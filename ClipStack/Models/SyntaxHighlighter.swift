import AppKit
import SwiftUI

/// Lightweight, zero-dependency syntax highlighter for code snippets and JSON previews.
enum SyntaxHighlighter {
    private static let keywordsRegex = try? NSRegularExpression(
        pattern: #"\b(?:func|struct|class|enum|protocol|extension|import|let|var|const|return|if|else|guard|switch|case|for|while|in|async|await|try|catch|throw|throws|public|private|internal|final|static|override|init|self|super|true|false|nil|null|undefined|function|export|default|from|def|lambda|yield|SELECT|FROM|WHERE|JOIN|ORDER|GROUP|BY|INSERT|UPDATE|DELETE|CREATE|TABLE|AND|OR|NOT)\b"#,
        options: []
    )
    private static let numberRegex = try? NSRegularExpression(pattern: #"\b\d+(?:\.\d+)?\b"#, options: [])
    private static let stringRegex = try? NSRegularExpression(pattern: #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"#, options: [])
    private static let jsonKeyRegex = try? NSRegularExpression(pattern: #""(?:\\.|[^"\\])*"(?=\s*:)"#, options: [])
    private static let lineCommentRegex = try? NSRegularExpression(pattern: #"//.*$|(?<!:)#.*$"#, options: [])

    static func highlightLine(_ line: String) -> AttributedString {
        var result = AttributedString(line.isEmpty ? " " : line)
        guard !line.isEmpty else { return result }

        let nsLine = line as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)

        // Apply base layers in ascending priority: numbers -> keywords -> strings -> json keys -> comments
        apply(regex: numberRegex, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemTeal))
        apply(regex: keywordsRegex, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemPurple), bold: true)
        apply(regex: stringRegex, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemOrange))
        apply(regex: jsonKeyRegex, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemBlue))
        apply(regex: lineCommentRegex, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemGreen))

        return result
    }

    static func highlightBlock(_ text: String) -> AttributedString {
        guard text.utf8.count <= 40_000 else {
            let prefix = String(text.prefix(40_000))
            var head = highlightBlock(prefix)
            head.append(AttributedString(text.dropFirst(prefix.count)))
            return head
        }
        let lines = text.components(separatedBy: .newlines)
        guard lines.count <= 1_000 else {
            var combined = AttributedString()
            for idx in 0..<1_000 {
                combined.append(highlightLine(lines[idx]))
                combined.append(AttributedString("\n"))
            }
            combined.append(AttributedString(lines[1_000...].joined(separator: "\n")))
            return combined
        }
        var combined = AttributedString()
        for (idx, line) in lines.enumerated() {
            combined.append(highlightLine(line))
            if idx < lines.count - 1 {
                combined.append(AttributedString("\n"))
            }
        }
        return combined
    }

    private static func apply(
        regex: NSRegularExpression?,
        in source: String,
        nsRange: NSRange,
        to attributed: inout AttributedString,
        color: Color,
        bold: Bool = false
    ) {
        guard let regex else { return }
        for match in regex.matches(in: source, options: [], range: nsRange) {
            guard let swiftRange = Range(match.range, in: source),
                  let attrRange = Range(swiftRange, in: attributed) else { continue }
            attributed[attrRange].foregroundColor = color
            if bold {
                attributed[attrRange].font = .system(size: 13, weight: .semibold, design: .monospaced)
            }
        }
    }
}
