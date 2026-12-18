import Foundation

/// Appels du serveur liés aux projets, membres, invitations et liens de lecture seule.
/// Le jeton de compte est ajouté automatiquement par `request(path:method:)`.
extension SyntaxServerClient {

    func fetchProjects() async throws -> [Project] {
        let req = try request(path: "/api/projects", method: "GET")
        let data = try await send(req)
        guard let list = try? SyntaxJSON.decoder.decode([Project].self, from: data) else {
            throw SyntaxServerError.decoding
        }
        return list
    }

    func putProjects(_ projects: [Project]) async throws -> [Project] {
        var req = try request(path: "/api/projects", method: "PUT")
        req.httpBody = try SyntaxJSON.encoder.encode(ProjectSyncBody(projects: projects))
        let data = try await send(req)
        guard let list = try? SyntaxJSON.decoder.decode([Project].self, from: data) else {
            throw SyntaxServerError.decoding
        }
        return list
    }

    func deleteProject(_ projectId: String) async throws {
        let req = try request(path: "/api/projects/\(projectId)", method: "DELETE")
        _ = try await send(req)
    }

    func removeMember(projectId: String, userId: String) async throws {
        let req = try request(path: "/api/projects/\(projectId)/members/\(userId)", method: "DELETE")
        _ = try await send(req)
    }

    func banMember(projectId: String, userId: String) async throws {
        let req = try request(path: "/api/projects/\(projectId)/members/\(userId)/ban", method: "POST")
        _ = try await send(req)
    }

    func setMemberRole(projectId: String, userId: String, role: String) async throws {
        var req = try request(path: "/api/projects/\(projectId)/members/\(userId)", method: "PATCH")
        req.httpBody = try JSONEncoder().encode(["role": role])
        _ = try await send(req)
    }

    func createInvitation(projectId: String, role: String, hours: Double = 72) async throws -> String {
        var req = try request(path: "/api/projects/\(projectId)/invitations", method: "POST")
        req.httpBody = try JSONEncoder().encode(InvitationBody(role: role, hours: hours))
        let data = try await send(req)
        guard let answer = try? JSONDecoder().decode(InvitationAnswer.self, from: data) else {
            throw SyntaxServerError.decoding
        }
        return answer.code
    }

    func acceptInvitation(code: String) async throws {
        let req = try request(path: "/api/invitations/\(code)/accept", method: "POST")
        _ = try await send(req)
    }

    /// Crée un lien public en lecture seule pour une conversation. Renvoie le chemin relatif.
    func createShareLink(conversationId: String) async throws -> String {
        let req = try request(path: "/api/conversations/\(conversationId)/share", method: "POST")
        let data = try await send(req)
        guard let answer = try? JSONDecoder().decode(ShareAnswer.self, from: data) else {
            throw SyntaxServerError.decoding
        }
        return answer.url
    }
}

private struct ProjectSyncBody: Encodable {
    let projects: [Project]
}

private struct InvitationBody: Encodable {
    let role: String
    let hours: Double
}

private struct InvitationAnswer: Decodable {
    let code: String
}

private struct ShareAnswer: Decodable {
    let url: String
}
