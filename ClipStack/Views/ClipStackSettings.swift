import SwiftUI

struct ClipStackSettings: View {
    @ObservedObject var store: ClipboardStore
    @State private var confirmClear = false
    @State private var trusted = false
    private var favorites: Int { store.entries.filter(\.isFavorite).count }

    var body: some View {
        Form {
            Section("自动粘贴") {
                LabeledContent {
                    if trusted {
                        Label("已开启", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("请求权限…") { store.requestAccessibilityPermission() }
                    }
                } label: {
                    Label("辅助功能权限", systemImage: "accessibility")
                    Text("未授权时仍可复制，返回原应用后按 ⌘V 粘贴。")
                }
            }
            Section("键盘快捷键") {
                LabeledContent("显示或隐藏快速面板", value: store.hotKeyRegistered ? "⌘ ⇧ V" : "⌘ ⇧ V  ·  全局注册失败")
                LabeledContent("搜索", value: "⌘ F")
                LabeledContent("选择记录", value: "↑  ↓")
                LabeledContent("粘贴选中项", value: "↩")
                LabeledContent("快速粘贴（未编辑搜索框时）", value: "1 – 9")
                LabeledContent("关闭窗口", value: "Esc")
            }
            Section("本机历史") {
                LabeledContent("共 \(store.entries.count) 条", value: "\(favorites) 条收藏")
                HStack {
                    let counts = store.countsByKind()
                    ForEach(ClipboardEntryKind.allCases) { kind in
                        Label("\(kind.title) \(counts[kind, default: 0])", systemImage: kind.icon)
                            .font(.callout).foregroundStyle(.secondary)
                        if kind != .color { Spacer() }
                    }
                }
                Button("清理非收藏记录…", role: .destructive) { confirmClear = true }
                    .disabled(favorites == store.entries.count)
            }
        }
        .formStyle(.grouped)
        .onAppear { trusted = store.canPaste }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = store.canPaste
        }
        .alert("清理 \(store.entries.count - favorites) 条记录？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清理", role: .destructive) { store.clearNonFavorites() }
        } message: {
            Text("所有收藏都会保留。清理后无法撤销。")
        }
    }
}
