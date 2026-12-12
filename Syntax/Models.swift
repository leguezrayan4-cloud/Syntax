import Foundation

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
struct DisplayMessage: Identifiable, Codable {
    enum Role: String, Codable {
        case user, assistant
    }

    var id = UUID()
    let role: Role
    let text: String
}

// Une conversation sauvegardée sur l'iPhone
struct Conversation: Identifiable, Codable {
    var id = UUID()
    var title: String
    var messages: [DisplayMessage] = []
    var updatedAt = Date()
}
