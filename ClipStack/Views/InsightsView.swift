import AppKit
import SwiftUI

struct InsightsView: View {
    @ObservedObject var store: ClipboardStore
    @State private var report: StorageInsightsReport?
    @State private var actionNotice: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.text("存储空间与使用洞察", en: "Storage & Usage Insights"))
                            .font(.system(size: 20, weight: .bold))
                        Text(L10n.text("本地离线分析剪贴板占用，一键压缩大截图与清理数据库碎片。", en: "Analyze local clipboard footprint, compress large screenshots, and vacuum SQLite."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        refresh()
                    } label: {
                        Label(L10n.text("刷新", en: "Refresh"), systemImage: "arrow.clockwise")
                    }
                }

                if let report {
                    summaryCards(report)
                    storageBreakdown(report)
                    maintenanceActions(report)
                    if !report.topApps.isEmpty {
                        topAppsSection(report)
                    }
                    if !report.largestImages.isEmpty {
                        largestImagesSection(report)
                    }
                }
            }
            .padding(22)
        }
        .frame(minWidth: 620, minHeight: 540)
        .onAppear { refresh() }
    }

    private func refresh() {
        report = store.computeStorageInsights()
    }

    private func summaryCards(_ report: StorageInsightsReport) -> some View {
        HStack(spacing: 12) {
            metricCard(
                title: L10n.text("总磁盘占用", en: "Total Disk"),
                value: ByteCountFormatter.string(fromByteCount: report.totalBytes, countStyle: .file),
                icon: "internaldrive.fill",
                tint: .blue
            )
            metricCard(
                title: L10n.text("历史条目", en: "Total Items"),
                value: "\(report.entryCount)",
                icon: "doc.on.clipboard.fill",
                tint: .indigo
            )
            metricCard(
                title: L10n.text("收藏 / 加密", en: "Starred / Vault"),
                value: "\(report.favoriteCount) / \(report.lockedCount)",
                icon: "lock.shield.fill",
                tint: .orange
            )
            metricCard(
                title: L10n.text("孤儿缓存文件", en: "Orphan Files"),
                value: "\(report.orphanFileCount)",
                icon: "sparkles",
                tint: report.orphanFileCount > 0 ? .red : .green
            )
        }
    }

    private func metricCard(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .font(.system(size: 16))
                .frame(height: 20)
            Text(value).font(.system(size: 18, weight: .bold, design: .rounded))
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func storageBreakdown(_ report: StorageInsightsReport) -> some View {
        let total = max(1, Double(report.totalBytes))
        let imgRatio = Double(report.imagesBytes) / total
        let dbRatio = Double(report.databaseBytes) / total
        let richRatio = Double(report.richDataBytes) / total

        return VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("存储分布", en: "Storage Breakdown"))
                .font(.headline)

            GeometryReader { geo in
                HStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.teal)
                        .frame(width: max(4, geo.size.width * imgRatio))
                    RoundedRectangle(cornerRadius: 4).fill(Color.indigo)
                        .frame(width: max(4, geo.size.width * dbRatio))
                    if report.richDataBytes > 0 {
                        RoundedRectangle(cornerRadius: 4).fill(Color.orange)
                            .frame(width: max(4, geo.size.width * richRatio))
                    }
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())

            HStack(spacing: 18) {
                legendDot(color: .teal, label: L10n.text("截图图片", en: "Images"), bytes: report.imagesBytes)
                legendDot(color: .indigo, label: "SQLite + FTS5", bytes: report.databaseBytes)
                legendDot(color: .orange, label: L10n.text("富文本附件", en: "Rich Text"), bytes: report.richDataBytes)
            }
            .font(.caption)
        }
        .padding(14)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func legendDot(color: Color, label: String, bytes: Int64) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(.secondary)
            Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                .fontWeight(.medium)
        }
    }

    private func maintenanceActions(_ report: StorageInsightsReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    let result = store.compressLargeStoredImages()
                    let saved = ByteCountFormatter.string(fromByteCount: result.savedBytes, countStyle: .file)
                    actionNotice = result.compressedCount > 0
                        ? L10n.text("已瘦身 \(result.compressedCount) 张大截图，释放 \(saved)", en: "Compressed \(result.compressedCount) screenshots, saved \(saved)")
                        : L10n.text("所有截图已处于紧凑状态，无需瘦身", en: "All screenshots are already optimized")
                    refresh()
                } label: {
                    Label(L10n.text("大截图一键瘦身", en: "Compress Large Images"), systemImage: "photo.badge.arrow.down")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    let result = store.cleanOrphanFilesAndVacuum()
                    let freed = ByteCountFormatter.string(fromByteCount: result.reclaimedBytes, countStyle: .file)
                    actionNotice = L10n.text("已清理 \(result.removedFiles) 个孤儿文件并完成 SQLite VACUUM（释放 \(freed)）", en: "Removed \(result.removedFiles) orphan files & vacuumed SQLite (\(freed) freed)")
                    refresh()
                } label: {
                    Label(L10n.text("清理孤儿文件 & SQLite VACUUM", en: "Clean Orphans & VACUUM"), systemImage: "wand.and.rays")
                }
                .buttonStyle(.bordered)

                Spacer()
            }

            if let actionNotice {
                Label(actionNotice, systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }

    private func topAppsSection(_ report: StorageInsightsReport) -> some View {
        let maxCount = max(1, report.topApps.first?.count ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("最常复制的来源应用", en: "Top Source Applications"))
                .font(.headline)
            ForEach(report.topApps) { stat in
                HStack(spacing: 10) {
                    Text(stat.app)
                        .font(.system(size: 12.5))
                        .frame(width: 130, alignment: .leading)
                        .lineLimit(1)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.accentColor.opacity(0.65))
                            .frame(width: max(8, geo.size.width * CGFloat(stat.count) / CGFloat(maxCount)))
                    }
                    .frame(height: 10)
                    Text("\(stat.count)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
        .padding(14)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func largestImagesSection(_ report: StorageInsightsReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("占用空间最大的截图（Top 10）", en: "Largest Screenshots (Top 10)"))
                .font(.headline)
            ForEach(report.largestImages) { item in
                HStack(spacing: 12) {
                    EntryIcon(entry: item.entry, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.entry.preview).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text("\(item.entry.sourceApp ?? "Screenshot") · \(item.entry.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button(role: .destructive) {
                        store.delete(item.entry)
                        refresh()
                    } label: {
                        Image(systemName: "trash").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.text("删除此截图", en: "Delete screenshot"))
                }
            }
        }
        .padding(14)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
