import SwiftUI
import WidgetKit

struct ClipStackWidgetEntry: TimelineEntry {
    let date: Date
    let totalCount: Int
    let items: [WidgetClipItem]
}

struct ClipStackWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ClipStackWidgetEntry {
        ClipStackWidgetEntry(
            date: Date(),
            totalCount: 12,
            items: [
                WidgetClipItem(id: UUID(), kindRaw: "text", preview: "struct ClipboardService { ... }", sourceApp: "Xcode", alias: "search", colorHex: nil, isFavorite: true, createdAt: Date()),
                WidgetClipItem(id: UUID(), kindRaw: "link", preview: "https://github.com/wangLinWuYing/ClipStack", sourceApp: "Safari", alias: "repo", colorHex: nil, isFavorite: true, createdAt: Date()),
                WidgetClipItem(id: UUID(), kindRaw: "color", preview: "#4F46E5", sourceApp: "Figma", alias: nil, colorHex: "#4F46E5", isFavorite: false, createdAt: Date())
            ]
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ClipStackWidgetEntry) -> Void) {
        completion(loadCurrentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClipStackWidgetEntry>) -> Void) {
        let entry = loadCurrentEntry()
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }

    private func loadCurrentEntry() -> ClipStackWidgetEntry {
        if let snapshot = WidgetSnapshot.load() {
            return ClipStackWidgetEntry(date: snapshot.updatedAt, totalCount: snapshot.totalCount, items: snapshot.items)
        }
        return ClipStackWidgetEntry(date: Date(), totalCount: 0, items: [])
    }
}

struct ClipStackWidgetView: View {
    let entry: ClipStackWidgetEntry
    @Environment(\.widgetFamily) private var family

    private var maxItems: Int {
        switch family {
        case .systemSmall: return 2
        case .systemMedium: return 3
        default: return 6
        }
    }

    private static let ultramarine = Color(red: 0.114, green: 0.435, blue: 0.886)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Self.ultramarine)
                    .frame(width: 7, height: 7)
                Text("ClipStack")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if family != .systemSmall {
                    Text("\(entry.totalCount)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.primary.opacity(0.06), in: Capsule())
                }
                Link(destination: URL(string: "clipstack://quick")!) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Self.ultramarine)
                }
            }

            if entry.items.isEmpty {
                Spacer()
                Text("暂无剪贴板记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entry.items.prefix(maxItems)) { item in
                        Link(destination: item.copyURL) {
                            HStack(spacing: 8) {
                                itemIcon(item)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 4) {
                                        if let alias = item.alias, !alias.isEmpty {
                                            Text("#\(alias)")
                                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                                .foregroundStyle(Self.ultramarine)
                                        }
                                        Text(item.preview)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                    }
                                    if family != .systemSmall, let app = item.sourceApp {
                                        Text(app)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                if item.isFavorite {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.orange)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, family == .systemSmall ? 5 : 6)
                            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private func itemIcon(_ item: WidgetClipItem) -> some View {
        if item.kindRaw == "color", let hex = item.colorHex, let color = colorFromHex(hex) {
            RoundedRectangle(cornerRadius: 4)
                .fill(color)
                .frame(width: 16, height: 16)
        } else {
            Image(systemName: item.systemIcon)
                .font(.system(size: 11))
                .foregroundStyle(Self.ultramarine)
                .frame(width: 16, height: 16)
        }
    }

    private func colorFromHex(_ hex: String) -> Color? {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines))
        guard s.count == 6, let val = Int(s, radix: 16) else { return nil }
        return Color(
            red: Double((val >> 16) & 0xFF) / 255.0,
            green: Double((val >> 8) & 0xFF) / 255.0,
            blue: Double(val & 0xFF) / 255.0
        )
    }
}

@main
struct ClipStackWidgetBundle: WidgetBundle {
    var body: some Widget {
        ClipStackRecentWidget()
    }
}

struct ClipStackRecentWidget: Widget {
    let kind = "ClipStackRecentWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ClipStackWidgetProvider()) { entry in
            ClipStackWidgetView(entry: entry)
        }
        .configurationDisplayName("ClipStack 最近记录")
        .description("在桌面或通知中心查看最近剪贴板记录，点击条目即可静默复制。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
