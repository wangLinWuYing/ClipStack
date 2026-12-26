import AppKit
import Foundation

struct ClipboardEntry: Identifiable, Codable, Equatable {
    let id: UUID
    var kind: ClipboardEntryKind
    var text: String?
    var imageData: Data?
    var imageFileName: String?
    var imageWidth: Int?
    var imageHeight: Int?
    var imageByteCount: Int?
    var imageHash: String?
    var fileURLs: [URL]
    var colorHex: String?
    var sourceApp: String?
    var createdAt: Date
    var isFavorite: Bool
    var alias: String?
    var snippetGroup: String?
    var ocrText: String?
    var detectedBarcodes: [String]
    var rtfFileName: String?
    var htmlFileName: String?
    var isLocked: Bool
    var encryptedPayload: Data?
    var burnAfterPaste: Bool

    init(
        id: UUID = UUID(),
        kind: ClipboardEntryKind,
        text: String? = nil,
        imageData: Data? = nil,
        imageFileName: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        imageByteCount: Int? = nil,
        imageHash: String? = nil,
        fileURLs: [URL] = [],
        colorHex: String? = nil,
        sourceApp: String? = nil,
        createdAt: Date = Date(),
        isFavorite: Bool = false,
        alias: String? = nil,
        snippetGroup: String? = nil,
        ocrText: String? = nil,
        detectedBarcodes: [String] = [],
        rtfFileName: String? = nil,
        htmlFileName: String? = nil,
        isLocked: Bool = false,
        encryptedPayload: Data? = nil,
        burnAfterPaste: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageData = imageData
        self.imageFileName = imageFileName
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.imageByteCount = imageByteCount
        self.imageHash = imageHash
        self.fileURLs = fileURLs
        self.colorHex = colorHex
        self.sourceApp = sourceApp
        self.createdAt = createdAt
        self.isFavorite = isFavorite
        self.alias = alias
        self.snippetGroup = snippetGroup
        self.ocrText = ocrText
        self.detectedBarcodes = detectedBarcodes
        self.rtfFileName = rtfFileName
        self.htmlFileName = htmlFileName
        self.isLocked = isLocked
        self.encryptedPayload = encryptedPayload
        self.burnAfterPaste = burnAfterPaste
    }

    var hasRichFormat: Bool {
        rtfFileName != nil || htmlFileName != nil
    }

    var preview: String {
        if isLocked {
            return L10n.text("🔒 已加密（需 Touch ID 解锁）", en: "🔒 Encrypted (Touch ID required)")
        }
        switch kind {
        case .text, .link:
            let raw = text ?? ""
            let slice = raw.count > 512 ? String(raw.prefix(512)) : raw
            let collapsed = slice.clipStackCollapsed
            return collapsed.isEmpty ? "空文本" : collapsed
        case .image:
            let desc = imageSizeDescription
            return desc.isEmpty ? "图片" : "图片 \(desc)"
        case .file:
            return fileURLs.map(\.lastPathComponent).joined(separator: ", ")
        case .color:
            return colorHex ?? "色值"
        }
    }

    var detailText: String {
        if isLocked {
            return L10n.text("该条目已使用 AES-256-GCM 加密保护。", en: "This entry is encrypted with AES-256-GCM.")
        }
        switch kind {
        case .text, .link:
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
        case .text, .link:
            return (text ?? "").utf8.count
        case .image:
            return imageByteCount ?? imageData?.count ?? 0
        case .file:
            return fileURLs.reduce(0) { total, url in
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return total + size
            }
        case .color:
            return colorHex?.utf8.count ?? 0
        }
    }

    var url: URL? {
        guard kind == .link, let text else { return nil }
        return TextTransformer.detectURL(in: text)
    }

    var plainTextValue: String {
        switch kind {
        case .text, .link:
            return (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        case .file:
            return fileURLs.map(\.path).joined(separator: "\n")
        case .color:
            return colorHex ?? text ?? ""
        case .image:
            return preview
        }
    }

    var image: NSImage? {
        resolveImage(from: .shared)
    }

    var thumbnail: NSImage? {
        resolveThumbnail(from: .shared)
    }

    func resolveImage(from storage: ClipboardStorage) -> NSImage? {
        if let imageFileName, let loaded = storage.loadImage(fileName: imageFileName) {
            return loaded
        }
        if let imageData {
            return NSImage(data: imageData)
        }
        return nil
    }

    func resolveThumbnail(from storage: ClipboardStorage, maxPixelSize: Int = 96) -> NSImage? {
        if let imageFileName, let thumb = storage.loadThumbnail(fileName: imageFileName, maxPixelSize: maxPixelSize) {
            return thumb
        }
        if let imageData {
            return ClipboardStorage.downsampleThumbnail(from: imageData, maxPixelSize: maxPixelSize)
        }
        return nil
    }

    var duplicateKey: String {
        if isLocked {
            return "locked:\(id.uuidString)"
        }
        switch kind {
        case .text:
            return "text:\(text ?? "")"
        case .link:
            return "link:\(text ?? "")"
        case .image:
            if let imageHash, !imageHash.isEmpty {
                return "image:\(imageHash)"
            }
            return "image:\(imageData?.base64EncodedString().prefix(120) ?? ""):\(byteCount)"
        case .file:
            return "file:\(fileURLs.map(\.path).joined(separator: "|"))"
        case .color:
            return "color:\(colorHex ?? "")"
        }
    }

    func itemProvider(storage: ClipboardStorage) -> NSItemProvider {
        switch kind {
        case .file:
            if let first = fileURLs.first, let provider = NSItemProvider(contentsOf: first) {
                return provider
            }
            return NSItemProvider(object: detailText as NSString)
        case .image:
            if let fileName = imageFileName {
                let url = storage.imageURL(for: fileName)
                if FileManager.default.fileExists(atPath: url.path),
                   let provider = NSItemProvider(contentsOf: url) {
                    return provider
                }
            }
            if let image = resolveImage(from: storage) {
                return NSItemProvider(object: image)
            }
            return NSItemProvider()
        case .link:
            if let url = self.url {
                return NSItemProvider(object: url as NSURL)
            }
            return NSItemProvider(object: (text ?? "") as NSString)
        case .text:
            return NSItemProvider(object: (text ?? "") as NSString)
        case .color:
            return NSItemProvider(object: (colorHex ?? text ?? "") as NSString)
        }
    }

    var searchableText: String {
        if isLocked {
            return [alias, snippetGroup, sourceApp, "vault", "locked", "加密", kind.title, kind.rawValue]
                .compactMap { $0 }
                .joined(separator: " ")
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
                .lowercased()
        }
        var parts: [String] = []
        parts.reserveCapacity(10)
        if let alias, !alias.isEmpty { parts.append(alias) }
        if let snippetGroup, !snippetGroup.isEmpty { parts.append(snippetGroup) }
        if let ocrText, !ocrText.isEmpty { parts.append(ocrText) }
        if !detectedBarcodes.isEmpty { parts.append(detectedBarcodes.joined(separator: " ")) }
        parts.append(kind.title)
        parts.append(kind.rawValue)
        if let sourceApp, !sourceApp.isEmpty { parts.append(sourceApp) }
        switch kind {
        case .text, .link:
            if let text, !text.isEmpty { parts.append(text) }
        case .image:
            parts.append(preview)
        case .color:
            if let colorHex, !colorHex.isEmpty { parts.append(colorHex) }
            if let text, !text.isEmpty, text != colorHex { parts.append(text) }
        case .file:
            if !fileURLs.isEmpty {
                parts.append(fileURLs.map(\.path).joined(separator: " "))
            }
        }
        return parts
            .joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
    }

    private var imageSizeDescription: String {
        if let imageWidth, let imageHeight, imageWidth > 0, imageHeight > 0 {
            return "\(imageWidth)x\(imageHeight)"
        }
        guard let image else { return "" }
        let size = image.size
        return "\(Int(size.width))x\(Int(size.height))"
    }
}

enum ClipboardEntryKind: String, Codable, CaseIterable, Identifiable {
    case text
    case link
    case image
    case file
    case color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: return L10n.text("纯文本", en: "Text")
        case .link: return L10n.text("链接", en: "Link")
        case .image: return L10n.text("图片", en: "Image")
        case .file: return L10n.text("文件", en: "File")
        case .color: return L10n.text("色值", en: "Color")
        }
    }

    var icon: String {
        switch self {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo.fill"
        case .file: return "doc.fill"
        case .color: return "eyedropper.halffull"
        }
    }

    var accentColor: NSColor {
        switch self {
        case .text:
            return NSColor(srgbRed: 0.34, green: 0.38, blue: 0.72, alpha: 1)
        case .link:
            return NSColor(srgbRed: 0.14, green: 0.46, blue: 0.84, alpha: 1)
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
        imageFileName = try container.decodeIfPresent(String.self, forKey: .imageFileName)
        imageWidth = try container.decodeIfPresent(Int.self, forKey: .imageWidth)
        imageHeight = try container.decodeIfPresent(Int.self, forKey: .imageHeight)
        imageByteCount = try container.decodeIfPresent(Int.self, forKey: .imageByteCount)
        imageHash = try container.decodeIfPresent(String.self, forKey: .imageHash)
        fileURLs = try container.decodeIfPresent([URL].self, forKey: .fileURLs) ?? []
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex)
        sourceApp = try container.decodeIfPresent(String.self, forKey: .sourceApp)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        alias = try container.decodeIfPresent(String.self, forKey: .alias)
        snippetGroup = try container.decodeIfPresent(String.self, forKey: .snippetGroup)
        ocrText = try container.decodeIfPresent(String.self, forKey: .ocrText)
        detectedBarcodes = try container.decodeIfPresent([String].self, forKey: .detectedBarcodes) ?? []
        rtfFileName = try container.decodeIfPresent(String.self, forKey: .rtfFileName)
        htmlFileName = try container.decodeIfPresent(String.self, forKey: .htmlFileName)
        isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        encryptedPayload = try container.decodeIfPresent(Data.self, forKey: .encryptedPayload)
        burnAfterPaste = try container.decodeIfPresent(Bool.self, forKey: .burnAfterPaste) ?? false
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
