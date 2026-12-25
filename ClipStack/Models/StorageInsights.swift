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

    func computeInsights(for entries: [ClipboardEntry]) -> StorageInsightsReport {
        let dbBytes = databaseDiskBytes()
        let imgBytes = directoryDiskBytes(imagesDirectory)
        let richBytes = directoryDiskBytes(richDataDirectory)

        let countsByKind = Dictionary(grouping: entries, by: \.kind).mapValues(\.count)

        var appCounts: [String: Int] = [:]
        for entry in entries {
            if let app = entry.sourceApp, !app.isEmpty {
                appCounts[app, default: 0] += 1
            }
        }
        let unsortedApps: [StorageInsightsReport.AppStat] = appCounts.map { key, value in
            StorageInsightsReport.AppStat(app: key, count: value)
        }
        let sortedApps = unsortedApps.sorted { lhs, rhs in
            if lhs.count == rhs.count { return lhs.app < rhs.app }
            return lhs.count > rhs.count
        }
        let topApps = Array(sortedApps.prefix(8))

        let imageEntries = entries.filter { $0.kind == .image }
        var largeImageItems: [StorageInsightsReport.LargeImageItem] = []
        largeImageItems.reserveCapacity(imageEntries.count)
        for entry in imageEntries {
            let diskSize: Int64
            if let fileName = entry.imageFileName,
               let sz = try? imageURL(for: fileName).resourceValues(forKeys: [.fileSizeKey]).fileSize {
                diskSize = Int64(sz)
            } else {
                diskSize = Int64(entry.byteCount)
            }
            largeImageItems.append(StorageInsightsReport.LargeImageItem(entry: entry, bytes: diskSize))
        }
        let largestImages = Array(largeImageItems.sorted { $0.bytes > $1.bytes }.prefix(10))

        let orphans = scanOrphanFiles(for: entries)

        return StorageInsightsReport(
            totalBytes: dbBytes + imgBytes + richBytes,
            databaseBytes: dbBytes,
            imagesBytes: imgBytes,
            richDataBytes: richBytes,
            entryCount: entries.count,
            favoriteCount: entries.filter(\.isFavorite).count,
            lockedCount: entries.filter(\.isLocked).count,
            countsByKind: countsByKind,
            topApps: topApps,
            largestImages: largestImages,
            orphanFileCount: orphans.imageFiles.count + orphans.richFiles.count,
            orphanBytes: orphans.bytes
        )
    }
}
