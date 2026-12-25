import AppKit
import Foundation

enum TextTransformAction: String, CaseIterable, Identifiable {
    case trimWhitespace
    case singleLine
    case uppercase
    case lowercase
    case prettyJSON
    case minifyJSON
    case urlEncode
    case urlDecode
    case base64Encode
    case base64Decode

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trimWhitespace: return L10n.text("去除首尾空白", en: "Trim Whitespace")
        case .singleLine: return L10n.text("合并为单行", en: "Join Single Line")
        case .uppercase: return L10n.text("转为大写", en: "UPPERCASE")
        case .lowercase: return L10n.text("转为小写", en: "lowercase")
        case .prettyJSON: return L10n.text("JSON 格式化", en: "Pretty JSON")
        case .minifyJSON: return L10n.text("JSON 压缩", en: "Minify JSON")
        case .urlEncode: return L10n.text("URL 编码", en: "URL Encode")
        case .urlDecode: return L10n.text("URL 解码", en: "URL Decode")
        case .base64Encode: return L10n.text("Base64 编码", en: "Base64 Encode")
        case .base64Decode: return L10n.text("Base64 解码", en: "Base64 Decode")
        }
    }

    var icon: String {
        switch self {
        case .trimWhitespace: return "scissors"
        case .singleLine: return "text.line.first.and.arrowtriangle.forward"
        case .uppercase: return "textformat.size.larger"
        case .lowercase: return "textformat.size.smaller"
        case .prettyJSON: return "curlybraces"
        case .minifyJSON: return "curlybraces.square"
        case .urlEncode, .urlDecode: return "link"
        case .base64Encode, .base64Decode: return "lock.doc"
        }
    }
}

struct ColorFormatItem: Identifiable, Equatable {
    let id: String
    let label: String
    let value: String
}

enum TextTransformer {
    static func apply(_ action: TextTransformAction, to text: String) -> String? {
        switch action {
        case .trimWhitespace:
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        case .singleLine:
            return text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        case .uppercase:
            return text.uppercased()
        case .lowercase:
            return text.lowercased()
        case .prettyJSON:
            return formatJSON(text, pretty: true)
        case .minifyJSON:
            return formatJSON(text, pretty: false)
        case .urlEncode:
            return text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        case .urlDecode:
            return text.removingPercentEncoding
        case .base64Encode:
            return Data(text.utf8).base64EncodedString()
        case .base64Decode:
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = Data(base64Encoded: cleaned),
                  let decoded = String(data: data, encoding: .utf8) else { return nil }
            return decoded
        }
    }

    static func availableActions(for text: String) -> [TextTransformAction] {
        var actions: [TextTransformAction] = [
            .trimWhitespace,
            .singleLine,
            .uppercase,
            .lowercase
        ]
        if formatJSON(text, pretty: true) != nil {
            actions.append(contentsOf: [.prettyJSON, .minifyJSON])
        }
        actions.append(contentsOf: [.urlEncode, .urlDecode, .base64Encode])
        if apply(.base64Decode, to: text) != nil {
            actions.append(.base64Decode)
        }
        return actions
    }

    static func formatJSON(_ text: String, pretty: Bool) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("["),
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        let options: JSONSerialization.WritingOptions = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        guard let output = try? JSONSerialization.data(withJSONObject: object, options: options),
              let formatted = String(data: output, encoding: .utf8) else {
            return nil
        }
        return formatted
    }

    static func detectURL(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    static func looksLikeCode(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("\n") || trimmed.count >= 24 else { return false }
        let codeTokens = [
            "func ", "struct ", "class ", "import ", "let ", "var ", "return ",
            "const ", "function ", "=>", "def ", "SELECT ", "FROM ",
            "#!/", "```", "{", "};", "()", "->", "=="
        ]
        let hits = codeTokens.reduce(0) { $0 + (trimmed.contains($1) ? 1 : 0) }
        return hits >= 2 || formatJSON(trimmed, pretty: true) != nil
    }

    static func looksLikeMarkdown(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else { return false }
        var score = 0
        if trimmed.range(of: #"(?m)^#{1,6}\s+\S"#, options: .regularExpression) != nil { score += 2 }
        if trimmed.range(of: #"\*\*[^*\n]+\*\*"#, options: .regularExpression) != nil { score += 1 }
        if trimmed.range(of: #"\[[^\]\n]+\]\(https?://[^\)\s]+\)"#, options: .regularExpression) != nil { score += 2 }
        if trimmed.range(of: #"(?m)^[-*+]\s+\S"#, options: .regularExpression) != nil { score += 1 }
        if trimmed.range(of: #"`[^`\n]+`"#, options: .regularExpression) != nil { score += 1 }
        return score >= 2
    }

    static func colorFormats(for hex: String) -> [ColorFormatItem] {
        guard let nsColor = NSColor(hexString: hex)?.usingColorSpace(.sRGB) else {
            return [ColorFormatItem(id: "hex", label: "HEX", value: hex)]
        }
        let r = nsColor.redComponent
        let g = nsColor.greenComponent
        let b = nsColor.blueComponent
        let rInt = Int(round(r * 255))
        let gInt = Int(round(g * 255))
        let bInt = Int(round(b * 255))

        let (h, s, l) = rgbToHSL(r: r, g: g, b: b)

        return [
            ColorFormatItem(id: "hex", label: "HEX", value: nsColor.clipStackHexString),
            ColorFormatItem(id: "rgb", label: "RGB", value: "rgb(\(rInt), \(gInt), \(bInt))"),
            ColorFormatItem(id: "hsl", label: "HSL", value: "hsl(\(Int(round(h))), \(Int(round(s * 100)))%, \(Int(round(l * 100)))%)"),
            ColorFormatItem(
                id: "swiftui",
                label: "SwiftUI",
                value: String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b)
            ),
            ColorFormatItem(
                id: "nscolor",
                label: "NSColor",
                value: String(format: "NSColor(srgbRed: %.3f, green: %.3f, blue: %.3f, alpha: 1.0)", r, g, b)
            )
        ]
    }

    static func containsTemplatePlaceholders(_ text: String) -> Bool {
        let tokens = ["{{date}}", "{{time}}", "{{datetime}}", "{{uuid}}", "{{clipboard}}"]
        return tokens.contains { text.contains($0) }
    }

    static func expandTemplate(
        _ text: String,
        clipboard: String?,
        now: Date = Date(),
        uuidProvider: () -> String = { UUID().uuidString }
    ) -> String {
        guard containsTemplatePlaceholders(text) else { return text }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")

        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateStr = dateFormatter.string(from: now)

        dateFormatter.dateFormat = "HH:mm:ss"
        let timeStr = dateFormatter.string(from: now)

        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"
        let dateTimeStr = dateFormatter.string(from: now)

        var output = text
            .replacingOccurrences(of: "{{date}}", with: dateStr)
            .replacingOccurrences(of: "{{time}}", with: timeStr)
            .replacingOccurrences(of: "{{datetime}}", with: dateTimeStr)
            .replacingOccurrences(of: "{{clipboard}}", with: clipboard ?? "")

        while let range = output.range(of: "{{uuid}}") {
            output.replaceSubrange(range, with: uuidProvider())
        }
        return output
    }

    private static func rgbToHSL(r: CGFloat, g: CGFloat, b: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC
        let l = (maxC + minC) / 2

        var h: CGFloat = 0
        var s: CGFloat = 0

        if delta > 0.0001 {
            s = delta / (1 - abs(2 * l - 1))
            if maxC == r {
                h = 60 * (((g - b) / delta).truncatingRemainder(dividingBy: 6))
            } else if maxC == g {
                h = 60 * (((b - r) / delta) + 2)
            } else {
                h = 60 * (((r - g) / delta) + 4)
            }
            if h < 0 { h += 360 }
        }
        return (h, min(max(s, 0), 1), min(max(l, 0), 1))
    }
}
