import Foundation

struct OllamaService {
    struct GenerateRequest: Encodable {
        var model: String
        var prompt: String
        var stream: Bool
    }

    struct GenerateResponse: Decodable {
        var model: String?
        var response: String
        var done: Bool?
    }

    struct VersionResponse: Decodable {
        var version: String
    }

    struct TagsResponse: Decodable {
        struct Model: Decodable {
            var name: String
        }

        var models: [Model]
    }

    func generate(baseURL: String, model: String, prompt: String) async throws -> String {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.appending(path: "api/generate") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 180
        request.httpBody = try JSONEncoder().encode(GenerateRequest(model: model, prompt: prompt, stream: false))

        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? "No response body"
            throw OllamaError.requestFailed(statusCode: httpResponse.statusCode, body: body)
        }

        return try JSONDecoder().decode(GenerateResponse.self, from: data).response
    }

    func version(baseURL: String) async throws -> String {
        let data = try await get(baseURL: baseURL, path: "api/version")
        return try JSONDecoder().decode(VersionResponse.self, from: data).version
    }

    func installedModels(baseURL: String) async throws -> [String] {
        let data = try await get(baseURL: baseURL, path: "api/tags")
        return try JSONDecoder().decode(TagsResponse.self, from: data).models.map(\.name)
    }

    func pullModel(model: String) async throws {
        let command = "ollama pull \(shellQuote(model))"
        _ = try await runShell(command)
    }

    func installWithHomebrew() async throws {
        _ = try await runShell("brew install ollama")
    }

    func isCLIInstalled() async -> Bool {
        (try? await runShell("command -v ollama")) != nil
    }

    func startServerProcess() throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", "ollama serve"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        return process
    }

    private func get(baseURL: String, path: String) async throws -> Data {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.appending(path: path) else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? "No response body"
            throw OllamaError.requestFailed(statusCode: httpResponse.statusCode, body: body)
        }
        return data
    }

    private func runShell(_ command: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", command]
            process.standardOutput = outputPipe
            process.standardError = errorPipe
            process.terminationHandler = { process in
                let output = String(data: outputPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let error = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                if process.terminationStatus == 0 {
                    continuation.resume(returning: output.trimmingCharacters(in: .whitespacesAndNewlines))
                } else {
                    continuation.resume(throwing: OllamaError.commandFailed(command: command, output: output, error: error))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum OllamaError: LocalizedError {
    case requestFailed(statusCode: Int, body: String)
    case commandFailed(command: String, output: String, error: String)

    var errorDescription: String? {
        switch self {
        case let .requestFailed(statusCode, body):
            "Ollama request failed with status \(statusCode): \(body)"
        case let .commandFailed(command, output, error):
            "Command failed: \(command)\n\(output)\n\(error)"
        }
    }
}
