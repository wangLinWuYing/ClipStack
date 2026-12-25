import Foundation

enum URLCommand: Equatable {
    case openLibrary
    case toggleQuick
    case search(String)
    case copyEntry(UUID)
    case pasteNextStack
    case pause(minutes: Int?)
    case resume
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
        case "settings":
            return .openSettings
        default:
            return nil
        }
    }
}
