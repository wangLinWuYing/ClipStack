import Foundation

struct StorageInsightsReport: Equatable {
    struct AppStat: Identifiable, Equatable {
        var id: String { app }
        let app: String
        let count: Int
    }

    struct LargeImageItem: Identifiable, Equatable {
        var id: UUID { entry.id }
        let entry: ClipboardEntry
        let bytes: Int64
    }

    let totalBytes: Int64
    let databaseBytes: Int64
    let imagesBytes: Int64
    let richDataBytes: Int64
    let entryCount: Int
    let favoriteCount: Int
    let lockedCount: Int
    let countsByKind: [ClipboardEntryKind: Int]
    let topApps: [AppStat]
    let largestImages: [LargeImageItem]
    let orphanFileCount: Int
    let orphanBytes: Int64
}

extension ClipboardStorage {
    func databaseDiskBytes() -> Int64 {
        let walURL = URL(fileURLWithPath: databaseURL.path + "-wal")
        let shmURL = URL(fileURLWithPath: databaseURL.path + "-shm")
        return [databaseURL, walURL, shmURL, historyFileURL].reduce(0) { sum, url in
            sum + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    func directoryDiskBytes(_ dir: URL) -> Int64 {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        return urls.reduce(0) { sum, url in
            sum + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    func scanOrphanFiles(for entries: [ClipboardEntry]) -> (imageFiles: [String], richFiles: [String], bytes: Int64) {
        let fm = FileManager.default
        let activeImages = Set(entries.compactMap(\.imageFileName))
        let activeRich = Set(entries.flatMap { [$0.rtfFileName, $0.htmlFileName].compactMap { $0 } })

        var orphanImages: [String] = []
        var orphanRich: [String] = []
        var bytes: Int64 = 0

        if let files = try? fm.contentsOfDirectory(atPath: imagesDirectory.path) {
            for file in files where !activeImages.contains(file) {
                orphanImages.append(file)
                let url = imagesDirectory.appendingPathComponent(file)
                bytes += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        if let files = try? fm.contentsOfDirectory(atPath: richDataDirectory.path) {
            for file in files where !activeRich.contains(file) {
                orphanRich.append(file)
                let url = richDataDirectory.appendingPathComponent(file)
                bytes += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return (orphanImages, orphanRich, bytes)
    }

    func removeOrphanFiles(for entries: [ClipboardEntry]) -> (count: Int, bytes: Int64) {
        let scan = scanOrphanFiles(for: entries)
        for img in scan.imageFiles {
            deleteImage(fileName: img)
        }
        for rich in scan.richFiles {
            deleteRichData(fileName: rich)
        }
        return (scan.imageFiles.count + scan.richFiles.count, scan.bytes)
    }

    private func scanDirectory(_ dir: URL) -> (totalBytes: Int64, fileSizes: [String: Int64]) {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: []
        ) else {
            return (0, [:])
        }
        var total: Int64 = 0
        var sizes: [String: Int64] = [:]
        sizes.reserveCapacity(urls.count)
        for url in urls {
            let sz = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            total += sz
            sizes[url.lastPathComponent] = sz
        }
        return (total, sizes)
    }

    func computeInsights(for entries: [ClipboardEntry]) -> StorageInsightsReport {
        let dbBytes = databaseDiskBytes()
        let imgScan = scanDirectory(imagesDirectory)
        let richScan = scanDirectory(richDataDirectory)

        var countsByKind: [ClipboardEntryKind: Int] = [:]
        var appCounts: [String: Int] = [:]
        var activeImages = Set<String>()
        var activeRich = Set<String>()
        var favoriteCount = 0
        var lockedCount = 0
        var largeImageItems: [StorageInsightsReport.LargeImageItem] = []

        for entry in entries {
            countsByKind[entry.kind, default: 0] += 1
            if entry.isFavorite { favoriteCount += 1 }
            if entry.isLocked { lockedCount += 1 }
            if let app = entry.sourceApp, !app.isEmpty {
                appCounts[app, default: 0] += 1
            }
            if let imgFile = entry.imageFileName {
                activeImages.insert(imgFile)
            }
            if let rtf = entry.rtfFileName { activeRich.insert(rtf) }
            if let html = entry.htmlFileName { activeRich.insert(html) }

            if entry.kind == .image {
                let diskSize = entry.imageFileName.flatMap { imgScan.fileSizes[$0] } ?? Int64(entry.byteCount)
                largeImageItems.append(StorageInsightsReport.LargeImageItem(entry: entry, bytes: diskSize))
            }
        }

        let appStats: [StorageInsightsReport.AppStat] = appCounts.map { key, value in
            StorageInsightsReport.AppStat(app: key, count: value)
        }
        let sortedApps = appStats.sorted { lhs, rhs in
            lhs.count == rhs.count ? lhs.app < rhs.app : lhs.count > rhs.count
        }
        let topApps = Array(sortedApps.prefix(8))
        let sortedLargeImages = largeImageItems.sorted { $0.bytes > $1.bytes }
        let largestImages = Array(sortedLargeImages.prefix(10))

        var orphanCount = 0
        var orphanBytes: Int64 = 0
        for (name, sz) in imgScan.fileSizes where !activeImages.contains(name) {
            orphanCount += 1
            orphanBytes += sz
        }
        for (name, sz) in richScan.fileSizes where !activeRich.contains(name) {
            orphanCount += 1
            orphanBytes += sz
        }

        return StorageInsightsReport(
            totalBytes: dbBytes + imgScan.totalBytes + richScan.totalBytes,
            databaseBytes: dbBytes,
            imagesBytes: imgScan.totalBytes,
            richDataBytes: richScan.totalBytes,
            entryCount: entries.count,
            favoriteCount: favoriteCount,
            lockedCount: lockedCount,
            countsByKind: countsByKind,
            topApps: topApps,
            largestImages: largestImages,
            orphanFileCount: orphanCount,
            orphanBytes: orphanBytes
        )
    }
}
