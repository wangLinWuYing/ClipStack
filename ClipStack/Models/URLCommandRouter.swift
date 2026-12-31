import AppKit
import Foundation

enum URLCommand: Equatable {
    case openLibrary
    case toggleQuick
    case search(String)
    case copyEntry(UUID)
    case pasteNextStack
    case pause(minutes: Int?)
    case resume
    case saveSnippet(text: String, alias: String?, group: String?)
    case openSettings
    case openInsights

    static func parse(_ url: URL) -> URLCommand? {
        guard url.scheme?.lowercased() == "clipstack" else { return nil }
        let host = (url.host ?? "").lowercased()
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let action = host.isEmpty ? path : host
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        switch action {
        case "", "open", "library":
            return .openLibrary
        case "quick":
            return .toggleQuick
        case "search":
            let q = queryItems.first(where: { $0.name == "q" || $0.name == "query" })?.value ?? ""
            return .search(q)
        case "copy":
            guard let idStr = queryItems.first(where: { $0.name == "id" })?.value,
                  let id = UUID(uuidString: idStr) else { return nil }
            return .copyEntry(id)
        case "insights":
            return .openInsights
        case "paste-next", "stack-next":
            return .pasteNextStack
        case "pause":
            let rawMinutes = queryItems.first(where: { $0.name == "minutes" || $0.name == "m" })?.value
            let minutes = rawMinutes.flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
            return .pause(minutes: minutes)
        case "resume":
            return .resume
        case "save-snippet":
            guard let text = queryItems.first(where: { $0.name == "text" })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            let alias = queryItems.first(where: { $0.name == "alias" })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let group = queryItems.first(where: { $0.name == "group" })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return .saveSnippet(
                text: text,
                alias: (alias?.isEmpty == false) ? alias : nil,
                group: (group?.isEmpty == false) ? group : nil
            )
        case "settings":
            return .openSettings
        default:
            return nil
        }
    }
}

/// 素序 · SuSuite 生态跨应用调用工具（严格遵循隐私红线：保险箱与阅后即焚条目禁止外发）。
enum LocalSuiteBridge {
    static let projectActivatedNotification = Notification.Name("com.wanglinwuying.suite.project.activated")
    static let meetingStartingNotification = Notification.Name("com.wanglinwuying.suite.meeting.starting")
    static let focusStartedNotification = Notification.Name("com.wanglinwuying.suite.focus.started")
    static let focusEndedNotification = Notification.Name("com.wanglinwuying.suite.focus.ended")
    static let appearanceChangedNotification = Notification.Name("com.wanglinwuying.suite.appearance.changed")
    static let presetAppliedNotification = Notification.Name("com.wanglinwuying.suite.preset.applied")

    static func projectName(fromActivatedUserInfo userInfo: [AnyHashable: Any]?) -> String? {
        guard let raw = userInfo?["projectName"] as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(80))
    }

    static func readWorkbenchActiveProject(from url: URL? = nil) -> String? {
        let targetURL: URL = url ?? {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            return base.appendingPathComponent("com.wanglinwuying.personal-workbench/widget-snapshot.json")
        }()
        guard let data = try? Data(contentsOf: targetURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = obj["activeProjectName"] as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(80))
    }

    static func workbenchURL(projectName: String?) -> URL? {
        var comps = URLComponents()
        comps.scheme = "suworkbench"
        let clean = projectName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if clean.isEmpty {
            comps.host = "home"
        } else {
            comps.host = "project"
            comps.queryItems = [URLQueryItem(name: "name", value: clean)]
        }
        return comps.url
    }

    static func openWorkbench(projectName: String?) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              let url = workbenchURL(projectName: projectName) else { return }
        NSWorkspace.shared.open(url)
    }

    static func postScenePreset(_ mode: String) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        DistributedNotificationCenter.default().postNotificationName(
            presetAppliedNotification,
            object: nil,
            userInfo: ["mode": mode, "source": "ClipStack"],
            deliverImmediately: true
        )
    }

    static func postAppearanceChanged(mode: AppThemeMode) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        DistributedNotificationCenter.default().postNotificationName(
            appearanceChangedNotification,
            object: nil,
            userInfo: ["mode": mode.rawValue, "source": "ClipStack"],
            deliverImmediately: true
        )
    }

    static func sendableText(for entry: ClipboardEntry) -> String? {
        guard !entry.isLocked, !entry.burnAfterPaste else { return nil }
        if let text = entry.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text
        }
        if let urlStr = entry.url?.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines), !urlStr.isEmpty {
            return urlStr
        }
        if let ocr = entry.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
            return ocr
        }
        return nil
    }

    static func calendarTodoAddURL(text: String) -> URL? {
        let cleaned = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        var comps = URLComponents()
        comps.scheme = "calendartodo"
        comps.host = "add"
        comps.queryItems = [URLQueryItem(name: "title", value: String(cleaned.prefix(240)))]
        return comps.url
    }

    static func markWriteAppendURL(text: String?, imagePath: String? = nil, source: String?) -> URL? {
        let trimmedText = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = (trimmedText?.isEmpty == false) ? trimmedText : nil
        let trimmedImg = imagePath?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanImg = (trimmedImg?.isEmpty == false) ? trimmedImg : nil
        guard cleanText != nil || cleanImg != nil else { return nil }

        var comps = URLComponents()
        comps.scheme = "markwrite"
        comps.host = "append"
        var items: [URLQueryItem] = []
        if let cleanImg {
            items.append(URLQueryItem(name: "image", value: cleanImg))
        }
        if let cleanText {
            items.append(URLQueryItem(name: "text", value: String(cleanText.prefix(4000))))
        }
        if let source, !source.isEmpty {
            items.append(URLQueryItem(name: "source", value: source))
        }
        comps.queryItems = items
        return comps.url
    }

    static func markWriteCardURL(kind: String = "灵感", title: String, body: String) -> URL? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty || !cleanBody.isEmpty else { return nil }
        var comps = URLComponents()
        comps.scheme = "markwrite"
        comps.host = "card"
        comps.queryItems = [
            URLQueryItem(name: "kind", value: kind),
            URLQueryItem(name: "title", value: String((cleanTitle.isEmpty ? cleanBody : cleanTitle).prefix(60))),
            URLQueryItem(name: "body", value: String(cleanBody.prefix(2000)))
        ]
        return comps.url
    }

    static func stageImageForMarkWrite(entry: ClipboardEntry, storage: ClipboardStorage) -> URL? {
        guard !entry.isLocked, !entry.burnAfterPaste, entry.kind == .image else { return nil }
        if let fileName = entry.imageFileName {
            let storedURL = storage.imagesDirectory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: storedURL.path) {
                return storedURL
            }
        }
        if let data = entry.imageData {
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("clipstack-mw-\(entry.id.uuidString).png")
            if (try? data.write(to: tmpURL, options: .atomic)) != nil {
                return tmpURL
            }
        }
        return nil
    }

    static func isSchemeInstalled(_ scheme: String) -> Bool {
        guard let url = URL(string: "\(scheme)://") else { return false }
        return NSWorkspace.shared.urlForApplication(toOpen: url) != nil
    }
}
