import AppKit
import Carbon.HIToolbox
import CryptoKit
import SwiftUI
import XCTest
@testable import ClipStack

@MainActor
final class ClipStackTests: XCTestCase {
    private var tempDir: URL!
    private var defaultsSuiteName: String!
    private var testDefaults: UserDefaults!
    private var storage: ClipboardStorage!
    private var store: ClipboardStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let id = UUID().uuidString
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ClipStackTests-\(id)", isDirectory: true)
        defaultsSuiteName = "com.local.ClipStack.tests.\(id)"
        testDefaults = UserDefaults(suiteName: defaultsSuiteName)!
        testDefaults.removePersistentDomain(forName: defaultsSuiteName)
        storage = ClipboardStorage(directory: tempDir)
        store = ClipboardStore(storage: storage, defaults: testDefaults, migrateLegacy: false)
        store.enableImageOCR = false
    }

    override func tearDownWithError() throws {
        store?.stopMonitoring()
        storage?.close()
        store = nil
        storage = nil
        if let defaultsSuiteName {
            UserDefaults.standard.removePersistentDomain(forName: defaultsSuiteName)
        }
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    // MARK: - Privacy & Filtering

    func testSensitivePasteboardTypesAreIgnored() {
        let concealed = [NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")]
        let transient = [NSPasteboard.PasteboardType("org.nspasteboard.TransientType")]
        let normal = [NSPasteboard.PasteboardType.string]

        XCTAssertTrue(store.shouldIgnorePasteboard(types: concealed, appName: "Notes", bundleID: "com.apple.Notes"))
        XCTAssertTrue(store.shouldIgnorePasteboard(types: transient, appName: "Notes", bundleID: "com.apple.Notes"))
        XCTAssertFalse(store.shouldIgnorePasteboard(types: normal, appName: "Notes", bundleID: "com.apple.Notes"))

        store.ignoreSensitivePasteboard = false
        XCTAssertFalse(store.shouldIgnorePasteboard(types: concealed, appName: "Notes", bundleID: "com.apple.Notes"))
    }

    func testExcludedAppsMatching() {
        XCTAssertTrue(store.isAppExcluded(name: "1Password", bundleID: "com.1password.1password"))
        XCTAssertTrue(store.isAppExcluded(name: "1password", bundleID: nil))
        XCTAssertFalse(store.isAppExcluded(name: "Xcode", bundleID: "com.apple.dt.Xcode"))

        store.addExcludedApp("com.example.SecretApp")
        XCTAssertTrue(store.isAppExcluded(name: "Secret", bundleID: "com.example.SecretApp"))

        store.removeExcludedApp("com.example.SecretApp")
        XCTAssertFalse(store.isAppExcluded(name: "Secret", bundleID: "com.example.SecretApp"))
    }

    // MARK: - Storage, Deduplication & Eviction

    func testDeduplicationPreservesFavoriteAndSnippetMetadata() {
        let entry = ClipboardEntry(kind: .text, text: "hello@example.com", sourceApp: "Mail")
        store.add(entry)
        store.updateSnippet(entry, alias: "email", group: "工作")
        store.add(ClipboardEntry(kind: .text, text: "other item", sourceApp: "Notes"))

        // Re-copying the favorited snippet should promote it without duplicating.
        store.add(ClipboardEntry(kind: .text, text: "hello@example.com", sourceApp: "Safari"))

        XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.entries.first?.text, "hello@example.com")
        XCTAssertEqual(store.entries.first?.isFavorite, true)
        XCTAssertEqual(store.entries.first?.alias, "email")
        XCTAssertEqual(store.entries.first?.snippetGroup, "工作")
    }

    func testDiskImagePersistenceAndCleanupOnDelete() {
        let sampleImage = NSImage(size: NSSize(width: 8, height: 8))
        sampleImage.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        sampleImage.unlockFocus()

        let tiff = sampleImage.tiffRepresentation!
        let bitmap = NSBitmapImageRep(data: tiff)!
        let png = bitmap.representation(using: .png, properties: [:])!

        let id = UUID()
        let fileName = storage.saveImageData(png, for: id)
        XCTAssertNotNil(fileName)

        let entry = ClipboardEntry(
            id: id,
            kind: .image,
            imageFileName: fileName,
            imageWidth: 8,
            imageHeight: 8,
            imageByteCount: png.count,
            imageHash: ClipboardStorage.sha256Hex(for: png)
        )
        store.add(entry)

        let fileURL = storage.imageURL(for: fileName!)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertNotNil(entry.resolveImage(from: storage))

        // Reload in a fresh store backed by the same directory.
        let reloadedStore = ClipboardStore(storage: storage, defaults: testDefaults, migrateLegacy: false)
        XCTAssertEqual(reloadedStore.entries.count, 1)
        XCTAssertEqual(reloadedStore.entries.first?.imageFileName, fileName)

        // Delete removes image file from disk.
        store.delete(entry)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testMaxEntriesEvictionKeepsFavorites() {
        store.maxEntries = 50
        let fav = ClipboardEntry(kind: .text, text: "keep-me", isFavorite: true)
        store.add(fav)
        for i in 0..<60 {
            store.add(ClipboardEntry(kind: .text, text: "item-\(i)"))
        }
        XCTAssertEqual(store.entries.count, 50)
        XCTAssertTrue(store.entries.contains(where: { $0.text == "keep-me" && $0.isFavorite }))
    }

    // MARK: - Search, Snippets, OCR & App Filter

    func testMultiTermSearchAliasPriorityAndOCRSearch() {
        let normal = ClipboardEntry(kind: .text, text: "Send email to dev team", sourceApp: "Mail")
        let snippet = ClipboardEntry(kind: .text, text: "user@clipstack.app", sourceApp: "Notes", isFavorite: true, alias: "email")
        let screenshot = ClipboardEntry(kind: .image, sourceApp: "Screenshot", ocrText: "Fatal Error: Timeout 504")

        store.add(normal)
        store.add(snippet)
        store.add(screenshot)

        // Exact alias match should rank #1 ahead of normal text containing "email".
        let emailResults = store.results(search: "email", kind: nil, favoritesOnly: false)
        XCTAssertEqual(emailResults.first?.id, snippet.id)

        // OCR text should be searchable.
        let ocrResults = store.results(search: "timeout 504", kind: .image, favoritesOnly: false)
        XCTAssertEqual(ocrResults.map(\.id), [screenshot.id])

        // Source app filter.
        let mailOnly = store.results(search: "", kind: nil, favoritesOnly: false, sourceApp: "Mail")
        XCTAssertEqual(mailOnly.map(\.id), [normal.id])
    }

    // MARK: - Paste Stack

    func testPasteStackFIFOAndLIFO() {
        let a = ClipboardEntry(kind: .text, text: "A")
        let b = ClipboardEntry(kind: .text, text: "B")
        let c = ClipboardEntry(kind: .text, text: "C")

        store.isStackRecording = true
        store.add(a)
        store.add(b)
        store.add(c)
        XCTAssertEqual(store.pasteStack.map(\.text), ["A", "B", "C"])

        store.stackModeFIFO = true
        XCTAssertEqual(store.popNextFromStack()?.text, "A")

        store.stackModeFIFO = false
        XCTAssertEqual(store.popNextFromStack()?.text, "C")
        XCTAssertEqual(store.popNextFromStack()?.text, "B")
        XCTAssertNil(store.popNextFromStack())
    }

    // MARK: - TextTransformer & Color & Hex

    func testTextTransformations() {
        XCTAssertEqual(TextTransformer.apply(.trimWhitespace, to: "  hello \n "), "hello")
        XCTAssertEqual(TextTransformer.apply(.singleLine, to: "line1\n  line2\n\nline3"), "line1 line2 line3")
        XCTAssertEqual(TextTransformer.apply(.uppercase, to: "abc"), "ABC")
        XCTAssertEqual(TextTransformer.apply(.lowercase, to: "ABC"), "abc")

        let minified = TextTransformer.apply(.minifyJSON, to: "{ \"b\": 2, \"a\": 1 }")
        XCTAssertEqual(minified, "{\"a\":1,\"b\":2}")
        XCTAssertNil(TextTransformer.apply(.prettyJSON, to: "not json"))

        let encoded = TextTransformer.apply(.base64Encode, to: "ClipStack")
        XCTAssertEqual(encoded, "Q2xpcFN0YWNr")
        XCTAssertEqual(TextTransformer.apply(.base64Decode, to: "Q2xpcFN0YWNr"), "ClipStack")
    }

    func testURLCodeAndColorDetection() {
        XCTAssertEqual(TextTransformer.detectURL(in: " https://github.com/wangLinWuYing/ClipStack ")?.host, "github.com")
        XCTAssertNil(TextTransformer.detectURL(in: "not a url"))

        XCTAssertEqual("#3366ff".detectedHexColor, "#3366FF")
        XCTAssertEqual("ff00aa".detectedHexColor, "#FF00AA")
        XCTAssertNil("hello".detectedHexColor)

        XCTAssertTrue(TextTransformer.looksLikeCode("func greet() -> String {\n    return \"hi\"\n}"))
        XCTAssertFalse(TextTransformer.looksLikeCode("今天天气不错"))

        let formats = TextTransformer.colorFormats(for: "#FF0000")
        XCTAssertEqual(formats.first(where: { $0.id == "hex" })?.value, "#FF0000")
        XCTAssertEqual(formats.first(where: { $0.id == "rgb" })?.value, "rgb(255, 0, 0)")
        XCTAssertEqual(formats.first(where: { $0.id == "hsl" })?.value, "hsl(0, 100%, 50%)")
        XCTAssertEqual(formats.count, 5)
    }

    // MARK: - Time Grouping & HotKeyShortcut

    func testHistoryTimeGrouping() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: now)!
        let twoWeeksAgo = calendar.date(byAdding: .day, value: -14, to: now)!

        XCTAssertEqual(HistoryTimeGroup.classify(now, relativeTo: now, calendar: calendar), .today)
        XCTAssertEqual(HistoryTimeGroup.classify(yesterday, relativeTo: now, calendar: calendar), .yesterday)
        XCTAssertEqual(HistoryTimeGroup.classify(threeDaysAgo, relativeTo: now, calendar: calendar), .thisWeek)
        XCTAssertEqual(HistoryTimeGroup.classify(twoWeeksAgo, relativeTo: now, calendar: calendar), .earlier)
    }

    func testHotKeyShortcutDisplayAndCodable() throws {
        let shortcut = HotKeyShortcut.default
        XCTAssertEqual(shortcut.displayString, "⇧ ⌘ V")

        let data = try JSONEncoder().encode(shortcut)
        let decoded = try JSONDecoder().decode(HotKeyShortcut.self, from: data)
        XCTAssertEqual(decoded, shortcut)
        XCTAssertEqual(HotKeyShortcut.defaultPasteStack.displayString, "⇧ ⌘ B")
    }

    // MARK: - v0.3.0: Dynamic Templates, Inline Edit, Rich Data, Pause & Batch

    func testDynamicSnippetTemplateExpansion() {
        let calendar = Calendar(identifier: .gregorian)
        let fixedDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 9, minute: 5, second: 3))!
        let template = "Date: {{date}} | Time: {{time}} | DT: {{datetime}} | ID: {{uuid}} | Clip: {{clipboard}}"
        XCTAssertTrue(TextTransformer.containsTemplatePlaceholders(template))

        let expanded = TextTransformer.expandTemplate(
            template,
            clipboard: "hello",
            now: fixedDate,
            uuidProvider: { "UUID-1234" }
        )
        XCTAssertEqual(expanded, "Date: 2026-12-25 | Time: 09:05:03 | DT: 2026-12-25 09:05 | ID: UUID-1234 | Clip: hello")
    }

    func testRichDataPersistenceInlineEditAndCleanup() {
        let id = UUID()
        let rtfFile = storage.saveRichData(Data("{\\rtf1 hi}".utf8), for: id, fileExtension: "rtf")
        XCTAssertNotNil(rtfFile)

        let entry = ClipboardEntry(id: id, kind: .text, text: "hi", rtfFileName: rtfFile)
        store.add(entry)
        XCTAssertTrue(store.entries.first?.hasRichFormat == true)

        // Editing text clears stale rich format file from disk.
        store.updateText(entry, newText: "https://example.com")
        XCTAssertEqual(store.entries.first?.kind, .link)
        XCTAssertEqual(store.entries.first?.hasRichFormat, false)
        XCTAssertNil(storage.loadRichData(fileName: rtfFile!))
    }

    func testPauseMonitoringAndBatchMergeDelete() {
        store.pauseMonitoring(minutes: 5)
        XCTAssertTrue(store.isPaused)
        XCTAssertNotNil(store.pauseUntil)

        store.resumeMonitoring()
        XCTAssertFalse(store.isPaused)
        XCTAssertNil(store.pauseUntil)

        let e1 = ClipboardEntry(kind: .text, text: "First")
        let e2 = ClipboardEntry(kind: .text, text: "Second")
        let e3 = ClipboardEntry(kind: .text, text: "Third")
        store.add(e1)
        store.add(e2)
        store.add(e3)

        XCTAssertEqual(store.mergeEntries([e1, e2], separator: ", "), "First, Second")
        store.delete(ids: Set([e1.id, e3.id]))
        XCTAssertEqual(store.entries.map(\.id), [e2.id])
    }

    // MARK: - v0.4.0: Timestamp, JWT, QR Code, Thumbnail Downsampling & Snippet Sync

    func testUnixTimestampAndJWTInspection() {
        let sec = SmartContentInspector.inspectTimestamp("1700000000", timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertNotNil(sec)
        XCTAssertFalse(sec!.isMilliseconds)
        XCTAssertEqual(sec!.iso8601UTC, "2023-11-14T22:13:20Z")

        let ms = SmartContentInspector.inspectTimestamp("1700000000000", timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertTrue(ms?.isMilliseconds == true)
        XCTAssertNil(SmartContentInspector.inspectTimestamp("12345"))

        // Sample JWT: {"alg":"HS256","typ":"JWT"}.{"sub":"clipstack","exp":1900000000}.sig
        let header = Data("{\"alg\":\"HS256\",\"typ\":\"JWT\"}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let payload = Data("{\"sub\":\"clipstack\",\"exp\":1900000000}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let jwt = "\(header).\(payload).signature"

        let inspected = SmartContentInspector.inspectJWT(jwt, now: Date(timeIntervalSince1970: 1700000000))
        XCTAssertNotNil(inspected)
        XCTAssertFalse(inspected!.isExpired)
        XCTAssertTrue(inspected!.payloadJSON.contains("clipstack"))
    }

    func testQRCodeGenerationAndVisionBarcodeDetectionRoundTrip() {
        let qrImage = SmartContentInspector.generateQRCode(from: "https://github.com/wangLinWuYing/ClipStack", size: 240)
        XCTAssertNotNil(qrImage)
        let tiff = qrImage!.tiffRepresentation!
        let png = NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!

        // Downsampled thumbnail works cleanly
        let thumb = ClipboardStorage.downsampleThumbnail(from: png, maxPixelSize: 64)
        XCTAssertNotNil(thumb)
        XCTAssertLessThanOrEqual(max(thumb!.size.width, thumb!.size.height), 64)

        // Vision detects the generated QR code payload offline
        let detected = ImageOCR.detectBarcodes(from: png)
        XCTAssertEqual(detected, ["https://github.com/wangLinWuYing/ClipStack"])
    }

    func testSnippetFolderSyncMerge() throws {
        let syncDir = tempDir.appendingPathComponent("sync", isDirectory: true)
        let localFav = ClipboardEntry(kind: .text, text: "local@clipstack.app", isFavorite: true, alias: "local")
        let remoteFav = ClipboardEntry(kind: .text, text: "remote@clipstack.app", isFavorite: true, alias: "remote")

        // Seed remote file
        _ = try SnippetSyncManager.syncFavorites(localEntries: [remoteFav], directory: syncDir)

        // Sync local with remote
        let merged = try SnippetSyncManager.syncFavorites(localEntries: [localFav], directory: syncDir)
        XCTAssertEqual(merged.syncedCount, 2)
        XCTAssertTrue(merged.merged.contains(where: { $0.text == "local@clipstack.app" && $0.alias == "local" }))
        XCTAssertTrue(merged.merged.contains(where: { $0.text == "remote@clipstack.app" && $0.alias == "remote" }))
    }

    // MARK: - v1.0.0: SQLite + FTS5, Retention, Export/Import & SemVer Update Checker

    func testSQLiteFTS5PersistenceAndSearch() {
        let e1 = ClipboardEntry(kind: .text, text: "SwiftUI SQLite FTS5 indexing benchmark", sourceApp: "Xcode")
        let e2 = ClipboardEntry(kind: .text, text: "Grocery shopping list apples oranges", sourceApp: "Notes")
        store.add(e1)
        store.add(e2)

        XCTAssertTrue(storage.database.isOpen)
        XCTAssertEqual(storage.database.count(), 2)

        let ftsMatches = storage.ftsSearchIDs(query: "sqlite bench")
        XCTAssertEqual(ftsMatches, Set([e1.id]))

        // Reload in a brand-new ClipboardStorage pointing to the same SQLite database.
        let reloadedStorage = ClipboardStorage(directory: tempDir)
        let loaded = reloadedStorage.loadEntries(migrateLegacyDefaults: false)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertTrue(loaded.contains(where: { $0.id == e1.id }))
    }

    func testRetentionPruningKeepsFavorites() {
        let now = Date()
        let oldDate = now.addingTimeInterval(-45 * 86_400)
        let recentDate = now.addingTimeInterval(-5 * 86_400)

        let oldRegular = ClipboardEntry(kind: .text, text: "expired", createdAt: oldDate, isFavorite: false)
        let oldFav = ClipboardEntry(kind: .text, text: "pinned-old", createdAt: oldDate, isFavorite: true)
        let recent = ClipboardEntry(kind: .text, text: "recent", createdAt: recentDate, isFavorite: false)

        store.retentionDays = 0
        store.add(oldRegular)
        store.add(oldFav)
        store.add(recent)

        store.retentionDays = 30
        let pruned = store.pruneExpiredEntries(relativeTo: now)
        XCTAssertEqual(pruned, 0) // already pruned via didSet
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertFalse(store.entries.contains(where: { $0.id == oldRegular.id }))
        XCTAssertTrue(store.entries.contains(where: { $0.id == oldFav.id }))
        XCTAssertTrue(store.entries.contains(where: { $0.id == recent.id }))
    }

    func testJSONExportImportAndSemVerComparison() throws {
        let fav = ClipboardEntry(kind: .text, text: "secret-snippet", isFavorite: true, alias: "sec")
        let normal = ClipboardEntry(kind: .text, text: "regular-entry", isFavorite: false)
        store.add(fav)
        store.add(normal)

        let exportedFavorites = try store.exportEntriesJSON(favoritesOnly: true)
        let freshDir = tempDir.appendingPathComponent("import-target", isDirectory: true)
        let freshStore = ClipboardStore(storage: ClipboardStorage(directory: freshDir), defaults: testDefaults, migrateLegacy: false)
        let importedCount = try freshStore.importEntriesJSON(exportedFavorites)
        XCTAssertEqual(importedCount, 1)
        XCTAssertEqual(freshStore.entries.first?.alias, "sec")

        // Re-importing same data adds 0 duplicates
        let secondImport = try freshStore.importEntriesJSON(exportedFavorites)
        XCTAssertEqual(secondImport, 0)

        XCTAssertTrue(UpdateChecker.isNewer(remote: "1.0.1", current: "1.0.0"))
        XCTAssertTrue(UpdateChecker.isNewer(remote: "v1.2.0", current: "1.1.9"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "1.0.0", current: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "0.9.9", current: "1.0.0"))
    }

    // MARK: - v1.1.0: Incremental SQLite Writes, QuickPanelPosition & L10n

    func testIncrementalSQLiteUpsertDeleteAndQuickPanelPositioning() {
        let e1 = ClipboardEntry(kind: .text, text: "alpha")
        let e2 = ClipboardEntry(kind: .text, text: "beta")
        store.add(e1)
        store.add(e2)
        XCTAssertEqual(storage.database.count(), 2)

        store.toggleFavorite(e1)
        let reloaded1 = ClipboardStorage(directory: tempDir).loadEntries(migrateLegacyDefaults: false)
        XCTAssertTrue(reloaded1.first(where: { $0.id == e1.id })?.isFavorite == true)

        store.delete(e2)
        XCTAssertEqual(storage.database.count(), 1)

        // Quick panel near-mouse frame stays clamped inside screen visibleFrame
        let screenFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize = NSSize(width: 660, height: 424)
        let edgeRect = ClipboardPanelController.quickPanelFrame(
            position: .nearMouse,
            mouseLocation: NSPoint(x: 1430, y: 20),
            visibleFrame: screenFrame,
            size: panelSize
        )
        XCTAssertGreaterThanOrEqual(edgeRect.minX, screenFrame.minX + 16)
        XCTAssertGreaterThanOrEqual(edgeRect.minY, screenFrame.minY + 16)
        XCTAssertLessThanOrEqual(edgeRect.maxX, screenFrame.maxX - 16)
        XCTAssertLessThanOrEqual(edgeRect.maxY, screenFrame.maxY - 16)

        // Bilingual toggle
        L10n.currentLanguage = .en
        XCTAssertEqual(ClipboardEntryKind.link.title, "Link")
        L10n.currentLanguage = .zhHans
        XCTAssertEqual(ClipboardEntryKind.link.title, "链接")
        L10n.currentLanguage = .system
    }

    // MARK: - v1.2.0: Secret Guard, URL Cleaner, Syntax Highlighting & Image Compression

    func testSecretGuardAndURLTrackingCleaner() {
        XCTAssertNotNil(ClipboardRules.detectSecret(in: "sk-proj-1234567890abcdefghijklmnop"))
        XCTAssertNotNil(ClipboardRules.detectSecret(in: "ghp_1234567890abcdefghijklmnop1234"))
        XCTAssertNotNil(ClipboardRules.detectSecret(in: "AKIAIOSFODNN7EXAMPLE"))
        XCTAssertNotNil(ClipboardRules.detectSecret(in: "-----BEGIN RSA PRIVATE KEY-----\nMIIE..."))
        XCTAssertNil(ClipboardRules.detectSecret(in: "Normal developer note about ClipStack"))

        // Secret Guard prevents storing detected keys via store.add(_:)
        store.enableSecretGuard = true
        store.add("ghp_1234567890abcdefghijklmnop1234")
        XCTAssertTrue(store.entries.isEmpty)

        // URL tracking parameter stripping keeps meaningful query params
        let dirtyURL = "https://example.com/post?id=42&utm_source=twitter&utm_medium=social&fbclid=abc123&lang=zh"
        let cleanURL = ClipboardRules.cleanTrackingParameters(from: dirtyURL)
        XCTAssertEqual(cleanURL, "https://example.com/post?id=42&lang=zh")

        let onlyTrackers = "https://example.com/page?spm=123&utm_campaign=launch"
        XCTAssertEqual(ClipboardRules.cleanTrackingParameters(from: onlyTrackers), "https://example.com/page")

        XCTAssertEqual(ClipboardRules.trimTrailingWhitespacePerLine("line1   \nline2\t\nline3"), "line1\nline2\nline3")
    }

    func testSyntaxHighlighterAndImageOptimization() {
        let highlighted = SyntaxHighlighter.highlightLine("let count = 42 // comment")
        XCTAssertEqual(String(highlighted.characters), "let count = 42 // comment")

        let bigImage = NSImage(size: NSSize(width: 400, height: 200))
        bigImage.lockFocus()
        NSColor.systemIndigo.setFill()
        NSRect(x: 0, y: 0, width: 400, height: 200).fill()
        bigImage.unlockFocus()
        let png = NSBitmapImageRep(data: bigImage.tiffRepresentation!)!.representation(using: .png, properties: [:])!

        let resized = ClipboardStorage.optimizeImageData(png, maxDimension: 160, compressLarge: true)
        XCTAssertLessThanOrEqual(max(resized.width, resized.height), 160)
        XCTAssertGreaterThan(resized.data.count, 0)
    }

    // MARK: - v1.3.0: Pinboard Groups & Sound Preference

    func testPinboardGroupFilteringAndOrdering() {
        let e1 = ClipboardEntry(kind: .text, text: "swift snippet 1", isFavorite: true, alias: "s1", snippetGroup: "Swift")
        let e2 = ClipboardEntry(kind: .text, text: "swift snippet 2", isFavorite: true, alias: "s2", snippetGroup: "Swift")
        let e3 = ClipboardEntry(kind: .text, text: "work report", isFavorite: true, alias: "w1", snippetGroup: "工作")
        store.add(e1)
        store.add(e2)
        store.add(e3)

        XCTAssertEqual(store.availableSnippetGroups(), ["Swift", "工作"])
        let swiftOnly = store.results(search: "", kind: nil, favoritesOnly: false, group: "Swift")
        XCTAssertEqual(swiftOnly.count, 2)
        let workOnly = store.results(search: "", kind: nil, favoritesOnly: false, group: "工作")
        XCTAssertEqual(workOnly.map(\.id), [e3.id])
    }

    // MARK: - v1.4.0: Text Diff Engine, Markdown Detection & Appearance

    func testTextDiffEngineAndMarkdownDetection() {
        let oldText = "line 1\nline 2\nline 3"
        let newText = "line 1\nline 2 modified\nline 3\nline 4"
        let diff = TextDiffEngine.diff(old: oldText, new: newText)

        XCTAssertEqual(diff.removedCount, 1)
        XCTAssertEqual(diff.addedCount, 2)
        XCTAssertTrue(diff.unifiedText.contains("- line 2"))
        XCTAssertTrue(diff.unifiedText.contains("+ line 2 modified"))
        XCTAssertTrue(diff.unifiedText.contains("+ line 4"))

        XCTAssertTrue(TextTransformer.looksLikeMarkdown("# Release Notes\n- **Diff** preview\n- [GitHub](https://github.com)"))
        XCTAssertFalse(TextTransformer.looksLikeMarkdown("plain short text"))

        XCTAssertEqual(ListDensity.compact.rowHeight(quick: false), 35)
        XCTAssertEqual(ListDensity.comfortable.rowHeight(quick: false), 43)
    }

    // MARK: - v1.5.0: URL Scheme, Custom Rules & AI Request Builder

    func testURLCommandRouterParsing() {
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://open")!), .openLibrary)
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://quick")!), .toggleQuick)
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://search?q=swift")!), .search("swift"))
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://paste-next")!), .pasteNextStack)
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://pause?minutes=10")!), .pause(minutes: 10))
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://pause")!), .pause(minutes: nil))
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://resume")!), .resume)
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://settings")!), .openSettings)
        XCTAssertNil(URLCommand.parse(URL(string: "https://example.com")!))
    }

    func testCustomSecretRegexCustomURLParamsAndAIRequestBuilder() throws {
        XCTAssertTrue(store.addCustomSecretPattern(#"CORP_TOK_[0-9]{8}"#))
        XCTAssertFalse(store.addCustomSecretPattern("[invalid-regex"))
        XCTAssertNotNil(ClipboardRules.detectSecret(in: "token=CORP_TOK_12345678", customPatterns: store.customSecretPatterns))

        store.addCustomTrackingParam("share_id")
        let cleaned = ClipboardRules.cleanTrackingParameters(
            from: "https://example.com/item?id=9&share_id=xyz&utm_source=app",
            extraKeys: store.customTrackingParams
        )
        XCTAssertEqual(cleaned, "https://example.com/item?id=9")

        // AI transforms disabled by default
        XCTAssertThrowsError(try AITransformService.buildRequest(action: .summarize, text: "hello", config: .defaultOllama))

        var cfg = AIConfig.defaultOllama
        cfg.enabled = true
        cfg.apiKey = "test-key"
        let req = try AITransformService.buildRequest(action: .translate, text: "hello", config: cfg)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        XCTAssertNotNil(req.httpBody)
    }

    // MARK: - v1.6.0: 10,000-Entry SQLite + FTS5 Scale & Latency Benchmark

    func testTenThousandEntriesSQLiteFTS5PerformanceAndCorrectness() {
        let totalCount = 10_000
        let baseDate = Date()
        var batch: [ClipboardEntry] = []
        batch.reserveCapacity(totalCount)

        for i in 0..<totalCount {
            let text = i == 7_777
                ? "ClipStack needle benchmark token xylophone_9981"
                : "Sample clipboard history record #\(i) generated for SQLite FTS5 stress testing"
            batch.append(ClipboardEntry(
                kind: .text,
                text: text,
                sourceApp: i % 2 == 0 ? "Xcode" : "Terminal",
                createdAt: baseDate.addingTimeInterval(Double(-i))
            ))
        }

        let insertStart = CFAbsoluteTimeGetCurrent()
        storage.database.replaceAll(batch)
        let insertSeconds = CFAbsoluteTimeGetCurrent() - insertStart
        XCTAssertEqual(storage.database.count(), totalCount)
        XCTAssertLessThan(insertSeconds, 10.0, "10k batch insert took \(insertSeconds)s")

        let searchStart = CFAbsoluteTimeGetCurrent()
        let hits = storage.ftsSearchIDs(query: "xylophone_9981 needle")
        let searchMs = (CFAbsoluteTimeGetCurrent() - searchStart) * 1000
        XCTAssertEqual(hits, Set([batch[7_777].id]))
        XCTAssertLessThan(searchMs, 100.0, "10k FTS5 search took \(searchMs)ms")

        let upsertStart = CFAbsoluteTimeGetCurrent()
        let extra = ClipboardEntry(kind: .text, text: "Incremental O(1) insert on 10k DB")
        storage.database.upsert(extra)
        let upsertMs = (CFAbsoluteTimeGetCurrent() - upsertStart) * 1000
        XCTAssertEqual(storage.database.count(), totalCount + 1)
        XCTAssertLessThan(upsertMs, 100.0, "Incremental upsert on 10k DB took \(upsertMs)ms")
    }

    // MARK: - v1.7.0: Vault AES-GCM Crypto, Search Syntax & Custom Shell Scripts

    func testVaultAESGCMEncryptionAndLockEntry() throws {
        let testKey = SymmetricKey(size: .bits256)
        let vault = VaultCrypto(key: testKey)
        let vaultStore = ClipboardStore(storage: storage, defaults: testDefaults, migrateLegacy: false, vault: vault)

        let entry = ClipboardEntry(kind: .text, text: "super-secret-recovery-code-9988", sourceApp: "Notes", alias: "recovery")
        vaultStore.add(entry)
        XCTAssertTrue(vaultStore.lockEntry(entry))

        let locked = vaultStore.entries.first!
        XCTAssertTrue(locked.isLocked)
        XCTAssertNil(locked.text)
        XCTAssertNotNil(locked.encryptedPayload)
        XCTAssertFalse(locked.searchableText.contains("9988"))
        XCTAssertTrue(locked.searchableText.contains("recovery"))

        let decrypted = vaultStore.decryptEntryInMemory(locked)
        XCTAssertEqual(decrypted, "super-secret-recovery-code-9988")
    }

    func testGeekSearchQueryParserAndStoreFiltering() {
        let e1 = ClipboardEntry(kind: .text, text: "docker compose up", sourceApp: "Terminal", isFavorite: true, snippetGroup: "Dev")
        let e2 = ClipboardEntry(kind: .image, sourceApp: "Screenshot", ocrText: "502 Bad Gateway", detectedBarcodes: ["https://status.example.com"])
        let e3 = ClipboardEntry(kind: .text, text: "temp otp", sourceApp: "Messages", burnAfterPaste: true)
        store.add(e1)
        store.add(e2)
        store.add(e3)

        XCTAssertEqual(store.results(search: "app:terminal docker", kind: nil, favoritesOnly: false).map(\.id), [e1.id])
        XCTAssertEqual(store.results(search: "type:image has:ocr has:qr", kind: nil, favoritesOnly: false).map(\.id), [e2.id])
        XCTAssertEqual(store.results(search: "group:dev is:fav", kind: nil, favoritesOnly: false).map(\.id), [e1.id])
        XCTAssertEqual(store.results(search: "is:burn", kind: nil, favoritesOnly: false).map(\.id), [e3.id])
    }

    func testCustomShellScriptRunner() throws {
        let output = try CustomScriptRunner.run(command: "sort -u", input: "banana\napple\nbanana")
        XCTAssertEqual(output, "apple\nbanana")
    }

    // MARK: - v1.8.0: Inline Snippet Expansion Matcher & Image Redaction/Crop

    func testSnippetExpansionMatcher() {
        let email = ClipboardEntry(kind: .text, text: "dev@clipstack.app", isFavorite: true, alias: "email")
        let emailWork = ClipboardEntry(kind: .text, text: "work@clipstack.app", isFavorite: true, alias: "email-work")
        let locked = ClipboardEntry(kind: .text, text: nil, isFavorite: true, alias: "secret", isLocked: true)
        let entries = [email, emailWork, locked]

        // Exact trigger at start of buffer
        let m1 = SnippetExpansionMatcher.match(buffer: ";email", prefix: ";", entries: entries)
        XCTAssertEqual(m1?.entry.id, email.id)
        XCTAssertEqual(m1?.triggerLength, 6)

        // Longest alias wins when overlapping prefix
        let m2 = SnippetExpansionMatcher.match(buffer: "contact ;email-work", prefix: ";", entries: entries)
        XCTAssertEqual(m2?.entry.id, emailWork.id)
        XCTAssertEqual(m2?.triggerLength, 11)

        // Mid-word boundary should NOT false-trigger
        XCTAssertNil(SnippetExpansionMatcher.match(buffer: "foo;email", prefix: ";", entries: entries))

        // Locked vault entries are never auto-expanded silently
        XCTAssertNil(SnippetExpansionMatcher.match(buffer: ";secret", prefix: ";", entries: entries))
    }

    func testImageEditorMosaicBlurAndCrop() {
        let img = NSImage(size: NSSize(width: 200, height: 100))
        img.lockFocus()
        NSColor.systemRed.setFill()
        NSRect(x: 0, y: 0, width: 100, height: 100).fill()
        NSColor.systemBlue.setFill()
        NSRect(x: 100, y: 0, width: 100, height: 100).fill()
        img.unlockFocus()

        let region = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        let mosaicked = ImageEditorEngine.applyMosaic(to: img, normalizedRect: region, blockScale: 12)
        XCTAssertNotNil(mosaicked)
        XCTAssertEqual(Int(mosaicked!.size.width), 200)
        XCTAssertEqual(Int(mosaicked!.size.height), 100)

        let blurred = ImageEditorEngine.applyGaussianBlur(to: img, normalizedRect: region, radius: 10)
        XCTAssertNotNil(blurred)
        XCTAssertEqual(Int(blurred!.size.width), 200)

        let cropped = ImageEditorEngine.crop(image: img, normalizedRect: CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6))
        XCTAssertNotNil(cropped)
        XCTAssertEqual(Int(cropped!.size.width), 100)
        XCTAssertEqual(Int(cropped!.size.height), 60)
    }

    // MARK: - v2.0.0: Storage Insights, Compression, Widget Snapshot & Action Palette

    func testStorageInsightsAndOrphanCleanupAndVacuum() throws {
        let e1 = ClipboardEntry(kind: .text, text: "swift build", sourceApp: "Xcode", isFavorite: true)
        let e2 = ClipboardEntry(kind: .text, text: "git status", sourceApp: "Xcode")
        let e3 = ClipboardEntry(kind: .link, text: "https://apple.com", sourceApp: "Safari")
        store.add(e1)
        store.add(e2)
        store.add(e3)

        // Write an orphan file into imagesDirectory
        try FileManager.default.createDirectory(at: store.storage.imagesDirectory, withIntermediateDirectories: true)
        let orphanURL = store.storage.imagesDirectory.appendingPathComponent("orphan-test.png")
        try Data(repeating: 0xAB, count: 4096).write(to: orphanURL)

        let report = store.computeStorageInsights()
        XCTAssertEqual(report.entryCount, 3)
        XCTAssertEqual(report.favoriteCount, 1)
        XCTAssertEqual(report.topApps.first?.app, "Xcode")
        XCTAssertEqual(report.topApps.first?.count, 2)
        XCTAssertEqual(report.orphanFileCount, 1)
        XCTAssertEqual(report.orphanBytes, 4096)

        let cleaned = store.cleanOrphanFilesAndVacuum()
        XCTAssertEqual(cleaned.removedFiles, 1)
        XCTAssertGreaterThanOrEqual(cleaned.reclaimedBytes, 4096)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanURL.path))
        XCTAssertEqual(store.computeStorageInsights().orphanFileCount, 0)
    }

    func testCompressLargeStoredImages() throws {
        // Generate a noisy 400x400 PNG so downscale/compression achieves real disk savings
        let width = 400
        let height = 400
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let raw = rep.bitmapData else {
            XCTFail("Failed to allocate bitmap")
            return
        }
        var seed: UInt64 = 0x1234_5678_9ABC_DEF0
        for y in 0..<height {
            for x in 0..<width {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let offset = y * rep.bytesPerRow + x * 4
                raw[offset] = UInt8((seed >> 16) & 0xFF)
                raw[offset + 1] = UInt8((seed >> 24) & 0xFF)
                raw[offset + 2] = UInt8((seed >> 32) & 0xFF)
                raw[offset + 3] = 255
            }
        }
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Failed to encode PNG")
            return
        }

        let entryID = UUID()
        let fileName = store.storage.saveImageData(pngData, for: entryID, fileExtension: "png")
        XCTAssertNotNil(fileName)
        let entry = ClipboardEntry(
            id: entryID,
            kind: .image,
            imageFileName: fileName,
            imageWidth: width,
            imageHeight: height,
            imageByteCount: pngData.count,
            imageHash: ClipboardStorage.sha256Hex(for: pngData),
            sourceApp: "Screenshot"
        )
        store.add(entry)

        let beforeReport = store.computeStorageInsights()
        XCTAssertEqual(beforeReport.largestImages.count, 1)

        let result = store.compressLargeStoredImages(minBytes: 1024, maxDimension: 200)
        XCTAssertEqual(result.compressedCount, 1)
        XCTAssertGreaterThan(result.savedBytes, 0)
        XCTAssertLessThan(store.entries.first?.imageByteCount ?? pngData.count, pngData.count)
    }

    func testWidgetSnapshotAndURLCommandsV2() throws {
        let id = UUID()
        let item = WidgetClipItem(
            id: id,
            kindRaw: "text",
            preview: "Hello Widget 2.0",
            sourceApp: "Notes",
            alias: "hi",
            colorHex: nil,
            isFavorite: true,
            createdAt: Date(timeIntervalSince1970: 1_750_000_000)
        )
        let snapshot = WidgetSnapshot(updatedAt: Date(timeIntervalSince1970: 1_750_000_100), totalCount: 42, items: [item])
        let tmpURL = tempDir.appendingPathComponent("widget-snapshot-test.json")
        snapshot.save(to: tmpURL)

        let loaded = WidgetSnapshot.load(from: tmpURL)
        XCTAssertEqual(loaded, snapshot)
        XCTAssertEqual(URLCommand.parse(item.copyURL), .copyEntry(id))
        XCTAssertEqual(URLCommand.parse(URL(string: "clipstack://insights")!), .openInsights)
    }

    func testActionPaletteMatching() {
        let pinAction = PaletteActionItem(
            id: "pin",
            title: "贴在屏幕上（置顶浮窗）",
            subtitle: "保持置顶，支持透明度调节",
            icon: "pin.fill",
            keywords: "pin float sticky snipaste"
        ) {}
        XCTAssertTrue(pinAction.matches(""))
        XCTAssertTrue(pinAction.matches("pin"))
        XCTAssertTrue(pinAction.matches("snipaste 浮窗"))
        XCTAssertFalse(pinAction.matches("pin qr"))
    }

    @MainActor
    func testLocalSuiteBridgeAndSaveSnippet() {
        let cmd = URLCommand.parse(URL(string: "clipstack://save-snippet?text=%E6%B5%8B%E8%AF%95%E7%9F%AD%E8%AF%AD&alias=t1&group=%E5%A2%A8%E5%86%99")!)
        XCTAssertEqual(cmd, .saveSnippet(text: "测试短语", alias: "t1", group: "墨写"))

        let normalEntry = ClipboardEntry(kind: .text, text: "明天下午3点 评审方案 !高", sourceApp: "WeChat")
        XCTAssertNotNil(LocalSuiteBridge.sendableText(for: normalEntry))
        XCTAssertEqual(
            LocalSuiteBridge.calendarTodoAddURL(text: "明天下午3点 评审方案")?.scheme,
            "calendartodo"
        )
        let mwURL = LocalSuiteBridge.markWriteAppendURL(text: "灵感片段", source: "WeChat")
        XCTAssertEqual(mwURL?.scheme, "markwrite")
        XCTAssertEqual(mwURL?.host, "append")

        // 截图 + OCR URL 构造与临时落盘
        let mwImgURL = LocalSuiteBridge.markWriteAppendURL(text: "OCR正文", imagePath: "/tmp/a.png", source: "Safari")
        XCTAssertEqual(mwImgURL?.scheme, "markwrite")
        XCTAssertTrue(mwImgURL?.absoluteString.contains("image=") == true)
        XCTAssertTrue(mwImgURL?.absoluteString.contains("text=") == true)

        // 隐私红线：加密保险箱与阅后即焚条目禁止外发
        let lockedEntry = ClipboardEntry(kind: .text, text: "secret", isLocked: true)
        XCTAssertNil(LocalSuiteBridge.sendableText(for: lockedEntry))
        let burnEntry = ClipboardEntry(kind: .text, text: "once", burnAfterPaste: true)
        XCTAssertNil(LocalSuiteBridge.sendableText(for: burnEntry))

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("clipstack-suite-\(UUID().uuidString)")
        let storage = ClipboardStorage(directory: tempDir)
        defer {
            storage.close()
            try? FileManager.default.removeItem(at: tempDir)
        }
        let imgEntry = ClipboardEntry(kind: .image, imageData: Data([0x89, 0x50, 0x4E, 0x47]), sourceApp: "Preview")
        let staged = LocalSuiteBridge.stageImageForMarkWrite(entry: imgEntry, storage: storage)
        XCTAssertNotNil(staged)
        if let staged { try? FileManager.default.removeItem(at: staged) }
        let burnImg = ClipboardEntry(kind: .image, imageData: Data([0x89, 0x50]), burnAfterPaste: true)
        XCTAssertNil(LocalSuiteBridge.stageImageForMarkWrite(entry: burnImg, storage: storage))

        // 保存外部短语
        let defaults = UserDefaults(suiteName: "clipstack.suite.test.\(UUID().uuidString)")!
        let store = ClipboardStore(storage: storage, defaults: defaults, migrateLegacy: false)
        let saved = store.saveExternalSnippet(text: "潮汐邮局金句", alias: "tide", group: "潮汐邮局")
        XCTAssertNotNil(saved)
        XCTAssertEqual(store.entries.first?.isFavorite, true)
        XCTAssertEqual(store.entries.first?.snippetGroup, "潮汐邮局")
        XCTAssertEqual(store.entries.first?.alias, "tide")

        // 跨应用浅色/深色外观同步
        store.syncSuiteAppearance = true
        store.applyRemoteThemeMode("dark")
        XCTAssertEqual(store.themeMode, .dark)
        store.applyRemoteThemeMode("light")
        XCTAssertEqual(store.themeMode, .light)
        store.applyRemoteThemeMode("system")
        XCTAssertEqual(store.themeMode, .system)
        store.syncSuiteAppearance = false
        store.applyRemoteThemeMode("dark")
        XCTAssertEqual(store.themeMode, .system)
    }

    @MainActor
    func testRenderPortalScreenshotsIfRequested() throws {
        guard let outDir = ProcessInfo.processInfo.environment["CLIPSTACK_SCREENSHOT_DIR"],
              !outDir.isEmpty else {
            throw XCTSkip("设置 CLIPSTACK_SCREENSHOT_DIR 可渲染官网用脱敏双色截图")
        }

        let dirURL = URL(fileURLWithPath: outDir)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let mockDir = FileManager.default.temporaryDirectory.appendingPathComponent("clipstack-shot-\(UUID().uuidString)")
        let storage = ClipboardStorage(directory: mockDir)
        defer {
            storage.close()
            try? FileManager.default.removeItem(at: mockDir)
        }
        let suiteName = "clipstack.shot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ClipboardStore(storage: storage, defaults: defaults, migrateLegacy: false)
        store.accentPalette = .classic

        let samples: [ClipboardEntry] = [
            ClipboardEntry(
                kind: .text,
                text: "DistributedNotificationCenter.default().postNotificationName(\n    EventName.appearanceChanged,\n    object: nil,\n    userInfo: [\"mode\": mode, \"source\": \"ClipStack\"],\n    deliverImmediately: true\n)",
                sourceApp: "Xcode",
                isFavorite: true,
                alias: "suite-theme",
                snippetGroup: "SuSuite"
            ),
            ClipboardEntry(
                kind: .link,
                text: "https://wanglinwuying.github.io/SuSuite/",
                sourceApp: "Safari",
                isFavorite: true,
                alias: "portal",
                snippetGroup: "SuSuite"
            ),
            ClipboardEntry(
                kind: .color,
                text: "#1D6FE2",
                colorHex: "#1D6FE2",
                sourceApp: "Figma",
                alias: "ultramarine",
                snippetGroup: "色板"
            ),
            ClipboardEntry(
                kind: .text,
                text: "傍晚六点半，潮水退过邮局石阶，信封上的朱砂邮戳在湿冷的海风里依然清晰。",
                sourceApp: "MarkWrite",
                isFavorite: true,
                alias: "tide-opening",
                snippetGroup: "潮汐邮局"
            ),
            ClipboardEntry(
                kind: .text,
                text: "brew tap wangLinWuYing/tap && brew install --cask clipstack calendartodo markwrite activitylogger",
                sourceApp: "Terminal",
                snippetGroup: "命令"
            ),
            ClipboardEntry(
                kind: .color,
                text: "#1E8C76",
                colorHex: "#1E8C76",
                sourceApp: "Figma",
                alias: "pine-jade",
                snippetGroup: "色板"
            ),
        ]
        for entry in samples.reversed() {
            store.add(entry)
        }

        let size = NSSize(width: 1080, height: 675)
        for (isDark, fileName) in [(false, "clipstack.png"), (true, "clipstack-dark.png")] {
            let panel = ClipboardPanelView(
                store: store,
                quick: false,
                close: {},
                openLibrary: {},
                openQuick: {},
                openSettings: {},
                paste: { _, _ in },
                pasteRaw: { _ in },
                pasteNextStack: {}
            )
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, isDark ? .dark : .light)

            let hosting = NSHostingView(rootView: panel)
            let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            hosting.appearance = appearance
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            window.appearance = appearance
            hosting.frame = NSRect(origin: .zero, size: size)
            window.contentView = hosting
            window.layoutIfNeeded()
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))

            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds),
                  let png = {
                      hosting.cacheDisplay(in: hosting.bounds, to: rep)
                      return rep.representation(using: .png, properties: [:])
                  }() else {
                XCTFail("Failed to render ClipStack screenshot \(fileName)")
                return
            }
            try png.write(to: dirURL.appendingPathComponent(fileName), options: .atomic)
        }
    }

    @MainActor
    func testTemplateDoesNotReExpandClipboardPlaceholdersAndFTSFallsBackOnSubstring() {
        let expanded = TextTransformer.expandTemplate(
            "id={{uuid}} clip={{clipboard}}",
            clipboard: "literal {{uuid}} token",
            uuidProvider: { "FIXED-UUID" }
        )
        XCTAssertEqual(expanded, "id=FIXED-UUID clip=literal {{uuid}} token")

        // When history exceeds 400 items, mid-word substring queries (which FTS prefix tokens miss)
        // must still match via in-memory fallback.
        store.maxEntries = 500
        for i in 0..<405 {
            store.add(ClipboardEntry(kind: .text, text: "filler item number \(i)"))
        }
        store.add(ClipboardEntry(kind: .text, text: "supercalifragilistic_midtoken_xyz"))
        let hits = store.results(search: "midtoken", kind: nil, favoritesOnly: false)
        XCTAssertEqual(hits.count, 1)
        XCTAssertTrue(hits[0].text?.contains("midtoken") == true)
    }

    @MainActor
    func testPerformanceBenchmarks() throws {
        guard ProcessInfo.processInfo.environment["PERF_BENCH"] == "1" else {
            throw XCTSkip("设置 PERF_BENCH=1 运行性能基准测试")
        }
        let benchDir = FileManager.default.temporaryDirectory.appendingPathComponent("clipstack-bench-\(UUID().uuidString)")
        let benchStorage = ClipboardStorage(directory: benchDir)
        let suiteName = "clipstack.bench.\(UUID().uuidString)"
        let benchDefaults = UserDefaults(suiteName: suiteName)!
        defer {
            benchStorage.close()
            benchDefaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: benchDir)
        }
        let benchStore = ClipboardStore(storage: benchStorage, defaults: benchDefaults, migrateLegacy: false)
        benchStore.maxEntries = 1200

        // Populate 600 entries (1 KB each)
        let filler = String(repeating: "Swift macOS native clipboard manager performance benchmark text. ", count: 16)
        let tInsert0 = CFAbsoluteTimeGetCurrent()
        for i in 0..<200 {
            benchStore.add(ClipboardEntry(
                kind: .text,
                text: "item-\(i) \(filler) uniqueToken\(i)",
                sourceApp: i % 2 == 0 ? "Xcode" : "Safari",
                alias: i % 20 == 0 ? "al\(i)" : nil
            ))
        }
        let dbUpsert200Ms = (CFAbsoluteTimeGetCurrent() - tInsert0) * 1000

        // Search 50 times (simulating typing + arrow navigation in SwiftUI body)
        let tSearch0 = CFAbsoluteTimeGetCurrent()
        var totalHits = 0
        for _ in 0..<50 {
            totalHits += benchStore.results(search: "uniqueToken12", kind: nil, favoritesOnly: false).count
        }
        let search50Ms = (CFAbsoluteTimeGetCurrent() - tSearch0) * 1000
        XCTAssertGreaterThan(totalHits, 0)

        // groupedByTime 50 times
        let snapshotEntries = benchStore.results(search: "", kind: nil, favoritesOnly: false)
        let tGroup0 = CFAbsoluteTimeGetCurrent()
        var groupCount = 0
        for _ in 0..<50 {
            groupCount += ClipboardStore.groupedByTime(snapshotEntries).count
        }
        let group50Ms = (CFAbsoluteTimeGetCurrent() - tGroup0) * 1000
        XCTAssertGreaterThan(groupCount, 0)

        // Secret detection 500 times
        let tSecret0 = CFAbsoluteTimeGetCurrent()
        var secretHits = 0
        for _ in 0..<500 {
            if ClipboardRules.detectSecret(in: filler, customPatterns: ["CORP_TOKEN_[A-Z0-9]{12}"]) != nil {
                secretHits += 1
            }
        }
        let secret500Ms = (CFAbsoluteTimeGetCurrent() - tSecret0) * 1000
        XCTAssertEqual(secretHits, 0)

        // Large JSON looksLikeCode + availableActions 50 times
        let bigJSON = "{" + (0..<200).map { "\"key_\($0)\": \"value_\($0)\"" }.joined(separator: ",") + "}"
        let tJSON0 = CFAbsoluteTimeGetCurrent()
        var jsonCount = 0
        for _ in 0..<50 {
            if TextTransformer.looksLikeCode(bigJSON) { jsonCount += 1 }
            jsonCount += TextTransformer.availableActions(for: bigJSON).count
        }
        let json50Ms = (CFAbsoluteTimeGetCurrent() - tJSON0) * 1000
        XCTAssertGreaterThan(jsonCount, 0)

        print(String(format: "PERF_CS | upsert200=%.2fms | search50=%.2fms | group50=%.2fms | secret500=%.2fms | json50=%.2fms",
                     dbUpsert200Ms, search50Ms, group50Ms, secret500Ms, json50Ms))
    }

    func testBeautifyPresetsProducePaddedImages() {
        let base = NSImage(size: NSSize(width: 240, height: 140))
        base.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 240, height: 140).fill()
        base.unlockFocus()

        for preset in BeautifyPreset.allCases {
            let output = ImageEditorEngine.beautify(image: base, preset: preset)
            XCTAssertNotNil(output, "Beautify preset \(preset.rawValue) should produce an image")
            if let output {
                XCTAssertGreaterThan(output.size.width, base.size.width)
                XCTAssertGreaterThan(output.size.height, base.size.height)
            }
        }

        let annotated = ImageEditorEngine.applyHighlightBox(to: base, normalizedRect: CGRect(x: 0.15, y: 0.2, width: 0.5, height: 0.4))
        XCTAssertNotNil(annotated)
        XCTAssertEqual(annotated?.size, base.size)

        let badged = ImageEditorEngine.applyStepBadge(to: base, normalizedPoint: CGPoint(x: 0.4, y: 0.5), stepNumber: 1)
        XCTAssertNotNil(badged)
        XCTAssertEqual(badged?.size, base.size)

        let arrowed = ImageEditorEngine.applyArrow(
            to: base,
            normalizedStart: CGPoint(x: 0.2, y: 0.3),
            normalizedEnd: CGPoint(x: 0.8, y: 0.7)
        )
        XCTAssertNotNil(arrowed)
        XCTAssertEqual(arrowed?.size, base.size)

        let callout = ImageEditorEngine.applyTextCallout(
            to: base,
            normalizedPoint: CGPoint(x: 0.5, y: 0.5),
            text: "重点核对"
        )
        XCTAssertNotNil(callout)
        XCTAssertEqual(callout?.size, base.size)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let sampleDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 9, minute: 30))!
        let expanded = ClipboardStore.resolveSnippetVariables(
            "日期：{今天}（{星期}）{时间} · 引用：{剪贴板}",
            now: sampleDate,
            clipboardText: "方案定稿",
            calendar: cal
        )
        XCTAssertTrue(expanded.contains("2026-12-31"))
        XCTAssertTrue(expanded.contains("09:30"))
        XCTAssertTrue(expanded.contains("方案定稿"))
    }

    @MainActor
    func testExpertModeDefaultsToOffForMainstreamUsers() {
        let suite = "com.clipstack.test.expert.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("cs-expert-\(UUID().uuidString)")
        let store = ClipboardStore(storage: ClipboardStorage(directory: tempDir), defaults: defaults, migrateLegacy: false)
        XCTAssertFalse(store.expertMode)
        store.expertMode = true
        XCTAssertTrue(defaults.bool(forKey: "clipstack.expertMode.v1"))
        XCTAssertEqual(store.seedStarterInfoCards(), 4)
        XCTAssertEqual(store.seedStarterInfoCards(), 0, "Seeding starter info cards should be idempotent")
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testWave9PrivacyDetectionAspectCanvasStitchingAndMarkWriteCard() {
        // 1. 敏感文字规则校验
        XCTAssertTrue(ImageOCR.containsSensitiveData("联系电话：13812345678"))
        XCTAssertTrue(ImageOCR.containsSensitiveData("收件邮箱：hello.world@example.com"))
        XCTAssertTrue(ImageOCR.containsSensitiveData("实付金额 ¥1,299.50"))
        XCTAssertTrue(ImageOCR.containsSensitiveData("API Key: sk-proj1234567890abcdef"))
        XCTAssertFalse(ImageOCR.containsSensitiveData("今天天气不错，适合写一篇文章"))

        // 2. 3:4 小红书与 2.35:1 公众号头图画布比例 + 落款水印
        let base = NSImage(size: NSSize(width: 240, height: 180))
        base.lockFocus()
        NSColor.systemTeal.setFill()
        NSRect(x: 0, y: 0, width: 240, height: 180).fill()
        base.unlockFocus()

        if let xhs = ImageEditorEngine.beautify(image: base, preset: .porcelain, aspect: .xiaohongshu3x4, watermarkText: "素序周报") {
            let ratio = xhs.size.width / xhs.size.height
            XCTAssertEqual(ratio, 0.75, accuracy: 0.03)
        } else {
            XCTFail("Expected 3:4 canvas image")
        }

        if let banner = ImageEditorEngine.beautify(image: base, preset: .indigoMist, aspect: .wechatBanner235, watermarkText: "墨写专栏") {
            let ratio = banner.size.width / banner.size.height
            XCTAssertEqual(ratio, 2.35, accuracy: 0.04)
        } else {
            XCTFail("Expected 2.35:1 banner image")
        }

        // 3. 多图纵向拼长图 & 横向并排对比
        let vertical = ImageEditorEngine.stitchVertical(images: [base, base])
        XCTAssertNotNil(vertical)
        XCTAssertGreaterThan(vertical?.size.height ?? 0, base.size.height * 2)

        let horizontal = ImageEditorEngine.stitchHorizontal(images: [base, base])
        XCTAssertNotNil(horizontal)
        XCTAssertGreaterThan(horizontal?.size.width ?? 0, base.size.width * 2)

        // 4. markwrite://card URL 构造
        let cardURL = LocalSuiteBridge.markWriteCardURL(kind: "灵感", title: "潮汐邮局", body: "旧码头石阶上的湿气")
        XCTAssertEqual(cardURL?.scheme, "markwrite")
        XCTAssertEqual(cardURL?.host, "card")
        XCTAssertTrue(cardURL?.absoluteString.contains("kind=") == true)

        // Wave 11: 中文日常三键洗稿（去 PDF 硬断行 / 文本隐私脱敏 / 中英间距规范）
        let pdfExcerpt = "这是从PDF复制的\n第一段文字内容。\n\n- 保留清单项1\n- 保留清单项2"
        let unwrapped = TextTransformer.unwrapParagraphs(pdfExcerpt)
        XCTAssertTrue(unwrapped.contains("这是从PDF复制的第一段文字内容。"))
        XCTAssertTrue(unwrapped.contains("- 保留清单项1"))

        let pii = "联系人 13812345678，邮箱 alice@example.com，证件 110101199001011234"
        let masked = TextTransformer.redactPII(pii)
        XCTAssertTrue(masked.contains("138****5678"))
        XCTAssertTrue(masked.contains("a***@example.com"))
        XCTAssertTrue(masked.contains("1101**********1234"))

        let spaced = TextTransformer.normalizeSpacing("在Mac上写2026年方案")
        XCTAssertEqual(spaced, "在 Mac 上写 2026 年方案")
    }

    @MainActor
    func testSuiteProjectActivatedMatchingSnippetGroup() {
        XCTAssertEqual(
            LocalSuiteBridge.projectName(fromActivatedUserInfo: ["projectName": "  潮汐邮局  "]),
            "潮汐邮局"
        )
        XCTAssertNil(LocalSuiteBridge.projectName(fromActivatedUserInfo: ["projectName": "   "]))

        let suite = "com.clipstack.test.project.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("cs-proj-\(UUID().uuidString)")
        let store = ClipboardStore(storage: ClipboardStorage(directory: tempDir), defaults: defaults, migrateLegacy: false)
        _ = store.saveExternalSnippet(text: "潮汐邮局角色设定", alias: "设定", group: "潮汐邮局")
        XCTAssertEqual(store.matchingSnippetGroup(for: "潮汐邮局"), "潮汐邮局")
        XCTAssertEqual(store.matchingSnippetGroup(for: "潮汐"), "潮汐邮局")
        XCTAssertNil(store.matchingSnippetGroup(for: "完全无关项目"))
        try? FileManager.default.removeItem(at: tempDir)

        // Wave 14: Workbench deep-link & 0o600 widget snapshot
        XCTAssertEqual(LocalSuiteBridge.workbenchURL(projectName: "潮汐邮局")?.scheme, "suworkbench")
        XCTAssertEqual(LocalSuiteBridge.workbenchURL(projectName: nil)?.absoluteString, "suworkbench://home")

        let snapDir = FileManager.default.temporaryDirectory.appendingPathComponent("cs-perm-\(UUID().uuidString)")
        let snapFile = snapDir.appendingPathComponent("widget-snapshot.json")
        defer { try? FileManager.default.removeItem(at: snapDir) }
        WidgetSnapshot(updatedAt: Date(), totalCount: 0, items: []).save(to: snapFile)
        let attrs = try? FileManager.default.attributesOfItem(atPath: snapFile.path)
        let mode = (attrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0
        XCTAssertEqual(mode & 0o777, 0o600)
    }
}
