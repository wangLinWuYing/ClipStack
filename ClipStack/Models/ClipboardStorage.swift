import AppKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Manages on-disk persistence for ClipStack in Application Support,
/// storing metadata in JSON and images as separate PNG files with an in-memory cache.
final class ClipboardStorage {
    static let shared = ClipboardStorage()

    let baseDirectory: URL
    let imagesDirectory: URL
    let richDataDirectory: URL
    let historyFileURL: URL
    let databaseURL: URL
    let database: ClipboardDatabase
    private let legacyDefaultsKey = "clipstack.history.v1"
    private let imageCache = NSCache<NSString, NSImage>()
    private let thumbnailCache = NSCache<NSString, NSImage>()
    private let fileIconCache = NSCache<NSString, NSImage>()
    private let fileManager = FileManager.default

    init(directory: URL? = nil) {
        if let directory {
            self.baseDirectory = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.baseDirectory = appSupport.appendingPathComponent("ClipStack", isDirectory: true)
        }
        self.imagesDirectory = baseDirectory.appendingPathComponent("images", isDirectory: true)
        self.richDataDirectory = baseDirectory.appendingPathComponent("rich", isDirectory: true)
        self.historyFileURL = baseDirectory.appendingPathComponent("history.json")
        self.databaseURL = baseDirectory.appendingPathComponent("clipstack.sqlite")
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        self.database = ClipboardDatabase(url: databaseURL)
        imageCache.countLimit = 40
        imageCache.totalCostLimit = 64 * 1024 * 1024
        thumbnailCache.countLimit = 240
        thumbnailCache.totalCostLimit = 16 * 1024 * 1024
        fileIconCache.countLimit = 256
        ensureDirectories()
    }

    func fileIcon(forPath path: String) -> NSImage {
        let key = path as NSString
        if let cached = fileIconCache.object(forKey: key) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        fileIconCache.setObject(icon, forKey: key)
        return icon
    }

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: richDataDirectory, withIntermediateDirectories: true)
    }

    func close() {
        database.close()
    }

    func loadEntries(migrateLegacyDefaults: Bool = true) -> [ClipboardEntry] {
        ensureDirectories()
        if database.isOpen, database.count() > 0 {
            return migrateInlineImagesIfNeeded(database.loadAllEntries())
        }

        if fileManager.fileExists(atPath: historyFileURL.path),
           let data = try? Data(contentsOf: historyFileURL),
           let entries = try? JSONDecoder().decode([ClipboardEntry].self, from: data) {
            let migrated = migrateInlineImagesIfNeeded(entries)
            if database.isOpen, !migrated.isEmpty {
                database.replaceAll(migrated)
                // Rename migrated history.json so clearing the SQLite DB later never resurrects deleted items.
                let migratedURL = baseDirectory.appendingPathComponent("history.json.migrated")
                try? fileManager.removeItem(at: migratedURL)
                try? fileManager.moveItem(at: historyFileURL, to: migratedURL)
            }
            return migrated
        }

        guard migrateLegacyDefaults,
              let legacyData = UserDefaults.standard.data(forKey: legacyDefaultsKey),
              let legacyEntries = try? JSONDecoder().decode([ClipboardEntry].self, from: legacyData) else {
            return []
        }

        let migrated = migrateInlineImagesIfNeeded(legacyEntries)
        saveEntries(migrated)
        UserDefaults.standard.removeObject(forKey: legacyDefaultsKey)
        return migrated
    }

    func saveEntries(_ entries: [ClipboardEntry]) {
        ensureDirectories()
        if database.isOpen {
            database.replaceAll(entries)
        } else {
            guard let data = try? JSONEncoder().encode(entries) else { return }
            try? data.write(to: historyFileURL, options: [.atomic])
        }
    }

    func upsertEntry(_ entry: ClipboardEntry, searchableText: String? = nil, fallbackAll: () -> [ClipboardEntry]) {
        ensureDirectories()
        if database.isOpen {
            database.upsert(entry, searchableText: searchableText)
        } else {
            saveEntries(fallbackAll())
        }
    }

    func commit(upsert entry: ClipboardEntry?, searchableText: String? = nil, deleteIDs: [UUID], fallbackAll: () -> [ClipboardEntry]) {
        ensureDirectories()
        if database.isOpen {
            database.commit(upsert: entry, searchableText: searchableText, deleteIDs: deleteIDs)
        } else {
            saveEntries(fallbackAll())
        }
    }

    func deleteEntryRows(ids: [UUID], fallbackAll: () -> [ClipboardEntry]) {
        guard !ids.isEmpty else { return }
        if database.isOpen {
            database.delete(ids: ids)
        } else {
            saveEntries(fallbackAll())
        }
    }

    func ftsSearchIDs(query: String) -> Set<UUID>? {
        guard database.isOpen else { return nil }
        return database.ftsSearchIDs(query: query)
    }

    func saveImageData(_ data: Data, for id: UUID, fileExtension ext: String = "png") -> String? {
        ensureDirectories()
        let fileName = "\(id.uuidString).\(ext)"
        let url = imagesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: [.atomic])
            if let image = NSImage(data: data) {
                imageCache.setObject(image, forKey: fileName as NSString, cost: Self.pixelCost(image))
            }
            return fileName
        } catch {
            return nil
        }
    }

    private static func pixelCost(_ image: NSImage) -> Int {
        max(1, Int(image.size.width * image.size.height) * 4)
    }

    private static func encodeCGImage(_ cgImage: CGImage, as type: UTType, quality: Double? = nil) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        var props: [CFString: Any] = [:]
        if let quality {
            props[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(dest, cgImage, props.isEmpty ? nil : props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Downscales oversized screenshots and optionally compresses large PNGs to high-quality JPEG via ImageIO without TIFF intermediates.
    static func optimizeImageData(
        _ pngData: Data,
        maxDimension: Int,
        compressLarge: Bool,
        jpegThresholdBytes: Int = 1_500_000
    ) -> (data: Data, fileExtension: String, width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil) else {
            let fallback = NSImage(data: pngData)
            return (pngData, "png", Int(fallback?.size.width ?? 0), Int(fallback?.size.height ?? 0))
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        var width = props?[kCGImagePropertyPixelWidth] as? Int ?? 0
        var height = props?[kCGImagePropertyPixelHeight] as? Int ?? 0

        if maxDimension > 0, max(width, height) > maxDimension {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension
            ]
            if let cgResized = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                width = cgResized.width
                height = cgResized.height
                if compressLarge,
                   let jpg = encodeCGImage(cgResized, as: .jpeg, quality: 0.85),
                   jpg.count < pngData.count {
                    return (jpg, "jpg", width, height)
                }
                if let resizedPNG = encodeCGImage(cgResized, as: .png) {
                    return (resizedPNG, "png", width, height)
                }
            }
        }

        if compressLarge, pngData.count >= jpegThresholdBytes,
           let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil),
           let jpg = encodeCGImage(cgImage, as: .jpeg, quality: 0.85),
           jpg.count < pngData.count {
            return (jpg, "jpg", cgImage.width, cgImage.height)
        }

        return (pngData, "png", width, height)
    }

    func imageURL(for fileName: String) -> URL {
        imagesDirectory.appendingPathComponent(fileName)
    }

    func loadImage(fileName: String) -> NSImage? {
        if let cached = imageCache.object(forKey: fileName as NSString) {
            return cached
        }
        let url = imageURL(for: fileName)
        guard let data = try? Data(contentsOf: url), let image = NSImage(data: data) else {
            return nil
        }
        imageCache.setObject(image, forKey: fileName as NSString, cost: Self.pixelCost(image))
        return image
    }

    func loadImageData(fileName: String) -> Data? {
        try? Data(contentsOf: imageURL(for: fileName))
    }

    func loadThumbnail(fileName: String, maxPixelSize: Int = 96) -> NSImage? {
        let cacheKey = "\(fileName)#\(maxPixelSize)" as NSString
        if let cached = thumbnailCache.object(forKey: cacheKey) {
            return cached
        }
        let url = imageURL(for: fileName)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumb = Self.downsample(source: source, maxPixelSize: maxPixelSize) else {
            return loadImage(fileName: fileName)
        }
        thumbnailCache.setObject(thumb, forKey: cacheKey, cost: Self.pixelCost(thumb))
        return thumb
    }

    static func downsampleThumbnail(from data: Data, maxPixelSize: Int = 96) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return NSImage(data: data)
        }
        return downsample(source: source, maxPixelSize: maxPixelSize) ?? NSImage(data: data)
    }

    private static func downsample(source: CGImageSource, maxPixelSize: Int) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    func deleteImage(fileName: String?) {
        guard let fileName else { return }
        imageCache.removeObject(forKey: fileName as NSString)
        thumbnailCache.removeObject(forKey: "\(fileName)#96" as NSString)
        try? fileManager.removeItem(at: imageURL(for: fileName))
    }

    func saveRichData(_ data: Data, for id: UUID, fileExtension ext: String) -> String? {
        ensureDirectories()
        let fileName = "\(id.uuidString).\(ext)"
        let url = richDataDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: [.atomic])
            return fileName
        } catch {
            return nil
        }
    }

    func loadRichData(fileName: String) -> Data? {
        try? Data(contentsOf: richDataDirectory.appendingPathComponent(fileName))
    }

    func deleteRichData(fileName: String?) {
        guard let fileName else { return }
        try? fileManager.removeItem(at: richDataDirectory.appendingPathComponent(fileName))
    }

    func deleteAssociatedFiles(for entry: ClipboardEntry) {
        deleteImage(fileName: entry.imageFileName)
        deleteRichData(fileName: entry.rtfFileName)
        deleteRichData(fileName: entry.htmlFileName)
    }

    func pruneUnusedImages(keeping activeFileNames: Set<String>) {
        guard let files = try? fileManager.contentsOfDirectory(atPath: imagesDirectory.path) else { return }
        for file in files where !activeFileNames.contains(file) {
            imageCache.removeObject(forKey: file as NSString)
            try? fileManager.removeItem(at: imagesDirectory.appendingPathComponent(file))
        }
    }

    func totalDiskUsageBytes() -> Int64 {
        var total: Int64 = 0
        let walURL = URL(fileURLWithPath: databaseURL.path + "-wal")
        for fileURL in [databaseURL, walURL, historyFileURL] {
            if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
                total += Int64(size)
            }
        }
        for dir in [imagesDirectory, richDataDirectory] {
            if let urls = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
                for url in urls {
                    if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
                        total += Int64(size)
                    }
                }
            }
        }
        return total
    }

    static func sha256Hex(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func migrateInlineImagesIfNeeded(_ entries: [ClipboardEntry]) -> [ClipboardEntry] {
        var didMigrate = false
        let updated = entries.map { entry -> ClipboardEntry in
            guard entry.kind == .image, entry.imageFileName == nil, let inlineData = entry.imageData else {
                return entry
            }
            var copy = entry
            if let fileName = saveImageData(inlineData, for: entry.id) {
                copy.imageFileName = fileName
                copy.imageByteCount = inlineData.count
                copy.imageHash = Self.sha256Hex(for: inlineData)
                if let img = NSImage(data: inlineData) {
                    copy.imageWidth = Int(img.size.width)
                    copy.imageHeight = Int(img.size.height)
                }
                copy.imageData = nil
                didMigrate = true
            }
            return copy
        }
        if didMigrate {
            saveEntries(updated)
        }
        return updated
    }
}
