import Foundation

struct DiffLine: Identifiable, Equatable {
    enum Kind: Equatable {
        case equal
        case added
        case removed
    }

    let id: Int
    let kind: Kind
    let oldLineNumber: Int?
    let newLineNumber: Int?
    let text: String
}

struct TextDiffResult: Equatable {
    let lines: [DiffLine]
    let addedCount: Int
    let removedCount: Int

    var unifiedText: String {
        lines.map { line in
            switch line.kind {
            case .equal: return "  \(line.text)"
            case .added: return "+ \(line.text)"
            case .removed: return "- \(line.text)"
            }
        }.joined(separator: "\n")
    }
}

/// Zero-dependency line-level diff engine built on Swift's standard `CollectionDifference`.
enum TextDiffEngine {
    static func diff(old oldText: String, new newText: String) -> TextDiffResult {
        let oldLines = oldText.components(separatedBy: .newlines)
        let newLines = newText.components(separatedBy: .newlines)

        let difference = newLines.difference(from: oldLines)
        var removedOffsets = Set<Int>()
        var insertedByOffset: [Int: String] = [:]

        for change in difference {
            switch change {
            case .remove(let offset, _, _):
                removedOffsets.insert(offset)
            case .insert(let offset, let element, _):
                insertedByOffset[offset] = element
            }
        }

        var result: [DiffLine] = []
        var oldIdx = 0
        var newIdx = 0
        var nextID = 0
        var added = 0
        var removed = 0

        while oldIdx < oldLines.count || newIdx < newLines.count {
            if oldIdx < oldLines.count && removedOffsets.contains(oldIdx) {
                result.append(DiffLine(
                    id: nextID,
                    kind: .removed,
                    oldLineNumber: oldIdx + 1,
                    newLineNumber: nil,
                    text: oldLines[oldIdx]
                ))
                nextID += 1
                oldIdx += 1
                removed += 1
            } else if newIdx < newLines.count, let inserted = insertedByOffset[newIdx] {
                result.append(DiffLine(
                    id: nextID,
                    kind: .added,
                    oldLineNumber: nil,
                    newLineNumber: newIdx + 1,
                    text: inserted
                ))
                nextID += 1
                newIdx += 1
                added += 1
            } else if oldIdx < oldLines.count && newIdx < newLines.count {
                result.append(DiffLine(
                    id: nextID,
                    kind: .equal,
                    oldLineNumber: oldIdx + 1,
                    newLineNumber: newIdx + 1,
                    text: oldLines[oldIdx]
                ))
                nextID += 1
                oldIdx += 1
                newIdx += 1
            } else if oldIdx < oldLines.count {
                result.append(DiffLine(
                    id: nextID,
                    kind: .removed,
                    oldLineNumber: oldIdx + 1,
                    newLineNumber: nil,
                    text: oldLines[oldIdx]
                ))
                nextID += 1
                oldIdx += 1
                removed += 1
            } else if newIdx < newLines.count {
                result.append(DiffLine(
                    id: nextID,
                    kind: .added,
                    oldLineNumber: nil,
                    newLineNumber: newIdx + 1,
                    text: newLines[newIdx]
                ))
                nextID += 1
                newIdx += 1
                added += 1
            }
        }

        return TextDiffResult(lines: result, addedCount: added, removedCount: removed)
    }
}
