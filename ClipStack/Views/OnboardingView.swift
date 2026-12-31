import SwiftUI

struct OnboardingView: View {
    @ObservedObject var store: ClipboardStore
    let onFinish: () -> Void

    @State private var step = 0
    @State private var trusted = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                Group {
                    switch step {
                    case 0: welcomeStep
                    case 1: shortcutsStep
                    default: privacyAndPowerStep
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(28)

            Divider()

            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { idx in
                        Capsule()
                            .fill(idx == step ? Color.accentColor : Color.primary.opacity(0.15))
                            .frame(width: idx == step ? 20 : 7, height: 7)
                    }
                }
                Spacer()
                if step > 0 {
                    Button(L10n.text("上一步", en: "Back")) { step -= 1 }
                }
                if step < 2 {
                    Button(L10n.text("下一步", en: "Next")) { step += 1 }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button(L10n.text("开始使用 ClipStack", en: "Get Started")) {
                        onFinish()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 540, height: 420)
        .onAppear { trusted = store.canPaste }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = store.canPaste
        }
    }

    private var welcomeStep: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
            Text(L10n.text("欢迎使用 ClipStack", en: "Welcome to ClipStack"))
                .font(.system(size: 22, weight: .bold))
            Text(L10n.text("刚复制的文字、截图和链接随时找回，支持离线识字与打码美化，全部内容只留在你的电脑里。", en: "Keep copied text, screenshots, and links at hand with offline OCR and quick redaction—100% local on your Mac."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                Image(systemName: trusted ? "checkmark.seal.fill" : "accessibility")
                    .font(.system(size: 22))
                    .foregroundStyle(trusted ? .green : .accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("辅助功能自动粘贴权限", en: "Accessibility Auto-Paste"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(trusted
                         ? L10n.text("已授权！选择任意记录即可自动回切原应用粘贴。", en: "Enabled! Selecting an item pastes directly into your previous app.")
                         : L10n.text("授予后按回车自动粘贴到原应用（不授权也可随时复制）。", en: "Grant to auto-paste on Return (copying still works without it)."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !trusted {
                    Button(L10n.text("去授权…", en: "Grant…")) {
                        store.requestAccessibilityPermission()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(14)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            .padding(.top, 8)
        }
    }

    private var shortcutsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.text("掌握核心键盘流", en: "Master the Keyboard Flow"))
                .font(.system(size: 20, weight: .bold))
            VStack(spacing: 10) {
                shortcutRow(key: store.hotKeyShortcut.displayString, title: L10n.text("全局呼出快速粘贴面板", en: "Toggle Quick Paste Panel"), desc: L10n.text("按 1–9 直达粘贴，按 Tab 展开右侧迷你预览抽屉", en: "Press 1–9 to paste, Tab for mini preview drawer"))
                shortcutRow(key: store.stackHotKeyShortcut.displayString, title: L10n.text("全局粘贴栈依次出栈", en: "Global Paste Stack Pop"), desc: L10n.text("开启录制连续复制 A/B/C，切到表单盲打按序粘贴", en: "Copy A/B/C in sequence and paste them one by one"))
                shortcutRow(key: "⌘ K", title: L10n.text("极速动作面板", en: "Action Palette"), desc: L10n.text("模糊搜索触发贴图、二维码、加锁、JSON/Shell/AI 转换", en: "Fuzzy-search any action: Pin, QR, Vault, JSON, Scripts"))
                shortcutRow(key: "app: / is:fav", title: L10n.text("极客搜索过滤语法", en: "Search Directives"), desc: L10n.text("支持 app:xcode、type:image、has:ocr、is:locked 精准定位", en: "Combine app:, type:, group:, is:fav, has:ocr directly"))
            }
        }
    }

    private var privacyAndPowerStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.text("隐私守护与 2.0 新特性", en: "Privacy & 2.0 Highlights"))
                .font(.system(size: 20, weight: .bold))
            VStack(alignment: .leading, spacing: 12) {
                featureRow(icon: "lock.shield.fill", color: .blue, title: L10n.text("Touch ID 加密保险箱 & Secret Guard", en: "Touch ID Vault & Secret Guard"), desc: L10n.text("AES-256-GCM 密文落盘、自动拦截 API Key 与密码管理器敏感内容。", en: "AES-256-GCM encryption on disk + automatic API key & password manager blocking."))
                featureRow(icon: "pin.fill", color: .orange, title: L10n.text("贴在屏幕上（置顶浮窗）", en: "Pin to Screen"), desc: L10n.text("把截图、代码或色卡钉在桌面角落，随时对照参考。", en: "Float screenshots, code snippets, or colors above all windows."))
                featureRow(icon: "chart.bar.xaxis", color: .teal, title: L10n.text("空间洞察 & 桌面小组件", en: "Storage Insights & Desktop Widgets"), desc: L10n.text("一键压缩大截图与 SQLite VACUUM，或在 macOS 桌面添加 ClipStack 小组件一键复制。", en: "Compress large images, vacuum SQLite, and copy directly from macOS Desktop Widgets."))
            }
        }
    }

    private func shortcutRow(key: String, title: String, desc: String) -> some View {
        HStack(spacing: 12) {
            Text(key)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: 90)
                .padding(.vertical, 5)
                .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                Text(desc).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func featureRow(icon: String, color: Color, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                Text(desc).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
