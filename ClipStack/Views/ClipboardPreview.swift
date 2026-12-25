import AppKit
import SwiftUI

struct EntryIcon: View {
    let entry: ClipboardEntry
    let size: CGFloat

    var body: some View {
        Group {
            if entry.kind == .image, let image = entry.thumbnail {
                Image(nsImage: image).resizable().scaledToFill()
            } else if entry.kind == .color, let color = NSColor(hexString: entry.colorHex ?? "") {
                Color(nsColor: color)
            } else if entry.kind == .file, let first = entry.fileURLs.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first.path)).resizable().scaledToFit()
            } else if entry.kind == .link {
                let accent = Color(nsColor: entry.kind.accentColor)
                RoundedRectangle(cornerRadius: 8).fill(accent.opacity(0.14))
                    .overlay(Image(systemName: entry.kind.icon).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(accent))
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
    let copyText: (String) -> Void
    let updateText: (String) -> Void
    let updateSnippet: (String?, String?) -> Void
    let enqueueStack: () -> Void
    let canQuickLook: Bool
    let quickLook: () -> Void
    let isRunningOCR: Bool
    let runOCR: () -> Void
    let itemProvider: () -> NSItemProvider

    @State private var copiedTag: String?
    @State private var editingSnippet = false
    @State private var draftAlias = ""
    @State private var draftGroup = ""
    @State private var editingText = false
    @State private var draftText = ""
    @State private var showingQRCode = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                EntryIcon(entry: entry, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(entry.sourceApp ?? entry.kind.title)
                            .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        if let alias = entry.alias, !alias.isEmpty {
                            Text("#\(alias)")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                        if let group = entry.snippetGroup, !group.isEmpty {
                            Text(group)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.primary.opacity(0.07), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(entry.createdAt, format: .dateTime.year().month().day().hour().minute())
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)

                if entry.kind == .text || entry.kind == .link {
                    Button {
                        if editingText {
                            editingText = false
                        } else {
                            draftText = entry.text ?? ""
                            editingText = true
                        }
                    } label: {
                        Image(systemName: editingText ? "pencil.circle.fill" : "pencil")
                            .foregroundStyle(editingText ? Color.accentColor : Color.secondary)
                            .frame(width: 26, height: 28)
                    }
                    .help(editingText ? L10n.text("退出编辑", en: "Exit Editor") : L10n.text("编辑内容 / 插入动态模板占位符", en: "Edit Text / Insert Template Placeholders"))
                }

                if entry.kind == .text || entry.kind == .link, let text = entry.text, !text.isEmpty {
                    Button {
                        showingQRCode.toggle()
                    } label: {
                        Image(systemName: "qrcode")
                            .foregroundStyle(showingQRCode ? Color.accentColor : Color.secondary)
                            .frame(width: 26, height: 28)
                    }
                    .help(L10n.text("生成二维码供手机扫码", en: "Show QR Code"))
                    .popover(isPresented: $showingQRCode, arrowEdge: .bottom) {
                        VStack(spacing: 12) {
                            Text(L10n.text("扫描二维码", en: "Scan QR Code")).font(.headline)
                            if let qr = SmartContentInspector.generateQRCode(from: text, size: 200) {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 200, height: 200)
                                    .padding(10)
                                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                            } else {
                                ContentUnavailableView(L10n.text("内容过长，无法生成二维码", en: "Content too long for QR code"), systemImage: "qrcode")
                                    .frame(width: 200, height: 140)
                            }
                            Text(String(text.prefix(80)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(maxWidth: 210)
                        }
                        .padding(16)
                    }

                    Menu {
                        ForEach(TextTransformer.availableActions(for: text)) { action in
                            Button {
                                if let transformed = TextTransformer.apply(action, to: text) {
                                    copyText(transformed)
                                    flashCopied(action.title)
                                }
                            } label: {
                                Label(action.title, systemImage: action.icon)
                            }
                        }
                    } label: {
                        Image(systemName: "wand.and.stars")
                            .frame(width: 26, height: 28)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("文本转换并复制")
                }

                if canQuickLook {
                    Button(action: quickLook) {
                        Image(systemName: "eye")
                            .frame(width: 26, height: 28)
                    }
                    .foregroundStyle(.secondary)
                    .help("快速预览（Space）")
                }

                if entry.kind == .image {
                    Button(action: runOCR) {
                        if !entry.detectedBarcodes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("识别到二维码 / 条码", systemImage: "qrcode.viewfinder")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(entry.detectedBarcodes, id: \.self) { payload in
                        HStack(spacing: 8) {
                            Text(verbatim: payload)
                                .font(.system(size: 12.5, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(2)
                            Spacer()
                            if let url = TextTransformer.detectURL(in: payload) {
                                Button {
                                    NSWorkspace.shared.open(url)
                                } label: {
                                    Image(systemName: "arrow.up.right.square")
                                }
                                .buttonStyle(.borderless)
                                .help("在浏览器打开")
                            }
                            Button {
                                copyText(payload)
                                flashCopied("二维码内容")
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            .help("复制二维码内容")
                        }
                    }
                }
                .padding(12)
                .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if isRunningOCR {
                            ProgressView().controlSize(.small)
                                .frame(width: 26, height: 28)
                        } else {
                            Image(systemName: "text.viewfinder")
                                .foregroundStyle(entry.ocrText == nil ? Color.secondary : Color.accentColor)
                                .frame(width: 26, height: 28)
                        }
                    }
                    .disabled(isRunningOCR)
                    .help(entry.ocrText == nil ? "识别图片中的文字（OCR）" : "重新识别图片文字")
                }

                SharePickerButton(items: shareItems)
                    .frame(width: 28, height: 28)
                    .help(L10n.text("系统分享 / AirDrop", en: "Share / AirDrop"))

                Button(action: enqueueStack) {
                    Image(systemName: "square.stack.3d.up")
                        .frame(width: 30, height: 30)
                }
                .foregroundStyle(.secondary)
                .help("加入粘贴栈")

                Button {
                    draftAlias = entry.alias ?? ""
                    draftGroup = entry.snippetGroup ?? ""
                    editingSnippet = true
                } label: {
                    Image(systemName: entry.alias == nil ? "tag" : "tag.fill")
                        .foregroundStyle(entry.alias == nil ? Color.secondary : Color.accentColor)
                        .frame(width: 30, height: 30)
                }
                .help("设置常用短语别名与分组")
                .popover(isPresented: $editingSnippet, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.text("常用短语设置", en: "Snippet Settings")).font(.headline)
                        TextField(L10n.text("触发别名（如 email、sql）", en: "Alias (e.g. email, sql)"), text: $draftAlias)
                            .textFieldStyle(.roundedBorder)
                        TextField(L10n.text("分组标签（可选，如 工作、开发）", en: "Group (optional, e.g. Work, Dev)"), text: $draftGroup)
                            .textFieldStyle(.roundedBorder)
                        Text(L10n.text("设置别名后将自动收藏，搜索别名可置顶命中。", en: "Setting an alias pins the item and prioritizes it in search."))
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            if entry.alias != nil || entry.snippetGroup != nil {
                                Button(L10n.text("清除", en: "Clear"), role: .destructive) {
                                    updateSnippet(nil, nil)
                                    editingSnippet = false
                                }
                            }
                            Spacer()
                            Button(L10n.text("取消", en: "Cancel")) { editingSnippet = false }
                            Button(L10n.text("保存", en: "Save")) {
                                updateSnippet(draftAlias, draftGroup)
                                editingSnippet = false
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(14)
                    .frame(width: 260)
                }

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
            .font(.system(size: 15))
            .padding(.top, 22).padding(.bottom, 20)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack(spacing: 8) {
                Label(entry.kind.title, systemImage: entry.kind.icon)
                if entry.kind == .text || entry.kind == .link {
                    Text("·")
                    Text(L10n.text("\(entry.text?.count ?? 0) 个字符", en: "\(entry.text?.count ?? 0) chars"))
                    if entry.hasRichFormat {
                        Text("·")
                        Label(L10n.text("富文本", en: "Rich Text"), systemImage: "textformat")
                    }
                    if let text = entry.text, TextTransformer.containsTemplatePlaceholders(text) {
                        Text("·")
                        Label(L10n.text("动态模板", en: "Template"), systemImage: "curlybraces.square")
                            .foregroundStyle(Color.accentColor)
                    }
                    if entry.kind == .text, let text = entry.text, TextTransformer.looksLikeCode(text) {
                        Text("·")
                        Label(L10n.text("代码片段", en: "Code"), systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }
                if let copiedTag {
                    Text("·")
                    Label(L10n.text("已复制：\(copiedTag)", en: "Copied: \(copiedTag)"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                Spacer()
                if entry.kind == .file {
                    Text(L10n.text("\(entry.fileURLs.count) 个项目", en: "\(entry.fileURLs.count) items"))
                } else {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(entry.byteCount), countStyle: .file))
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.vertical, 16)
        }
        .padding(.horizontal, 26)
        .task(id: copiedTag) {
            guard copiedTag != nil else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { copiedTag = nil }
        }
    }

    private func flashCopied(_ tag: String) {
        copiedTag = tag
    }

    @ViewBuilder private var content: some View {
        if editingText && (entry.kind == .text || entry.kind == .link) {
            inlineEditor
        } else {
            switch entry.kind {
            case .text:
                let text = entry.text ?? ""
                if let ts = SmartContentInspector.inspectTimestamp(text) {
                    timestampContent(text: text, info: ts)
                } else if let jwt = SmartContentInspector.inspectJWT(text) {
                    jwtContent(text: text, info: jwt)
                } else if TextTransformer.looksLikeCode(text) {
                    codeContent(text)
                } else {
                    ScrollView {
                        let short = text.count < 55 && !text.contains("\n")
                        Text(verbatim: text)
                            .font(.system(size: short ? 24 : 16, weight: short ? .semibold : .regular))
                            .lineSpacing(6)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            case .link:
                linkContent
            case .image:
                imageContent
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
                colorContent
            }
        }
    }

    private var inlineEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("插入占位符：").font(.caption).foregroundStyle(.secondary)
                ForEach(["{{date}}", "{{time}}", "{{datetime}}", "{{uuid}}", "{{clipboard}}"], id: \.self) { token in
                    Button(token) {
                        draftText.append(token)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.system(size: 11, design: .monospaced))
                }
            }
            TextEditor(text: $draftText)
                .font(.system(size: 13.5, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor.opacity(0.35)))
            HStack {
                Text("保存后粘贴时自动展开占位符").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("取消") { editingText = false }
                Button("保存修改") {
                    updateText(draftText)
                    editingText = false
                    flashCopied("已保存")
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var imageContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let image = entry.image {
                Image(nsImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onDrag(itemProvider)
            } else {
                ContentUnavailableView("无法预览图片", systemImage: "photo")
            }

            if !entry.detectedBarcodes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("识别到二维码 / 条码", systemImage: "qrcode.viewfinder")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(entry.detectedBarcodes, id: \.self) { payload in
                        HStack(spacing: 8) {
                            Text(verbatim: payload)
                                .font(.system(size: 12.5, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(2)
                            Spacer()
                            if let url = TextTransformer.detectURL(in: payload) {
                                Button {
                                    NSWorkspace.shared.open(url)
                                } label: {
                                    Image(systemName: "arrow.up.right.square")
                                }
                                .buttonStyle(.borderless)
                                .help("在浏览器打开")
                            }
                            Button {
                                copyText(payload)
                                flashCopied("二维码内容")
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            .help("复制二维码内容")
                        }
                    }
                }
                .padding(12)
                .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if isRunningOCR {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在离线识别图片文字…").font(.caption).foregroundStyle(.secondary)
                }
            } else if let ocrText = entry.ocrText, !ocrText.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("已识别文字（OCR）", systemImage: "text.viewfinder")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            copyText(ocrText)
                            flashCopied("OCR 文字")
                        } label: {
                            Label("复制文字", systemImage: "doc.on.doc")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                    }
                    ScrollView {
                        Text(verbatim: ocrText)
                            .font(.system(size: 12.5))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                }
                .padding(12)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func timestampContent(text: String, info: TimestampInspection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: text)
                    .font(.system(size: 24, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
                VStack(alignment: .leading, spacing: 10) {
                    Label(info.isMilliseconds ? "Unix 时间戳（毫秒）" : "Unix 时间戳（秒）", systemImage: "clock.badge.checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    inspectCopyRow(label: "本地时间", value: info.localFormatted)
                    inspectCopyRow(label: "UTC ISO", value: info.iso8601UTC)
                }
                .padding(14)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func jwtContent(text: String, info: JWTInspection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Label("JWT Token 解析", systemImage: "key.horizontal.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if let exp = info.expiresAt {
                        Text(info.isExpired ? "已过期" : "有效至 \(exp.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background((info.isExpired ? Color.red : Color.green).opacity(0.14), in: Capsule())
                            .foregroundStyle(info.isExpired ? .red : .green)
                    }
                }
                jwtSection(title: "Header", json: info.headerJSON)
                jwtSection(title: "Payload", json: info.payloadJSON)
                Text(verbatim: text)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(3)
            }
        }
    }

    private var shareItems: [Any] {
        switch entry.kind {
        case .file:
            return entry.fileURLs
        case .image:
            if let image = entry.image { return [image] }
            return []
        case .link:
            if let url = entry.url { return [url] }
            return [entry.detailText]
        case .text, .color:
            return [entry.detailText]
        }
    }

    private func jwtSection(title: String, json: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    copyText(json)
                    flashCopied("JWT \(title)")
                } label: {
                    Label(L10n.text("复制", en: "Copy"), systemImage: "doc.on.doc").font(.caption)
                }
                .buttonStyle(.borderless)
            }
            Text(SyntaxHighlighter.highlightBlock(json))
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func inspectCopyRow(label: String, value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
            Text(verbatim: value).font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
            Spacer()
            Button {
                copyText(value)
                flashCopied(label)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
        }
    }

    private func codeContent(_ text: String) -> some View {
        let lines = text.components(separatedBy: .newlines)
        let numbered = lines.count > 1 && lines.count <= 500
        return ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 3) {
                if numbered {
                    let gutterWidth = CGFloat(max(2, String(lines.count).count) * 9 + 4)
                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(width: gutterWidth, alignment: .trailing)
                            Text(SyntaxHighlighter.highlightLine(line))
                                .font(.system(size: 13, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                } else {
                    Text(SyntaxHighlighter.highlightBlock(text))
                        .font(.system(size: 13, design: .monospaced))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.07)))
        }
    }

    private var linkContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let url = entry.url {
                HStack(spacing: 12) {
                    Image(systemName: "globe")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(nsColor: ClipboardEntryKind.link.accentColor))
                        .frame(width: 40, height: 40)
                        .background(Color(nsColor: ClipboardEntryKind.link.accentColor).opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(url.host ?? "网页链接").font(.headline)
                        Text(url.scheme?.uppercased() ?? "URL").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("在浏览器打开", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(14)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            ScrollView {
                Text(verbatim: entry.detailText)
                    .font(.system(size: 14, design: .monospaced))
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var colorContent: some View {
        let hex = entry.colorHex ?? entry.detailText
        let formats = TextTransformer.colorFormats(for: hex)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let color = NSColor(hexString: hex) {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color(nsColor: color))
                        .frame(height: 150)
                        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.08)))
                }
                VStack(spacing: 8) {
                    ForEach(formats) { item in
                        HStack(spacing: 10) {
                            Text(item.label)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 56, alignment: .leading)
                            Text(verbatim: item.value)
                                .font(.system(size: 13, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button {
                                copyText(item.value)
                                flashCopied(item.label)
                            } label: {
                                Image(systemName: copiedTag == item.label ? "checkmark" : "doc.on.doc")
                                    .foregroundStyle(copiedTag == item.label ? .green : .secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("复制 \(item.label) 格式")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }
}

private struct SharePickerButton: NSViewRepresentable {
    let items: [Any]

    func makeCoordinator() -> Coordinator { Coordinator(items: items) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Share") ?? NSImage(),
            target: context.coordinator,
            action: #selector(Coordinator.share(_:))
        )
        button.isBordered = false
        button.bezelStyle = .inline
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.items = items
    }

    @MainActor
    final class Coordinator: NSObject {
        var items: [Any]
        init(items: [Any]) { self.items = items }

        @objc func share(_ sender: NSButton) {
            guard !items.isEmpty else { return }
            let picker = NSSharingServicePicker(items: items)
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}
