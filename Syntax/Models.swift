import Foundation

// Encodeurs/décodeurs partagés : les dates sont en ISO 8601 partout (local
// ET réseau) pour que le serveur Node (qui fait `Date.parse(updatedAt)`
// pour la fusion) comprenne exactement les mêmes timestamps que l'app.
enum SyntaxJSON {
    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }
    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

// Valeur JSON générique (les arguments d'outils peuvent être de plusieurs types)
enum JSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? c.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Valeur JSON inconnue")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }
}

// Messages échangés avec Ollama (format /api/chat)
struct APIMessage: Codable {
    var role: String
    var content: String?
    var tool_calls: [ToolCall]?
    var tool_name: String?
}

struct ToolCall: Codable {
    let function: ToolFunction
}

struct ToolFunction: Codable {
    let name: String
    let arguments: [String: JSONValue]
}

struct ToolSpec: Codable {
    let type: String
    let function: FunctionSpec
}

struct FunctionSpec: Codable {
    let name: String
    let description: String
    let parameters: JSONValue
}

struct ChatRequest: Codable {
    let model: String
    let messages: [APIMessage]
    let tools: [ToolSpec]?
    let stream: Bool
}

struct ChatResponse: Decodable {
    let message: APIMessage
}

// Message affiché et sauvegardé
struct DisplayMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable, Equatable {
        case user, assistant
    }

    var id = UUID()
    let role: Role
    let text: String
}

// Une conversation : stockée en local ET synchronisée avec Syntax Server.
// `id` est une chaîne stable (UUID en texte) pour matcher exactement le
// format JSON échangé avec le serveur (clé de fusion `byId`).
// `deleted` est un tombstone : au lieu de supprimer localement et de faire
// disparaître la conversation du prochain envoi au serveur (ce qui la
// ressusciterait sur les autres appareils), on marque `deleted = true` avec
// un `updatedAt` récent. Le serveur la retire alors de partout, puis purge
// le tombstone après 30 jours.
struct Conversation: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var messages: [DisplayMessage] = []
    var updatedAt: Date = Date()
    var deleted: Bool = false

    enum CodingKeys: String, CodingKey { case id, title, messages, updatedAt, deleted }

    init(id: String = UUID().uuidString, title: String, messages: [DisplayMessage] = [], updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id
        self.title = title
        self.messages = messages
        self.updatedAt = updatedAt
        self.deleted = deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        title = (try? c.decode(String.self, forKey: .title)) ?? "Conversation"
        messages = (try? c.decode([DisplayMessage].self, forKey: .messages)) ?? []
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
        deleted = (try? c.decode(Bool.self, forKey: .deleted)) ?? false
    }
}
