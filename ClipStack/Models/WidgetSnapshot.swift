import Foundation

struct WidgetClipItem: Identifiable, Codable, Equatable {
    let id: UUID
    let kindRaw: String
    let preview: String
    let sourceApp: String?
    let alias: String?
    let colorHex: String?
    let isFavorite: Bool
    let createdAt: Date

    var copyURL: URL {
        URL(string: "clipstack://copy?id=\(id.uuidString)")!
    }

    var systemIcon: String {
        switch kindRaw {
        case "link": return "link"
        case "image": return "photo.fill"
        case "file": return "doc.fill"
        case "color": return "eyedropper.halffull"
        default: return "text.alignleft"
        }
    }
}

struct WidgetSnapshot: Codable, Equatable {
    let updatedAt: Date
    let totalCount: Int
    let items: [WidgetClipItem]

    static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("ClipStack", isDirectory: true)
            .appendingPathComponent("widget-snapshot.json")
    }

    static func load(from url: URL = defaultFileURL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save(to url: URL = defaultFileURL) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: [.atomic])
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
