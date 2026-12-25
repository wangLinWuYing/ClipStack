import AppKit
import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var store: ClipboardStore
    let quick: Bool
    let close: () -> Void
    let openLibrary: () -> Void
    let openQuick: () -> Void
    let openSettings: () -> Void
    let paste: (ClipboardEntry, Bool) -> Void
    let pasteRaw: (String) -> Void
    let pasteNextStack: () -> Void

    @State private var search = ""
    @State private var editing = false
    @State private var kind: ClipboardEntryKind?
    @State private var favoritesOnly = false
    @State private var sourceAppFilter: String?
    @State private var selectedID: UUID?
    @State private var multiSelectedIDs: Set<UUID> = []
    @State private var multiSelectMode = false
    @State private var copiedID: UUID?
    @State private var canPaste = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { quick ? .indigo : .blue }

    var body: some View {
        let entries = store.results(search: search, kind: kind, favoritesOnly: favoritesOnly, sourceApp: sourceAppFilter)
        let index = entries.firstIndex { $0.id == selectedID } ?? 0
        let selected = entries.isEmpty ? nil : entries[index]

        VStack(spacing: 0) {
            if quick {
                header(entries, index: index)
                if store.isPaused {
                    Divider()
                    pausedBanner
                }
                if store.isStackRecording || !store.pasteStack.isEmpty {
                    Divider()
                    pasteStackBar
                }
                Divider()
                results(entries, selected: selected)
                Divider()
                footer(selected, count: entries.count)
            } else {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            header(entries, index: index)
                            if store.isPaused {
                                Divider()
                                pausedBanner
                            }
                            if store.isStackRecording || !store.pasteStack.isEmpty {
                                Divider()
                                pasteStackBar
                            }
                            if multiSelectMode || multiSelectedIDs.count > 1 {
                                Divider()
                                batchActionBar(entries)
                            }
                            results(entries, selected: selected)
                            Divider()
                            libraryStatus(entries.count)
                        }
                        .frame(width: max(356, min(geometry.size.width * 0.42, 520)))
                        .background(.regularMaterial)
                        Divider()
                        VStack(spacing: 0) {
                            if let selected {
                                ClipboardPreview(
                                    entry: selected,
                                    favorite: { store.toggleFavorite(selected) },
                                    delete: { store.delete(selected) },
                                    copyText: { raw in store.copyRawString(raw) },
                                    updateText: { updated in store.updateText(selected, newText: updated) },
                                    updateSnippet: { alias, group in store.updateSnippet(selected, alias: alias, group: group) },
                                    enqueueStack: { store.enqueueToStack(selected) },
                                    canQuickLook: QuickLookCoordinator.shared.canPreview(selected, storage: store.storage),
                                    quickLook: { QuickLookCoordinator.shared.togglePreview(for: selected, storage: store.storage) },
                                    isRunningOCR: store.ocrInProgressIDs.contains(selected.id),
                                    runOCR: { store.runOCR(for: selected) },
                                    itemProvider: { selected.itemProvider(storage: store.storage) }
                                )
                                .id(selected.id)
                                .transition(.opacity)
                            } else {
                                ContentUnavailableView("未选择记录", systemImage: "rectangle.on.rectangle")
                            }
                            Divider()
                            footer(selected, count: entries.count)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .textBackgroundColor))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if quick {
                ZStack {
                    Backdrop()
                    Color(nsColor: .windowBackgroundColor).opacity(0.43)
                    LinearGradient(colors: [.indigo.opacity(0.065), .clear], startPoint: .topLeading, endPoint: .center)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: quick ? 20 : 0, style: .continuous))
        .overlay {
            if quick {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(0.24), lineWidth: 1).allowsHitTesting(false)
            }
        }
        .tint(tint)
        .onAppear { canPaste = store.canPaste }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            canPaste = store.canPaste
        }
        .onChange(of: search) { selectedID = nil }
        .onChange(of: kind) { selectedID = nil }
        .onChange(of: favoritesOnly) { selectedID = nil }
        .onChange(of: sourceAppFilter) { selectedID = nil }
        .task(id: copiedID) {
            guard copiedID != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copiedID = nil }
        }
    }

    private var pausedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash.fill").foregroundStyle(.orange)
            Text("隐身模式已开启 · 暂不记录新复制内容")
                .font(.system(size: 12, weight: .medium))
            Spacer()
            Button("恢复监听") { store.resumeMonitoring() }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.orange)
        }
        .padding(.horizontal, quick ? 20 : 16)
        .padding(.vertical, 7)
        .background(Color.orange.opacity(0.1))
    }

    private func batchActionBar(_ entries: [ClipboardEntry]) -> some View {
        let selectedEntries = entries.filter { multiSelectedIDs.contains($0.id) }
        return HStack(spacing: 8) {
            Text("已选 \(selectedEntries.count) 项")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            if selectedEntries.count >= 2 {
                Menu("合并粘贴") {
                    Button("换行拼接") {
                        pasteRaw(store.mergeEntries(selectedEntries, separator: "\n"))
                        clearMultiSelection()
                    }
                    Button("空格拼接") {
                        pasteRaw(store.mergeEntries(selectedEntries, separator: " "))
                        clearMultiSelection()
                    }
                    Button("逗号拼接") {
                        pasteRaw(store.mergeEntries(selectedEntries, separator: ", "))
                        clearMultiSelection()
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .font(.system(size: 11, weight: .semibold))
            }
            if !selectedEntries.isEmpty {
                Button("入粘贴栈") {
                    selectedEntries.forEach { store.enqueueToStack($0) }
                    clearMultiSelection()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint)

                Button("删除") {
                    store.delete(ids: Set(selectedEntries.map(\.id)))
                    clearMultiSelection()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.red)
            }
            Button("完成") { clearMultiSelection() }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(tint.opacity(0.08))
    }

    private func clearMultiSelection() {
        multiSelectMode = false
        multiSelectedIDs.removeAll()
    }

    private var pasteStackBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(store.isStackRecording ? Color.red : Color.secondary)
                    .frame(width: 7, height: 7)
                Text("粘贴栈 \(store.pasteStack.count)")
                    .font(.system(size: 12, weight: .semibold))
            }
            Button {
                store.stackModeFIFO.toggle()
            } label: {
                Text(store.stackModeFIFO ? "先进先出" : "后进先出")
                    .font(.system(size: 11))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.primary.opacity(0.07), in: Capsule())
            }
            .buttonStyle(.plain)
            .help("切换粘贴栈出栈顺序")

            Spacer(minLength: 0)

            Button {
                store.toggleStackRecording()
            } label: {
                Text(store.isStackRecording ? "暂停录制" : "继续录制")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(store.isStackRecording ? .orange : .secondary)

            if !store.pasteStack.isEmpty {
                Button {
                    pasteNextStack()
                } label: {
                    Text("粘贴下一条 \(store.stackHotKeyShortcut.displayString)")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(.white)
                        .background(tint, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    store.clearPasteStack()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("清空粘贴栈")
            }
        }
        .padding(.horizontal, quick ? 20 : 16)
        .padding(.vertical, 8)
        .background(tint.opacity(0.07))
    }

    private func header(_ entries: [ClipboardEntry], index: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !quick {
                HStack(spacing: 10) {
                    Text("剪贴板历史").font(.system(size: 21, weight: .bold))
                    Spacer()
                    Button {
                        if multiSelectMode {
                            clearMultiSelection()
                        } else {
                            multiSelectMode = true
                        }
                    } label: {
                        Image(systemName: multiSelectMode ? "checklist.checked" : "checklist")
                            .foregroundStyle(multiSelectMode ? tint : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 15))
                    .help("批量多选（也可按住 ⌘/⇧ 点击）")

                    Button {
                        if store.isPaused { store.resumeMonitoring() } else { store.pauseMonitoring(minutes: 5) }
                    } label: {
                        Image(systemName: store.isPaused ? "eye.slash.fill" : "eye.slash")
                            .foregroundStyle(store.isPaused ? .orange : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 15))
                    .help(store.isPaused ? "恢复剪贴板监听" : "隐身模式：暂停监听 5 分钟")

                    Button { store.toggleStackRecording() } label: {
                        Image(systemName: store.isStackRecording ? "square.stack.3d.up.fill" : "square.stack.3d.up")
                            .foregroundStyle(store.isStackRecording ? tint : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 15))
                    .help(store.isStackRecording ? "停止粘贴栈录制" : "开启粘贴栈录制（连续复制并依次粘贴）")

                    Button(action: openSettings) { Image(systemName: "gearshape") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .font(.system(size: 16)).help("设置  ⌘,")
                }
            }
            HStack(spacing: quick ? 12 : 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: quick ? 20 : 14, weight: .medium))
                    .foregroundStyle(editing ? tint : .secondary)
                PanelSearch(text: $search, focused: $editing, quick: quick, move: { step in
                    guard !entries.isEmpty else { return }
                    selectedID = entries[min(max(0, index + step), entries.count - 1)].id
                }, choose: { number, plainText in
                    let target = number ?? index
                    if entries.indices.contains(target) { paste(entries[target], plainText) }
                }, escape: close, quickLook: {
                    if entries.indices.contains(index) {
                        QuickLookCoordinator.shared.togglePreview(for: entries[index], storage: store.storage)
                    }
                })
                .frame(minWidth: 80, maxWidth: .infinity)
                .frame(height: quick ? 27 : 21)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("清空搜索")
                } else if !quick && !editing {
                    KeyCap(label: "⌘ F")
                }
                if quick {
                    Button { store.toggleStackRecording() } label: {
                        Image(systemName: store.isStackRecording ? "square.stack.3d.up.fill" : "square.stack.3d.up")
                            .foregroundStyle(store.isStackRecording ? tint : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(store.isStackRecording ? "停止粘贴栈录制" : "开启粘贴栈录制")
                    quickFilter
                }
            }
            .padding(.horizontal, quick ? 0 : 10)
            .padding(.vertical, quick ? 0 : 7)
            .background {
                if !quick {
                    RoundedRectangle(cornerRadius: 10).fill(.background.opacity(0.8))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(editing ? tint.opacity(0.7) : Color.primary.opacity(0.09)))
                }
            }
            if !quick {
                HStack(spacing: 8) {
                    Picker("类型", selection: $kind) {
                        Text("全部").tag(nil as ClipboardEntryKind?)
                        ForEach(ClipboardEntryKind.allCases) { type in
                            Text(type == .text ? "文本" : type.title).tag(Optional(type))
                        }
                    }
                    .labelsHidden().pickerStyle(.segmented)
                    Spacer(minLength: 0)
                    sourceAppMenu
                    Button { favoritesOnly.toggle() } label: {
                        Image(systemName: favoritesOnly ? "star.fill" : "star")
                            .foregroundStyle(favoritesOnly ? Color.orange : .secondary)
                            .frame(width: 25, height: 23)
                    }
                    .buttonStyle(.plain).help(favoritesOnly ? "显示全部记录" : "仅看收藏")
                }
            }
        }
        .padding(.horizontal, quick ? 22 : 18)
        .padding(.top, quick ? 17 : 20)
        .padding(.bottom, quick ? 17 : 12)
    }

    private var sourceAppMenu: some View {
        let apps = store.availableSourceApps()
        return Menu {
            Button {
                sourceAppFilter = nil
            } label: {
                if sourceAppFilter == nil {
                    Label("全部来源应用", systemImage: "checkmark")
                } else {
                    Text("全部来源应用")
                }
            }
            if !apps.isEmpty {
                Divider()
                ForEach(apps, id: \.self) { app in
                    Button {
                        sourceAppFilter = app
                    } label: {
                        if sourceAppFilter == app {
                            Label(app, systemImage: "checkmark")
                        } else {
                            Text(app)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: sourceAppFilter == nil ? "app.dashed" : "app.fill")
                .foregroundStyle(sourceAppFilter == nil ? Color.secondary : tint)
                .frame(width: 24, height: 23)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(sourceAppFilter.map { "来源筛选：\($0)" } ?? "按来源应用筛选")
    }

    private var quickFilter: some View {
        let apps = store.availableSourceApps()
        return Menu {
            Picker("类型", selection: $kind) {
                Text("全部").tag(nil as ClipboardEntryKind?)
                ForEach(ClipboardEntryKind.allCases) { type in
                    Label(type.title, systemImage: type.icon).tag(Optional(type))
                }
            }
            .pickerStyle(.inline)
            if !apps.isEmpty {
                Divider()
                Menu("来源应用：\(sourceAppFilter ?? "全部")") {
                    Button("全部来源应用") { sourceAppFilter = nil }
                    Divider()
                    ForEach(apps, id: \.self) { app in
                        Button(app) { sourceAppFilter = app }
                    }
                }
            }
            Divider()
            Toggle("仅看收藏", isOn: $favoritesOnly)
        } label: {
            HStack(spacing: 6) {
                if favoritesOnly { Image(systemName: "star.fill").foregroundStyle(.orange) }
                if sourceAppFilter != nil { Image(systemName: "app.fill").font(.caption2).foregroundStyle(tint) }
                Text(kind?.title ?? "全部")
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }

    @ViewBuilder
    private func results(_ entries: [ClipboardEntry], selected: ClipboardEntry?) -> some View {
        if entries.isEmpty {
            ContentUnavailableView {
                Label(store.entries.isEmpty ? "还没有记录" : "未找到记录", systemImage: "doc.text.magnifyingglass")
            } description: {
                Text(store.entries.isEmpty ? "复制的内容会出现在这里" : "试试其他关键词或筛选条件")
            } actions: {
                if !store.entries.isEmpty {
                    Button("查看全部") { search = ""; kind = nil; favoritesOnly = false; sourceAppFilter = nil }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    if !quick && search.isEmpty {
                        let groups = ClipboardStore.groupedByTime(entries)
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(groups, id: \.group) { section in
                                Text(section.group.localizedTitle)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 12)
                                    .padding(.top, section.group == groups.first?.group ? 4 : 10)
                                    .padding(.bottom, 3)
                                ForEach(section.items, id: \.entry.id) { item in
                                    rowView(entry: item.entry, index: item.index, entries: entries, selected: selected)
                                }
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 4)
                    } else {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                rowView(entry: entry, index: index, entries: entries, selected: selected)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, quick ? 8 : 4)
                    }
                }
                .onChange(of: selected?.id) { _, id in
                    guard let id else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                        proxy.scrollTo(id)
                    }
                }
            }
        }
    }

    private func rowView(entry: ClipboardEntry, index: Int, entries: [ClipboardEntry], selected: ClipboardEntry?) -> some View {
        let isMultiChecked = multiSelectedIDs.contains(entry.id)
        return HistoryRow(entry: entry, quick: quick, selected: selected?.id == entry.id || isMultiChecked,
                          multiSelect: !quick && (multiSelectMode || multiSelectedIDs.count > 1),
                          checked: isMultiChecked,
                          number: index < 9 ? index + 1 : nil, tint: tint)
            .id(entry.id)
            .onDrag { entry.itemProvider(storage: store.storage) }
            .onTapGesture(count: 2) { paste(entry, false) }
            .onTapGesture {
                handleRowTap(entry: entry, index: index, entries: entries)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { selectedID = entry.id }
            .contextMenu {
                Button("复制") { copy(entry) }
                Button("粘贴") { paste(entry, false) }
                Button("纯文本粘贴（⇧↩）") { paste(entry, true) }
                if let url = entry.url {
                    Button("在浏览器中打开") { NSWorkspace.shared.open(url) }
                }
                if QuickLookCoordinator.shared.canPreview(entry, storage: store.storage) {
                    Button("快速预览（Space）") {
                        QuickLookCoordinator.shared.togglePreview(for: entry, storage: store.storage)
                    }
                }
                if entry.kind == .image {
                    Button(entry.ocrText == nil ? "识别图片文字（OCR）" : "重新识别图片文字") {
                        store.runOCR(for: entry)
                    }
                }
                if (entry.kind == .text || entry.kind == .link), let text = entry.text, !text.isEmpty {
                    Menu("文本转换并复制") {
                        ForEach(TextTransformer.availableActions(for: text)) { action in
                            Button(action.title) {
                                if let transformed = TextTransformer.apply(action, to: text) {
                                    store.copyRawString(transformed)
                                    copiedID = entry.id
                                }
                            }
                        }
                    }
                }
                Divider()
                Button("加入粘贴栈") { store.enqueueToStack(entry) }
                Button(entry.isFavorite ? "取消收藏" : "收藏") { store.toggleFavorite(entry) }
                Button("删除", role: .destructive) { store.delete(entry) }
            }
    }

    private func handleRowTap(entry: ClipboardEntry, index: Int, entries: [ClipboardEntry]) {
        guard !quick else {
            selectedID = entry.id
            return
        }
        let flags = NSEvent.modifierFlags.intersection([.command, .shift])
        if multiSelectMode || flags.contains(.command) {
            if multiSelectedIDs.contains(entry.id) {
                multiSelectedIDs.remove(entry.id)
            } else {
                multiSelectedIDs.insert(entry.id)
            }
            selectedID = entry.id
        } else if flags.contains(.shift),
                  let anchorID = selectedID,
                  let anchorIdx = entries.firstIndex(where: { $0.id == anchorID }) {
            let lower = min(anchorIdx, index)
            let upper = max(anchorIdx, index)
            for idx in lower...upper {
                multiSelectedIDs.insert(entries[idx].id)
            }
            selectedID = entry.id
        } else {
            multiSelectedIDs.removeAll()
            selectedID = entry.id
        }
    }

    private func libraryStatus(_ count: Int) -> some View {
        HStack(spacing: 6) {
            Text("\(count) 条记录")
            Spacer()
            Button(action: openQuick) {
                HStack(spacing: 6) {
                    Text("快速粘贴")
                    KeyCap(label: store.hotKeyShortcut.displayString)
                }
            }
            .buttonStyle(.plain)
            .help("打开快速粘贴面板")
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 18)
        .frame(height: 56)
    }

    private func copy(_ entry: ClipboardEntry) {
        store.copy(entry)
        copiedID = entry.id
    }

    private func footer(_ selected: ClipboardEntry?, count: Int) -> some View {
        HStack(spacing: 12) {
            if quick {
                Button(action: openLibrary) {
                    Label("管理历史", systemImage: "sidebar.left")
                }
                .help("打开双栏管理窗口")
                Text("\(count) 条").foregroundStyle(.secondary).font(.caption)
            }
            if !canPaste {
                Button(action: openSettings) {
                    Label("启用自动粘贴", systemImage: "lock.open")
                        .font(.system(size: 12)).foregroundStyle(tint)
                }
                .help("尚未开启辅助功能权限，粘贴时将仅复制到剪贴板")
            }
            Spacer(minLength: 0)
            if let entry = selected {
                if quick {
                    Button { store.toggleFavorite(entry) } label: {
                        Image(systemName: entry.isFavorite ? "star.fill" : "star")
                            .foregroundStyle(entry.isFavorite ? Color.orange : .secondary)
                    }
                    .help(entry.isFavorite ? "取消收藏" : "收藏")
                }
                Button { copy(entry) } label: {
                    Label(copiedID == entry.id ? "已复制" : "复制",
                          systemImage: copiedID == entry.id ? "checkmark" : "doc.on.doc")
                }
                Button { paste(entry, false) } label: {
                    HStack(spacing: 7) {
                        Text(canPaste ? "粘贴" : "复制并返回")
                        Image(systemName: "return").font(.caption.bold())
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 31)
                    .foregroundStyle(.white).background(tint.gradient, in: Capsule())
                }
                .help(canPaste ? "粘贴到上一个应用（⇧↩ 纯文本粘贴）" : "复制并返回上一个应用，按 ⌘V 粘贴")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, quick ? 20 : 22)
        .frame(height: quick ? 52 : 56)
        .frame(maxWidth: .infinity)
    }
}

private struct HistoryRow: View {
    let entry: ClipboardEntry
    let quick: Bool
    let selected: Bool
    var multiSelect: Bool = false
    var checked: Bool = false
    let number: Int?
    let tint: Color
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 11) {
            if multiSelect {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? tint : .secondary)
                    .font(.system(size: 15))
            }
            EntryIcon(entry: entry, size: quick ? 29 : 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let alias = entry.alias, !alias.isEmpty {
                        Text("#\(alias)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(tint.opacity(0.14), in: Capsule())
                            .foregroundStyle(tint)
                            .fixedSize()
                    }
                    Text(verbatim: String(entry.preview.prefix(180)))
                        .font(.system(size: 14, weight: selected ? .semibold : .regular))
                        .lineLimit(1).truncationMode(.tail)
                }
                if !quick {
                    HStack(spacing: 6) {
                        Text(entry.sourceApp ?? entry.kind.title)
                        if let group = entry.snippetGroup, !group.isEmpty {
                            Text("· \(group)")
                        }
                    }
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if entry.isFavorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.orange) }
            if quick, let source = entry.sourceApp {
                Text(source).lineLimit(1).frame(maxWidth: 100, alignment: .trailing)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text(entry.createdAt, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
            KeyCap(label: number.map(String.init) ?? "", tint: selected ? tint : nil)
                .opacity(number == nil ? 0 : 1)
        }
        .padding(.horizontal, 12)
        .frame(height: quick ? 47 : 43)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? tint.opacity(0.14) : Color.primary.opacity(hovered ? 0.055 : 0))
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct KeyCap: View {
    let label: String
    var tint: Color? = nil

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(tint == nil ? Color.secondary : .white)
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
            .background(tint ?? Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 5))
            .fixedSize()
    }
}

private struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
