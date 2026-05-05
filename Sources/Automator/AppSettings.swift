import Foundation

struct AppSettings: Codable, Hashable {
    var captureRawClipboardText: Bool = false
    var captureRawKeystrokes: Bool = false
    var captureBrowserDOM: Bool = true
    var useLocalLLM: Bool = false
    var runLocalLLMAfterRecording: Bool = false
    var ollamaBaseURL: String = "http://127.0.0.1:11434"
    var ollamaModel: String = "llama3.2"
    var hasDismissedOnboarding: Bool = false
    var recordingGoal: String = ""
    var capturePack: CapturePack = .mixed
    var expectsSensitiveData: Bool = false

    var captureSettings: CaptureSettings {
        CaptureSettings(
            captureRawClipboardText: captureRawClipboardText,
            captureRawKeystrokes: captureRawKeystrokes,
            captureBrowserDOM: captureBrowserDOM,
            capturePack: capturePack
        )
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case captureRawClipboardText
        case captureRawKeystrokes
        case captureBrowserDOM
        case useLocalLLM
        case runLocalLLMAfterRecording
        case ollamaBaseURL
        case ollamaModel
        case hasDismissedOnboarding
        case recordingGoal
        case capturePack
        case expectsSensitiveData
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        captureRawClipboardText = try container.decodeIfPresent(Bool.self, forKey: .captureRawClipboardText) ?? false
        captureRawKeystrokes = try container.decodeIfPresent(Bool.self, forKey: .captureRawKeystrokes) ?? false
        captureBrowserDOM = try container.decodeIfPresent(Bool.self, forKey: .captureBrowserDOM) ?? true
        useLocalLLM = try container.decodeIfPresent(Bool.self, forKey: .useLocalLLM) ?? false
        runLocalLLMAfterRecording = try container.decodeIfPresent(Bool.self, forKey: .runLocalLLMAfterRecording) ?? false
        ollamaBaseURL = try container.decodeIfPresent(String.self, forKey: .ollamaBaseURL) ?? "http://127.0.0.1:11434"
        ollamaModel = try container.decodeIfPresent(String.self, forKey: .ollamaModel) ?? "llama3.2"
        hasDismissedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasDismissedOnboarding) ?? false
        recordingGoal = try container.decodeIfPresent(String.self, forKey: .recordingGoal) ?? ""
        capturePack = try container.decodeIfPresent(CapturePack.self, forKey: .capturePack) ?? .mixed
        expectsSensitiveData = try container.decodeIfPresent(Bool.self, forKey: .expectsSensitiveData) ?? false
    }
}

struct AppSettingsStore {
    private let key = "Automatowl.AppSettings"

    func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    func save(_ settings: AppSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
