import Foundation

struct CustomScriptAction: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var command: String

    init(id: UUID = UUID(), name: String, command: String) {
        self.id = id
        self.name = name
        self.command = command
    }

    static let presets: [CustomScriptAction] = [
        CustomScriptAction(name: "排序并去重 (sort -u)", command: "sort -u"),
        CustomScriptAction(name: "统计行数 (wc -l)", command: "wc -l | tr -d ' '"),
        CustomScriptAction(name: "去除空行 (grep)", command: "grep -v '^[[:space:]]*$'")
    ]
}

enum CustomScriptError: LocalizedError {
    case emptyCommand
    case executionFailed(Int32, String)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .emptyCommand:
            return L10n.text("脚本命令不能为空。", en: "Script command cannot be empty.")
        case .executionFailed(let code, let stderr):
            return L10n.text("脚本执行失败（退出码 \(code)）：\(stderr)", en: "Script failed (exit \(code)): \(stderr)")
        case .timedOut:
            return L10n.text("脚本执行超时（超过 10 秒）。", en: "Script execution timed out (10s limit).")
        }
    }
}

/// Runs user-defined shell transform scripts locally via /bin/zsh, passing entry text on stdin and reading stdout.
enum CustomScriptRunner {
    static func run(command: String, input: String, timeoutSeconds: TimeInterval = 10) throws -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CustomScriptError.emptyCommand }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", trimmed]

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in semaphore.signal() }

        try process.run()

        // Drain stdout/stderr concurrently so outputs >64KB never deadlock the pipe buffer.
        let ioGroup = DispatchGroup()
        var outData = Data()
        var errData = Data()

        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }
        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }
        DispatchQueue.global(qos: .userInitiated).async {
            if let data = input.data(using: .utf8) {
                try? stdinPipe.fileHandleForWriting.write(contentsOf: data)
            }
            try? stdinPipe.fileHandleForWriting.close()
        }

        if semaphore.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            process.terminate()
            _ = ioGroup.wait(timeout: .now() + 1.0)
            throw CustomScriptError.timedOut
        }
        _ = ioGroup.wait(timeout: .now() + 2.0)

        if process.terminationStatus != 0 {
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw CustomScriptError.executionFailed(process.terminationStatus, errText)
        }

        let output = String(data: outData, encoding: .utf8) ?? ""
        return output.hasSuffix("\n") ? String(output.dropLast()) : output
    }
}
