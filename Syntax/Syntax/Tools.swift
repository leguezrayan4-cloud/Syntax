import Foundation

// Outils que l'IA peut appeler. Chaque résultat est exact et vérifiable.
enum ToolBox {
    static let specs: [ToolSpec] = [calculator, currentTime]

    private static let calculator = ToolSpec(
        type: "function",
        function: FunctionSpec(
            name: "calculator",
            description: "Calcule une expression arithmétique exacte. Utilise-le pour TOUT calcul, jamais de tête.",
            parameters: .object([
                "type": .string("object"),
                "properties": .object([
                    "expression": .object([
                        "type": .string("string"),
                        "description": .string("Expression avec des chiffres et + - * / ( ), par exemple (12 + 3) * 4")
                    ])
                ]),
                "required": .array([.string("expression")])
            ])
        )
    )

    private static let currentTime = ToolSpec(
        type: "function",
        function: FunctionSpec(
            name: "current_time",
            description: "Donne la date et l'heure actuelles de l'iPhone. Utilise-le dès que la date ou l'heure compte.",
            parameters: .object([
                "type": .string("object"),
                "properties": .object([:])
            ])
        )
    )

    static func run(name: String, arguments: [String: JSONValue]) -> String {
        switch name {
        case "calculator":
            return calculate(arguments["expression"]?.stringValue ?? "")
        case "current_time":
            let f = DateFormatter()
            f.locale = Locale(identifier: "fr_FR")
            f.dateStyle = .full
            f.timeStyle = .short
            return f.string(from: Date())
        default:
            return "Outil inconnu : \(name)"
        }
    }

    static func calculate(_ expression: String) -> String {
        var parser = ArithmeticParser(expression)
        guard let value = parser.parse() else {
            return "Calcul impossible : expression invalide ou division par zéro."
        }
        if value.rounded() == value && abs(value) < 1e15 {
            return String(Int(value))
        }
        return String(value)
    }
}

// Petit analyseur arithmétique : pas d'évaluation de code, seulement + - * / et parenthèses
struct ArithmeticParser {
    private let chars: [Character]
    private var pos = 0

    init(_ text: String) {
        chars = Array(text.filter { !$0.isWhitespace })
    }

    mutating func parse() -> Double? {
        guard let value = expression(), pos == chars.count else { return nil }
        return value
    }

    private mutating func expression() -> Double? {
        guard var value = term() else { return nil }
        while pos < chars.count, chars[pos] == "+" || chars[pos] == "-" {
            let op = chars[pos]
            pos += 1
            guard let rhs = term() else { return nil }
            value = op == "+" ? value + rhs : value - rhs
        }
        return value
    }

    private mutating func term() -> Double? {
        guard var value = factor() else { return nil }
        while pos < chars.count, chars[pos] == "*" || chars[pos] == "/" {
            let op = chars[pos]
            pos += 1
            guard let rhs = factor() else { return nil }
            if op == "/" {
                if rhs == 0 { return nil }
                value /= rhs
            } else {
                value *= rhs
            }
        }
        return value
    }

    private mutating func factor() -> Double? {
        if pos < chars.count, chars[pos] == "-" {
            pos += 1
            guard let value = factor() else { return nil }
            return -value
        }
        if pos < chars.count, chars[pos] == "(" {
            pos += 1
            guard let value = expression(), pos < chars.count, chars[pos] == ")" else { return nil }
            pos += 1
            return value
        }
        let start = pos
        while pos < chars.count, chars[pos].isNumber || chars[pos] == "." {
            pos += 1
        }
        return Double(String(chars[start..<pos]))
    }
}
