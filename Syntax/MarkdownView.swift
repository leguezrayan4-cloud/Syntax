import SwiftUI
import UIKit

/// Rendu Markdown léger mais complet : paragraphes, titres, listes, citations,
/// blocs de code avec bouton « Copier », gras/italique/code inline.
struct MarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.parse(text).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(AIFont.current.font(size: 16))
    }

    private static func headingFont(_ level: Int) -> Font {
        switch level {
        case ...1: return .title3.weight(.bold)
        case 2: return .headline
        default: return .subheadline.weight(.semibold)
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .paragraph(let value):
            Text(inline(value))
                .fixedSize(horizontal: false, vertical: true)

        case .heading(let level, let value):
            Text(inline(value))
                .font(Self.headingFont(level))
                .padding(.top, 2)
                .fixedSize(horizontal: false, vertical: true)

        case .bullets(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 7) {
                        Text("•").fontWeight(.bold).foregroundStyle(.secondary)
                        Text(inline(item)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .numbered(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(index + 1).").fontWeight(.semibold).foregroundStyle(.secondary)
                        Text(inline(item)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .quote(let value):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Theme.gradient)
                    .frame(width: 3)
                Text(inline(value))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)

        case .divider:
            Divider().opacity(0.4)

        case .code(let language, let code):
            CodeBlockView(language: language, code: code)
        }
    }

    private func inline(_ value: String) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        return (try? AttributedString(markdown: value, options: options)) ?? AttributedString(value)
    }

    // MARK: - Analyseur de blocs

    enum MarkdownBlock {
        case paragraph(String)
        case heading(Int, String)
        case bullets([String])
        case numbered([String])
        case quote(String)
        case divider
        case code(String?, String)
    }

    static func parse(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let lines = source.components(separatedBy: .newlines)
        var index = 0

        func isBlockStart(_ line: String) -> Bool {
            let value = line.trimmingCharacters(in: .whitespaces)
            if value.isEmpty { return true }
            if value.hasPrefix("```") || value.hasPrefix("#") || value.hasPrefix("> ") { return true }
            if value == "---" || value == "***" { return true }
            if value.hasPrefix("- ") || value.hasPrefix("* ") || value.hasPrefix("• ") { return true }
            if let first = value.first, first.isNumber, value.contains(".") || value.contains(")") {
                let head = value.prefix(while: { $0.isNumber })
                if let next = value.dropFirst(head.count).first, next == "." || next == ")" { return true }
            }
            return false
        }

        while index < lines.count {
            let raw = lines[index]
            let line = raw.trimmingCharacters(in: .whitespaces)

            if line.isEmpty { index += 1; continue }

            if line.hasPrefix("```") {
                let language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.trimmingCharacters(in: .whitespaces).hasPrefix("```") { index += 1; break }
                    code.append(candidate)
                    index += 1
                }
                blocks.append(.code(language.isEmpty ? nil : language, code.joined(separator: "\n")))
                continue
            }

            if line == "---" || line == "***" {
                blocks.append(.divider)
                index += 1
                continue
            }

            if line.hasPrefix("#") {
                let hashes = line.prefix(while: { $0 == "#" })
                let content = line.dropFirst(hashes.count).trimmingCharacters(in: .whitespaces)
                blocks.append(.heading(hashes.count, content))
                index += 1
                continue
            }

            if line.hasPrefix("> ") {
                var quoted: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix("> ") else { break }
                    quoted.append(String(candidate.dropFirst(2)))
                    index += 1
                }
                blocks.append(.quote(quoted.joined(separator: "\n")))
                continue
            }

            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                var items: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix("- ") || candidate.hasPrefix("* ") || candidate.hasPrefix("• ") else { break }
                    items.append(String(candidate.dropFirst(2)))
                    index += 1
                }
                blocks.append(.bullets(items))
                continue
            }

            if let first = line.first, first.isNumber {
                let digits = line.prefix(while: { $0.isNumber })
                let rest = line.dropFirst(digits.count)
                if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                    var items: [String] = []
                    while index < lines.count {
                        let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                        let candidateDigits = candidate.prefix(while: { $0.isNumber })
                        let candidateRest = candidate.dropFirst(candidateDigits.count)
                        guard !candidateDigits.isEmpty,
                              candidateRest.hasPrefix(". ") || candidateRest.hasPrefix(") ") else { break }
                        items.append(String(candidateRest.dropFirst(2)))
                        index += 1
                    }
                    blocks.append(.numbered(items))
                    continue
                }
            }

            var paragraph: [String] = []
            while index < lines.count {
                let candidate = lines[index]
                if !paragraph.isEmpty, isBlockStart(candidate) { break }
                paragraph.append(candidate.trimmingCharacters(in: .whitespaces))
                index += 1
            }
            let joined = paragraph.joined(separator: "\n")
            if !joined.isEmpty { blocks.append(.paragraph(joined)) }
        }

        return blocks
    }
}

struct CodeBlockView: View {
    let language: String?
    let code: String

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text((language ?? "code").uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                    Haptics.play(.success)
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copié" : "Copier", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.04))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.1), lineWidth: 1))
    }
}
