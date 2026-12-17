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
    /// Images JPEG encodées en base64 (sans préfixe `data:`), acceptées par
    /// `messages[].images` côté serveur et par les modèles de vision Ollama.
    var images: [String]?

    init(role: String, content: String?, tool_calls: [ToolCall]? = nil, tool_name: String? = nil, images: [String]? = nil) {
        self.role = role
        self.content = content
        self.tool_calls = tool_calls
        self.tool_name = tool_name
        self.images = images
    }
}

struct ToolCall: Codable {
    let function: ToolFunction
}

struct ToolFunction: Codable {
    let name: String
    let arguments: [String: JSONValue]

    enum CodingKeys: String, CodingKey { case name, arguments }

    init(name: String, arguments: [String: JSONValue]) {
        self.name = name
        self.arguments = arguments
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        // Ollama renvoie parfois les arguments sous forme de chaîne JSON.
        if let dict = try? c.decode([String: JSONValue].self, forKey: .arguments) {
            arguments = dict
        } else if let raw = try? c.decode(String.self, forKey: .arguments),
                  let data = raw.data(using: .utf8),
                  let dict = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
            arguments = dict
        } else {
            arguments = [:]
        }
    }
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

// Message affiché et sauvegardé. Les photos sont conservées en JPEG (Data) et
// affichées dans la bulle ; elles sont reconverties en base64 à l'envoi.
struct DisplayMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable, Equatable {
        case user, assistant
    }

    var id = UUID()
    let role: Role
    var text: String
    var images: [Data]? = nil
    var fileName: String? = nil
    var at: Date = Date()
    var edited: Bool = false
    /// Vidéos et documents joints, stockés sur le disque (voir AttachmentStore).
    var files: [AttachedFile]? = nil
    /// Lignes d'activité de l'IA, conservées après la réponse.
    var activities: [ActivityLine]? = nil
    /// Réflexion du modèle (texte brut), conservée pour la ligne dépliable.
    var thinking: String? = nil
    /// Durée de la génération en secondes, pour « A réfléchi 4 s ».
    var thinkingSeconds: Double? = nil
    /// Morceaux de la réponse, dans l'ordre réel (texte, activité, texte…). nil = ancienne réponse.
    var segments: [MessageSegment]? = nil

    enum CodingKeys: String, CodingKey { case id, role, text, images, fileName, at, edited, files, activities, thinking, thinkingSeconds, segments }

    init(role: Role, text: String, images: [Data]? = nil, fileName: String? = nil, files: [AttachedFile]? = nil, at: Date = Date()) {
        self.role = role
        self.text = text
        self.images = images
        self.fileName = fileName
        self.files = files
        self.at = at
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        role = (try? c.decode(Role.self, forKey: .role)) ?? .assistant
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        images = try? c.decode([Data].self, forKey: .images)
        fileName = try? c.decode(String.self, forKey: .fileName)
        at = (try? c.decode(Date.self, forKey: .at)) ?? Date.distantPast
        edited = (try? c.decode(Bool.self, forKey: .edited)) ?? false
        files = try? c.decode([AttachedFile].self, forKey: .files)
        activities = try? c.decode([ActivityLine].self, forKey: .activities)
        thinking = try? c.decode(String.self, forKey: .thinking)
        thinkingSeconds = try? c.decode(Double.self, forKey: .thinkingSeconds)
        segments = try? c.decode([MessageSegment].self, forKey: .segments)
    }
}

// Une conversation : stockée en local ET synchronisée avec Syntax Server.
// `id` est une chaîne stable (UUID en texte) pour matcher exactement le
// format JSON échangé avec le serveur (clé de fusion `byId`).
// `deleted` est un tombstone : au lieu de supprimer localement et de faire
// disparaître la conversation du prochain envoi au serveur (ce qui la
// ressusciterait sur les autres appareils), on marque `deleted = true` avec
// un `updatedAt` récent et une date `deletedAt`. Les messages sont conservés
// 30 jours dans la corbeille (restaurables), puis purgés définitivement côté
// serveur et côté app.
// `pinned` épingle la conversation en haut ; `autoTitleDone` empêche l'IA de
// renommer une conversation que l'utilisateur a déjà renommée.
struct Conversation: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var messages: [DisplayMessage] = []
    var updatedAt: Date = Date()
    var deleted: Bool = false
    /// Date d'entrée dans la corbeille : la conversation et ses messages sont
    /// conservés 30 jours, puis purgés. nil quand la conversation est active.
    var deletedAt: Date? = nil
    var pinned: Bool = false
    var autoTitleDone: Bool = false
    var projectId: String? = nil
    /// Dernière interaction (envoi ou modification) : pilote le libellé « Il y a … ».
    var lastInteractionAt: Date = Date()
    /// Conversation verrouillée : Face ID demandé avant de l'ouvrir.
    var locked: Bool = false

    enum CodingKeys: String, CodingKey { case id, title, messages, updatedAt, deleted, deletedAt, pinned, autoTitleDone, projectId, lastInteractionAt, locked }

    init(
        id: String = UUID().uuidString,
        title: String,
        messages: [DisplayMessage] = [],
        updatedAt: Date = Date(),
        deleted: Bool = false,
        pinned: Bool = false,
        autoTitleDone: Bool = false,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.updatedAt = updatedAt
        self.deleted = deleted
        self.deletedAt = deleted ? (deletedAt ?? updatedAt) : nil
        self.pinned = pinned
        self.autoTitleDone = autoTitleDone
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        title = (try? c.decode(String.self, forKey: .title)) ?? "Conversation"
        messages = (try? c.decode([DisplayMessage].self, forKey: .messages)) ?? []
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
        deleted = (try? c.decode(Bool.self, forKey: .deleted)) ?? false
        deletedAt = try? c.decode(Date.self, forKey: .deletedAt)
        if !deleted {
            deletedAt = nil
        } else if deletedAt == nil {
            // Ancien tombstone sans date de suppression : `updatedAt` la datait.
            deletedAt = updatedAt
        }
        pinned = (try? c.decode(Bool.self, forKey: .pinned)) ?? false
        autoTitleDone = (try? c.decode(Bool.self, forKey: .autoTitleDone)) ?? false
        projectId = try? c.decode(String.self, forKey: .projectId)
        lastInteractionAt = (try? c.decode(Date.self, forKey: .lastInteractionAt)) ?? updatedAt
        locked = (try? c.decode(Bool.self, forKey: .locked)) ?? false
    }
}

/// Construit les messages envoyés au serveur : prompt système + instructions
/// personnalisées + historique récent, avec les photos en base64.
enum PromptBuilder {
    static let maxHistory = 20
    // Budget approximatif de tokens pour l'historique envoyé (hors prompt
    // système), pour rester sous la fenêtre de contexte du serveur même si
    // les 20 derniers messages sont longs (code, texte collé...). ~4 car. /
    // token en moyenne pour du texte mixte FR/code : on reste prudent.
    private static let approxHistoryCharBudget = 10_000

    /// Seules les instructions personnalisées de l'utilisateur partent avec la requête.
    /// La personnalité et les règles de Syntax sont dans le modèle (Modelfile côté serveur).
    static var customInstructionsMessage: String? {
        let custom = UserDefaults.standard.string(forKey: AppSettings.customInstructionsKey) ?? ""
        let clean = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        return "Instructions personnalisées de l'utilisateur (à respecter) :\n" + clean
    }

    static func messages(for conversation: Conversation) -> [APIMessage] {
        messages(from: conversation.messages)
    }

    static func messages(from history: [DisplayMessage]) -> [APIMessage] {
        // On part des 20 derniers messages, mais on retire en plus les plus
        // anciens si leur volume total dépasse le budget : ça évite qu'une
        // conversation avec de longs messages dépasse la fenêtre de contexte
        // du serveur et fasse tronquer le prompt système ou la question en
        // cours par Ollama (symptôme : réponses qui partent hors sujet).
        // La dernière question de l'utilisateur est toujours gardée, même
        // seule, quitte à dépasser légèrement le budget.
        var recent = Array(history.suffix(maxHistory))
        var totalChars = recent.reduce(0) { $0 + $1.text.count }
        while recent.count > 1 && totalChars > approxHistoryCharBudget {
            totalChars -= recent.removeFirst().text.count
        }

        var result: [APIMessage] = []
        if let custom = customInstructionsMessage {
            result.append(APIMessage(role: "system", content: custom))
        }
        for message in recent {
            let images = message.images?.compactMap { $0.isEmpty ? nil : $0.base64EncodedString() }
            result.append(APIMessage(
                role: message.role == .user ? "user" : "assistant",
                // L'IA ne voit pas la vidéo, mais elle doit savoir qu'elle a été envoyée.
                content: message.text.isEmpty && !(message.files ?? []).isEmpty
                    ? "Fichier joint : " + (message.files ?? []).map(\.name).joined(separator: ", ")
                    : message.text,
                images: (images?.isEmpty == false) ? images : nil
            ))
        }
        return result
    }
}

enum AppSettings {
    static let customInstructionsKey = "customInstructions"
    /// Portée de la mémoire de l'IA : par chat (défaut) ou globale au compte.
    static let memoryScopeKey = "memoryScope"
    static let memoryScopeChat = "chat"
    static let memoryScopeGlobal = "global"
    /// Emojis dans les réponses : interrupteur et niveau (0 = aucun, 100 = beaucoup ; 50 par défaut).
    static let emojiEnabledKey = "emojiEnabled"
    static let emojiLevelKey = "emojiLevel"

    /// Niveau envoyé au serveur avec chaque génération.
    static var emojiLevelForRequest: Int {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: emojiEnabledKey) as? Bool ?? true
        guard enabled else { return 0 }
        return Int(defaults.object(forKey: emojiLevelKey) as? Double ?? 50)
    }
    static let textSizeKey = "textSizeOption"
    static let faceIDKey = "faceIDEnabled"
    static let appearanceKey = "appearanceMode"
    static let bottomBarHiddenKey = "bottomBarHidden"
    static let deleteChatsWithProjectKey = "deleteChatsWithProject"
}

/// Une ligne d'activité de l'IA, avec ses sous-lignes pliables.
/// Morceau d'une réponse : du texte, ou une ligne d'activité (par son identifiant).
enum MessageSegment: Codable, Equatable {
    case text(String)
    case activity(UUID)
}

struct ActivityLine: Identifiable, Codable, Equatable {
    var id = UUID()
    let label: String
    var isExpanded: Bool = false
    var subLines: [ActivitySubLine] = []
    var createdAt: Date = Date()
}

/// Sous-ligne d'activité (ex: site consulté avec logo).
struct ActivitySubLine: Identifiable, Codable, Equatable {
    var id = UUID()
    let label: String
    var icon: String? = nil
}

/// Titre généré par le questionnaire d'instructions personnalisées.
struct CustomProfile: Codable, Equatable {
    var firstName: String = ""
    var lastName: String = ""
    var age: String = ""
    var other: String = ""

    var isEmpty: Bool {
        firstName.isEmpty && lastName.isEmpty && age.isEmpty && other.isEmpty
    }

    var summary: String {
        var parts: [String] = []
        if !firstName.isEmpty { parts.append("Prénom : \(firstName)") }
        if !lastName.isEmpty { parts.append("Nom : \(lastName)") }
        if !age.isEmpty { parts.append("Âge : \(age)") }
        if !other.isEmpty { parts.append("Autre : \(other)") }
        return parts.joined(separator: " | ")
    }
}

/// Projet regroupant des conversations. `members` et `isShared` servent au partage.
/// Membre d'un projet, tel que renvoyé par le serveur.
struct ProjectMember: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var role: String

    init(id: String, name: String, role: String = "reader") {
        self.id = id
        self.name = name
        self.role = role
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? id
        role = (try? c.decode(String.self, forKey: .role)) ?? "reader"
    }

    var roleTitle: String {
        switch role {
        case "owner": return "Propriétaire"
        case "admin": return "Administrateur"
        case "editor": return "Éditeur"
        case "commenter": return "Commentateur"
        default: return "Lecteur"
        }
    }
}

/// Projet regroupant des conversations. Les membres et le rôle de l'utilisateur
/// viennent du serveur ; un projet créé hors ligne a `ownerId == "local-user"`
/// tant qu'il n'a pas été envoyé.
struct Project: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var isShared: Bool
    var members: [ProjectMember]
    var ownerId: String
    var createdAt: Date
    var banned: [ProjectMember] = []
    /// Rôle de l'utilisateur courant dans ce projet.
    var role: String = "owner"

    enum CodingKeys: String, CodingKey { case id, name, isShared, members, ownerId, createdAt, banned, role }

    init(id: String = UUID().uuidString, name: String, isShared: Bool = false, members: [ProjectMember] = [], ownerId: String = "local-user", createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.isShared = isShared
        self.members = members
        self.ownerId = ownerId
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? "Projet"
        isShared = (try? c.decode(Bool.self, forKey: .isShared)) ?? false
        members = (try? c.decode([ProjectMember].self, forKey: .members)) ?? []
        ownerId = (try? c.decode(String.self, forKey: .ownerId)) ?? "local-user"
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
        banned = (try? c.decode([ProjectMember].self, forKey: .banned)) ?? []
        role = (try? c.decode(String.self, forKey: .role)) ?? "owner"
    }

    /// Peut gérer le projet (renommer, inviter, exclure, partager).
    var canManage: Bool { role == "owner" || role == "admin" }
}
