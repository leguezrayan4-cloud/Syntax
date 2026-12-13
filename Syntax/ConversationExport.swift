import SwiftUI
import UIKit

/// Partage natif (copier, Enregistrer dans Fichiers, Messages, Mail…).
struct SharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

enum ConversationExporter {
    static func text(_ conversation: Conversation) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateStyle = .long
        formatter.timeStyle = .short

        var output = "\(conversation.title)\n"
        output += "Exporté le \(formatter.string(from: Date()))\n"
        output += String(repeating: "─", count: 32) + "\n\n"

        for message in conversation.messages {
            output += message.role == .user ? "VOUS\n" : "SYNTAX\n"
            if let name = message.fileName {
                output += "[Fichier : \(name)]\n"
            }
            if message.images?.isEmpty == false {
                output += "[\(message.images?.count ?? 0) photo(s) jointe(s)]\n"
            }
            output += message.text + "\n\n"
        }
        return output
    }

    /// Génère un PDF paginé et renvoie son URL temporaire.
    static func pdf(_ conversation: Conversation) -> URL? {
        let pageSize = CGSize(width: 595, height: 842) // A4
        let margin: CGFloat = 42
        let contentWidth = pageSize.width - margin * 2

        let titleStyle: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 22),
            .foregroundColor: UIColor.black
        ]
        let metaStyle: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10),
            .foregroundColor: UIColor.darkGray
        ]
        let roleStyle: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 10),
            .foregroundColor: UIColor(red: 0.95, green: 0.45, blue: 0.0, alpha: 1)
        ]
        let bodyStyle: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 12),
            .foregroundColor: UIColor.black
        ]

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
        let data = renderer.pdfData { context in
            context.beginPage()
            var y = margin

            func ensure(_ height: CGFloat) {
                if y + height > pageSize.height - margin {
                    context.beginPage()
                    y = margin
                }
            }

            let title = NSAttributedString(string: conversation.title, attributes: titleStyle)
            ensure(title.size().height)
            title.draw(at: CGPoint(x: margin, y: y))
            y += title.size().height + 4

            let meta = NSAttributedString(
                string: "Exporté le \(DateFormatter.localizedString(from: Date(), dateStyle: .long, timeStyle: .short))",
                attributes: metaStyle
            )
            meta.draw(at: CGPoint(x: margin, y: y))
            y += meta.size().height + 18

            for message in conversation.messages {
                let role = NSAttributedString(
                    string: message.role == .user ? "VOUS" : "SYNTAX",
                    attributes: roleStyle
                )
                ensure(role.size().height + 6)
                role.draw(at: CGPoint(x: margin, y: y))
                y += role.size().height + 3

                var bodyText = message.text
                if let name = message.fileName { bodyText = "[Fichier : \(name)]\n" + bodyText }
                if let images = message.images, !images.isEmpty {
                    bodyText = "[\(images.count) photo(s) jointe(s)]\n" + bodyText
                }

                let body = NSAttributedString(string: bodyText.isEmpty ? "(vide)" : bodyText, attributes: bodyStyle)
                let height = body.boundingRect(
                    with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                ).height + 2

                ensure(height)
                body.draw(
                    with: CGRect(x: margin, y: y, width: contentWidth, height: height),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                )
                y += height + 16
            }
        }

        let safeName = conversation.title
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(safeName.isEmpty ? "conversation" : safeName)
            .appendingPathExtension("pdf")
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
