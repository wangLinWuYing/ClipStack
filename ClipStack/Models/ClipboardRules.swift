import Foundation

enum ClipboardRules {
    private static let compiledSecretPatterns: [(name: String, regex: NSRegularExpression)] = [
        ("Private Key", #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----"#),
        ("API Key (sk-)", #"\bsk-(?:proj-|ant-|live-|test-)?[A-Za-z0-9_-]{20,}\b"#),
        ("GitHub Token", #"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b"#),
        ("GitHub PAT", #"\bgithub_pat_[A-Za-z0-9_]{20,}\b"#),
        ("AWS Access Key", #"\bAKIA[0-9A-Z]{16}\b"#),
        ("Slack Token", #"\bxox[baprs]-[0-9A-Za-z-]{10,}\b"#),
        ("Google API Key", #"\bAIza[0-9A-Za-z_-]{35}\b"#)
    ].compactMap { item in
        guard let regex = try? NSRegularExpression(pattern: item.1) else { return nil }
        return (item.0, regex)
    }

    private static let customRegexLock = NSLock()
    private static var customRegexCache: [String: NSRegularExpression?] = [:]

    private static func compiledCustomRegex(for pattern: String) -> NSRegularExpression? {
        customRegexLock.lock()
        if let cached = customRegexCache[pattern] {
            customRegexLock.unlock()
            return cached
        }
        customRegexLock.unlock()

        let compiled = try? NSRegularExpression(pattern: pattern)
        customRegexLock.lock()
        if customRegexCache.count > 128 {
            customRegexCache.removeAll(keepingCapacity: true)
        }
        customRegexCache[pattern] = compiled
        customRegexLock.unlock()
        return compiled
    }

    private static let trackingQueryKeys: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid",
        "spm", "spm_id_from", "vd_source", "from_source",
        "igsh", "igshid", "si",
        "mc_cid", "mc_eid", "ref_src", "ref_url",
        "_hsenc", "_hsmi", "yclid", "wickedid"
    ]

    /// Returns the matched secret rule name if the text appears to contain a sensitive credential.
    static func detectSecret(in text: String, customPatterns: [String] = []) -> String? {
        let range = NSRange(location: 0, length: (text as NSString).length)
        for rule in compiledSecretPatterns {
            if rule.regex.firstMatch(in: text, options: [], range: range) != nil {
                return rule.name
            }
        }
        for pattern in customPatterns {
            let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let regex = compiledCustomRegex(for: trimmed) else { continue }
            if regex.firstMatch(in: text, options: [], range: range) != nil {
                return L10n.text("自定义规则", en: "Custom Rule")
            }
        }
        return nil
    }

    static func isValidRegex(_ pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return compiledCustomRegex(for: trimmed) != nil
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
