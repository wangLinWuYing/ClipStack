import Foundation

enum AITransformAction: String, CaseIterable, Identifiable {
    case translate
    case summarize
    case explainError
    case polish

    var id: String { rawValue }

    var title: String {
        switch self {
        case .translate: return L10n.text("AI 中英互译", en: "AI Translate (ZH ↔ EN)")
        case .summarize: return L10n.text("AI 提炼摘要", en: "AI Summarize")
        case .explainError: return L10n.text("AI 解释代码 / 报错", en: "AI Explain Code / Error")
        case .polish: return L10n.text("AI 润色文案", en: "AI Polish Writing")
        }
    }

    var icon: String {
        switch self {
        case .translate: return "globe"
        case .summarize: return "text.quote"
        case .explainError: return "ladybug"
        case .polish: return "sparkles"
        }
    }

    var systemPrompt: String {
        switch self {
        case .translate:
            return "You are a concise translator. If the input is mainly Chinese, translate it to natural English; otherwise translate it to natural Simplified Chinese. Output only the translation."
        case .summarize:
            return "Summarize the key points of the input concisely in bullet points using the same language as the input. Output only the summary."
        case .explainError:
            return "Explain what this code snippet or error log means and suggest the most likely fix concisely in the user's language."
        case .polish:
            return "Polish the input text for clarity, grammar, and flow while preserving its original meaning and language. Output only the revised text."
        }
    }
}

struct AIConfig: Codable, Equatable {
    var enabled: Bool = false
    var endpoint: String = "http://localhost:11434/v1/chat/completions"
    var model: String = "qwen2.5:7b"
    var apiKey: String = ""

    static let defaultOllama = AIConfig(
        enabled: false,
        endpoint: "http://localhost:11434/v1/chat/completions",
        model: "qwen2.5:7b",
        apiKey: ""
    )
}

enum AITransformError: LocalizedError, Equatable {
    case disabled
    case invalidEndpoint
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .disabled:
            return L10n.text("AI 快捷处理未开启，请在设置中启用。", en: "AI transforms are disabled. Enable them in Settings.")
        case .invalidEndpoint:
            return L10n.text("AI 接口地址无效。", en: "Invalid AI endpoint URL.")
        case .httpError(let code, let detail):
            return L10n.text("AI 请求失败（HTTP \(code)）：\(detail)", en: "AI request failed (HTTP \(code)): \(detail)")
        case .emptyResponse:
            return L10n.text("AI 返回内容为空。", en: "AI returned an empty response.")
        }
    }
}

/// Zero-dependency OpenAI-compatible / local Ollama HTTP client built on URLSession.
enum AITransformService {
    static func buildRequest(action: AITransformAction, text: String, config: AIConfig) throws -> URLRequest {
        guard config.enabled else { throw AITransformError.disabled }
        guard let url = URL(string: config.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https") else {
            throw AITransformError.invalidEndpoint
        }

        struct ChatPayload: Encodable {
            struct Message: Encodable {
                let role: String
                let content: String
            }
            let model: String
            let temperature: Double
            let messages: [Message]
        }

        let body = ChatPayload(
            model: config.model.trimmingCharacters(in: .whitespacesAndNewlines),
            temperature: 0.2,
            messages: [
                .init(role: "system", content: action.systemPrompt),
                .init(role: "user", content: text)
            ]
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    static func run(action: AITransformAction, text: String, config: AIConfig) async throws -> String {
        let request = try buildRequest(action: action, text: text, config: config)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let preview = String(data: data, encoding: .utf8)?.prefix(160) ?? ""
            throw AITransformError.httpError(http.statusCode, String(preview))
        }

        struct ChatResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String?
                }
                let message: Message
            }
            let choices: [Choice]
        }

        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw AITransformError.emptyResponse
        }
        return content
    }
}
