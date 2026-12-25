import AppKit
import Foundation

struct ClipboardEntry: Identifiable, Codable, Equatable {
    let id: UUID
    var kind: ClipboardEntryKind
    var text: String?
    var imageData: Data?
    var fileURLs: [URL]
    var colorHex: String?
    var sourceApp: String?
    var createdAt: Date
    var isFavorite: Bool

    init(
        id: UUID = UUID(),
        kind: ClipboardEntryKind,
        text: String? = nil,
        imageData: Data? = nil,
        fileURLs: [URL] = [],
        colorHex: String? = nil,
        sourceApp: String? = nil,
        createdAt: Date = Date(),
        isFavorite: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageData = imageData
        self.fileURLs = fileURLs
        self.colorHex = colorHex
        self.sourceApp = sourceApp
        self.createdAt = createdAt
        self.isFavorite = isFavorite
    }

    var preview: String {
        switch kind {
        case .text:
            let collapsed = (text ?? "")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\t", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return collapsed.isEmpty ? "空文本" : collapsed
        case .image:
            return "图片 \(imageSizeDescription)"
        case .file:
            return fileURLs.map(\.lastPathComponent).joined(separator: ", ")
        case .color:
            return colorHex ?? "色值"
        }
    }

    var detailText: String {
        switch kind {
        case .text:
            return text ?? ""
        case .image:
            return "图片已保存，可再次复制到剪贴板"
        case .file:
            return fileURLs.map(\.path).joined(separator: "\n")
        case .color:
            return colorHex ?? ""
        }
    }

    var byteCount: Int {
        switch kind {
        case .text:
            return (text ?? "").utf8.count
        case .image:
            return imageData?.count ?? 0
        case .file:
            return fileURLs.reduce(0) { total, url in
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return total + size
            }
        case .color:
            return colorHex?.utf8.count ?? 0
        }
    }

    var image: NSImage? {
        guard let imageData else { return nil }
        return NSImage(data: imageData)
    }

    var duplicateKey: String {
        switch kind {
        case .text:
            return "text:\(text ?? "")"
        case .image:
            return "image:\(imageData?.base64EncodedString().prefix(120) ?? ""):\(imageData?.count ?? 0)"
        case .file:
            return "file:\(fileURLs.map(\.path).joined(separator: "|"))"
        case .color:
            return "color:\(colorHex ?? "")"
        }
    }

    var searchableText: String {
        [
            kind.title,
            kind.rawValue,
            preview,
            detailText,
            text,
            colorHex,
            sourceApp,
            fileURLs.map(\.lastPathComponent).joined(separator: " "),
            fileURLs.map(\.path).joined(separator: " ")
        ]
        .compactMap { $0 }
        .joined(separator: " ")
        .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
        .lowercased()
    }

    private var imageSizeDescription: String {
        guard let image else { return "" }
        let size = image.size
        return "\(Int(size.width))x\(Int(size.height))"
    }
}

enum ClipboardEntryKind: String, Codable, CaseIterable, Identifiable {
    case text
    case image
    case file
    case color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: return "纯文本"
        case .image: return "图片"
        case .file: return "文件"
        case .color: return "色值"
        }
    }

    var icon: String {
        switch self {
        case .text: return "text.alignleft"
        case .image: return "photo.fill"
        case .file: return "doc.fill"
        case .color: return "eyedropper.halffull"
        }
    }

    var accentColor: NSColor {
        switch self {
        case .text:
            return NSColor(srgbRed: 0.34, green: 0.38, blue: 0.72, alpha: 1)
        case .image:
            return NSColor(srgbRed: 0.14, green: 0.58, blue: 0.58, alpha: 1)
        case .file:
            return NSColor(srgbRed: 0.72, green: 0.48, blue: 0.18, alpha: 1)
        case .color:
            return NSColor(srgbRed: 0.70, green: 0.32, blue: 0.50, alpha: 1)
        }
    }
}

extension NSColor {
    convenience init?(hexString: String) {
        let sanitized = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines))
        guard sanitized.count == 6, let value = Int(sanitized, radix: 16) else { return nil }
        let red = CGFloat((value >> 16) & 0xFF) / 255
        let green = CGFloat((value >> 8) & 0xFF) / 255
        let blue = CGFloat(value & 0xFF) / 255
        self.init(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    var clipStackHexString: String {
        let color = usingColorSpace(.sRGB) ?? self
        let red = Int(round(color.redComponent * 255))
        let green = Int(round(color.greenComponent * 255))
        let blue = Int(round(color.blueComponent * 255))
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

extension ClipboardEntry {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try container.decodeIfPresent(ClipboardEntryKind.self, forKey: .kind) ?? .text
        text = try container.decodeIfPresent(String.self, forKey: .text)
        imageData = try container.decodeIfPresent(Data.self, forKey: .imageData)
        fileURLs = try container.decodeIfPresent([URL].self, forKey: .fileURLs) ?? []
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex)
        sourceApp = try container.decodeIfPresent(String.self, forKey: .sourceApp)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
    }
}

private extension String {
    var clipStackCollapsed: String {
        self
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
