import AppKit
import QuickLookUI

@MainActor
final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLookCoordinator()

    private var previewURLs: [NSURL] = []

    func togglePreview(for entry: ClipboardEntry, storage: ClipboardStorage) {
        let urls = resolvableURLs(for: entry, storage: storage)
        guard !urls.isEmpty else { return }

        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible, previewURLs == urls {
            panel.orderOut(nil)
            return
        }

        previewURLs = urls
        panel.dataSource = self
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func canPreview(_ entry: ClipboardEntry, storage: ClipboardStorage) -> Bool {
        !resolvableURLs(for: entry, storage: storage).isEmpty
    }

    private func resolvableURLs(for entry: ClipboardEntry, storage: ClipboardStorage) -> [NSURL] {
        switch entry.kind {
        case .file:
            return entry.fileURLs
                .filter { FileManager.default.fileExists(atPath: $0.path) }
                .map { $0 as NSURL }
        case .image:
            if let fileName = entry.imageFileName {
                let url = storage.imageURL(for: fileName)
                if FileManager.default.fileExists(atPath: url.path) {
                    return [url as NSURL]
                }
            }
            return []
        default:
            return []
        }
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { previewURLs.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated {
            guard previewURLs.indices.contains(index) else { return nil }
            return previewURLs[index]
        }
    }
}
