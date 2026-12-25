import AppKit
import CryptoKit
import Foundation

/// Manages on-disk persistence for ClipStack in Application Support,
/// storing metadata in JSON and images as separate PNG files with an in-memory cache.
final class ClipboardStorage {
    static let shared = ClipboardStorage()

    let baseDirectory: URL
    let imagesDirectory: URL
    let historyFileURL: URL
    private let legacyDefaultsKey = "clipstack.history.v1"
    private let imageCache = NSCache<NSString, NSImage>()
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
        self.historyFileURL = baseDirectory.appendingPathComponent("history.json")
        imageCache.countLimit = 80
        ensureDirectories()
    }

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
    }

    func loadEntries(migrateLegacyDefaults: Bool = true) -> [ClipboardEntry] {
        ensureDirectories()
        if fileManager.fileExists(atPath: historyFileURL.path),
           let data = try? Data(contentsOf: historyFileURL),
           let entries = try? JSONDecoder().decode([ClipboardEntry].self, from: data) {
            return migrateInlineImagesIfNeeded(entries)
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
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: historyFileURL, options: [.atomic])
    }

    func saveImageData(_ data: Data, for id: UUID) -> String? {
        ensureDirectories()
        let fileName = "\(id.uuidString).png"
        let url = imagesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: [.atomic])
            if let image = NSImage(data: data) {
                imageCache.setObject(image, forKey: fileName as NSString)
            }
            return fileName
        } catch {
            return nil
        }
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
        imageCache.setObject(image, forKey: fileName as NSString)
        return image
    }

    func loadImageData(fileName: String) -> Data? {
        try? Data(contentsOf: imageURL(for: fileName))
    }

    func deleteImage(fileName: String?) {
        guard let fileName else { return }
        imageCache.removeObject(forKey: fileName as NSString)
        try? fileManager.removeItem(at: imageURL(for: fileName))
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
        if let size = (try? historyFileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
            total += Int64(size)
        }
        if let urls = try? fileManager.contentsOfDirectory(at: imagesDirectory, includingPropertiesForKeys: [.fileSizeKey]) {
            for url in urls {
                if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
                    total += Int64(size)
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
