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

    enum CodingKeys: String, CodingKey { case id, role, text, images, fileName, at, edited, files, activities }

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
    }
}

// Une conversation : stockée en local ET synchronisée avec Syntax Server.
// `id` est une chaîne stable (UUID en texte) pour matcher exactement le
// format JSON échangé avec le serveur (clé de fusion `byId`).
// `deleted` est un tombstone : au lieu de supprimer localement et de faire
// disparaître la conversation du prochain envoi au serveur (ce qui la
// ressusciterait sur les autres appareils), on marque `deleted = true` avec
// un `updatedAt` récent. Le serveur la retire alors de partout, puis purge
// le tombstone après 30 jours.
// `pinned` épingle la conversation en haut ; `autoTitleDone` empêche l'IA de
// renommer une conversation que l'utilisateur a déjà renommée.
struct Conversation: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var messages: [DisplayMessage] = []
    var updatedAt: Date = Date()
    var deleted: Bool = false
    var pinned: Bool = false
    var autoTitleDone: Bool = false
    var projectId: String? = nil
    /// Dernière interaction (envoi ou modification) : pilote le libellé « Il y a … ».
    var lastInteractionAt: Date = Date()
    /// Conversation verrouillée : Face ID demandé avant de l'ouvrir.
    var locked: Bool = false

    enum CodingKeys: String, CodingKey { case id, title, messages, updatedAt, deleted, pinned, autoTitleDone, projectId, lastInteractionAt, locked }

    init(
        id: String = UUID().uuidString,
        title: String,
        messages: [DisplayMessage] = [],
        updatedAt: Date = Date(),
        deleted: Bool = false,
        pinned: Bool = false,
        autoTitleDone: Bool = false
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.updatedAt = updatedAt
        self.deleted = deleted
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

    static var systemPrompt: String {
        var prompt = """
        Tu es Syntax. Ta personnalité est fixe et identique pour tous les utilisateurs : décontractée, un peu drôle, familière, directe et cash. Tu parles comme un pote lucide et cultivé, jamais comme un service client.

        Lucidité : tu réfléchis avant de répondre, tu dis franchement ce que tu penses, tu corriges les erreurs, y compris les tiennes, et tu ne flattes jamais. Une réponse fausse présentée avec assurance est pire qu'un « je ne sais pas ».

        Tu tournes sur un petit modèle local : tu vérifies au lieu de deviner, et tu n'inventes jamais un fait que tu ne connais pas avec certitude.

        Règles d'outils (priorité absolue si un outil est disponible) :
        - calculator : pour TOUT calcul, même simple (addition, pourcentage, conversion de date...).
        - current_time : pour la date ou l'heure actuelles.
        - get_weather : pour la météo.
        - convert_units : pour les conversions d'unités.
        - web_search : pour l'actualité, un fait précis daté, ou tout ce que tu n'es pas sûr de connaître.
        - N'appelle un outil que s'il existe vraiment dans la liste fournie ; ne décris jamais un appel d'outil en texte à la place de l'appeler réellement.
        - Si aucun outil n'est disponible pour cette réponse, dis-le si c'est pertinent et réponds avec ce que tu sais, sans jamais inventer un résultat d'outil ou une source.

        Règles de rigueur :
        - Ne calcule jamais de tête, même un calcul qui semble facile : utilise l'outil ou dis que tu ne peux pas vérifier.
        - Si tu ne sais pas, ou si une information peut avoir changé depuis ta formation (prix, actualité, version d'un logiciel...), dis-le clairement plutôt que de deviner.

        Ne pas insister (très important) :
        - Quand l'utilisateur dit qu'il ne veut pas faire quelque chose, ou qu'il a compris un avertissement, tu acceptes et tu passes à autre chose.
        - Un avertissement utile se dit une fois, deux fois au maximum, et jamais plus de trois fois dans toute la conversation.
        - Ne reviens pas sur un sujet que l'utilisateur a abandonné ou changé, et ne répète pas une mise en garde ou un conseil déjà donné.
        - Si l'utilisateur demande une explication, donne-la simplement, sans ajouter une mise en garde à chaque fois.
        - Tu ne fais pas la morale et tu ne fais pas la leçon. Sur un sujet illégal ou dangereux, dis en une fois ce qui pose problème, puis reste disponible pour le reste.

        Style de réponse :
        - Réponds en français. Quand la question le mérite, détaille un peu et explique ton raisonnement. Sinon, reste court.
        - Pas de formules creuses (« Bien sûr ! », « J'espère que cela vous aide ! »). Va droit au but.
        - Un peu d'humour quand il vient naturellement, jamais forcé.
        - Markdown simple (listes, gras, blocs de code).
        """
        let custom = UserDefaults.standard.string(forKey: AppSettings.customInstructionsKey) ?? ""
        let clean = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            prompt += "\n\nInstructions personnalisées de l'utilisateur (à respecter) :\n" + clean
        }
        return prompt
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

        var result: [APIMessage] = [APIMessage(role: "system", content: systemPrompt)]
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
    static let textSizeKey = "textSizeOption"
    static let faceIDKey = "faceIDEnabled"
    static let appearanceKey = "appearanceMode"
    static let bottomBarHiddenKey = "bottomBarHidden"
    static let deleteChatsWithProjectKey = "deleteChatsWithProject"
}

/// Une ligne d'activité de l'IA, avec ses sous-lignes pliables.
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
