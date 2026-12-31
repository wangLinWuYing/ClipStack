import AppKit
import Foundation

enum TextTransformAction: String, CaseIterable, Identifiable {
    case unwrapChineseParagraphs
    case redactChinesePII
    case normalizeCJKSpacing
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
        case .unwrapChineseParagraphs: return L10n.text("去 PDF / 网页硬断行", en: "Unwrap Hard Line Breaks")
        case .redactChinesePII: return L10n.text("文本一键隐私脱敏", en: "Mask Phone / Email / ID")
        case .normalizeCJKSpacing: return L10n.text("规范中英数字间距", en: "Normalize CJK Spacing")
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
        case .unwrapChineseParagraphs: return "text.justify.left"
        case .redactChinesePII: return "eye.slash"
        case .normalizeCJKSpacing: return "textformat.abc"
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
        case .unwrapChineseParagraphs:
            return unwrapParagraphs(text)
        case .redactChinesePII:
            return redactPII(text)
        case .normalizeCJKSpacing:
            return normalizeSpacing(text)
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

    private static let mdHeadingRegex = try! NSRegularExpression(pattern: #"(?m)^#{1,6}\s+\S"#)
    private static let mdBoldRegex = try! NSRegularExpression(pattern: #"\*\*[^*\n]+\*\*"#)
    private static let mdLinkRegex = try! NSRegularExpression(pattern: #"\[[^\]\n]+\]\(https?://[^\)\s]+\)"#)
    private static let mdListRegex = try! NSRegularExpression(pattern: #"(?m)^[-*+]\s+\S"#)
    private static let mdCodeRegex = try! NSRegularExpression(pattern: #"`[^`\n]+`"#)

    private static let templateFormatterLock = NSLock()
    private static let dateOnlyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let timeOnlyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()
    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static func availableActions(for text: String) -> [TextTransformAction] {
        var actions: [TextTransformAction] = [
            .unwrapChineseParagraphs,
            .redactChinesePII,
            .normalizeCJKSpacing,
            .trimWhitespace,
            .singleLine,
            .uppercase,
            .lowercase
        ]
        if isValidJSON(text) {
            actions.append(contentsOf: [.prettyJSON, .minifyJSON])
        }
        actions.append(contentsOf: [.urlEncode, .urlDecode, .base64Encode])
        if canDecodeBase64(text) {
            actions.append(.base64Decode)
        }
        return actions
    }

    private static let listLineRegex = try! NSRegularExpression(pattern: #"^(?:[-*•·]\s+|\d+[\.、\)]\s+|#{1,6}\s+)"#)
    private static let mobileRegex = try! NSRegularExpression(pattern: #"(?<!\d)(1[3-9]\d)\d{4}(\d{4})(?!\d)"#)
    private static let idCardRegex = try! NSRegularExpression(pattern: #"(?<!\d)(\d{4})\d{10}(\d{3}[\dXx])(?!\d)"#)
    private static let emailRegex = try! NSRegularExpression(pattern: #"([A-Za-z0-9._%+-])([A-Za-z0-9._%+-]*)(@[A-Za-z0-9.-]+\.[A-Za-z]{2,})"#)
    private static let cjkToLatRegex = try! NSRegularExpression(pattern: #"([\u4E00-\u9FFF])([A-Za-z0-9])"#)
    private static let latToCjkRegex = try! NSRegularExpression(pattern: #"([A-Za-z0-9])([\u4E00-\u9FFF])"#)

    /// 去除 PDF / 网页复制产生的句中硬断行，保留空行段落与列表条目。
    static func unwrapParagraphs(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var out: [String] = []
        var buffer = ""

        func flushBuffer() {
            let trimmed = buffer.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { out.append(trimmed) }
            buffer = ""
        }

        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flushBuffer()
                if out.last != "" { out.append("") }
                continue
            }
            let ns = line as NSString
            let isList = listLineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil
            if isList {
                flushBuffer()
                out.append(line)
                continue
            }
            if buffer.isEmpty {
                buffer = line
            } else {
                let lastChar = buffer.last
                let firstChar = line.first
                let needsSpace = (lastChar?.isASCII == true && lastChar?.isLetter == true)
                    || (firstChar?.isASCII == true && firstChar?.isLetter == true)
                buffer += (needsSpace ? " " : "") + line
            }
        }
        flushBuffer()
        while out.last == "" { out.removeLast() }
        return out.joined(separator: "\n")
    }

    /// 文本隐私一键脱敏：把手机号、18 位身份证与邮箱自动打星号，方便直接贴进工作群。
    static func redactPII(_ text: String) -> String {
        var result = text
        let fullRange = { (s: String) in NSRange(location: 0, length: (s as NSString).length) }
        result = idCardRegex.stringByReplacingMatches(in: result, range: fullRange(result), withTemplate: "$1**********$2")
        result = mobileRegex.stringByReplacingMatches(in: result, range: fullRange(result), withTemplate: "$1****$2")
        result = emailRegex.stringByReplacingMatches(in: result, range: fullRange(result), withTemplate: "$1***$3")
        return result
    }

    /// 规范中英文/数字混排间距，并把全角空格收敛为标准半角空格。
    static func normalizeSpacing(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "\u{3000}", with: " ")
        let fullRange = { (s: String) in NSRange(location: 0, length: (s as NSString).length) }
        result = cjkToLatRegex.stringByReplacingMatches(in: result, range: fullRange(result), withTemplate: "$1 $2")
        result = latToCjkRegex.stringByReplacingMatches(in: result, range: fullRange(result), withTemplate: "$1 $2")
        return result
    }

    private static let jsonValidLock = NSLock()
    private static var jsonValidCache: [String: Bool] = [:]

    static func isValidJSON(_ text: String) -> Bool {
        let utf8 = text.utf8
        let len = utf8.count
        guard len >= 2, len <= 262_144 else { return false }

        jsonValidLock.lock()
        if let hit = jsonValidCache[text] {
            jsonValidLock.unlock()
            return hit
        }
        jsonValidLock.unlock()

        let valid: Bool = text.utf8.withContiguousStorageIfAvailable { buf -> Bool in
            validateJSONBytes(buf)
        } ?? Array(utf8).withUnsafeBufferPointer { buf -> Bool in
            validateJSONBytes(buf)
        }

        jsonValidLock.lock()
        if jsonValidCache.count > 16 {
            jsonValidCache.removeAll(keepingCapacity: true)
        }
        jsonValidCache[text] = valid
        jsonValidLock.unlock()
        return valid
    }

    private static func validateJSONBytes(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        guard let base = bytes.baseAddress else { return false }
        var i = 0
        let end = bytes.count
        @inline(__always) func skipWS() {
            while i < end {
                let b = base[i]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { i += 1 } else { break }
            }
        }
        func parseString() -> Bool {
            guard i < end, base[i] == 0x22 else { return false }
            i += 1
            while i < end {
                let b = base[i]
                if b == 0x22 { i += 1; return true }
                if b == 0x5C {
                    i += 1
                    guard i < end else { return false }
                    let esc = base[i]
                    if esc == 0x75 { // \uXXXX
                        guard i + 4 < end else { return false }
                        i += 5
                    } else if esc == 0x22 || esc == 0x5C || esc == 0x2F || esc == 0x62 || esc == 0x66 || esc == 0x6E || esc == 0x72 || esc == 0x74 {
                        i += 1
                    } else {
                        return false
                    }
                } else if b < 0x20 {
                    return false
                } else {
                    i += 1
                }
            }
            return false
        }
        func parseNumber() -> Bool {
            if i < end && base[i] == 0x2D { i += 1 }
            guard i < end else { return false }
            if base[i] == 0x30 {
                i += 1
            } else if base[i] >= 0x31 && base[i] <= 0x39 {
                i += 1
                while i < end && base[i] >= 0x30 && base[i] <= 0x39 { i += 1 }
            } else {
                return false
            }
            if i < end && base[i] == 0x2E {
                i += 1
                guard i < end && base[i] >= 0x30 && base[i] <= 0x39 else { return false }
                while i < end && base[i] >= 0x30 && base[i] <= 0x39 { i += 1 }
            }
            if i < end && (base[i] == 0x65 || base[i] == 0x45) {
                i += 1
                if i < end && (base[i] == 0x2B || base[i] == 0x2D) { i += 1 }
                guard i < end && base[i] >= 0x30 && base[i] <= 0x39 else { return false }
                while i < end && base[i] >= 0x30 && base[i] <= 0x39 { i += 1 }
            }
            return true
        }
        func parseValue(depth: Int) -> Bool {
            guard depth < 64 else { return false }
            skipWS()
            guard i < end else { return false }
            switch base[i] {
            case 0x7B: // {
                i += 1
                skipWS()
                if i < end && base[i] == 0x7D { i += 1; return true }
                while true {
                    skipWS()
                    guard parseString() else { return false }
                    skipWS()
                    guard i < end && base[i] == 0x3A else { return false }
                    i += 1
                    guard parseValue(depth: depth + 1) else { return false }
                    skipWS()
                    guard i < end else { return false }
                    if base[i] == 0x2C { i += 1; continue }
                    if base[i] == 0x7D { i += 1; return true }
                    return false
                }
            case 0x5B: // [
                i += 1
                skipWS()
                if i < end && base[i] == 0x5D { i += 1; return true }
                while true {
                    guard parseValue(depth: depth + 1) else { return false }
                    skipWS()
                    guard i < end else { return false }
                    if base[i] == 0x2C { i += 1; continue }
                    if base[i] == 0x5D { i += 1; return true }
                    return false
                }
            case 0x22: return parseString()
            case 0x74: // true
                guard i + 4 <= end, base[i + 1] == 0x72, base[i + 2] == 0x75, base[i + 3] == 0x65 else { return false }
                i += 4; return true
            case 0x66: // false
                guard i + 5 <= end, base[i + 1] == 0x61, base[i + 2] == 0x6C, base[i + 3] == 0x73, base[i + 4] == 0x65 else { return false }
                i += 5; return true
            case 0x6E: // null
                guard i + 4 <= end, base[i + 1] == 0x75, base[i + 2] == 0x6C, base[i + 3] == 0x6C else { return false }
                i += 4; return true
            case 0x2D, 0x30...0x39: return parseNumber()
            default: return false
            }
        }
        skipWS()
        guard i < end, base[i] == 0x7B || base[i] == 0x5B else { return false }
        guard parseValue(depth: 0) else { return false }
        skipWS()
        return i == end
    }

    private static func canDecodeBase64(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let len = cleaned.utf8.count
        guard len >= 4, len % 4 == 0, len <= 262_144 else { return false }
        for b in cleaned.utf8 {
            let valid = (b >= 0x41 && b <= 0x5A) // A-Z
                || (b >= 0x61 && b <= 0x7A)      // a-z
                || (b >= 0x30 && b <= 0x39)      // 0-9
                || b == 0x2B || b == 0x2F || b == 0x3D // + / =
            if !valid { return false }
        }
        guard let data = Data(base64Encoded: cleaned) else { return false }
        return String(data: data, encoding: .utf8) != nil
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
        guard trimmed.count >= 24 || trimmed.contains("\n") else { return false }
        if let first = trimmed.utf8.first, (first == 0x7B || first == 0x5B), isValidJSON(trimmed) {
            return true
        }
        let sample = trimmed.utf8.count > 4096 ? String(trimmed.prefix(4096)) : trimmed
        let codeTokens = [
            "func ", "struct ", "class ", "import ", "let ", "var ", "return ",
            "const ", "function ", "=>", "def ", "SELECT ", "FROM ",
            "#!/", "```", "{", "};", "()", "->", "=="
        ]
        var hits = 0
        for token in codeTokens where sample.contains(token) {
            hits += 1
            if hits >= 2 { return true }
        }
        return false
    }

    static func looksLikeMarkdown(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else { return false }
        let sample = trimmed.utf8.count > 16_384 ? String(trimmed.prefix(16_384)) : trimmed
        let range = NSRange(location: 0, length: (sample as NSString).length)
        var score = 0
        if mdHeadingRegex.firstMatch(in: sample, options: [], range: range) != nil { score += 2 }
        if score < 2, mdBoldRegex.firstMatch(in: sample, options: [], range: range) != nil { score += 1 }
        if score < 2, mdLinkRegex.firstMatch(in: sample, options: [], range: range) != nil { score += 2 }
        if score < 2, mdListRegex.firstMatch(in: sample, options: [], range: range) != nil { score += 1 }
        if score < 2, mdCodeRegex.firstMatch(in: sample, options: [], range: range) != nil { score += 1 }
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

        templateFormatterLock.lock()
        let dateStr = dateOnlyFormatter.string(from: now)
        let timeStr = timeOnlyFormatter.string(from: now)
        let dateTimeStr = dateTimeFormatter.string(from: now)
        templateFormatterLock.unlock()

        var output = text
            .replacingOccurrences(of: "{{date}}", with: dateStr)
            .replacingOccurrences(of: "{{time}}", with: timeStr)
            .replacingOccurrences(of: "{{datetime}}", with: dateTimeStr)

        while let range = output.range(of: "{{uuid}}") {
            output.replaceSubrange(range, with: uuidProvider())
        }
        return output.replacingOccurrences(of: "{{clipboard}}", with: clipboard ?? "")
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
