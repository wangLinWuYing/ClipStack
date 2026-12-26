import AppIntents
import Foundation

struct GetLatestClipboardIntent: AppIntent {
    static var title: LocalizedStringResource = "获取最新剪贴板记录"
    static var description = IntentDescription("返回 ClipStack 中最近一条剪贴板记录的文本内容。")

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let entries = ClipboardStorage.shared.loadEntries(migrateLegacyDefaults: false)
        let latest = entries.first(where: { !$0.isLocked && !$0.burnAfterPaste })?.plainTextValue ?? ""
        return .result(value: latest)
    }
}

struct SearchClipboardIntent: AppIntent {
    static var title: LocalizedStringResource = "搜索 ClipStack 历史"
    static var description = IntentDescription("按关键词搜索 ClipStack 本地剪贴板历史，返回匹配的文本列表。")

    @Parameter(title: "关键词")
    var query: String

    @Parameter(title: "最多返回条数", default: 5)
    var limit: Int

    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let entries = ClipboardStorage.shared.loadEntries(migrateLegacyDefaults: false)
        let terms = query
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)

        let matches = entries.filter { entry in
            guard !entry.isLocked, !entry.burnAfterPaste else { return false }
            guard !terms.isEmpty else { return true }
            let content = entry.searchableText
            return terms.allSatisfy { content.contains($0) }
        }
        let maxCount = max(1, min(limit, 50))
        return .result(value: matches.prefix(maxCount).map(\.plainTextValue))
    }
}

struct SaveSnippetIntent: AppIntent {
    static var title: LocalizedStringResource = "保存常用短语到 ClipStack"
    static var description = IntentDescription("将指定文本保存并收藏到 ClipStack 剪贴板历史中。")

    @Parameter(title: "文本内容")
    var text: String

    @Parameter(title: "短语别名")
    var alias: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .result(value: "空文本未保存") }

        let storage = ClipboardStorage.shared
        var entries = storage.loadEntries(migrateLegacyDefaults: false)
        let entry = ClipboardEntry(
            kind: TextTransformer.detectURL(in: trimmed) != nil ? .link : .text,
            text: text,
            sourceApp: "Shortcuts",
            isFavorite: true,
            alias: alias?.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let removedIDs = entries.filter { $0.duplicateKey == entry.duplicateKey }.map(\.id)
        entries.removeAll { $0.duplicateKey == entry.duplicateKey }
        entries.insert(entry, at: 0)
        storage.deleteEntryRows(ids: removedIDs, fallbackAll: { entries })
        storage.upsertEntry(entry, fallbackAll: { entries })
        return .result(value: "已保存到 ClipStack")
    }
}

struct ClipStackShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetLatestClipboardIntent(),
            phrases: ["获取 \(.applicationName) 最新剪贴板"],
            shortTitle: "最新剪贴板",
            systemImageName: "doc.on.clipboard"
        )
        AppShortcut(
            intent: SearchClipboardIntent(),
            phrases: ["在 \(.applicationName) 中搜索剪贴板"],
            shortTitle: "搜索剪贴板",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: SaveSnippetIntent(),
            phrases: ["保存到 \(.applicationName) 短语"],
            shortTitle: "保存短语",
            systemImageName: "star.fill"
        )
    }
}
