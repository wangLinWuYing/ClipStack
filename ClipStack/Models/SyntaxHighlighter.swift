import AppKit
import SwiftUI

/// Lightweight, zero-dependency syntax highlighter for code snippets and JSON previews.
enum SyntaxHighlighter {
    private static let keywordsPattern = #"\b(?:func|struct|class|enum|protocol|extension|import|let|var|const|return|if|else|guard|switch|case|for|while|in|async|await|try|catch|throw|throws|public|private|internal|final|static|override|init|self|super|true|false|nil|null|undefined|function|export|default|from|def|lambda|yield|SELECT|FROM|WHERE|JOIN|ORDER|GROUP|BY|INSERT|UPDATE|DELETE|CREATE|TABLE|AND|OR|NOT)\b"#
    private static let numberPattern = #"\b\d+(?:\.\d+)?\b"#
    private static let stringPattern = #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"#
    private static let jsonKeyPattern = #""(?:\\.|[^"\\])*"(?=\s*:)"#
    private static let lineCommentPattern = #"//.*$|(?<!:)#.*$"#

    static func highlightLine(_ line: String) -> AttributedString {
        var result = AttributedString(line.isEmpty ? " " : line)
        guard !line.isEmpty else { return result }

        let nsLine = line as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)

        // Apply base layers in ascending priority: numbers -> keywords -> strings -> json keys -> comments
        apply(pattern: numberPattern, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemTeal))
        apply(pattern: keywordsPattern, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemPurple), bold: true)
        apply(pattern: stringPattern, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemOrange))
        apply(pattern: jsonKeyPattern, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemBlue))
        apply(pattern: lineCommentPattern, in: line, nsRange: fullRange, to: &result, color: Color(nsColor: .systemGreen))

        return result
    }

    static func highlightBlock(_ text: String) -> AttributedString {
        let lines = text.components(separatedBy: .newlines)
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
        pattern: String,
        in source: String,
        nsRange: NSRange,
        to attributed: inout AttributedString,
        color: Color,
        bold: Bool = false
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return }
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
