import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import WidgetKit

enum QuickPanelPosition: String, CaseIterable, Identifiable {
    case center
    case nearMouse

    var id: String { rawValue }

    var title: String {
        switch self {
        case .center: return L10n.text("屏幕居中（Spotlight 风格）", en: "Center of Screen")
        case .nearMouse: return L10n.text("跟随鼠标光标附近", en: "Near Mouse Cursor")
        }
    }
}

enum HistoryTimeGroup: String, CaseIterable, Identifiable {
    case today = "今天"
    case yesterday = "昨天"
    case thisWeek = "本周"
    case earlier = "更早"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .today: return L10n.text("今天", en: "Today")
        case .yesterday: return L10n.text("昨天", en: "Yesterday")
        case .thisWeek: return L10n.text("本周", en: "This Week")
        case .earlier: return L10n.text("更早", en: "Earlier")
        }
    }

    static func classify(_ date: Date, relativeTo now: Date = Date(), calendar: Calendar = .current) -> HistoryTimeGroup {
        if calendar.isDate(date, inSameDayAs: now) {
            return .today
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return .yesterday
        }
        if let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)),
           date >= weekAgo {
            return .thisWeek
        }
        return .earlier
    }
}

@MainActor
final class ClipboardStore: ObservableObject {
    @Published private(set) var entries: [ClipboardEntry] = [] {
        didSet {
            entriesRevision &+= 1
            cachedResultsKey = nil
            cachedResults = []
            cachedSourceApps = nil
            cachedSnippetGroups = nil
        }
    }
    private(set) var entriesRevision: Int = 0
    private struct ResultsCacheKey: Equatable {
        let revision: Int
        let search: String
        let kind: ClipboardEntryKind?
        let favoritesOnly: Bool
        let sourceApp: String?
        let group: String?
    }
    private var cachedResultsKey: ResultsCacheKey?
    private var cachedResults: [ClipboardEntry] = []
    private var searchIndex: [UUID: (foldedText: String, foldedAlias: String)] = [:]
    private var cachedSourceApps: [String]?
    private var cachedSnippetGroups: [String]?
    private var normalizedExcludedApps: Set<String> = []
    private var widgetSnapshotTask: Task<Void, Never>?
    private static let widgetWriteQueue = DispatchQueue(label: "com.clipstack.widget-snapshot", qos: .utility)
    @Published private(set) var pasteStack: [ClipboardEntry] = []
    @Published private(set) var ocrInProgressIDs: Set<UUID> = []
    @Published private(set) var unlockedVaultTexts: [UUID: String] = [:]
    @Published var isStackRecording = false
    @Published var stackModeFIFO = true
    @Published private(set) var isPaused = false
    @Published private(set) var pauseUntil: Date?
    @Published var hotKeyRegistered = false
    @Published var stackHotKeyRegistered = false
    @Published var hotKeyShortcut: HotKeyShortcut {
        didSet {
            saveHotKeyShortcut(hotKeyShortcut, forKey: Self.hotKeyStorageKey)
            if let onHotKeyChange {
                hotKeyRegistered = onHotKeyChange(hotKeyShortcut)
            }
        }
    }
    @Published var stackHotKeyShortcut: HotKeyShortcut {
        didSet {
            saveHotKeyShortcut(stackHotKeyShortcut, forKey: Self.stackHotKeyStorageKey)
            if let onStackHotKeyChange {
                stackHotKeyRegistered = onStackHotKeyChange(stackHotKeyShortcut)
            }
        }
    }
    @Published var maxEntries: Int {
        didSet {
            defaults.set(maxEntries, forKey: Self.maxEntriesKey)
            let evicted = enforceMaxEntries()
            storage.deleteEntryRows(ids: evicted, fallbackAll: { self.entries })
        }
    }
    @Published var retentionDays: Int {
        didSet {
            defaults.set(retentionDays, forKey: Self.retentionDaysKey)
            pruneExpiredEntries()
        }
    }
    @Published var appLanguage: AppLanguage {
        didSet {
            L10n.currentLanguage = appLanguage
        }
    }
    @Published var quickPanelPosition: QuickPanelPosition {
        didSet {
            defaults.set(quickPanelPosition.rawValue, forKey: Self.quickPanelPositionKey)
        }
    }
    @Published var enableSecretGuard: Bool {
        didSet {
            defaults.set(enableSecretGuard, forKey: Self.enableSecretGuardKey)
        }
    }
    @Published var cleanURLTrackingParams: Bool {
        didSet {
            defaults.set(cleanURLTrackingParams, forKey: Self.cleanURLTrackingKey)
        }
    }
    @Published var trimTrailingWhitespace: Bool {
        didSet {
            defaults.set(trimTrailingWhitespace, forKey: Self.trimTrailingWhitespaceKey)
        }
    }
    @Published var maxImageDimension: Int {
        didSet {
            defaults.set(maxImageDimension, forKey: Self.maxImageDimensionKey)
        }
    }
    @Published var compressLargeImages: Bool {
        didSet {
            defaults.set(compressLargeImages, forKey: Self.compressLargeImagesKey)
        }
    }
    @Published var enableSoundFeedback: Bool {
        didSet {
            defaults.set(enableSoundFeedback, forKey: Self.enableSoundFeedbackKey)
        }
    }
    @Published var themeMode: AppThemeMode {
        didSet {
            defaults.set(themeMode.rawValue, forKey: Self.themeModeKey)
            themeMode.apply()
            if !isApplyingRemoteAppearance && syncSuiteAppearance {
                LocalSuiteBridge.postAppearanceChanged(mode: themeMode)
            }
        }
    }
    @Published var accentPalette: AppAccentPalette {
        didSet {
            defaults.set(accentPalette.rawValue, forKey: Self.accentPaletteKey)
        }
    }
    @Published var listDensity: ListDensity {
        didSet {
            defaults.set(listDensity.rawValue, forKey: Self.listDensityKey)
        }
    }
    @Published var customSecretPatterns: [String] {
        didSet {
            defaults.set(customSecretPatterns, forKey: Self.customSecretPatternsKey)
        }
    }
    @Published var customTrackingParams: [String] {
        didSet {
            defaults.set(customTrackingParams, forKey: Self.customTrackingParamsKey)
        }
    }
    @Published var aiConfig: AIConfig {
        didSet {
            if let data = try? JSONEncoder().encode(aiConfig) {
                defaults.set(data, forKey: Self.aiConfigKey)
            }
        }
    }
    @Published var customScripts: [CustomScriptAction] {
        didSet {
            if let data = try? JSONEncoder().encode(customScripts) {
                defaults.set(data, forKey: Self.customScriptsKey)
            }
        }
    }
    @Published var vaultAutoClearSeconds: Int {
        didSet {
            defaults.set(vaultAutoClearSeconds, forKey: Self.vaultAutoClearKey)
        }
    }
    @Published var enableSnippetExpansion: Bool {
        didSet {
            defaults.set(enableSnippetExpansion, forKey: Self.enableSnippetExpansionKey)
        }
    }
    @Published var snippetTriggerPrefix: String {
        didSet {
            defaults.set(snippetTriggerPrefix, forKey: Self.snippetTriggerPrefixKey)
        }
    }
    @Published var onboardingCompleted: Bool {
        didSet {
            defaults.set(onboardingCompleted, forKey: Self.onboardingCompletedKey)
        }
    }
    @Published var autoPauseOnMeeting: Bool {
        didSet {
            defaults.set(autoPauseOnMeeting, forKey: Self.autoPauseOnMeetingKey)
        }
    }
    @Published var autoPauseOnFocus: Bool {
        didSet {
            defaults.set(autoPauseOnFocus, forKey: Self.autoPauseOnFocusKey)
        }
    }
    @Published var syncSuiteAppearance: Bool {
        didSet {
            defaults.set(syncSuiteAppearance, forKey: Self.syncSuiteAppearanceKey)
        }
    }
    @Published var expertMode: Bool {
        didSet {
            defaults.set(expertMode, forKey: Self.expertModeKey)
        }
    }
    private var isApplyingRemoteAppearance = false
    @Published var pendingSearchQuery: String?
    /// 当前从素序工作台（Personal Workbench）同步过来的活动项目名（仅内存态，不落盘）
    @Published var activeSuiteProjectName: String?
    @Published var ignoreSensitivePasteboard: Bool {
        didSet {
            defaults.set(ignoreSensitivePasteboard, forKey: Self.ignoreSensitiveKey)
        }
    }
    @Published var excludedApps: [String] {
        didSet {
            defaults.set(excludedApps, forKey: Self.excludedAppsKey)
            normalizedExcludedApps = Self.normalizeExcludedApps(excludedApps)
        }
    }
    @Published var enableImageOCR: Bool {
        didSet {
            defaults.set(enableImageOCR, forKey: Self.enableImageOCRKey)
        }
    }
    @Published var enableSnippetSync: Bool {
        didSet {
            defaults.set(enableSnippetSync, forKey: Self.enableSnippetSyncKey)
            if enableSnippetSync {
                syncSnippetsNow()
            }
        }
    }
    @Published var snippetSyncDirectoryPath: String {
        didSet {
            defaults.set(snippetSyncDirectoryPath, forKey: Self.snippetSyncDirKey)
        }
    }
    @Published private(set) var lastSnippetSyncAt: Date?
    @Published private(set) var snippetSyncStatus: String?

    var onHotKeyChange: ((HotKeyShortcut) -> Bool)?
    var onStackHotKeyChange: ((HotKeyShortcut) -> Bool)?

    let storage: ClipboardStorage
    let vault: VaultCrypto
    private let defaults: UserDefaults
    private let pasteboard = NSPasteboard.general
    private var timer: Timer?
    private var pauseTimer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount

    private static let hotKeyStorageKey = "clipstack.hotkey.v1"
    private static let stackHotKeyStorageKey = "clipstack.stackHotkey.v1"
    private static let maxEntriesKey = "clipstack.maxEntries.v1"
    private static let retentionDaysKey = "clipstack.retentionDays.v1"
    private static let ignoreSensitiveKey = "clipstack.ignoreSensitive.v1"
    private static let excludedAppsKey = "clipstack.excludedApps.v1"
    private static let enableImageOCRKey = "clipstack.enableImageOCR.v1"
    private static let enableSnippetSyncKey = "clipstack.enableSnippetSync.v1"
    private static let snippetSyncDirKey = "clipstack.snippetSyncDir.v1"
    private static let quickPanelPositionKey = "clipstack.quickPanelPosition.v1"
    private static let enableSecretGuardKey = "clipstack.enableSecretGuard.v1"
    private static let cleanURLTrackingKey = "clipstack.cleanURLTracking.v1"
    private static let trimTrailingWhitespaceKey = "clipstack.trimTrailingWhitespace.v1"
    private static let maxImageDimensionKey = "clipstack.maxImageDimension.v1"
    private static let compressLargeImagesKey = "clipstack.compressLargeImages.v1"
    private static let enableSoundFeedbackKey = "clipstack.enableSoundFeedback.v1"
    private static let themeModeKey = "clipstack.themeMode.v1"
    private static let accentPaletteKey = "clipstack.accentPalette.v1"
    private static let listDensityKey = "clipstack.listDensity.v1"
    private static let customSecretPatternsKey = "clipstack.customSecretPatterns.v1"
    private static let customTrackingParamsKey = "clipstack.customTrackingParams.v1"
    private static let aiConfigKey = "clipstack.aiConfig.v1"
    private static let customScriptsKey = "clipstack.customScripts.v1"
    private static let vaultAutoClearKey = "clipstack.vaultAutoClear.v1"
    private static let enableSnippetExpansionKey = "clipstack.enableSnippetExpansion.v1"
    private static let snippetTriggerPrefixKey = "clipstack.snippetTriggerPrefix.v1"
    private static let onboardingCompletedKey = "clipstack.onboardingCompleted.v2"
    private static let autoPauseOnMeetingKey = "clipstack.autoPauseOnMeeting.v1"
    private static let autoPauseOnFocusKey = "clipstack.autoPauseOnFocus.v1"
    private static let syncSuiteAppearanceKey = "clipstack.syncSuiteAppearance.v1"
    private static let expertModeKey = "clipstack.expertMode.v1"

    static let defaultExcludedApps: [String] = [
        "1Password",
        "Keychain Access",
        "钥匙串访问",
        "Bitwarden",
        "KeePassXC",
        "Passwords",
        "密码",
        "Dashlane",
        "Enpass",
        "LastPass"
    ]

    /// Standard NSPasteboard marker types used by password managers & transient tools.
    static let sensitivePasteboardTypes: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword",
        "com.typeit4me.clipping",
        "de.petermaurer.TransientPasteboardType"
    ]

    init(
        storage: ClipboardStorage = .shared,
        defaults: UserDefaults = .standard,
        migrateLegacy: Bool = true,
        vault: VaultCrypto = .shared
    ) {
        self.storage = storage
        self.defaults = defaults
        self.vault = vault

        if let data = defaults.data(forKey: Self.hotKeyStorageKey),
           let savedShortcut = try? JSONDecoder().decode(HotKeyShortcut.self, from: data) {
            self.hotKeyShortcut = savedShortcut
        } else {
            self.hotKeyShortcut = .default
        }

        if let data = defaults.data(forKey: Self.stackHotKeyStorageKey),
           let savedStackShortcut = try? JSONDecoder().decode(HotKeyShortcut.self, from: data) {
            self.stackHotKeyShortcut = savedStackShortcut
        } else {
            self.stackHotKeyShortcut = .defaultPasteStack
        }

        let savedMax = defaults.integer(forKey: Self.maxEntriesKey)
        self.maxEntries = savedMax >= 50 ? savedMax : 1000

        if defaults.object(forKey: Self.retentionDaysKey) != nil {
            self.retentionDays = defaults.integer(forKey: Self.retentionDaysKey)
        } else {
            self.retentionDays = 30
        }

        self.appLanguage = L10n.currentLanguage
        if let rawPos = defaults.string(forKey: Self.quickPanelPositionKey),
           let pos = QuickPanelPosition(rawValue: rawPos) {
            self.quickPanelPosition = pos
        } else {
            self.quickPanelPosition = .center
        }

        self.enableSecretGuard = defaults.object(forKey: Self.enableSecretGuardKey) != nil
            ? defaults.bool(forKey: Self.enableSecretGuardKey) : true
        self.cleanURLTrackingParams = defaults.object(forKey: Self.cleanURLTrackingKey) != nil
            ? defaults.bool(forKey: Self.cleanURLTrackingKey) : true
        self.trimTrailingWhitespace = defaults.bool(forKey: Self.trimTrailingWhitespaceKey)
        self.maxImageDimension = defaults.object(forKey: Self.maxImageDimensionKey) != nil
            ? defaults.integer(forKey: Self.maxImageDimensionKey) : 1920
        self.compressLargeImages = defaults.object(forKey: Self.compressLargeImagesKey) != nil
            ? defaults.bool(forKey: Self.compressLargeImagesKey) : true
        self.enableSoundFeedback = defaults.bool(forKey: Self.enableSoundFeedbackKey)
        self.themeMode = defaults.string(forKey: Self.themeModeKey).flatMap(AppThemeMode.init(rawValue:)) ?? .system
        self.accentPalette = defaults.string(forKey: Self.accentPaletteKey).flatMap(AppAccentPalette.init(rawValue:)) ?? .classic
        self.listDensity = defaults.string(forKey: Self.listDensityKey).flatMap(ListDensity.init(rawValue:)) ?? .comfortable
        self.customSecretPatterns = defaults.stringArray(forKey: Self.customSecretPatternsKey) ?? []
        self.customTrackingParams = defaults.stringArray(forKey: Self.customTrackingParamsKey) ?? []
        if let aiData = defaults.data(forKey: Self.aiConfigKey),
           let decodedAI = try? JSONDecoder().decode(AIConfig.self, from: aiData) {
            self.aiConfig = decodedAI
        } else {
            self.aiConfig = .defaultOllama
        }
        if let scriptData = defaults.data(forKey: Self.customScriptsKey),
           let decodedScripts = try? JSONDecoder().decode([CustomScriptAction].self, from: scriptData) {
            self.customScripts = decodedScripts
        } else {
            self.customScripts = CustomScriptAction.presets
        }
        self.vaultAutoClearSeconds = defaults.object(forKey: Self.vaultAutoClearKey) != nil
            ? defaults.integer(forKey: Self.vaultAutoClearKey) : 30
        self.enableSnippetExpansion = defaults.bool(forKey: Self.enableSnippetExpansionKey)
        self.snippetTriggerPrefix = defaults.string(forKey: Self.snippetTriggerPrefixKey) ?? ";"
        self.onboardingCompleted = defaults.bool(forKey: Self.onboardingCompletedKey)
        self.autoPauseOnMeeting = defaults.object(forKey: Self.autoPauseOnMeetingKey) != nil
            ? defaults.bool(forKey: Self.autoPauseOnMeetingKey) : true
        self.autoPauseOnFocus = defaults.bool(forKey: Self.autoPauseOnFocusKey)
        self.syncSuiteAppearance = defaults.object(forKey: Self.syncSuiteAppearanceKey) != nil
            ? defaults.bool(forKey: Self.syncSuiteAppearanceKey) : true
        self.expertMode = defaults.bool(forKey: Self.expertModeKey)

        if defaults.object(forKey: Self.ignoreSensitiveKey) != nil {
            self.ignoreSensitivePasteboard = defaults.bool(forKey: Self.ignoreSensitiveKey)
        } else {
            self.ignoreSensitivePasteboard = true
        }

        let initialExcluded = defaults.stringArray(forKey: Self.excludedAppsKey) ?? Self.defaultExcludedApps
        self.excludedApps = initialExcluded
        self.normalizedExcludedApps = Self.normalizeExcludedApps(initialExcluded)

        if defaults.object(forKey: Self.enableImageOCRKey) != nil {
            self.enableImageOCR = defaults.bool(forKey: Self.enableImageOCRKey)
        } else {
            self.enableImageOCR = true
        }

        self.enableSnippetSync = defaults.bool(forKey: Self.enableSnippetSyncKey)
        self.snippetSyncDirectoryPath = defaults.string(forKey: Self.snippetSyncDirKey)
            ?? SnippetSyncManager.defaultICloudDirectory.path

        self.entries = storage.loadEntries(migrateLegacyDefaults: migrateLegacy)
        pruneExpiredEntries()
        if enableSnippetSync {
            syncSnippetsNow()
        }
        publishWidgetSnapshot()
    }

    // MARK: - Storage Insights, Image Compression & Widget Snapshot

    func computeStorageInsights() -> StorageInsightsReport {
        storage.computeInsights(for: entries)
    }

    @discardableResult
    func compressLargeStoredImages(minBytes: Int = 300_000, maxDimension: Int = 1600) -> (compressedCount: Int, savedBytes: Int64) {
        var compressedCount = 0
        var savedBytes: Int64 = 0

        for idx in entries.indices {
            guard entries[idx].kind == .image,
                  let fileName = entries[idx].imageFileName,
                  let originalData = storage.loadImageData(fileName: fileName),
                  originalData.count >= minBytes else {
                continue
            }
            let optimized = ClipboardStorage.optimizeImageData(
                originalData,
                maxDimension: maxDimension,
                compressLarge: true,
                jpegThresholdBytes: minBytes
            )
            guard optimized.data.count < originalData.count else { continue }
            let newID = UUID()
            guard let newFile = storage.saveImageData(optimized.data, for: newID, fileExtension: optimized.fileExtension) else {
                continue
            }
            storage.deleteImage(fileName: fileName)
            savedBytes += Int64(originalData.count - optimized.data.count)
            compressedCount += 1
            entries[idx].imageFileName = newFile
            entries[idx].imageWidth = optimized.width
            entries[idx].imageHeight = optimized.height
            entries[idx].imageByteCount = optimized.data.count
            entries[idx].imageHash = ClipboardStorage.sha256Hex(for: optimized.data)
            storage.upsertEntry(entries[idx], fallbackAll: { self.entries })
        }
        return (compressedCount, savedBytes)
    }

    @discardableResult
    func cleanOrphanFilesAndVacuum() -> (removedFiles: Int, reclaimedBytes: Int64) {
        let beforeDB = storage.databaseDiskBytes()
        let orphans = storage.removeOrphanFiles(for: entries)
        storage.database.vacuum()
        let afterDB = storage.databaseDiskBytes()
        let dbSaved = max(0, beforeDB - afterDB)
        return (orphans.count, orphans.bytes + dbSaved)
    }

    func publishWidgetSnapshot() {
        widgetSnapshotTask?.cancel()
        let widgetItems = entries
            .filter { !$0.isLocked && !$0.burnAfterPaste }
            .prefix(8)
            .map { entry in
                WidgetClipItem(
                    id: entry.id,
                    kindRaw: entry.kind.rawValue,
                    preview: String(entry.preview.prefix(100)),
                    sourceApp: entry.sourceApp,
                    alias: entry.alias,
                    colorHex: entry.colorHex,
                    isFavorite: entry.isFavorite,
                    createdAt: entry.createdAt
                )
            }
        let total = entries.count
        let url = storage.baseDirectory.appendingPathComponent("widget-snapshot.json")
        let isXCTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        widgetSnapshotTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            Self.widgetWriteQueue.async {
                let snapshot = WidgetSnapshot(updatedAt: Date(), totalCount: total, items: widgetItems)
                snapshot.save(to: url)
                if !isXCTest {
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
        }
    }

    private func indexedSearch(for entry: ClipboardEntry) -> (foldedText: String, foldedAlias: String) {
        if let cached = searchIndex[entry.id] {
            return cached
        }
        let foldedText = entry.searchableText
        let foldedAlias = entry.alias?
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased() ?? ""
        let pair = (foldedText, foldedAlias)
        searchIndex[entry.id] = pair
        return pair
    }

    private static func normalizeExcludedApps(_ apps: [String]) -> Set<String> {
        Set(apps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
    }

    @discardableResult
    func pruneExpiredEntries(relativeTo now: Date = Date()) -> Int {
        guard retentionDays > 0 else { return 0 }
        let cutoff = now.addingTimeInterval(-TimeInterval(retentionDays) * 86_400)
        let expired = entries.filter { !$0.isFavorite && $0.createdAt < cutoff }
        guard !expired.isEmpty else { return 0 }
        let expiredIDs = expired.map(\.id)
        let expiredSet = Set(expiredIDs)
        entries.removeAll { expiredSet.contains($0.id) }
        expired.forEach { storage.deleteAssociatedFiles(for: $0) }
        expiredIDs.forEach {
            unlockedVaultTexts.removeValue(forKey: $0)
            searchIndex.removeValue(forKey: $0)
        }
        pasteStack.removeAll { expiredSet.contains($0.id) }
        storage.deleteEntryRows(ids: expiredIDs, fallbackAll: { self.entries })
        publishWidgetSnapshot()
        return expired.count
    }

    func exportEntriesJSON(favoritesOnly: Bool) throws -> Data {
        let items = favoritesOnly ? entries.filter(\.isFavorite) : entries
        let payload = SnippetSyncPayload(updatedAt: Date(), snippets: items)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(payload)
    }

    @discardableResult
    func importEntriesJSON(_ data: Data) throws -> Int {
        let decoder = JSONDecoder()
        let imported: [ClipboardEntry]
        if let payload = try? decoder.decode(SnippetSyncPayload.self, from: data) {
            imported = payload.snippets
        } else {
            imported = try decoder.decode([ClipboardEntry].self, from: data)
        }

        var existingKeys = Set(entries.map(\.duplicateKey))
        var addedCount = 0
        for item in imported {
            if !existingKeys.contains(item.duplicateKey) {
                entries.append(item)
                existingKeys.insert(item.duplicateKey)
                addedCount += 1
            }
        }
        if addedCount > 0 {
            entries.sort { $0.createdAt > $1.createdAt }
            enforceMaxEntries()
            searchIndex.removeAll(keepingCapacity: true)
            save()
        }
        return addedCount
    }

    var snippetSyncDirectoryURL: URL {
        URL(fileURLWithPath: snippetSyncDirectoryPath, isDirectory: true)
    }

    func syncSnippetsNow() {
        do {
            let result = try SnippetSyncManager.syncFavorites(
                localEntries: entries,
                directory: snippetSyncDirectoryURL
            )
            entries = result.merged
            searchIndex.removeAll(keepingCapacity: true)
            save()
            lastSnippetSyncAt = Date()
            snippetSyncStatus = "已同步 \(result.syncedCount) 条收藏/短语"
        } catch {
            snippetSyncStatus = "同步失败：\(error.localizedDescription)"
        }
    }

    func results(
        search: String,
        kind: ClipboardEntryKind?,
        favoritesOnly: Bool,
        sourceApp: String? = nil,
        group: String? = nil
    ) -> [ClipboardEntry] {
        let cacheKey = ResultsCacheKey(
            revision: entriesRevision,
            search: search,
            kind: kind,
            favoritesOnly: favoritesOnly,
            sourceApp: sourceApp,
            group: group
        )
        if cachedResultsKey == cacheKey {
            return cachedResults
        }

        let parsed = SearchQueryParser.parse(search)
        let normalizedQuery = parsed.rawKeywords
        let useFTS = entries.count > 400
            && !parsed.terms.isEmpty
            && parsed.terms.allSatisfy { $0.count >= 3 && $0.allSatisfy(\.isASCII) }
        let ftsCandidateIDs: Set<UUID>? = {
            guard useFTS, let ids = storage.ftsSearchIDs(query: normalizedQuery), !ids.isEmpty else {
                return nil
            }
            return ids
        }()

        let needsText = !parsed.terms.isEmpty
        var filtered: [ClipboardEntry] = []
        filtered.reserveCapacity(entries.count)
        for entry in entries {
            guard (!favoritesOnly || entry.isFavorite),
                  kind == nil || kind == entry.kind,
                  sourceApp == nil || entry.sourceApp == sourceApp,
                  group == nil || entry.snippetGroup == group else { continue }
            if let ftsCandidateIDs, !ftsCandidateIDs.contains(entry.id) {
                continue
            }
            if needsText {
                let idx = indexedSearch(for: entry)
                if parsed.matches(entry, precomputedSearchableText: idx.foldedText) {
                    filtered.append(entry)
                }
            } else if parsed.matches(entry, precomputedSearchableText: nil) {
                filtered.append(entry)
            }
        }

        let finalResults: [ClipboardEntry]
        if normalizedQuery.isEmpty {
            finalResults = filtered
        } else {
            let ranks: [UUID: Int] = Dictionary(uniqueKeysWithValues: filtered.map { entry in
                let alias = indexedSearch(for: entry).foldedAlias
                let rank = alias == normalizedQuery ? 2 : (alias.hasPrefix(normalizedQuery) ? 1 : 0)
                return (entry.id, rank)
            })
            finalResults = filtered.sorted { lhs, rhs in
                (ranks[lhs.id] ?? 0) > (ranks[rhs.id] ?? 0)
            }
        }

        cachedResultsKey = cacheKey
        cachedResults = finalResults
        return finalResults
    }

    // MARK: - Vault Encryption, Burn-After-Paste & Custom Scripts

    @discardableResult
    func lockEntry(_ entry: ClipboardEntry) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }),
              !entries[index].isLocked,
              entries[index].kind == .text || entries[index].kind == .link || entries[index].kind == .color else {
            return false
        }
        let rawSecret: String
        if entries[index].kind == .color {
            rawSecret = entries[index].colorHex ?? entries[index].text ?? ""
        } else {
            rawSecret = entries[index].text ?? ""
        }
        guard !rawSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let cipher = try? vault.encrypt(rawSecret) else { return false }
        storage.deleteRichData(fileName: entries[index].rtfFileName)
        storage.deleteRichData(fileName: entries[index].htmlFileName)
        entries[index].rtfFileName = nil
        entries[index].htmlFileName = nil
        entries[index].text = nil
        entries[index].colorHex = nil
        entries[index].isLocked = true
        entries[index].encryptedPayload = cipher
        entries[index].isFavorite = true
        unlockedVaultTexts.removeValue(forKey: entry.id)
        searchIndex.removeValue(forKey: entry.id)
        storage.upsertEntry(entries[index], fallbackAll: { self.entries })
        publishWidgetSnapshot()
        return true
    }

    func decryptEntryInMemory(_ entry: ClipboardEntry) -> String? {
        guard let cipher = entry.encryptedPayload else { return nil }
        return try? vault.decrypt(cipher)
    }

    func unlockEntryWithAuth(_ entry: ClipboardEntry) async -> Result<String, VaultError> {
        if let cached = unlockedVaultTexts[entry.id] {
            return .success(cached)
        }
        let reason = L10n.text("验证身份以解锁 ClipStack 加密条目", en: "Authenticate to unlock encrypted ClipStack entry")
        let auth = await VaultCrypto.authenticate(reason: reason)
        switch auth {
        case .failure(let err):
            return .failure(err)
        case .success:
            guard let plaintext = decryptEntryInMemory(entry) else {
                return .failure(.decryptionFailed)
            }
            unlockedVaultTexts[entry.id] = plaintext
            return .success(plaintext)
        }
    }

    func relockEntry(_ id: UUID) {
        unlockedVaultTexts.removeValue(forKey: id)
    }

    func relockAllVaultEntries() {
        unlockedVaultTexts.removeAll()
    }

    func removeLockWithAuth(_ entry: ClipboardEntry) async -> Result<Void, VaultError> {
        let unlocked = await unlockEntryWithAuth(entry)
        switch unlocked {
        case .failure(let err):
            return .failure(err)
        case .success(let plaintext):
            guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return .success(()) }
            if entries[index].kind == .color {
                entries[index].colorHex = plaintext
                entries[index].text = plaintext
            } else {
                entries[index].text = plaintext
            }
            entries[index].isLocked = false
            entries[index].encryptedPayload = nil
            unlockedVaultTexts.removeValue(forKey: entry.id)
            searchIndex.removeValue(forKey: entry.id)
            storage.upsertEntry(entries[index], fallbackAll: { self.entries })
            publishWidgetSnapshot()
            return .success(())
        }
    }

    func toggleBurnAfterPaste(_ entry: ClipboardEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].burnAfterPaste.toggle()
        storage.upsertEntry(entries[index], fallbackAll: { self.entries })
        publishWidgetSnapshot()
    }

    func addCustomScript(name: String, command: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, !c.isEmpty else { return }
        customScripts.append(CustomScriptAction(name: n, command: c))
    }

    func removeCustomScript(_ id: UUID) {
        customScripts.removeAll { $0.id == id }
    }

    func availableSnippetGroups() -> [String] {
        if let cachedSnippetGroups { return cachedSnippetGroups }
        var counts: [String: Int] = [:]
        for entry in entries {
            if let group = entry.snippetGroup?.trimmingCharacters(in: .whitespacesAndNewlines), !group.isEmpty {
                counts[group, default: 0] += 1
            }
        }
        let sorted = counts.keys.sorted { lhs, rhs in
            let lc = counts[lhs, default: 0]
            let rc = counts[rhs, default: 0]
            return lc == rc ? lhs < rhs : lc > rc
        }
        cachedSnippetGroups = sorted
        return sorted
    }

    func matchingSnippetGroup(for projectName: String) -> String? {
        let target = projectName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return nil }
        let groups = availableSnippetGroups()
        if let exact = groups.first(where: { $0.lowercased() == target }) {
            return exact
        }
        return groups.first { group in
            let lower = group.lowercased()
            return lower.contains(target) || target.contains(lower)
        }
    }

    func playFeedbackSound(stackPop: Bool = false) {
        guard enableSoundFeedback else { return }
        let soundName = NSSound.Name(stackPop ? "Pop" : "Tink")
        NSSound(named: soundName)?.play()
    }

    func availableSourceApps() -> [String] {
        if let cachedSourceApps { return cachedSourceApps }
        var counts: [String: Int] = [:]
        for entry in entries {
            if let app = entry.sourceApp, !app.isEmpty {
                counts[app, default: 0] += 1
            }
        }
        let sorted = counts.keys.sorted { lhs, rhs in
            let lc = counts[lhs, default: 0]
            let rc = counts[rhs, default: 0]
            return lc == rc ? lhs < rhs : lc > rc
        }
        cachedSourceApps = sorted
        return sorted
    }

    static func groupedByTime(
        _ entries: [ClipboardEntry],
        relativeTo now: Date = Date(),
        calendar: Calendar = .current
    ) -> [(group: HistoryTimeGroup, items: [(index: Int, entry: ClipboardEntry)])] {
        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday.addingTimeInterval(86_400)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-86_400)
        let startOfWeek = calendar.date(byAdding: .day, value: -7, to: startOfToday) ?? startOfToday.addingTimeInterval(-7 * 86_400)

        var todayItems: [(Int, ClipboardEntry)] = []
        var yesterdayItems: [(Int, ClipboardEntry)] = []
        var weekItems: [(Int, ClipboardEntry)] = []
        var earlierItems: [(Int, ClipboardEntry)] = []

        for (idx, entry) in entries.enumerated() {
            let d = entry.createdAt
            if d >= startOfToday && d < startOfTomorrow {
                todayItems.append((idx, entry))
            } else if d >= startOfYesterday && d < startOfToday {
                yesterdayItems.append((idx, entry))
            } else if d >= startOfWeek {
                weekItems.append((idx, entry))
            } else {
                earlierItems.append((idx, entry))
            }
        }

        var result: [(group: HistoryTimeGroup, items: [(index: Int, entry: ClipboardEntry)])] = []
        result.reserveCapacity(4)
        if !todayItems.isEmpty { result.append((.today, todayItems)) }
        if !yesterdayItems.isEmpty { result.append((.yesterday, yesterdayItems)) }
        if !weekItems.isEmpty { result.append((.thisWeek, weekItems)) }
        if !earlierItems.isEmpty { result.append((.earlier, earlierItems)) }
        return result
    }

    func startMonitoring() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollPasteboard()
            }
        }
    }

    func pollPasteboard() {
        if isPaused {
            if let pauseUntil, Date() >= pauseUntil {
                resumeMonitoring()
            } else {
                // Swallow clipboard changes while paused so they aren't captured on resume.
                lastChangeCount = pasteboard.changeCount
                return
            }
        }
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        if shouldIgnoreCurrentPasteboard() { return }
        guard let entry = readCurrentPasteboardEntry() else { return }
        add(entry)
    }

    func pauseMonitoring(minutes: Int? = nil) {
        pauseTimer?.invalidate()
        pauseTimer = nil
        isPaused = true
        lastChangeCount = pasteboard.changeCount
        if let minutes, minutes > 0 {
            let until = Date().addingTimeInterval(TimeInterval(minutes * 60))
            pauseUntil = until
            pauseTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.resumeMonitoring()
                }
            }
        } else {
            pauseUntil = nil
        }
    }

    func resumeMonitoring() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        isPaused = false
        pauseUntil = nil
        lastChangeCount = pasteboard.changeCount
    }

    func shouldIgnorePasteboard(types: [NSPasteboard.PasteboardType]?, appName: String?, bundleID: String?) -> Bool {
        if ignoreSensitivePasteboard, let types {
            let typeNames = Set(types.map(\.rawValue))
            if !typeNames.isDisjoint(with: Self.sensitivePasteboardTypes) {
                return true
            }
        }
        return isAppExcluded(name: appName, bundleID: bundleID)
    }

    func isAppExcluded(name: String?, bundleID: String?) -> Bool {
        guard !normalizedExcludedApps.isEmpty else { return false }
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), normalizedExcludedApps.contains(name) {
            return true
        }
        if let bundleID = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), normalizedExcludedApps.contains(bundleID) {
            return true
        }
        return false
    }

    func addExcludedApp(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !excludedApps.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            excludedApps.append(trimmed)
        }
    }

    func removeExcludedApp(_ name: String) {
        excludedApps.removeAll { $0 == name }
    }

    func resetExcludedApps() {
        excludedApps = Self.defaultExcludedApps
    }

    func resetHotKey() {
        hotKeyShortcut = .default
    }

    func resetStackHotKey() {
        stackHotKeyShortcut = .defaultPasteStack
    }

    func addCustomSecretPattern(_ pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ClipboardRules.isValidRegex(trimmed) else { return false }
        if !customSecretPatterns.contains(trimmed) {
            customSecretPatterns.append(trimmed)
        }
        return true
    }

    func removeCustomSecretPattern(_ pattern: String) {
        customSecretPatterns.removeAll { $0 == pattern }
    }

    func addCustomTrackingParam(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, !customTrackingParams.contains(trimmed) else { return }
        customTrackingParams.append(trimmed)
    }

    func removeCustomTrackingParam(_ key: String) {
        customTrackingParams.removeAll { $0 == key }
    }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if enableSecretGuard, ClipboardRules.detectSecret(in: text, customPatterns: customSecretPatterns) != nil {
            return
        }
        if let colorHex = text.detectedHexColor {
            add(ClipboardEntry(kind: .color, text: text, colorHex: colorHex, sourceApp: currentSourceAppName()))
        } else if TextTransformer.detectURL(in: text) != nil {
            let finalURL = cleanURLTrackingParams
                ? ClipboardRules.cleanTrackingParameters(from: trimmed, extraKeys: customTrackingParams)
                : trimmed
            add(ClipboardEntry(kind: .link, text: finalURL, sourceApp: currentSourceAppName()))
        } else {
            let processed = trimTrailingWhitespace ? ClipboardRules.trimTrailingWhitespacePerLine(text) : text
            add(ClipboardEntry(kind: .text, text: processed, sourceApp: currentSourceAppName()))
        }
    }

    func add(_ entry: ClipboardEntry) {
        var incoming = entry
        let incomingKey = incoming.duplicateKey
        if let first = entries.first, first.duplicateKey == incomingKey {
            if let newFile = incoming.imageFileName, newFile != first.imageFileName {
                storage.deleteImage(fileName: newFile)
            }
            if let newRTF = incoming.rtfFileName, newRTF != first.rtfFileName {
                storage.deleteRichData(fileName: newRTF)
            }
            if let newHTML = incoming.htmlFileName, newHTML != first.htmlFileName {
                storage.deleteRichData(fileName: newHTML)
            }
            var merged = false
            if incoming.isFavorite && !entries[0].isFavorite {
                entries[0].isFavorite = true
                merged = true
            }
            if let alias = incoming.alias, !alias.isEmpty, entries[0].alias != alias {
                entries[0].alias = alias
                merged = true
            }
            if let group = incoming.snippetGroup, !group.isEmpty, entries[0].snippetGroup != group {
                entries[0].snippetGroup = group
                merged = true
            }
            if merged {
                searchIndex.removeValue(forKey: entries[0].id)
                let idx = indexedSearch(for: entries[0])
                storage.upsertEntry(entries[0], searchableText: idx.foldedText, fallbackAll: { self.entries })
                publishWidgetSnapshot()
            }
            if isStackRecording {
                enqueueToStack(entries[0])
            }
            return
        }

        // Preserve favorite status, snippet metadata & OCR text when re-copying an existing item.
        var preservedFavorite = incoming.isFavorite
        var preservedAlias = incoming.alias
        var preservedGroup = incoming.snippetGroup
        var preservedOCR = incoming.ocrText
        var preservedBarcodes = incoming.detectedBarcodes
        var oldImageFiles: [String] = []
        var oldRichFiles: [String] = []
        var removedIDs: [UUID] = []
        entries.removeAll { existing in
            guard existing.duplicateKey == incomingKey else { return false }
            if existing.isFavorite { preservedFavorite = true }
            if preservedAlias == nil { preservedAlias = existing.alias }
            if preservedGroup == nil { preservedGroup = existing.snippetGroup }
            if preservedOCR == nil { preservedOCR = existing.ocrText }
            if preservedBarcodes.isEmpty { preservedBarcodes = existing.detectedBarcodes }
            if let oldFile = existing.imageFileName, oldFile != incoming.imageFileName {
                oldImageFiles.append(oldFile)
            }
            if let oldRTF = existing.rtfFileName, oldRTF != incoming.rtfFileName {
                oldRichFiles.append(oldRTF)
            }
            if let oldHTML = existing.htmlFileName, oldHTML != incoming.htmlFileName {
                oldRichFiles.append(oldHTML)
            }
            removedIDs.append(existing.id)
            return true
        }
        incoming.isFavorite = preservedFavorite
        incoming.alias = preservedAlias
        incoming.snippetGroup = preservedGroup
        incoming.ocrText = preservedOCR
        incoming.detectedBarcodes = preservedBarcodes
        entries.insert(incoming, at: 0)

        for file in oldImageFiles { storage.deleteImage(fileName: file) }
        for file in oldRichFiles { storage.deleteRichData(fileName: file) }

        if isStackRecording {
            enqueueToStack(incoming)
        }

        let evictedIDs = enforceMaxEntries()
        let allDeleted = removedIDs + evictedIDs
        for id in allDeleted {
            searchIndex.removeValue(forKey: id)
        }
        let idx = indexedSearch(for: incoming)
        storage.commit(upsert: incoming, searchableText: idx.foldedText, deleteIDs: allDeleted, fallbackAll: { self.entries })
        publishWidgetSnapshot()

        if enableImageOCR, incoming.kind == .image, incoming.ocrText == nil {
            runOCR(for: incoming)
        }
    }

    /// 供素序 SuSuite 外观广播同步浅色 / 深色 / 跟随系统模式。
    func applyRemoteThemeMode(_ raw: String) {
        guard syncSuiteAppearance, let mapped = AppThemeMode(rawValue: raw), mapped != themeMode else { return }
        isApplyingRemoteAppearance = true
        themeMode = mapped
        isApplyingRemoteAppearance = false
    }

    /// 供 LocalSuite（如 MarkWrite）通过 `clipstack://save-snippet` 收藏常用短语。
    @discardableResult
    func saveExternalSnippet(text: String, alias: String? = nil, group: String? = nil) -> ClipboardEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let entry = ClipboardEntry(
            kind: .text,
            text: trimmed,
            sourceApp: "LocalSuite",
            isFavorite: true,
            alias: alias,
            snippetGroup: group
        )
        add(entry)
        return entry
    }

    // MARK: - Image OCR

    func runOCR(for entry: ClipboardEntry) {
        guard entry.kind == .image, !ocrInProgressIDs.contains(entry.id) else { return }
        let rawData: Data? = entry.imageData ?? entry.imageFileName.flatMap { storage.loadImageData(fileName: $0) }
        guard let imageData = rawData else { return }

        let targetID = entry.id
        ocrInProgressIDs.insert(targetID)

        Task { [weak self] in
            let analysis = await Task.detached(priority: .utility) {
                ImageOCR.analyze(imageData: imageData)
            }.value
            guard let self else { return }
            self.ocrInProgressIDs.remove(targetID)
            guard let index = self.entries.firstIndex(where: { $0.id == targetID }) else { return }
            var changed = false
            if let text = analysis.ocrText {
                self.entries[index].ocrText = text
                changed = true
            }
            if !analysis.barcodes.isEmpty {
                self.entries[index].detectedBarcodes = analysis.barcodes
                changed = true
            }
            if changed {
                self.searchIndex.removeValue(forKey: targetID)
                let idx = self.indexedSearch(for: self.entries[index])
                self.storage.upsertEntry(self.entries[index], searchableText: idx.foldedText, fallbackAll: { self.entries })
            }
        }
    }

    // MARK: - Paste Stack

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
        pauseTimer?.invalidate()
        pauseTimer = nil
    }

    func toggleStackRecording() {
        isStackRecording.toggle()
    }

    func enqueueToStack(_ entry: ClipboardEntry) {
        pasteStack.append(entry)
    }

    func removeFromStack(_ id: UUID) {
        if let idx = pasteStack.firstIndex(where: { $0.id == id }) {
            pasteStack.remove(at: idx)
        }
    }

    func clearPasteStack() {
        pasteStack.removeAll()
    }

    func popNextFromStack() -> ClipboardEntry? {
        guard !pasteStack.isEmpty else { return nil }
        return stackModeFIFO ? pasteStack.removeFirst() : pasteStack.removeLast()
    }

    @discardableResult
    func pasteNextFromStack(into app: NSRunningApplication?) -> Bool {
        guard let next = popNextFromStack() else { return false }
        paste(next, into: app)
        return true
    }

    // MARK: - Copy, Paste, Edit, Batch & Snippets

    func copy(_ entry: ClipboardEntry) {
        if entry.isLocked {
            guard let secret = unlockedVaultTexts[entry.id] else { return }
            copyRawString(secret)
            let clearChangeCount = lastChangeCount
            playFeedbackSound(stackPop: false)
            if vaultAutoClearSeconds > 0 {
                let delay = vaultAutoClearSeconds
                DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(delay)) { [weak self] in
                    guard let self, self.pasteboard.changeCount == clearChangeCount else { return }
                    self.pasteboard.clearContents()
                    self.lastChangeCount = self.pasteboard.changeCount
                }
            }
            return
        }
        let currentClip = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        write(entry, currentClipboardText: currentClip)
        lastChangeCount = pasteboard.changeCount
        playFeedbackSound(stackPop: false)
    }

    func copyRawString(_ string: String) {
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
        lastChangeCount = pasteboard.changeCount
    }

    func copyImage(_ image: NSImage) {
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        lastChangeCount = pasteboard.changeCount
        playFeedbackSound(stackPop: false)
    }

    /// Saves a newly generated image (e.g. stitched long screenshot) into history and copies it to the clipboard.
    @discardableResult
    func saveGeneratedImage(_ image: NSImage, sourceApp: String = "ClipStack") -> ClipboardEntry? {
        guard let rawPNG = image.pngData else { return nil }
        let optimized = ClipboardStorage.optimizeImageData(
            rawPNG,
            maxDimension: maxImageDimension,
            compressLarge: compressLargeImages
        )
        let id = UUID()
        guard let fileName = storage.saveImageData(optimized.data, for: id, fileExtension: optimized.fileExtension) else { return nil }
        let entry = ClipboardEntry(
            id: id,
            kind: .image,
            imageFileName: fileName,
            imageWidth: optimized.width,
            imageHeight: optimized.height,
            imageByteCount: optimized.data.count,
            imageHash: ClipboardStorage.sha256Hex(for: optimized.data),
            sourceApp: sourceApp
        )
        add(entry)
        copyImage(image)
        return entry
    }

    func updateImage(_ entry: ClipboardEntry, newImage: NSImage) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }),
              let rawPNG = newImage.pngData else { return }
        let optimized = ClipboardStorage.optimizeImageData(
            rawPNG,
            maxDimension: maxImageDimension,
            compressLarge: compressLargeImages
        )
        let oldFile = entries[index].imageFileName
        let newID = UUID()
        guard let newFile = storage.saveImageData(optimized.data, for: newID, fileExtension: optimized.fileExtension) else { return }
        storage.deleteImage(fileName: oldFile)
        entries[index].imageFileName = newFile
        entries[index].imageData = nil
        entries[index].imageWidth = optimized.width
        entries[index].imageHeight = optimized.height
        entries[index].imageByteCount = optimized.data.count
        entries[index].imageHash = ClipboardStorage.sha256Hex(for: optimized.data)
        entries[index].ocrText = nil
        entries[index].detectedBarcodes = []
        searchIndex.removeValue(forKey: entry.id)
        let idx = indexedSearch(for: entries[index])
        storage.upsertEntry(entries[index], searchableText: idx.foldedText, fallbackAll: { self.entries })
        if enableImageOCR {
            runOCR(for: entries[index])
        }
    }

    var canPaste: Bool { AXIsProcessTrusted() }

    func paste(_ entry: ClipboardEntry, into app: NSRunningApplication?, plainText: Bool = false) {
        if entry.isLocked {
            Task { [weak self] in
                guard let self else { return }
                let result = await self.unlockEntryWithAuth(entry)
                if case .success(let secret) = result {
                    self.copyRawString(secret)
                    let clearChangeCount = self.lastChangeCount
                    self.pasteCurrentPasteboard(into: app)
                    if self.vaultAutoClearSeconds > 0 {
                        let delay = self.vaultAutoClearSeconds
                        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(delay)) { [weak self] in
                            guard let self, self.pasteboard.changeCount == clearChangeCount else { return }
                            self.pasteboard.clearContents()
                            self.lastChangeCount = self.pasteboard.changeCount
                        }
                    }
                    if entry.burnAfterPaste {
                        self.delete(entry)
                    }
                }
            }
            return
        }

        if plainText {
            let currentClip = pasteboard.string(forType: .string)
            let expanded = TextTransformer.expandTemplate(entry.plainTextValue, clipboard: currentClip)
            copyRawString(expanded)
        } else {
            copy(entry)
        }
        pasteCurrentPasteboard(into: app)
        if entry.burnAfterPaste {
            delete(entry)
            HUDPanelController.shared.show(
                icon: "flame.fill",
                title: L10n.text("阅后即焚：已从历史移除", en: "Burned After Paste"),
                tint: .orange
            )
        }
    }

    func pasteRawString(_ string: String, into app: NSRunningApplication?) {
        copyRawString(string)
        pasteCurrentPasteboard(into: app)
    }

    private func pasteCurrentPasteboard(into app: NSRunningApplication?) {
        guard let app, !app.isTerminated else { return }
        if !app.isActive { app.activate() }
        guard canPaste else { return }
        let changeCount = lastChangeCount
        // Never send Cmd-V to an unrelated app if focus changed during dismissal.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self, self.pasteboard.changeCount == changeCount,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  !NSApp.isActive else { return }
            self.simulatePaste()
        }
    }

    func updateText(_ entry: ClipboardEntry, newText: String) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        storage.deleteRichData(fileName: entries[index].rtfFileName)
        storage.deleteRichData(fileName: entries[index].htmlFileName)
        entries[index].rtfFileName = nil
        entries[index].htmlFileName = nil
        entries[index].text = newText
        if entries[index].kind == .link, TextTransformer.detectURL(in: newText) == nil {
            entries[index].kind = .text
        } else if entries[index].kind == .text, TextTransformer.detectURL(in: newText) != nil {
            entries[index].kind = .link
        }
        searchIndex.removeValue(forKey: entry.id)
        let idx = indexedSearch(for: entries[index])
        storage.upsertEntry(entries[index], searchableText: idx.foldedText, fallbackAll: { self.entries })
    }

    func mergeEntries(_ selected: [ClipboardEntry], separator: String) -> String {
        selected.map(\.plainTextValue).filter { !$0.isEmpty }.joined(separator: separator)
    }

    func delete(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let removed = entries.filter { ids.contains($0.id) }
        entries.removeAll { ids.contains($0.id) }
        removed.forEach { storage.deleteAssociatedFiles(for: $0) }
        ids.forEach {
            unlockedVaultTexts.removeValue(forKey: $0)
            searchIndex.removeValue(forKey: $0)
        }
        pasteStack.removeAll { ids.contains($0.id) }
        storage.deleteEntryRows(ids: Array(ids), fallbackAll: { self.entries })
        publishWidgetSnapshot()
    }

    func updateSnippet(_ entry: ClipboardEntry, alias: String?, group: String?) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let cleanAlias = alias?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanGroup = group?.trimmingCharacters(in: .whitespacesAndNewlines)
        entries[index].alias = (cleanAlias?.isEmpty == false) ? cleanAlias : nil
        entries[index].snippetGroup = (cleanGroup?.isEmpty == false) ? cleanGroup : nil
        if entries[index].alias != nil {
            entries[index].isFavorite = true
        }
        searchIndex.removeValue(forKey: entry.id)
        let idx = indexedSearch(for: entries[index])
        storage.upsertEntry(entries[index], searchableText: idx.foldedText, fallbackAll: { self.entries })
        if enableSnippetSync { syncSnippetsNow() }
    }

    func toggleFavorite(_ entry: ClipboardEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].isFavorite.toggle()
        storage.upsertEntry(entries[index], fallbackAll: { self.entries })
        if enableSnippetSync { syncSnippetsNow() }
    }

    func delete(_ entry: ClipboardEntry) {
        entries.removeAll { $0.id == entry.id }
        storage.deleteAssociatedFiles(for: entry)
        unlockedVaultTexts.removeValue(forKey: entry.id)
        searchIndex.removeValue(forKey: entry.id)
        pasteStack.removeAll { $0.id == entry.id }
        storage.deleteEntryRows(ids: [entry.id], fallbackAll: { self.entries })
        publishWidgetSnapshot()
    }

    func clearNonFavorites() {
        let removed = entries.filter { !$0.isFavorite }
        let removedIDs = Set(removed.map(\.id))
        entries.removeAll { !$0.isFavorite }
        removed.forEach { storage.deleteAssociatedFiles(for: $0) }
        removedIDs.forEach {
            unlockedVaultTexts.removeValue(forKey: $0)
            searchIndex.removeValue(forKey: $0)
        }
        pasteStack.removeAll { removedIDs.contains($0.id) }
        storage.deleteEntryRows(ids: removed.map(\.id), fallbackAll: { self.entries })
        publishWidgetSnapshot()
    }

    /// Expands user-friendly Chinese & English dynamic variables inside info cards (`{今天}`, `{明天}`, `{星期}`, `{时间}`, `{剪贴板}`).
    static func resolveSnippetVariables(
        _ text: String,
        now: Date = Date(),
        clipboardText: String? = nil,
        calendar: Calendar = .current
    ) -> String {
        guard text.contains("{") else { return text }
        let df = DateFormatter()
        df.calendar = calendar
        df.timeZone = calendar.timeZone
        df.dateFormat = "yyyy-MM-dd"
        let today = df.string(from: now)
        let tomorrowDate = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let tomorrow = df.string(from: tomorrowDate)
        df.dateFormat = "HH:mm"
        let timeStr = df.string(from: now)
        let weekdayNames = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
        let wdIndex = max(1, min(7, calendar.component(.weekday, from: now))) - 1
        let weekday = weekdayNames[wdIndex]
        let clip = clipboardText ?? (NSPasteboard.general.string(forType: .string) ?? "")

        return text
            .replacingOccurrences(of: "{今天}", with: today)
            .replacingOccurrences(of: "{today}", with: today)
            .replacingOccurrences(of: "{明天}", with: tomorrow)
            .replacingOccurrences(of: "{tomorrow}", with: tomorrow)
            .replacingOccurrences(of: "{星期}", with: weekday)
            .replacingOccurrences(of: "{时间}", with: timeStr)
            .replacingOccurrences(of: "{time}", with: timeStr)
            .replacingOccurrences(of: "{剪贴板}", with: clip)
            .replacingOccurrences(of: "{clipboard}", with: clip)
    }

    /// Seeds 4 everyday starter info cards (address, invoice, email sign-off, today's date) without duplicating existing aliases.
    @discardableResult
    func seedStarterInfoCards() -> Int {
        let templates: [(alias: String, text: String)] = [
            ("地址", "收件人：张三\n电话：138-0000-0000\n地址：上海市静安区示例路 88 号（请点击预览区修改为你的真实地址）"),
            ("发票", "抬头：示例科技有限公司\n税号：91310000MA0000000X（请点击预览区修改）"),
            ("落款", "祝好，\n你的名字\n{{date}}"),
            ("今天", "{{date}}")
        ]
        let existingAliases = Set(entries.compactMap { $0.alias?.lowercased() })
        var added = 0
        for item in templates.reversed() where !existingAliases.contains(item.alias.lowercased()) {
            let entry = ClipboardEntry(
                kind: .text,
                text: item.text,
                sourceApp: "ClipStack",
                isFavorite: true,
                alias: item.alias,
                snippetGroup: "常用信息卡"
            )
            add(entry)
            added += 1
        }
        return added
    }

    func countsByKind() -> [ClipboardEntryKind: Int] {
        Dictionary(grouping: entries, by: \.kind).mapValues(\.count)
    }

    func diskUsageBytes() -> Int64 {
        storage.totalDiskUsageBytes()
    }

    func requestAccessibilityPermission() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func shouldIgnoreCurrentPasteboard() -> Bool {
        let frontmost = NSWorkspace.shared.frontmostApplication
        return shouldIgnorePasteboard(
            types: pasteboard.types,
            appName: frontmost?.localizedName,
            bundleID: frontmost?.bundleIdentifier
        )
    }

    @discardableResult
    private func enforceMaxEntries() -> [UUID] {
        guard entries.count > maxEntries else { return [] }
        let favorites = entries.filter(\.isFavorite)
        let regularLimit = max(0, maxEntries - favorites.count)
        let regular = entries.filter { !$0.isFavorite }
        let keptRegular = Array(regular.prefix(regularLimit))
        let evicted = Array(regular.dropFirst(regularLimit))
        for item in evicted {
            storage.deleteAssociatedFiles(for: item)
            unlockedVaultTexts.removeValue(forKey: item.id)
        }
        // Maintain chronological order among kept entries.
        let keptIDs = Set(favorites.map(\.id)).union(keptRegular.map(\.id))
        entries = entries.filter { keptIDs.contains($0.id) }
        return evicted.map(\.id)
    }

    private func simulatePaste() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private func readCurrentPasteboardEntry() -> ClipboardEntry? {
        let sourceApp = currentSourceAppName()

        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty, urls.allSatisfy(\.isFileURL) {
            return ClipboardEntry(kind: .file, fileURLs: urls, sourceApp: sourceApp)
        }

        if let color = NSColor(from: pasteboard) {
            return ClipboardEntry(kind: .color, colorHex: color.clipStackHexString, sourceApp: sourceApp)
        }

        if let image = NSImage(pasteboard: pasteboard), let rawPNG = image.pngData {
            let entryID = UUID()
            let optimized = ClipboardStorage.optimizeImageData(
                rawPNG,
                maxDimension: maxImageDimension,
                compressLarge: compressLargeImages
            )
            let hash = ClipboardStorage.sha256Hex(for: optimized.data)
            let fileName = storage.saveImageData(optimized.data, for: entryID, fileExtension: optimized.fileExtension)
            return ClipboardEntry(
                id: entryID,
                kind: .image,
                imageData: fileName == nil ? optimized.data : nil,
                imageFileName: fileName,
                imageWidth: optimized.width,
                imageHeight: optimized.height,
                imageByteCount: optimized.data.count,
                imageHash: hash,
                sourceApp: sourceApp
            )
        }

        guard let text = pasteboard.string(forType: .string) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if enableSecretGuard, let secretKind = ClipboardRules.detectSecret(in: text, customPatterns: customSecretPatterns) {
            HUDPanelController.shared.show(
                icon: "shield.lefthalf.filled.badge.checkmark",
                title: L10n.text("敏感凭据已拦截", en: "Secret Blocked"),
                subtitle: L10n.text("检测到 \(secretKind)，未保存到历史", en: "Detected \(secretKind), not saved"),
                tint: .orange
            )
            return nil
        }

        if let colorHex = text.detectedHexColor {
            return ClipboardEntry(kind: .color, text: text, colorHex: colorHex, sourceApp: sourceApp)
        }

        if TextTransformer.detectURL(in: text) != nil {
            let finalURL = cleanURLTrackingParams
                ? ClipboardRules.cleanTrackingParameters(from: trimmed, extraKeys: customTrackingParams)
                : trimmed
            return ClipboardEntry(kind: .link, text: finalURL, sourceApp: sourceApp)
        }

        let processedText = trimTrailingWhitespace ? ClipboardRules.trimTrailingWhitespacePerLine(text) : text
        let entryID = UUID()
        let rtfFile = pasteboard.data(forType: .rtf).flatMap { storage.saveRichData($0, for: entryID, fileExtension: "rtf") }
        let htmlFile = pasteboard.data(forType: .html).flatMap { storage.saveRichData($0, for: entryID, fileExtension: "html") }

        return ClipboardEntry(
            id: entryID,
            kind: .text,
            text: processedText,
            sourceApp: sourceApp,
            rtfFileName: rtfFile,
            htmlFileName: htmlFile
        )
    }

    private func write(_ entry: ClipboardEntry, currentClipboardText: String?) {
        switch entry.kind {
        case .text:
            let raw = entry.text ?? ""
            if TextTransformer.containsTemplatePlaceholders(raw) {
                let expanded = TextTransformer.expandTemplate(raw, clipboard: currentClipboardText)
                pasteboard.setString(expanded, forType: .string)
            } else {
                var types: [NSPasteboard.PasteboardType] = [.string]
                let rtfData = entry.rtfFileName.flatMap { storage.loadRichData(fileName: $0) }
                let htmlData = entry.htmlFileName.flatMap { storage.loadRichData(fileName: $0) }
                if rtfData != nil { types.append(.rtf) }
                if htmlData != nil { types.append(.html) }
                pasteboard.declareTypes(types, owner: nil)
                pasteboard.setString(raw, forType: .string)
                if let rtfData { pasteboard.setData(rtfData, forType: .rtf) }
                if let htmlData { pasteboard.setData(htmlData, forType: .html) }
            }
        case .link:
            pasteboard.setString(entry.text ?? "", forType: .string)
        case .image:
            guard let image = entry.resolveImage(from: storage) else { return }
            pasteboard.writeObjects([image])
        case .file:
            pasteboard.writeObjects(entry.fileURLs as [NSURL])
        case .color:
            if let colorHex = entry.colorHex, let color = NSColor(hexString: colorHex) {
                color.write(to: pasteboard)
                pasteboard.setString(colorHex, forType: .string)
            } else {
                pasteboard.setString(entry.text ?? "", forType: .string)
            }
        }
    }

    private func currentSourceAppName() -> String? {
        NSWorkspace.shared.frontmostApplication?.localizedName
    }

    private func saveHotKeyShortcut(_ shortcut: HotKeyShortcut, forKey key: String) {
        guard let data = try? JSONEncoder().encode(shortcut) else { return }
        defaults.set(data, forKey: key)
    }

    private func save() {
        storage.saveEntries(entries)
    }
}

private extension NSImage {
    var pngData: Data? {
        guard let tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffRepresentation) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }
}

extension String {
    var detectedHexColor: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        let bytes = trimmed.utf8
        let hasHash = bytes.first == 0x23
        guard bytes.count == (hasHash ? 7 : 6) else { return nil }
        var idx = hasHash ? bytes.index(after: bytes.startIndex) : bytes.startIndex
        while idx < bytes.endIndex {
            let b = bytes[idx]
            let isHex = (b >= 0x30 && b <= 0x39)
                || (b >= 0x41 && b <= 0x46)
                || (b >= 0x61 && b <= 0x66)
            if !isHex { return nil }
            idx = bytes.index(after: idx)
        }
        return hasHash ? trimmed.uppercased() : "#\(trimmed.uppercased())"
    }
}
