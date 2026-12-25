import Foundation

enum ClipboardRules {
    private static let secretPatterns: [(name: String, pattern: String)] = [
        ("Private Key", #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----"#),
        ("API Key (sk-)", #"\bsk-(?:proj-|ant-|live-|test-)?[A-Za-z0-9_-]{20,}\b"#),
        ("GitHub Token", #"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b"#),
        ("GitHub PAT", #"\bgithub_pat_[A-Za-z0-9_]{20,}\b"#),
        ("AWS Access Key", #"\bAKIA[0-9A-Z]{16}\b"#),
        ("Slack Token", #"\bxox[baprs]-[0-9A-Za-z-]{10,}\b"#),
        ("Google API Key", #"\bAIza[0-9A-Za-z_-]{35}\b"#)
    ]

    private static let trackingQueryKeys: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid",
        "spm", "spm_id_from", "vd_source", "from_source",
        "igsh", "igshid", "si",
        "mc_cid", "mc_eid", "ref_src", "ref_url",
        "_hsenc", "_hsmi", "yclid", "wickedid"
    ]

    /// Returns the matched secret rule name if the text appears to contain a sensitive credential.
    static func detectSecret(in text: String, customPatterns: [String] = []) -> String? {
        for rule in secretPatterns {
            if text.range(of: rule.pattern, options: .regularExpression) != nil {
                return rule.name
            }
        }
        for pattern in customPatterns {
            let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if (try? NSRegularExpression(pattern: trimmed)) != nil,
               text.range(of: trimmed, options: .regularExpression) != nil {
                return L10n.text("自定义规则", en: "Custom Rule")
            }
        }
        return nil
    }

    static func isValidRegex(_ pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return (try? NSRegularExpression(pattern: trimmed)) != nil
    }

    /// Removes common analytics/tracking query parameters (utm_*, fbclid, spm, etc.) from a URL string.
    static func cleanTrackingParameters(from urlString: String, extraKeys: [String] = []) -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let items = components.queryItems, !items.isEmpty else {
            return trimmed
        }
        let extraSet = Set(extraKeys.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        let filtered = items.filter { item in
            let lower = item.name.lowercased()
            if lower.hasPrefix("utm_") { return false }
            if trackingQueryKeys.contains(lower) || extraSet.contains(lower) { return false }
            return true
        }
        guard filtered.count != items.count else { return trimmed }
        components.queryItems = filtered.isEmpty ? nil : filtered
        return components.string ?? trimmed
    }

    /// Strips trailing horizontal whitespace from each line.
    static func trimTrailingWhitespacePerLine(_ text: String) -> String {
        text.components(separatedBy: .newlines)
            .map { line in
                var s = line
                while let last = s.last, last == " " || last == "\t" {
                    s.removeLast()
                }
                return s
            }
            .joined(separator: "\n")
    }
}
