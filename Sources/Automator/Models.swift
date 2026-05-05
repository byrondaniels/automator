import Foundation

enum ActivityEventKind: String, Codable, CaseIterable, Identifiable {
    case recordingStarted
    case recordingStopped
    case appChanged
    case windowChanged
    case contextSample
    case screenshotCaptured
    case ocrExtracted
    case clipboardChanged
    case mouseClick
    case keyboardShortcut
    case rawKeystroke
    case browserEvent
    case semanticAppEvent

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recordingStarted: "Recording started"
        case .recordingStopped: "Recording stopped"
        case .appChanged: "App changed"
        case .windowChanged: "Window changed"
        case .contextSample: "Context sample"
        case .screenshotCaptured: "Screenshot"
        case .ocrExtracted: "Screen text"
        case .clipboardChanged: "Clipboard changed"
        case .mouseClick: "Mouse click"
        case .keyboardShortcut: "Keyboard shortcut"
        case .rawKeystroke: "Keystroke"
        case .browserEvent: "Browser event"
        case .semanticAppEvent: "Semantic app event"
        }
    }
}

struct CaptureSettings: Codable, Hashable {
    var captureRawClipboardText: Bool = false
    var captureRawKeystrokes: Bool = false
    var captureBrowserDOM: Bool = true
    var capturePack: CapturePack = .mixed

    var deepLoggingEnabled: Bool {
        captureRawClipboardText || captureRawKeystrokes
    }

    init(
        captureRawClipboardText: Bool = false,
        captureRawKeystrokes: Bool = false,
        captureBrowserDOM: Bool = true,
        capturePack: CapturePack = .mixed
    ) {
        self.captureRawClipboardText = captureRawClipboardText
        self.captureRawKeystrokes = captureRawKeystrokes
        self.captureBrowserDOM = captureBrowserDOM
        self.capturePack = capturePack
    }

    private enum CodingKeys: String, CodingKey {
        case captureRawClipboardText
        case captureRawKeystrokes
        case captureBrowserDOM
        case capturePack
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        captureRawClipboardText = try container.decodeIfPresent(Bool.self, forKey: .captureRawClipboardText) ?? false
        captureRawKeystrokes = try container.decodeIfPresent(Bool.self, forKey: .captureRawKeystrokes) ?? false
        captureBrowserDOM = try container.decodeIfPresent(Bool.self, forKey: .captureBrowserDOM) ?? true
        capturePack = try container.decodeIfPresent(CapturePack.self, forKey: .capturePack) ?? .mixed
    }
}

enum CapturePack: String, Codable, CaseIterable, Identifiable, Hashable {
    case browser = "Browser"
    case files = "Files"
    case spreadsheet = "Spreadsheet"
    case messages = "Messages"
    case mixed = "Mixed"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .browser: "safari"
        case .files: "folder"
        case .spreadsheet: "tablecells"
        case .messages: "bubble.left.and.bubble.right"
        case .mixed: "square.stack.3d.up"
        }
    }

    var description: String {
        switch self {
        case .browser:
            "Best for web apps, forms, portals, admin panels, and Playwright drafts."
        case .files:
            "Best for Finder selections, downloads, PDFs, renames, folders, and Python scripts."
        case .spreadsheet:
            "Best for rows, columns, CSVs, spreadsheet-to-browser transfer, and data cleanup."
        case .messages:
            "Best for repetitive email or message drafting, triage, and attachment flows."
        case .mixed:
            "Best when the workflow crosses several apps and you are still discovering the pattern."
        }
    }
}

struct ActivityEvent: Codable, Identifiable, Hashable {
    var id = UUID()
    var timestamp: Date
    var kind: ActivityEventKind
    var appName: String?
    var bundleIdentifier: String?
    var windowTitle: String?
    var detail: String
    var metadata: [String: String]
    var privacy: PrivacyLevel

    init(
        timestamp: Date = Date(),
        kind: ActivityEventKind,
        appName: String? = nil,
        bundleIdentifier: String? = nil,
        windowTitle: String? = nil,
        detail: String,
        metadata: [String: String] = [:],
        privacy: PrivacyLevel = .safeMetadata
    ) {
        self.timestamp = timestamp
        self.kind = kind
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.windowTitle = windowTitle
        self.detail = detail
        self.metadata = metadata
        self.privacy = privacy
    }
}

enum PrivacyLevel: String, Codable, Hashable {
    case safeMetadata
    case sensitiveMetadata
    case userContent
}

struct WorkflowSession: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var startedAt: Date
    var endedAt: Date?
    var events: [ActivityEvent]
    var analysis: AnalysisResult?
    var captureSettings: CaptureSettings?
    var frequency: FrequencySettings?
    var annotations: WorkflowAnnotations?

    var duration: TimeInterval {
        (endedAt ?? Date()).timeIntervalSince(startedAt)
    }
}

struct WorkflowAnnotations: Codable, Hashable {
    var userLabel: String = ""
    var notes: String = ""
    var ignoredApps: [String] = []
}

struct AnalysisResult: Codable, Hashable {
    var generatedAt: Date
    var summary: String
    var metrics: WorkflowMetrics
    var evidenceDigest: EvidenceDigest?
    var workflowSteps: [WorkflowStep]?
    var cycleAnalysis: CycleAnalysis?
    var timeEstimate: TimeEstimate?
    var localLLMInsight: LocalLLMInsight?
    var automationDrafts: [AutomationDraft]?
    var validationChecks: [ValidationCheck]?
    var guidedRecordingPlan: GuidedRecordingPlan?
    var matchedPatterns: [WorkflowPattern]?
    var opportunityScore: OpportunityScore? = nil
    var sourceTargetInference: SourceTargetInference? = nil
    var repetitiveSignals: [String]
    var suggestions: [AutomationSuggestion]
    var implementationChecklist: [String]
}

struct OpportunityScore: Codable, Hashable {
    var score: Int
    var label: String
    var reasons: [String]
    var risks: [String]
}

struct SourceTargetInference: Codable, Hashable {
    var source: String
    var target: String
    var transferType: String
    var confidence: Double
    var evidence: [String]
}

struct LocalLLMInsight: Codable, Hashable {
    var generatedAt: Date
    var provider: String
    var model: String
    var promptVersion: String
    var response: String
    var errorMessage: String?
}

struct WorkflowStep: Codable, Identifiable, Hashable {
    var id = UUID()
    var startedAt: Date
    var endedAt: Date
    var kind: WorkflowStepKind
    var title: String
    var detail: String
    var appName: String?
    var eventCount: Int
    var evidence: [String]
}

enum WorkflowStepKind: String, Codable, Hashable {
    case appNavigation = "App navigation"
    case windowNavigation = "Window navigation"
    case browserInteraction = "Browser interaction"
    case clipboard = "Clipboard"
    case mouseInput = "Mouse input"
    case keyboardInput = "Keyboard input"
    case screenReading = "Screen reading"
    case rawInput = "Raw input"
    case fileWork = "File work"
    case context = "Context"
}

struct CycleAnalysis: Codable, Hashable {
    var repeatedCycleCount: Int
    var averageCycleSeconds: Int
    var confidence: Double
    var repeatedPattern: [String]
    var explanation: String
}

struct FrequencySettings: Codable, Hashable {
    var runsPerWeek: Int = 5
}

struct TimeEstimate: Codable, Hashable {
    var secondsPerRun: Int
    var runsPerWeek: Int
    var minutesPerWeek: Int
    var hoursPerMonth: Double
    var explanation: String
}

struct EvidenceDigest: Codable, Hashable {
    var observations: [String]
    var apps: [String]
    var windowTitles: [String]
    var ocrSnippets: [String]
    var detectedContentTypes: [String]
    var browserPages: [String]?
    var fileHints: [String]?
}

struct WorkflowMetrics: Codable, Hashable {
    var durationSeconds: Int
    var eventCount: Int
    var appSwitches: Int
    var clipboardChanges: Int
    var mouseClicks: Int
    var keyboardShortcuts: Int
    var screenshots: Int
    var ocrTextEvents: Int
    var uniqueApps: [String]
    var browserEvents: Int?
    var estimatedRepeatedCycles: Int
    var estimatedMinutesWastedPerRun: Int
}

struct AutomationSuggestion: Codable, Identifiable, Hashable {
    var id = UUID()
    var tool: AutomationTool
    var title: String
    var reason: String
    var difficulty: Difficulty
    var confidence: Double
    var nextSteps: [String]
}

enum AutomationTool: String, Codable, Hashable {
    case playwright = "Playwright"
    case python = "Python"
    case appleScript = "AppleScript"
    case keyboardMaestro = "Keyboard Maestro"
    case zapier = "Zapier or Make"
    case shortcuts = "Apple Shortcuts"
}

struct AutomationDraft: Codable, Identifiable, Hashable {
    var id = UUID()
    var tool: AutomationTool
    var title: String
    var language: String
    var draft: String
    var assumptions: [String]
    var safeTestPlan: [String]
}

struct AutomationRecipe: Codable, Identifiable, Hashable {
    var id = UUID()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var sourceSessionID: UUID
    var title: String
    var tool: AutomationTool
    var trigger: String
    var inputs: [String]
    var outputs: [String]
    var steps: [AutomationRecipeStep]
    var humanApprovalPoints: [String]
    var dryRunBehavior: String
    var requiredAppsOrAccounts: [String]
    var status: RecipeStatus = .draft
}

struct AutomationRecipeStep: Codable, Identifiable, Hashable {
    var id = UUID()
    var order: Int
    var title: String
    var detail: String
    var needsHumanApproval: Bool
}

enum RecipeStatus: String, Codable, CaseIterable, Hashable {
    case draft = "Draft"
    case testing = "Testing"
    case ready = "Ready"
    case blocked = "Blocked"
}

struct TestRunResult: Codable, Identifiable, Hashable {
    var id = UUID()
    var createdAt: Date = Date()
    var sourceSessionID: UUID
    var tool: AutomationTool
    var status: TestRunStatus
    var summary: String
    var checks: [ValidationCheck]
    var logs: [String]
    var workingDirectory: String?
    var executedCommand: String?
    var exitCode: Int32?
    var runMode: AutomationRunMode? = nil
}

enum TestRunStatus: String, Codable, Hashable {
    case ready = "Ready"
    case notReady = "Not Ready"
    case dangerous = "Dangerous"
}

enum AutomationRunMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case dryRun = "Dry Run"
    case sandbox = "Sandbox Run"
    case real = "Real Run"

    var id: String { rawValue }

    static var runnableModes: [AutomationRunMode] {
        [.dryRun, .sandbox]
    }

    var description: String {
        switch self {
        case .dryRun:
            "Compile or preflight the draft and only print intended actions."
        case .sandbox:
            "Run only against duplicate local sample data inside a session folder."
        case .real:
            "Blocked inside Automatowl for now. Export a handoff bundle and review it manually."
        }
    }
}

struct WorkflowPattern: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var category: CapturePack
    var description: String
    var recommendedTool: AutomationTool
    var confidence: Double
    var signals: [String]
}

struct ShareBundleArtifact: Codable, Hashable {
    var createdAt: Date
    var directoryPath: String
    var files: [String]
    var summary: String
}

struct SQLiteMigrationSnapshot: Hashable {
    var isReady: Bool = false
    var databasePath: String = ""
    var schemaVersion: Int = 0
    var status: String = "Not checked"
}

struct SigningStatusSnapshot: Hashable {
    var bundleIdentifier: String = "com.localfirst.automatowl"
    var signingAuthority: String = "Unknown"
    var isAdHoc: Bool = true
    var status: String = "Not checked"
}

struct GuidedRecordingPlan: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var instructions: [String]
    var targetEventCount: Int
    var targetCycleCount: Int
    var focusApps: [String]
    var missingEvidence: [String]
}

struct ValidationCheck: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var reason: String
    var status: ValidationStatus
}

enum ValidationStatus: String, Codable, Hashable {
    case ready = "Ready"
    case needsEvidence = "Needs evidence"
    case blocked = "Blocked"
}

struct BacklogItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var createdAt: Date = Date()
    var sourceSessionID: UUID
    var sourceSessionName: String
    var tool: AutomationTool
    var title: String
    var reason: String
    var status: BacklogStatus = .candidate
    var nextSteps: [String]
}

struct OpportunityWorkspace: Codable, Identifiable, Hashable {
    var id = UUID()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var title: String
    var status: OpportunityStatus = .capturing
    var capturePack: CapturePack
    var linkedSessionIDs: [UUID]
    var topTool: AutomationTool?
    var evidenceQuality: String
    var minutesPerWeek: Int
    var nextAction: String
    var notes: String = ""
    var artifactPaths: [String] = []
}

enum OpportunityStatus: String, Codable, CaseIterable, Hashable {
    case capturing = "Capturing"
    case readyToBuild = "Ready to Build"
    case draftBuilt = "Draft Built"
    case sandboxed = "Sandboxed"
    case handedOff = "Handed Off"
}

enum BacklogStatus: String, Codable, CaseIterable, Hashable {
    case candidate = "Candidate"
    case planned = "Planned"
    case building = "Building"
    case shipped = "Shipped"
}

struct WorkflowMemoryItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var signature: String
    var title: String
    var apps: [String]
    var topTool: AutomationTool?
    var sessionIDs: [UUID]
    var count: Int
    var lastSeenAt: Date
    var minutesPerWeek: Int
    var confidence: Double
}

extension ActivityEvent {
    private enum CodingKeys: String, CodingKey {
        case id
        case timestamp
        case kind
        case appName
        case bundleIdentifier
        case windowTitle
        case detail
        case metadata
        case privacy
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        timestamp = try container.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
        kind = try container.decodeIfPresent(ActivityEventKind.self, forKey: .kind) ?? .contextSample
        appName = try container.decodeIfPresent(String.self, forKey: .appName)
        bundleIdentifier = try container.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        windowTitle = try container.decodeIfPresent(String.self, forKey: .windowTitle)
        detail = try container.decodeIfPresent(String.self, forKey: .detail) ?? kind.label
        metadata = try container.decodeIfPresent([String: String].self, forKey: .metadata) ?? [:]
        privacy = try container.decodeIfPresent(PrivacyLevel.self, forKey: .privacy) ?? .safeMetadata
    }
}

extension WorkflowSession {
    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case startedAt
        case endedAt
        case events
        case analysis
        case captureSettings
        case frequency
        case annotations
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Recovered Recording"
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt) ?? Date()
        endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
        events = try container.decodeIfPresent([ActivityEvent].self, forKey: .events) ?? []
        analysis = try container.decodeIfPresent(AnalysisResult.self, forKey: .analysis)
        captureSettings = try container.decodeIfPresent(CaptureSettings.self, forKey: .captureSettings)
        frequency = try container.decodeIfPresent(FrequencySettings.self, forKey: .frequency)
        annotations = try container.decodeIfPresent(WorkflowAnnotations.self, forKey: .annotations)
    }
}

extension AutomationRecipe {
    private enum CodingKeys: String, CodingKey {
        case id
        case createdAt
        case updatedAt
        case sourceSessionID
        case title
        case tool
        case trigger
        case inputs
        case outputs
        case steps
        case humanApprovalPoints
        case dryRunBehavior
        case requiredAppsOrAccounts
        case status
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        sourceSessionID = try container.decodeIfPresent(UUID.self, forKey: .sourceSessionID) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Recovered Recipe"
        tool = try container.decodeIfPresent(AutomationTool.self, forKey: .tool) ?? .shortcuts
        trigger = try container.decodeIfPresent(String.self, forKey: .trigger) ?? "Manual trigger"
        inputs = try container.decodeIfPresent([String].self, forKey: .inputs) ?? []
        outputs = try container.decodeIfPresent([String].self, forKey: .outputs) ?? []
        steps = try container.decodeIfPresent([AutomationRecipeStep].self, forKey: .steps) ?? []
        humanApprovalPoints = try container.decodeIfPresent([String].self, forKey: .humanApprovalPoints) ?? []
        dryRunBehavior = try container.decodeIfPresent(String.self, forKey: .dryRunBehavior) ?? "Preview intended actions without changing data."
        requiredAppsOrAccounts = try container.decodeIfPresent([String].self, forKey: .requiredAppsOrAccounts) ?? []
        status = try container.decodeIfPresent(RecipeStatus.self, forKey: .status) ?? .draft
    }
}

extension AutomationRecipeStep {
    private enum CodingKeys: String, CodingKey {
        case id
        case order
        case title
        case detail
        case needsHumanApproval
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        order = try container.decodeIfPresent(Int.self, forKey: .order) ?? 1
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Recovered Step"
        detail = try container.decodeIfPresent(String.self, forKey: .detail) ?? ""
        needsHumanApproval = try container.decodeIfPresent(Bool.self, forKey: .needsHumanApproval) ?? true
    }
}

extension TestRunResult {
    private enum CodingKeys: String, CodingKey {
        case id
        case createdAt
        case sourceSessionID
        case tool
        case status
        case summary
        case checks
        case logs
        case workingDirectory
        case executedCommand
        case exitCode
        case runMode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        sourceSessionID = try container.decodeIfPresent(UUID.self, forKey: .sourceSessionID) ?? UUID()
        tool = try container.decodeIfPresent(AutomationTool.self, forKey: .tool) ?? .shortcuts
        status = try container.decodeIfPresent(TestRunStatus.self, forKey: .status) ?? .notReady
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? "Recovered test run"
        checks = try container.decodeIfPresent([ValidationCheck].self, forKey: .checks) ?? []
        logs = try container.decodeIfPresent([String].self, forKey: .logs) ?? []
        workingDirectory = try container.decodeIfPresent(String.self, forKey: .workingDirectory)
        executedCommand = try container.decodeIfPresent(String.self, forKey: .executedCommand)
        exitCode = try container.decodeIfPresent(Int32.self, forKey: .exitCode)
        runMode = try container.decodeIfPresent(AutomationRunMode.self, forKey: .runMode)
    }
}

struct AutomationBuildArtifact: Codable, Hashable {
    var createdAt: Date
    var directoryPath: String
    var files: [String]
    var summary: String
}

enum Difficulty: String, Codable, Hashable {
    case low = "Low"
    case medium = "Medium"
    case high = "High"
}

struct PermissionSnapshot: Hashable {
    var accessibilityTrusted: Bool = false
    var screenRecordingTrusted: Bool = false
    var inputMonitoringTrusted: Bool = false

    var missingPermissions: [String] {
        var values: [String] = []
        if !accessibilityTrusted { values.append("Accessibility") }
        if !screenRecordingTrusted { values.append("Screen Recording") }
        if !inputMonitoringTrusted { values.append("Input Monitoring") }
        return values
    }
}

struct OllamaSetupSnapshot: Hashable {
    var isChecking: Bool = false
    var isInstalling: Bool = false
    var isStarting: Bool = false
    var isPullingModel: Bool = false
    var isServerReachable: Bool = false
    var isCLIInstalled: Bool = false
    var isModelAvailable: Bool = false
    var installedVersion: String?
    var status: String = "Not checked"

    var isBusy: Bool {
        isChecking || isInstalling || isStarting || isPullingModel
    }
}
