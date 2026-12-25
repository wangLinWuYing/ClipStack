import AppKit
import SwiftUI

struct EntryIcon: View {
    let entry: ClipboardEntry
    let size: CGFloat

    var body: some View {
        Group {
            if entry.kind == .image, let image = entry.image {
                Image(nsImage: image).resizable().scaledToFill()
            } else if entry.kind == .color, let color = NSColor(hexString: entry.colorHex ?? "") {
                Color(nsColor: color)
            } else if entry.kind == .file, let first = entry.fileURLs.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first.path)).resizable().scaledToFit()
            } else if let icon = SourceIcons.shared.icon(for: entry.sourceApp) {
                Image(nsImage: icon).resizable().scaledToFit()
            } else {
                let accent = Color(nsColor: entry.kind.accentColor)
                RoundedRectangle(cornerRadius: 8).fill(accent.opacity(0.13))
                    .overlay(Image(systemName: entry.kind.icon).foregroundStyle(accent))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
        .accessibilityHidden(true)
    }
}

@MainActor
private final class SourceIcons {
    static let shared = SourceIcons()
    private var cache: [String: NSImage] = [:]
    private var missing = Set<String>()

    func icon(for name: String?) -> NSImage? {
        guard let name, !missing.contains(name), !name.contains("/") else { return nil }
        if let icon = cache[name] { return icon }
        let workspace = NSWorkspace.shared
        let running = workspace.runningApplications.first { $0.localizedName == name }
        let path = ["/Applications", "/System/Applications", "/System/Applications/Utilities"]
            .map { $0 + "/" + name + ".app" }.first { FileManager.default.fileExists(atPath: $0) }
        let icon = running?.icon ?? path.map { workspace.icon(forFile: $0) }
        if icon == nil { missing.insert(name) }
        cache[name] = icon
        return icon
    }
}

struct ClipboardPreview: View {
    let entry: ClipboardEntry
    let favorite: () -> Void
    let delete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                EntryIcon(entry: entry, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.sourceApp ?? entry.kind.title)
                        .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(entry.createdAt, format: .dateTime.year().month().day().hour().minute())
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: favorite) {
                    Image(systemName: entry.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(entry.isFavorite ? Color.orange : .secondary)
                        .frame(width: 30, height: 30)
                }
                .help(entry.isFavorite ? "取消收藏" : "收藏")
                Button(action: delete) {
                    Image(systemName: "trash").frame(width: 30, height: 30)
                }
                .help("删除记录").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .font(.system(size: 16))
            .padding(.top, 24).padding(.bottom, 25)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 8) {
                Label(entry.kind.title, systemImage: entry.kind.icon)
                if entry.kind == .text {
                    Text("·")
                    Text("\(entry.text?.count ?? 0) 个字符")
                }
                Spacer()
                if entry.kind == .file {
                    Text("\(entry.fileURLs.count) 个项目")
                } else {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(entry.byteCount), countStyle: .file))
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.vertical, 18)
        }
        .padding(.horizontal, 26)
    }

    @ViewBuilder private var content: some View {
        switch entry.kind {
        case .text:
            ScrollView {
                let text = entry.text ?? ""
                let short = text.count < 55 && !text.contains("\n")
                Text(verbatim: text)
                    .font(.system(size: short ? 24 : 16, weight: short ? .semibold : .regular))
                    .lineSpacing(6)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .image:
            if let image = entry.image {
                Image(nsImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("无法预览图片", systemImage: "photo")
            }
        case .file:
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(entry.fileURLs, id: \.self) { url in
                        HStack(spacing: 14) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable().scaledToFit().frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(url.lastPathComponent).font(.headline)
                                Text(url.path).font(.callout).foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } label: {
                                Image(systemName: "magnifyingglass")
                            }
                            .buttonStyle(.borderless).help("在访达中显示")
                        }
                    }
                }
            }
        case .color:
            VStack(alignment: .leading, spacing: 16) {
                if let color = NSColor(hexString: entry.colorHex ?? "") {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color(nsColor: color))
                        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.08)))
                }
                Text(entry.detailText).font(.system(size: 24, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
    }
}
