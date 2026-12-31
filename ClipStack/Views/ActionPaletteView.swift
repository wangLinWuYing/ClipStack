import SwiftUI

struct PaletteActionItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let icon: String
    let shortcut: String?
    let keywords: String
    let isDestructive: Bool
    let perform: () -> Void

    init(
        id: String,
        title: String,
        subtitle: String? = nil,
        icon: String,
        shortcut: String? = nil,
        keywords: String = "",
        isDestructive: Bool = false,
        perform: @escaping () -> Void
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.shortcut = shortcut
        self.keywords = keywords
        self.isDestructive = isDestructive
        self.perform = perform
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        let haystack = "\(title) \(subtitle ?? "") \(keywords)".lowercased()
        return q.split(whereSeparator: \.isWhitespace).allSatisfy { haystack.contains($0) }
    }
}

/// Raycast-style ⌘K searchable command palette for performing any action on the currently selected entry.
struct ActionPaletteView: View {
    let actions: [PaletteActionItem]
    let tint: Color
    let onDismiss: () -> Void

    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var searchFocused: Bool

    private var filtered: [PaletteActionItem] {
        actions.filter { $0.matches(query) }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "command")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tint)
                    TextField(L10n.text("输入动作名称或关键词（如 打码、脱敏、去断行、贴图、二维码、上锁）…", en: "Filter actions (redact, mask, unwrap, pin, qr, lock)…"), text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .focused($searchFocused)
                        .onSubmit { executeSelected() }
                    Button(action: onDismiss) {
                        Text("Esc")
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider()

                if filtered.isEmpty {
                    Text(L10n.text("没有匹配的动作", en: "No matching actions"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 100)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, item in
                                    let active = idx == min(selectedIndex, filtered.count - 1)
                                    Button {
                                        onDismiss()
                                        item.perform()
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: item.icon)
                                                .frame(width: 18)
                                                .foregroundStyle(item.isDestructive ? .red : (active ? tint : .secondary))
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.title)
                                                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                                                    .foregroundStyle(item.isDestructive ? .red : .primary)
                                                if let sub = item.subtitle, !sub.isEmpty {
                                                    Text(sub).font(.caption2).foregroundStyle(.secondary)
                                                }
                                            }
                                            Spacer()
                                            if let shortcut = item.shortcut {
                                                Text(shortcut)
                                                    .font(.system(size: 11, design: .rounded))
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(active ? tint.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(item.id)
                                }
                            }
                            .padding(8)
                        }
                        .frame(maxHeight: 280)
                        .onChange(of: selectedIndex) { _, newIdx in
                            if filtered.indices.contains(newIdx) {
                                proxy.scrollTo(filtered[newIdx].id)
                            }
                        }
                    }
                }
            }
            .frame(width: 400)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.24), lineWidth: 1))
            .shadow(color: .black.opacity(0.26), radius: 22, y: 10)
            .onKeyPress(.upArrow) {
                selectedIndex = max(0, selectedIndex - 1)
                return .handled
            }
            .onKeyPress(.downArrow) {
                selectedIndex = min(max(0, filtered.count - 1), selectedIndex + 1)
                return .handled
            }
            .onKeyPress(.escape) {
                onDismiss()
                return .handled
            }
        }
        .onAppear {
            searchFocused = true
        }
        .onChange(of: query) { selectedIndex = 0 }
    }

    private func executeSelected() {
        guard !filtered.isEmpty else { return }
        let idx = min(max(0, selectedIndex), filtered.count - 1)
        let action = filtered[idx]
        onDismiss()
        action.perform()
    }
}
