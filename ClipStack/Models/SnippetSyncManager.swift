import Foundation

/// Syncs favorited snippets as a transparent JSON file in iCloud Drive or a user-chosen folder.
/// Works without paid Apple Developer CloudKit entitlements and remains 100% zero-dependency.
struct SnippetSyncPayload: Codable {
    var version: Int = 1
    var updatedAt: Date
    var snippets: [ClipboardEntry]
}

final class SnippetSyncManager {
    static let defaultICloudDirectory: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/ClipStack", isDirectory: true)
    }()

    static func syncFileURL(in directory: URL) -> URL {
        directory.appendingPathComponent("snippets.json")
    }

    /// Merges local favorite entries with remote `snippets.json` and writes the unified result back.
    static func syncFavorites(
        localEntries: [ClipboardEntry],
        directory: URL
    ) throws -> (merged: [ClipboardEntry], syncedCount: Int) {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = syncFileURL(in: directory)

        var remoteSnippets: [ClipboardEntry] = []
        if fm.fileExists(atPath: fileURL.path),
           let data = try? Data(contentsOf: fileURL) {
            let decoder = JSONDecoder()
            if let payload = try? decoder.decode(SnippetSyncPayload.self, from: data) {
                remoteSnippets = payload.snippets
            } else if let direct = try? decoder.decode([ClipboardEntry].self, from: data) {
                remoteSnippets = direct
            }
        }

        // Only sync text/link/color favorites (portable across Macs without local file path/image blob issues).
        let localSyncableFavorites = localEntries.filter { $0.isFavorite && isPortable($0) }
        var byKey: [String: ClipboardEntry] = [:]

        for item in remoteSnippets where isPortable(item) {
            var fav = item
            fav.isFavorite = true
            byKey[fav.duplicateKey] = fav
        }

        for item in localSyncableFavorites {
            if let existing = byKey[item.duplicateKey] {
                var winner = item.createdAt >= existing.createdAt ? item : existing
                winner.isFavorite = true
                if winner.alias == nil { winner.alias = existing.alias ?? item.alias }
                if winner.snippetGroup == nil { winner.snippetGroup = existing.snippetGroup ?? item.snippetGroup }
                byKey[item.duplicateKey] = winner
            } else {
                byKey[item.duplicateKey] = item
            }
        }

        let mergedFavorites = byKey.values.sorted { $0.createdAt > $1.createdAt }
        let payload = SnippetSyncPayload(updatedAt: Date(), snippets: mergedFavorites)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let outData = try encoder.encode(payload)
        try outData.write(to: fileURL, options: [.atomic])

        // Reconcile merged favorites back into full local entries list
        var result = localEntries
        for remoteFav in mergedFavorites {
            if let idx = result.firstIndex(where: { $0.duplicateKey == remoteFav.duplicateKey }) {
                result[idx].isFavorite = true
                if result[idx].alias == nil { result[idx].alias = remoteFav.alias }
                if result[idx].snippetGroup == nil { result[idx].snippetGroup = remoteFav.snippetGroup }
            } else {
                result.append(remoteFav)
            }
        }
        result.sort { $0.createdAt > $1.createdAt }
        return (merged: result, syncedCount: mergedFavorites.count)
    }

    private static func isPortable(_ entry: ClipboardEntry) -> Bool {
        guard !entry.isLocked, !entry.burnAfterPaste else { return false }
        switch entry.kind {
        case .text, .link, .color:
            return true
        case .image, .file:
            return false
        }
    }
}
