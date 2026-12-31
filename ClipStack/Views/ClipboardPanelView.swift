import AppKit
import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var store: ClipboardStore
    let quick: Bool
    let close: () -> Void
    let openLibrary: () -> Void
    let openQuick: () -> Void
    let openSettings: () -> Void
    var openInsights: () -> Void = {}
    let paste: (ClipboardEntry, Bool) -> Void
    let pasteRaw: (String) -> Void
    let pasteNextStack: () -> Void
    var onQuickPreviewToggle: ((Bool) -> Void)? = nil

    @State private var search = ""
    @State private var editing = false
    @State private var kind: ClipboardEntryKind?
    @State private var favoritesOnly = false
    @State private var sourceAppFilter: String?
    @State private var selectedGroup: String?
    @State private var selectedID: UUID?
    @State private var multiSelectedIDs: Set<UUID> = []
    @State private var multiSelectMode = false
    @State private var diffPair: (ClipboardEntry, ClipboardEntry)?
    @State private var showQuickPreview = false
    @State private var showActionPalette = false
    @State private var editingImageEntry: ClipboardEntry?
    @State private var copiedID: UUID?
    @State private var canPaste = false
    @AppStorage("clipstack.libraryGridMode") private var gridMode = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { store.accentPalette.tintColor(quick: quick) }

    var body: some View {
        let entries = store.results(
            search: search,
            kind: kind,
            favoritesOnly: favoritesOnly,
            sourceApp: sourceAppFilter,
            group: selectedGroup
        )
        let index = entries.firstIndex { $0.id == selectedID } ?? 0
        let selected = entries.isEmpty ? nil : entries[index]

        VStack(spacing: 0) {
            if quick {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        header(entries, index: index)
                        if let activeProject = store.activeSuiteProjectName, !activeProject.isEmpty {
                            Divider()
                            suiteProjectBanner(activeProject)
                        }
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
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if showQuickPreview, let selected {
                        Divider()
                        QuickMiniPreview(entry: selected)
                            .frame(width: 280)
                            .background(Color(nsColor: .textBackgroundColor).opacity(0.65))
                    }
                }
            } else {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            header(entries, index: index)
                            if let activeProject = store.activeSuiteProjectName, !activeProject.isEmpty {
                                Divider()
                                suiteProjectBanner(activeProject)
                            }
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
                            if let pair = diffPair {
                                DiffPreviewView(
                                    first: pair.0,
                                    second: pair.1,
                                    onCopyDiff: { diffText in store.copyRawString(diffText) },
                                    onClose: { diffPair = nil }
                                )
                            } else if let selected {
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
                                    itemProvider: { selected.itemProvider(storage: store.storage) },
                                    aiConfig: store.aiConfig,
                                    customScripts: store.customScripts,
                                    unlockedText: store.unlockedVaultTexts[selected.id],
                                    onLock: { store.lockEntry(selected) },
                                    onUnlock: { await store.unlockEntryWithAuth(selected) },
                                    onRelock: { store.relockEntry(selected.id) },
                                    onRemoveLock: { await store.removeLockWithAuth(selected) },
                                    onToggleBurn: { store.toggleBurnAfterPaste(selected) },
                                    onCopyImage: { edited in store.copyImage(edited) },
                                    onUpdateImage: { edited in store.updateImage(selected, newImage: edited) },
                                    onPasteImage: { edited in
                                        if let saved = store.saveGeneratedImage(edited, sourceApp: selected.sourceApp ?? "ClipStack") {
                                            paste(saved, false)
                                        } else {
                                            store.copyImage(edited)
                                            close()
                                        }
                                    },
                                    onPin: {
                                        PinWindowController.shared.pin(selected, storage: store.storage) {
                                            store.copy(selected)
                                        }
                                    }
                                )
                                .id(selected.id)
                                .transition(.opacity)
                            } else {
                                ContentUnavailableView(L10n.text("未选择记录", en: "No Selection"), systemImage: "rectangle.on.rectangle")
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
        .overlay {
            if showActionPalette, let selected {
                ActionPaletteView(
                    actions: buildPaletteActions(for: selected),
                    tint: tint,
                    onDismiss: { showActionPalette = false }
                )
            }
        }
        .sheet(item: $editingImageEntry) { targetEntry in
            if let img = targetEntry.image {
                ImageEditorSheet(
                    originalImage: img,
                    onCopyImage: { edited in
                        store.copyImage(edited)
                        copiedID = targetEntry.id
                    },
                    onSaveImage: { edited in
                        store.updateImage(targetEntry, newImage: edited)
                        copiedID = targetEntry.id
                    },
                    onPasteImage: { edited in
                        if let saved = store.saveGeneratedImage(edited, sourceApp: targetEntry.sourceApp ?? "ClipStack") {
                            paste(saved, false)
                        } else {
                            store.copyImage(edited)
                            close()
                        }
                    }
                )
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
        .onChange(of: selectedGroup) { selectedID = nil }
        .onChange(of: store.pendingSearchQuery, initial: true) { _, pending in
            guard !quick, let pending else { return }
            search = pending
            store.pendingSearchQuery = nil
        }
        .onChange(of: store.entriesRevision) { _, _ in
            guard let pair = diffPair else { return }
            let has0 = store.entries.contains { $0.id == pair.0.id }
            let has1 = store.entries.contains { $0.id == pair.1.id }
            if !has0 || !has1 {
                diffPair = nil
            }
        }
        .task(id: copiedID) {
            guard copiedID != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copiedID = nil }
        }
    }

    private func quickPill(_ title: String, icon: String? = nil, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
            }
            .foregroundStyle(active ? Color.white : Color.primary.opacity(0.78))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(active ? tint : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func suiteProjectBanner(_ projectName: String) -> some View {
        let matchedGroup = store.matchingSnippetGroup(for: projectName)
        let isFilteringGroup = matchedGroup != nil && selectedGroup == matchedGroup
        let isSearchingProject = matchedGroup == nil && search == projectName
        return HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .font(.system(size: 11))
                .foregroundStyle(tint)
            Button {
                LocalSuiteBridge.openWorkbench(projectName: projectName)
            } label: {
                HStack(spacing: 3) {
                    Text(L10n.text("工作台：\(projectName)", en: "Workbench: \(projectName)"))
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .help(L10n.text("在素序工作台打开此项目", en: "Open project in Personal Workbench"))
            Spacer()
            if let group = matchedGroup {
                Button(isFilteringGroup
                       ? L10n.text("取消分组筛选", en: "Clear Group")
                       : L10n.text("看「\(group)」分组", en: "Group: \(group)")) {
                    selectedGroup = isFilteringGroup ? nil : group
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            } else {
                Button(isSearchingProject
                       ? L10n.text("清空筛选", en: "Clear")
                       : L10n.text("筛相关素材", en: "Filter")) {
                    search = isSearchingProject ? "" : projectName
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            }
            Button {
                store.activeSuiteProjectName = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(L10n.text("隐藏工作台项目提示", en: "Dismiss Workbench project context"))
        }
        .padding(.horizontal, quick ? 20 : 16)
        .padding(.vertical, 6)
        .background(tint.opacity(0.08))
    }

    private var pausedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash.fill").foregroundStyle(.orange)
            Text(L10n.text("隐身模式已开启 · 暂不记录新复制内容", en: "Incognito Mode · Clipboard paused"))
                .font(.system(size: 12, weight: .medium))
            Spacer()
            Button(L10n.text("恢复监听", en: "Resume")) { store.resumeMonitoring() }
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
        let selectedImages = selectedEntries.filter { $0.kind == .image && !$0.isLocked }.compactMap(\.image)
        return HStack(spacing: 8) {
            Text(L10n.text("已选 \(selectedEntries.count) 项", en: "\(selectedEntries.count) selected"))
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            if selectedImages.count >= 2 && selectedImages.count <= 6 {
                Button(L10n.text("拼成长图", en: "Stitch Vertical")) {
                    if let stitched = ImageEditorEngine.stitchVertical(images: selectedImages) {
                        _ = store.saveGeneratedImage(stitched, sourceApp: "ClipStack 拼图")
                        HUDPanelController.shared.show(
                            icon: "rectangle.split.1x2.fill",
                            title: L10n.text("已拼合 \(selectedImages.count) 张长图并复制", en: "Stitched \(selectedImages.count) images"),
                            subtitle: L10n.text("已存入历史顶部，可直接 ⌘V 粘贴", en: "Saved & copied"),
                            tint: .indigo
                        )
                    }
                    clearMultiSelection()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(red: 0.784, green: 0.235, blue: 0.180))

                Button(L10n.text("并排对比", en: "Side by Side")) {
                    if let stitched = ImageEditorEngine.stitchHorizontal(images: selectedImages) {
                        _ = store.saveGeneratedImage(stitched, sourceApp: "ClipStack 对比")
                        HUDPanelController.shared.show(
                            icon: "rectangle.split.2x1.fill",
                            title: L10n.text("已生成 \(selectedImages.count) 图并排对比并复制", en: "Side-by-side ready"),
                            subtitle: L10n.text("已存入历史顶部，可直接 ⌘V 粘贴", en: "Saved & copied"),
                            tint: .indigo
                        )
                    }
                    clearMultiSelection()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            }
            if selectedEntries.count == 2 && selectedEntries.allSatisfy({ $0.kind != .image && $0.kind != .file }) {
                Button(L10n.text("对比差异", en: "Diff")) {
                    diffPair = (selectedEntries[1], selectedEntries[0])
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.purple)
            }
            if selectedEntries.count >= 2 {
                Menu(L10n.text("合并粘贴", en: "Merge Paste")) {
                    Button(L10n.text("换行拼接", en: "Join with Newlines")) {
                        pasteRaw(store.mergeEntries(selectedEntries, separator: "\n"))
                        clearMultiSelection()
                    }
                    Button(L10n.text("空格拼接", en: "Join with Spaces")) {
                        pasteRaw(store.mergeEntries(selectedEntries, separator: " "))
                        clearMultiSelection()
                    }
                    Button(L10n.text("逗号拼接", en: "Join with Commas")) {
                        pasteRaw(store.mergeEntries(selectedEntries, separator: ", "))
                        clearMultiSelection()
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .font(.system(size: 11, weight: .semibold))
            }
            if !selectedEntries.isEmpty {
                Button(L10n.text("入粘贴栈", en: "Stack")) {
                    selectedEntries.forEach { store.enqueueToStack($0) }
                    clearMultiSelection()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint)

                Button(L10n.text("删除", en: "Delete")) {
                    store.delete(ids: Set(selectedEntries.map(\.id)))
                    clearMultiSelection()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.red)
            }
            Button(L10n.text("完成", en: "Done")) { clearMultiSelection() }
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
        diffPair = nil
    }

    private var pasteStackBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(store.isStackRecording ? Color.red : Color.secondary)
                    .frame(width: 7, height: 7)
                Text(L10n.text("粘贴栈 \(store.pasteStack.count)", en: "Stack \(store.pasteStack.count)"))
                    .font(.system(size: 12, weight: .semibold))
            }
            Button {
                store.stackModeFIFO.toggle()
            } label: {
                Text(store.stackModeFIFO ? L10n.text("先进先出", en: "FIFO") : L10n.text("后进先出", en: "LIFO"))
                    .font(.system(size: 11))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.primary.opacity(0.07), in: Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.text("切换粘贴栈出栈顺序", en: "Toggle FIFO / LIFO order"))

            Spacer(minLength: 0)

            Button {
                store.toggleStackRecording()
            } label: {
                Text(store.isStackRecording ? L10n.text("暂停录制", en: "Stop") : L10n.text("继续录制", en: "Record"))
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(store.isStackRecording ? .orange : .secondary)

            if !store.pasteStack.isEmpty {
                Button {
                    pasteNextStack()
                } label: {
                    Text(L10n.text("粘贴下一条 \(store.stackHotKeyShortcut.displayString)", en: "Paste Next \(store.stackHotKeyShortcut.displayString)"))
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
                .help(L10n.text("清空粘贴栈", en: "Clear Paste Stack"))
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
                    Text(L10n.text("剪贴板历史", en: "Clipboard History")).font(.system(size: 21, weight: .bold))
                    Spacer()
                    Button {
                        gridMode.toggle()
                    } label: {
                        Image(systemName: gridMode ? "list.bullet" : "square.grid.2x2")
                            .foregroundStyle(gridMode ? tint : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 14.5))
                    .help(gridMode ? L10n.text("切换为列表视图", en: "Switch to List View") : L10n.text("切换为卡片流视图", en: "Switch to Card Grid View"))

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
                    .help(L10n.text("批量多选（也可按住 ⌘/⇧ 点击）", en: "Multi-select (or ⌘/⇧ + Click)"))

                    Button {
                        if store.isPaused { store.resumeMonitoring() } else { store.pauseMonitoring(minutes: 5) }
                    } label: {
                        Image(systemName: store.isPaused ? "eye.slash.fill" : "eye.slash")
                            .foregroundStyle(store.isPaused ? .orange : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 15))
                    .help(store.isPaused ? L10n.text("恢复剪贴板监听", en: "Resume Monitoring") : L10n.text("隐身模式：暂停监听 5 分钟", en: "Incognito: Pause 5m"))

                    Button { store.toggleStackRecording() } label: {
                        Image(systemName: store.isStackRecording ? "square.stack.3d.up.fill" : "square.stack.3d.up")
                            .foregroundStyle(store.isStackRecording ? tint : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 15))
                    .help(store.isStackRecording ? L10n.text("停止粘贴栈录制", en: "Stop Paste Stack") : L10n.text("开启粘贴栈录制（连续复制并依次粘贴）", en: "Start Paste Stack Recording"))

                    Button(action: openInsights) { Image(systemName: "chart.bar.xaxis") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .font(.system(size: 15))
                        .accessibilityLabel(L10n.text("存储与使用洞察", en: "Storage Insights"))
                        .help(L10n.text("存储与使用洞察", en: "Storage Insights"))

                    Button(action: openSettings) { Image(systemName: "gearshape") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .font(.system(size: 16))
                        .accessibilityLabel(L10n.text("设置", en: "Settings"))
                        .help(L10n.text("设置  ⌘,", en: "Settings  ⌘,"))
                }
            }
            HStack(spacing: quick ? 12 : 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: quick ? 20 : 14, weight: .medium))
                    .foregroundStyle(editing ? tint : .secondary)
                PanelSearch(text: $search, focused: $editing, quick: quick, isSuspended: showActionPalette, move: { step in
                    guard !entries.isEmpty else { return }
                    selectedID = entries[min(max(0, index + step), entries.count - 1)].id
                }, choose: { number, plainText in
                    let target = number ?? index
                    if entries.indices.contains(target) { paste(entries[target], plainText) }
                }, escape: close, quickLook: {
                    if entries.indices.contains(index) {
                        QuickLookCoordinator.shared.togglePreview(for: entries[index], storage: store.storage)
                    }
                }, deleteSelected: {
                    if entries.indices.contains(index) {
                        store.delete(entries[index])
                    }
                }, toggleFavoriteSelected: {
                    if entries.indices.contains(index) {
                        store.toggleFavorite(entries[index])
                    }
                }, selectBoard: { boardIdx in
                    let groups = store.availableSnippetGroups()
                    if boardIdx == 0 {
                        favoritesOnly = false
                        selectedGroup = nil
                    } else if boardIdx == 1 {
                        favoritesOnly = true
                        selectedGroup = nil
                    } else {
                        let gIdx = boardIdx - 2
                        if groups.indices.contains(gIdx) {
                            favoritesOnly = false
                            selectedGroup = groups[gIdx]
                        }
                    }
                }, toggleQuickPreview: {
                    showQuickPreview.toggle()
                    onQuickPreviewToggle?(showQuickPreview)
                }, openActionPalette: {
                    if !entries.isEmpty {
                        showActionPalette.toggle()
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
                    Button {
                        showQuickPreview.toggle()
                        onQuickPreviewToggle?(showQuickPreview)
                    } label: {
                        Image(systemName: showQuickPreview ? "sidebar.right" : "sidebar.trailing")
                            .foregroundStyle(showQuickPreview ? tint : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.text("展开 / 收起预览抽屉（Tab）", en: "Toggle Preview Drawer (Tab)"))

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
            if quick {
                HStack(spacing: 6) {
                    let isAll = kind == nil && !favoritesOnly && selectedGroup == nil
                    let isCards = selectedGroup == "常用信息卡"
                    let isImages = kind == .image && !favoritesOnly && selectedGroup == nil
                    let isFav = favoritesOnly && kind == nil && selectedGroup == nil
                    quickPill(L10n.text("全部", en: "All"), active: isAll) {
                        kind = nil; favoritesOnly = false; selectedGroup = nil
                    }
                    quickPill(L10n.text("信息卡", en: "Cards"), icon: "rectangle.stack.badge.person.crop", active: isCards) {
                        kind = nil; favoritesOnly = false; selectedGroup = isCards ? nil : "常用信息卡"
                    }
                    quickPill(L10n.text("截图", en: "Images"), icon: "photo", active: isImages) {
                        favoritesOnly = false; selectedGroup = nil; kind = isImages ? nil : .image
                    }
                    quickPill(L10n.text("收藏", en: "Pinned"), icon: "star.fill", active: isFav) {
                        kind = nil; selectedGroup = nil; favoritesOnly = !isFav
                    }
                    Spacer()
                    if isCards && store.results(search: "", kind: nil, favoritesOnly: false, sourceApp: nil, group: "常用信息卡").isEmpty {
                        Button(L10n.text("+ 导入示例卡", en: "+ Starter Cards")) {
                            _ = store.seedStarterInfoCards()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                    }
                }
                .padding(.top, 2)
            }
            if !quick {
                HStack(spacing: 8) {
                    Picker(L10n.text("类型", en: "Kind"), selection: $kind) {
                        Text(L10n.text("全部", en: "All")).tag(nil as ClipboardEntryKind?)
                        ForEach(ClipboardEntryKind.allCases) { type in
                            Text(type == .text ? L10n.text("文本", en: "Text") : type.title).tag(Optional(type))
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
                    .buttonStyle(.plain).help(favoritesOnly ? L10n.text("显示全部记录", en: "Show All") : L10n.text("仅看收藏", en: "Favorites Only"))
                }
                let groups = store.availableSnippetGroups()
                if !groups.isEmpty {
                    pinboardBar(groups: groups)
                }
            }
        }
        .padding(.horizontal, quick ? 22 : 18)
        .padding(.top, quick ? 17 : 20)
        .padding(.bottom, quick ? 17 : 12)
    }

    private func pinboardBar(groups: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                boardPill(
                    title: L10n.text("全部", en: "All"),
                    icon: "tray.full",
                    active: selectedGroup == nil && !favoritesOnly
                ) {
                    selectedGroup = nil
                    favoritesOnly = false
                }
                boardPill(
                    title: L10n.text("收藏", en: "Starred"),
                    icon: "star.fill",
                    active: selectedGroup == nil && favoritesOnly
                ) {
                    selectedGroup = nil
                    favoritesOnly = true
                }
                ForEach(groups, id: \.self) { group in
                    boardPill(
                        title: group,
                        icon: "folder.fill",
                        active: selectedGroup == group
                    ) {
                        favoritesOnly = false
                        selectedGroup = (selectedGroup == group) ? nil : group
                    }
                }
            }
        }
    }

    private func boardPill(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10))
                Text(title).font(.system(size: 11.5, weight: active ? .semibold : .medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(active ? .white : .secondary)
            .background(active ? tint : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var sourceAppMenu: some View {
        let apps = store.availableSourceApps()
        return Menu {
            Button {
                sourceAppFilter = nil
            } label: {
                if sourceAppFilter == nil {
                    Label(L10n.text("全部来源应用", en: "All Apps"), systemImage: "checkmark")
                } else {
                    Text(L10n.text("全部来源应用", en: "All Apps"))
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
        .help(sourceAppFilter.map { L10n.text("来源筛选：\($0)", en: "App: \($0)") } ?? L10n.text("按来源应用筛选", en: "Filter by Source App"))
    }

    private var quickFilter: some View {
        let apps = store.availableSourceApps()
        return Menu {
            Picker(L10n.text("类型", en: "Kind"), selection: $kind) {
                Text(L10n.text("全部", en: "All")).tag(nil as ClipboardEntryKind?)
                ForEach(ClipboardEntryKind.allCases) { type in
                    Label(type.title, systemImage: type.icon).tag(Optional(type))
                }
            }
            .pickerStyle(.inline)
            if !apps.isEmpty {
                Divider()
                Menu(L10n.text("来源应用：\(sourceAppFilter ?? "全部")", en: "App: \(sourceAppFilter ?? "All")")) {
                    Button(L10n.text("全部来源应用", en: "All Apps")) { sourceAppFilter = nil }
                    Divider()
                    ForEach(apps, id: \.self) { app in
                        Button(app) { sourceAppFilter = app }
                    }
                }
            }
            Divider()
            Toggle(L10n.text("仅看收藏", en: "Favorites Only"), isOn: $favoritesOnly)
        } label: {
            HStack(spacing: 6) {
                if favoritesOnly { Image(systemName: "star.fill").foregroundStyle(.orange) }
                if sourceAppFilter != nil { Image(systemName: "app.fill").font(.caption2).foregroundStyle(tint) }
                Text(kind?.title ?? L10n.text("全部", en: "All"))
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
                Label(
                    store.entries.isEmpty ? L10n.text("还没有记录", en: "No Clipboard History") : L10n.text("未找到记录", en: "No Matching Items"),
                    systemImage: "doc.text.magnifyingglass"
                )
            } description: {
                Text(store.entries.isEmpty ? L10n.text("复制的内容会出现在这里", en: "Copied items will appear here") : L10n.text("试试其他关键词或筛选条件", en: "Try a different keyword or filter"))
            } actions: {
                if !store.entries.isEmpty {
                    Button(L10n.text("查看全部", en: "Show All")) {
                        search = ""; kind = nil; favoritesOnly = false; sourceAppFilter = nil; selectedGroup = nil
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    if !quick && gridMode {
                        let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                        LazyVGrid(columns: cols, spacing: 8) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                cardView(entry: entry, index: index, entries: entries, selected: selected)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                    } else if !quick && search.isEmpty {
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

    private func cardView(entry: ClipboardEntry, index: Int, entries: [ClipboardEntry], selected: ClipboardEntry?) -> some View {
        let isMultiChecked = multiSelectedIDs.contains(entry.id)
        return GridHistoryCard(
            entry: entry,
            selected: selected?.id == entry.id || isMultiChecked,
            tint: tint
        )
        .id(entry.id)
        .onDrag { entry.itemProvider(storage: store.storage) }
        .onTapGesture(count: 2) { paste(entry, false) }
        .onTapGesture {
            handleRowTap(entry: entry, index: index, entries: entries)
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { selectedID = entry.id }
        .contextMenu {
            Button(L10n.text("复制", en: "Copy")) { copy(entry) }
            Button(L10n.text("粘贴", en: "Paste")) { paste(entry, false) }
            Button(L10n.text("纯文本粘贴（⇧↩）", en: "Paste Plain Text (⇧↩)")) { paste(entry, true) }
            if !entry.isLocked {
                Button(L10n.text("贴在屏幕上（置顶浮窗）", en: "Pin to Screen (Floating)")) {
                    PinWindowController.shared.pin(entry, storage: store.storage) {
                        store.copy(entry)
                    }
                }
            }
            Divider()
            Button(L10n.text("删除", en: "Delete"), role: .destructive) { store.delete(entry) }
        }
    }

    private func rowView(entry: ClipboardEntry, index: Int, entries: [ClipboardEntry], selected: ClipboardEntry?) -> some View {
        let isMultiChecked = multiSelectedIDs.contains(entry.id)
        return HistoryRow(entry: entry, quick: quick, selected: selected?.id == entry.id || isMultiChecked,
                          multiSelect: !quick && (multiSelectMode || multiSelectedIDs.count > 1),
                          checked: isMultiChecked,
                          density: store.listDensity,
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
                Button(L10n.text("复制", en: "Copy")) { copy(entry) }
                Button(L10n.text("粘贴", en: "Paste")) { paste(entry, false) }
                Button(L10n.text("纯文本粘贴（⇧↩）", en: "Paste Plain Text (⇧↩)")) { paste(entry, true) }
                if let url = entry.url {
                    Button(L10n.text("在浏览器中打开", en: "Open in Browser")) { NSWorkspace.shared.open(url) }
                }
                if QuickLookCoordinator.shared.canPreview(entry, storage: store.storage) {
                    Button(L10n.text("快速预览（Space）", en: "Quick Look (Space)")) {
                        QuickLookCoordinator.shared.togglePreview(for: entry, storage: store.storage)
                    }
                }
                if !entry.isLocked {
                    Button(L10n.text("贴在屏幕上（置顶浮窗）", en: "Pin to Screen (Floating)")) {
                        PinWindowController.shared.pin(entry, storage: store.storage) {
                            store.copy(entry)
                        }
                    }
                }
                if entry.kind == .image {
                    Button(entry.ocrText == nil ? L10n.text("识别图片文字（OCR）", en: "Recognize Text (OCR)") : L10n.text("重新识别图片文字", en: "Re-run OCR")) {
                        store.runOCR(for: entry)
                    }
                }
                if (entry.kind == .text || entry.kind == .link), let text = entry.text, !text.isEmpty, !entry.isLocked {
                    Menu(L10n.text("文本转换并复制", en: "Transform & Copy")) {
                        ForEach(TextTransformer.availableActions(for: text)) { action in
                            Button(action.title) {
                                if let transformed = TextTransformer.apply(action, to: text) {
                                    store.copyRawString(transformed)
                                    copiedID = entry.id
                                }
                            }
                        }
                        if !store.customScripts.isEmpty {
                            Divider()
                            ForEach(store.customScripts) { script in
                                Button(script.name) {
                                    let cmd = script.command
                                    Task {
                                        let out = try? await Task.detached(priority: .userInitiated) {
                                            try CustomScriptRunner.run(command: cmd, input: text)
                                        }.value
                                        if let out {
                                            store.copyRawString(out)
                                            copiedID = entry.id
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Divider()
                if !entry.isLocked && (entry.kind == .text || entry.kind == .link || entry.kind == .color) {
                    Button(L10n.text("移入加密保险箱（Touch ID）", en: "Lock in Vault (Touch ID)")) {
                        store.lockEntry(entry)
                    }
                }
                Button(entry.burnAfterPaste ? L10n.text("取消阅后即焚", en: "Disable Burn After Paste") : L10n.text("设为阅后即焚", en: "Burn After Paste")) {
                    store.toggleBurnAfterPaste(entry)
                }
                Button(L10n.text("加入粘贴栈", en: "Add to Paste Stack")) { store.enqueueToStack(entry) }
                Button(entry.isFavorite ? L10n.text("取消收藏", en: "Unfavorite") : L10n.text("收藏", en: "Favorite")) { store.toggleFavorite(entry) }
                Button(L10n.text("删除", en: "Delete"), role: .destructive) { store.delete(entry) }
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
        } else if flags.contains(.shift) {
            let anchorIdx = selectedID.flatMap { anchorID in
                entries.firstIndex(where: { $0.id == anchorID })
            } ?? 0
            let lower = min(anchorIdx, index)
            let upper = max(anchorIdx, index)
            for idx in lower...upper {
                multiSelectedIDs.insert(entries[idx].id)
            }
            selectedID = entry.id
        } else {
            multiSelectedIDs.removeAll()
            diffPair = nil
            selectedID = entry.id
        }
    }

    private func libraryStatus(_ count: Int) -> some View {
        HStack(spacing: 6) {
            Text(L10n.text("\(count) 条记录", en: "\(count) items"))
            Spacer()
            Button(action: openQuick) {
                HStack(spacing: 6) {
                    Text(L10n.text("快速粘贴", en: "Quick Paste"))
                    KeyCap(label: store.hotKeyShortcut.displayString)
                }
            }
            .buttonStyle(.plain)
            .help(L10n.text("打开快速粘贴面板", en: "Open Quick Paste Panel"))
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
                    Label(L10n.text("管理历史", en: "Library"), systemImage: "sidebar.left")
                }
                .help(L10n.text("打开双栏管理窗口", en: "Open Dual-Pane Library"))
                Text(L10n.text("\(count) 条", en: "\(count)")).foregroundStyle(.secondary).font(.caption)
            }
            if !canPaste {
                Button(action: openSettings) {
                    Label(L10n.text("启用自动粘贴", en: "Enable Auto-Paste"), systemImage: "lock.open")
                        .font(.system(size: 12)).foregroundStyle(tint)
                }
                .help(L10n.text("尚未开启辅助功能权限，粘贴时将仅复制到剪贴板", en: "Grant Accessibility permission for automatic pasting"))
            }
            Spacer(minLength: 0)
            if let entry = selected {
                if quick {
                    Button { store.toggleFavorite(entry) } label: {
                        Image(systemName: entry.isFavorite ? "star.fill" : "star")
                            .foregroundStyle(entry.isFavorite ? Color.orange : .secondary)
                    }
                    .help(entry.isFavorite ? L10n.text("取消收藏", en: "Unfavorite") : L10n.text("收藏", en: "Favorite"))
                }
                Button { showActionPalette = true } label: {
                    HStack(spacing: 4) {
                        Text(L10n.text("动作", en: "Actions"))
                        KeyCap(label: "⌘ K")
                    }
                }
                .help(L10n.text("打开命令动作面板（⌘K）", en: "Open Action Palette (⌘K)"))
                Button { copy(entry) } label: {
                    Label(
                        copiedID == entry.id ? L10n.text("已复制", en: "Copied") : L10n.text("复制", en: "Copy"),
                        systemImage: copiedID == entry.id ? "checkmark" : "doc.on.doc"
                    )
                }
                Button { paste(entry, false) } label: {
                    HStack(spacing: 7) {
                        Text(canPaste ? L10n.text("粘贴", en: "Paste") : L10n.text("复制并返回", en: "Copy & Return"))
                        Image(systemName: "return").font(.caption.bold())
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 31)
                    .foregroundStyle(.white).background(tint.gradient, in: Capsule())
                }
                .help(canPaste ? L10n.text("粘贴到上一个应用（⇧↩ 纯文本粘贴）", en: "Paste into previous app (⇧↩ for plain text)") : L10n.text("复制并返回上一个应用，按 ⌘V 粘贴", en: "Copy and return to previous app, press ⌘V"))
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, quick ? 20 : 22)
        .frame(height: quick ? 52 : 56)
        .frame(maxWidth: .infinity)
    }

    private func buildPaletteActions(for entry: ClipboardEntry) -> [PaletteActionItem] {
        var items: [PaletteActionItem] = [
            PaletteActionItem(
                id: "paste",
                title: canPaste ? L10n.text("粘贴到上一个应用", en: "Paste into Previous App") : L10n.text("复制并返回", en: "Copy & Return"),
                icon: "return",
                shortcut: "↩",
                keywords: "paste apply insert"
            ) { paste(entry, false) },
            PaletteActionItem(
                id: "paste-plain",
                title: L10n.text("纯文本粘贴", en: "Paste as Plain Text"),
                icon: "text.alignleft",
                shortcut: "⇧↩",
                keywords: "plain text strip format"
            ) { paste(entry, true) },
            PaletteActionItem(
                id: "copy",
                title: L10n.text("仅复制到剪贴板", en: "Copy to Clipboard"),
                icon: "doc.on.doc",
                keywords: "copy clipboard"
            ) { copy(entry) }
        ]

        if !entry.isLocked {
            items.append(PaletteActionItem(
                id: "pin",
                title: L10n.text("贴在屏幕上（置顶浮窗）", en: "Pin to Screen (Floating Window)"),
                subtitle: L10n.text("保持置顶，支持透明度调节与拖拽", en: "Always-on-top floating window"),
                icon: "pin.fill",
                keywords: "pin float sticky snipaste screen"
            ) {
                PinWindowController.shared.pin(entry, storage: store.storage) {
                    store.copy(entry)
                }
            })
        }

        if QuickLookCoordinator.shared.canPreview(entry, storage: store.storage) {
            items.append(PaletteActionItem(
                id: "quicklook",
                title: L10n.text("快速预览（Quick Look）", en: "Quick Look Preview"),
                icon: "eye",
                shortcut: "Space",
                keywords: "preview quicklook space"
            ) {
                QuickLookCoordinator.shared.togglePreview(for: entry, storage: store.storage)
            })
        }

        if let url = entry.url {
            items.append(PaletteActionItem(
                id: "open-url",
                title: L10n.text("在浏览器中打开链接", en: "Open Link in Browser"),
                subtitle: url.absoluteString,
                icon: "safari",
                keywords: "open url link browser safari"
            ) {
                NSWorkspace.shared.open(url)
            })
        }

        if entry.kind == .image {
            items.append(PaletteActionItem(
                id: "edit-image",
                title: L10n.text("编辑 / 标注 / 自动打码截图", en: "Edit / Annotate / Auto-Redact Screenshot"),
                subtitle: L10n.text("自动识别隐私文字打码、箭头、步骤圈与 3:4 / 2.35:1 套壳", en: "Auto privacy mosaic, arrows, steps & framing"),
                icon: "wand.and.stars",
                keywords: "edit image mosaic blur redact arrow beautify 截图 打码 美化 标注"
            ) {
                editingImageEntry = entry
            })
            items.append(PaletteActionItem(
                id: "ocr",
                title: entry.ocrText == nil ? L10n.text("离线识别图片文字（OCR）", en: "Recognize Image Text (OCR)") : L10n.text("重新识别图片文字（OCR）", en: "Re-run OCR"),
                icon: "text.viewfinder",
                keywords: "ocr vision text scan qr"
            ) {
                store.runOCR(for: entry)
            })
        }

        items.append(PaletteActionItem(
            id: "favorite",
            title: entry.isFavorite ? L10n.text("取消收藏", en: "Remove from Favorites") : L10n.text("加入收藏", en: "Add to Favorites"),
            icon: entry.isFavorite ? "star.slash" : "star.fill",
            shortcut: "⌘D",
            keywords: "favorite star pinboard"
        ) {
            store.toggleFavorite(entry)
        })

        items.append(PaletteActionItem(
            id: "stack",
            title: L10n.text("加入粘贴栈", en: "Add to Paste Stack"),
            icon: "square.stack.3d.up",
            keywords: "stack queue fifo lifo"
        ) {
            store.enqueueToStack(entry)
        })

        if !entry.isLocked && (entry.kind == .text || entry.kind == .link || entry.kind == .color) {
            items.append(PaletteActionItem(
                id: "vault-lock",
                title: L10n.text("移入加密保险箱（AES-256 + Touch ID）", en: "Lock in Encrypted Vault"),
                icon: "lock.shield",
                keywords: "lock vault encrypt secret touchid"
            ) {
                store.lockEntry(entry)
            })
        } else if entry.isLocked && store.unlockedVaultTexts[entry.id] != nil {
            items.append(PaletteActionItem(
                id: "vault-relock",
                title: L10n.text("立即重新锁定", en: "Re-lock Vault Entry"),
                icon: "lock.fill",
                keywords: "relock lock vault"
            ) {
                store.relockEntry(entry.id)
            })
        }

        items.append(PaletteActionItem(
            id: "burn",
            title: entry.burnAfterPaste ? L10n.text("取消阅后即焚", en: "Disable Burn After Paste") : L10n.text("设为阅后即焚", en: "Set Burn After Paste"),
            icon: "flame",
            keywords: "burn once delete auto"
        ) {
            store.toggleBurnAfterPaste(entry)
        })

        if !entry.isLocked, (entry.kind == .text || entry.kind == .link), let text = entry.text, !text.isEmpty {
            for action in TextTransformer.availableActions(for: text) {
                items.append(PaletteActionItem(
                    id: "transform-\(action.id)",
                    title: "\(L10n.text("转换并复制：", en: "Transform: "))\(action.title)",
                    icon: action.icon,
                    keywords: "transform convert json base64 url case trim"
                ) {
                    if let transformed = TextTransformer.apply(action, to: text) {
                        store.copyRawString(transformed)
                        copiedID = entry.id
                    }
                })
            }
            for script in store.customScripts {
                items.append(PaletteActionItem(
                    id: "script-\(script.id.uuidString)",
                    title: "\(L10n.text("脚本管道：", en: "Script: "))\(script.name)",
                    subtitle: script.command,
                    icon: "terminal",
                    keywords: "script shell zsh pipe \(script.command)"
                ) {
                    let cmd = script.command
                    Task {
                        let out = try? await Task.detached(priority: .userInitiated) {
                            try CustomScriptRunner.run(command: cmd, input: text)
                        }.value
                        if let out {
                            store.copyRawString(out)
                            copiedID = entry.id
                        }
                    }
                })
            }
        }

        if !entry.isLocked && !entry.burnAfterPaste && entry.kind == .image {
            items.append(PaletteActionItem(
                id: "suite-send-markwrite-image",
                title: L10n.text("发送截图到 MarkWrite 素材箱（含 OCR）", en: "Send Screenshot + OCR to MarkWrite"),
                subtitle: L10n.text("图片自动落盘至 assets/ 并附识别文字引文", en: "Copies image into assets/ with OCR quote"),
                icon: "photo.badge.arrow.down",
                keywords: "markwrite 墨写 image screenshot ocr inbox suite 截图 素材 写作"
            ) {
                if let imgURL = LocalSuiteBridge.stageImageForMarkWrite(entry: entry, storage: store.storage),
                   let mwURL = LocalSuiteBridge.markWriteAppendURL(
                       text: entry.ocrText,
                       imagePath: imgURL.path,
                       source: entry.sourceApp ?? "ClipStack"
                   ) {
                    NSWorkspace.shared.open(mwURL)
                    HUDPanelController.shared.show(
                        icon: "photo.badge.arrow.down",
                        title: L10n.text("已发送截图到 MarkWrite 素材箱", en: "Sent Screenshot to MarkWrite"),
                        subtitle: entry.ocrText?.isEmpty == false ? L10n.text("已附 OCR 识别文字", en: "Includes OCR text") : entry.preview,
                        tint: .indigo
                    )
                }
            })
        }

        if let sendText = LocalSuiteBridge.sendableText(for: entry) {
            if let todoURL = LocalSuiteBridge.calendarTodoAddURL(text: sendText) {
                items.append(PaletteActionItem(
                    id: "suite-send-calendartodo",
                    title: L10n.text("发送到 CalendarTodo 待办", en: "Send to CalendarTodo as Todo"),
                    subtitle: L10n.text("自动运行中英 NLP 时间与优先级解析", en: "Auto-parse date & priority via NLP"),
                    icon: "checklist",
                    keywords: "calendartodo todo task reminder schedule suite 待办 日程"
                ) {
                    NSWorkspace.shared.open(todoURL)
                    HUDPanelController.shared.show(
                        icon: "checklist",
                        title: L10n.text("已发送到 CalendarTodo", en: "Sent to CalendarTodo"),
                        subtitle: entry.preview,
                        tint: .blue
                    )
                })
            }

            if entry.kind != .image,
               let mwURL = LocalSuiteBridge.markWriteAppendURL(text: sendText, source: entry.sourceApp ?? "ClipStack") {
                items.append(PaletteActionItem(
                    id: "suite-send-markwrite",
                    title: L10n.text("发送到 MarkWrite 素材箱", en: "Send to MarkWrite Inbox"),
                    subtitle: L10n.text("附来源与时间追加到素材收集.md", en: "Append with source & timestamp to MarkWrite"),
                    icon: "doc.text.fill",
                    keywords: "markwrite 墨写 write markdown note inbox suite 素材 写作"
                ) {
                    NSWorkspace.shared.open(mwURL)
                    HUDPanelController.shared.show(
                        icon: "doc.text.fill",
                        title: L10n.text("已发送到 MarkWrite 素材箱", en: "Sent to MarkWrite Inbox"),
                        subtitle: entry.preview,
                        tint: .indigo
                    )
                })
            }

            let firstLineTitle = sendText.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "灵感摘录"
            if let cardURL = LocalSuiteBridge.markWriteCardURL(kind: "灵感", title: String(firstLineTitle.prefix(24)), body: sendText) {
                items.append(PaletteActionItem(
                    id: "suite-send-markwrite-card",
                    title: L10n.text("存为墨写灵感资料卡", en: "Save as MarkWrite Inspiration Card"),
                    subtitle: L10n.text("直接收入墨写侧栏「资料」卡，不污染正文文件夹", en: "Saves into MarkWrite Creator Cards sidebar"),
                    icon: "rectangle.stack.badge.plus",
                    keywords: "markwrite 墨写 card inspiration 灵感 资料卡 人物 设定"
                ) {
                    NSWorkspace.shared.open(cardURL)
                    HUDPanelController.shared.show(
                        icon: "rectangle.stack.badge.plus",
                        title: L10n.text("已存为墨写灵感卡", en: "Saved as MarkWrite Card"),
                        subtitle: firstLineTitle,
                        tint: .indigo
                    )
                })
            }
        }

        items.append(PaletteActionItem(
            id: "insights",
            title: L10n.text("打开存储与使用洞察", en: "Open Storage & Usage Insights"),
            icon: "chart.bar.xaxis",
            keywords: "insights stats storage disk vacuum compress"
        ) {
            openInsights()
        })

        items.append(PaletteActionItem(
            id: "delete",
            title: L10n.text("删除此记录", en: "Delete Item"),
            icon: "trash",
            shortcut: "⌘⌫",
            keywords: "delete remove trash",
            isDestructive: true
        ) {
            store.delete(entry)
        })

        return items
    }
}

private struct HistoryRow: View {
    let entry: ClipboardEntry
    let quick: Bool
    let selected: Bool
    var multiSelect: Bool = false
    var checked: Bool = false
    var density: ListDensity = .comfortable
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
            EntryIcon(entry: entry, size: density.iconSize(quick: quick))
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
            if entry.isLocked { Image(systemName: "lock.fill").font(.caption).foregroundStyle(tint) }
            if entry.burnAfterPaste { Image(systemName: "flame.fill").font(.caption).foregroundStyle(.orange) }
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
        .frame(height: density.rowHeight(quick: quick))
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
        .help(String(entry.detailText.prefix(400)))
    }
}

private struct GridHistoryCard: View {
    let entry: ClipboardEntry
    let selected: Bool
    let tint: Color
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                EntryIcon(entry: entry, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.sourceApp ?? entry.kind.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(entry.createdAt, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                if entry.isFavorite {
                    Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.orange)
                }
                if entry.isLocked {
                    Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(tint)
                }
            }

            if let alias = entry.alias, !alias.isEmpty {
                Text("#\(alias)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                    .background(tint.opacity(0.14), in: Capsule())
                    .foregroundStyle(tint)
            }

            Text(verbatim: String(entry.preview.prefix(120)))
                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? tint.opacity(0.14) : Color.primary.opacity(hovered ? 0.065 : 0.035))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? tint.opacity(0.5) : Color.primary.opacity(0.08), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .help(String(entry.detailText.prefix(400)))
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
