import Foundation

struct ParsedSearchQuery: Equatable {
    var terms: [String] = []
    var appFilter: String?
    var kindFilter: ClipboardEntryKind?
    var groupFilter: String?
    var requireFavorite = false
    var requireLocked = false
    var requireRich = false
    var requireBurn = false
    var requireOCR = false
    var requireQR = false
    var requireAlias = false

    var rawKeywords: String {
        terms.joined(separator: " ")
    }

    var hasAnyFilter: Bool {
        !terms.isEmpty || appFilter != nil || kindFilter != nil || groupFilter != nil
            || requireFavorite || requireLocked || requireRich || requireBurn
            || requireOCR || requireQR || requireAlias
    }

    func matches(_ entry: ClipboardEntry, precomputedSearchableText: String? = nil) -> Bool {
        if let appFilter {
            guard let src = entry.sourceApp?.lowercased(), src.contains(appFilter) else { return false }
        }
        if let kindFilter, entry.kind != kindFilter {
            return false
        }
        if let groupFilter {
            guard let group = entry.snippetGroup?.lowercased(), group.contains(groupFilter) else { return false }
        }
        if requireFavorite && !entry.isFavorite { return false }
        if requireLocked && !entry.isLocked { return false }
        if requireRich && !entry.hasRichFormat { return false }
        if requireBurn && !entry.burnAfterPaste { return false }
        if requireOCR && (entry.ocrText?.isEmpty != false) { return false }
        if requireQR && entry.detectedBarcodes.isEmpty { return false }
        if requireAlias && (entry.alias?.isEmpty != false) { return false }

        if terms.isEmpty { return true }
        let content = precomputedSearchableText ?? entry.searchableText
        return terms.allSatisfy { content.contains($0) }
    }
}

enum SearchQueryParser {
    static func parse(_ raw: String) -> ParsedSearchQuery {
        let normalized = raw
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var parsed = ParsedSearchQuery()
        guard !normalized.isEmpty else { return parsed }

        for tokenSub in normalized.split(whereSeparator: \.isWhitespace) {
            let token = String(tokenSub)
            if let colonIdx = token.firstIndex(of: ":") {
                let key = String(token[..<colonIdx])
                let val = String(token[token.index(after: colonIdx)...])
                if !val.isEmpty, applyDirective(key: key, value: val, to: &parsed) {
                    continue
                }
            }
            parsed.terms.append(token)
        }
        return parsed
    }

    private static func applyDirective(key: String, value: String, to parsed: inout ParsedSearchQuery) -> Bool {
        switch key {
        case "app", "from":
            parsed.appFilter = value
            return true
        case "type", "kind":
            if let kind = parseKind(value) {
                parsed.kindFilter = kind
                return true
            }
            return false
        case "group", "board":
            parsed.groupFilter = value
            return true
        case "is":
            switch value {
            case "fav", "favorite", "star", "starred", "收藏":
                parsed.requireFavorite = true; return true
            case "lock", "locked", "vault", "加密":
                parsed.requireLocked = true; return true
            case "rich", "rtf", "html", "富文本":
                parsed.requireRich = true; return true
            case "burn", "temp", "焚毁":
                parsed.requireBurn = true; return true
            default:
                return false
            }
        case "has":
            switch value {
            case "ocr", "文字":
                parsed.requireOCR = true; return true
            case "qr", "barcode", "二维码":
                parsed.requireQR = true; return true
            case "alias", "tag", "别名":
                parsed.requireAlias = true; return true
            default:
                return false
            }
        default:
            return false
        }
    }

    private static func parseKind(_ value: String) -> ClipboardEntryKind? {
        switch value {
        case "text", "txt", "文本", "纯文本": return .text
        case "link", "url", "链接": return .link
        case "image", "img", "photo", "图片": return .image
        case "file", "files", "文件": return .file
        case "color", "hex", "色值": return .color
        default: return nil
        }
    }
}
