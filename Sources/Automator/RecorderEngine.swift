import AppKit
import ApplicationServices
import CryptoKit
import Foundation
import IOKit.hid
import Vision

@MainActor
final class RecorderEngine: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var currentSession: WorkflowSession?
    @Published private(set) var sessions: [WorkflowSession] = []
    @Published private(set) var permissions = PermissionSnapshot()
    @Published var settings: AppSettings
    @Published var selectedSessionID: UUID?
    @Published var errorMessage: String?
    @Published private(set) var isRunningLocalLLM = false
    @Published private(set) var localLLMStatus: String?
    @Published private(set) var ollamaSetup = OllamaSetupSnapshot()
    @Published private(set) var backlogItems: [BacklogItem] = []
    @Published private(set) var memoryItems: [WorkflowMemoryItem] = []
    @Published private(set) var opportunityWorkspaces: [OpportunityWorkspace] = []
    @Published private(set) var recipes: [AutomationRecipe] = []
    @Published private(set) var testRuns: [TestRunResult] = []
    @Published private(set) var sqliteMigration = SQLiteMigrationSnapshot()
    @Published private(set) var signingStatus = SigningStatusSnapshot()
    @Published var noticeMessage: String?

    private let store: RecordingStore
    private let backlogStore: BacklogStore
    private let memoryStore: WorkflowMemoryStore
    private let opportunityStore: OpportunityWorkspaceStore
    private let recipeStore: AutomationRecipeStore
    private let testRunStore: TestRunStore
    private let sqliteMigrationService: SQLiteMigrationService
    private let signingStatusService = SigningStatusService()
    private let settingsStore = AppSettingsStore()
    private let analyzer = AnalysisEngine()
    private let ollamaService = OllamaService()
    private let ocrService = ScreenOCRService()
    private let semanticSampler = SemanticAppSampler()
    private let artifactBuilder: AutomationArtifactBuilder
    private let testExecutor: LocalTestExecutor
    private var browserEventReceiver: BrowserEventReceiver?
    private var contextTimer: Timer?
    private var clipboardTimer: Timer?
    private var screenshotTimer: Timer?
    private var autosaveTimer: Timer?
    private var mouseMonitor: Any?
    private var keyboardMonitor: Any?
    private var lastAppName: String?
    private var lastWindowTitle: String?
    private var lastSemanticFingerprint: String?
    private var lastPasteboardChangeCount = NSPasteboard.general.changeCount
    private var isCapturingScreenshot = false
    private var lastAutosaveError: String?
    private var ollamaServeProcess: Process?

    init(store: RecordingStore) {
        self.store = store
        self.backlogStore = BacklogStore(rootURL: store.rootURL)
        self.memoryStore = WorkflowMemoryStore(rootURL: store.rootURL)
        self.opportunityStore = OpportunityWorkspaceStore(rootURL: store.rootURL)
        self.recipeStore = AutomationRecipeStore(rootURL: store.rootURL)
        self.testRunStore = TestRunStore(rootURL: store.rootURL)
        self.sqliteMigrationService = SQLiteMigrationService(rootURL: store.rootURL)
        self.artifactBuilder = AutomationArtifactBuilder(store: store)
        self.testExecutor = LocalTestExecutor(store: store)
        self.settings = settingsStore.load()
        refreshPermissions(prompt: false)
        loadSessions()
        loadBacklog()
        loadMemory()
        loadOpportunities()
        loadRecipes()
        loadTestRuns()
        refreshInfrastructureStatus()
        startBrowserEventReceiver()
    }

    var selectedSession: WorkflowSession? {
        if let currentSession, isRecording {
            return currentSession
        }
        guard let selectedSessionID else {
            return sessions.first
        }
        return sessions.first { $0.id == selectedSessionID }
    }

    func startRecording() {
        guard !isRecording else { return }
        refreshPermissions(prompt: false)

        let session = WorkflowSession(
            name: "Recording \(Date().formatted(date: .abbreviated, time: .shortened))",
            startedAt: Date(),
            events: [
                ActivityEvent(
                    kind: .recordingStarted,
                    detail: settings.recordingGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Recording started locally."
                        : "Recording started locally for goal: \(settings.recordingGoal).",
                    metadata: settings.recordingGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? [:]
                        : ["recordingGoal": settings.recordingGoal]
                )
            ],
            captureSettings: settings.captureSettings,
            annotations: settings.recordingGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : WorkflowAnnotations(userLabel: settings.recordingGoal, notes: "", ignoredApps: [])
        )
        currentSession = session
        selectedSessionID = session.id
        isRecording = true
        lastAppName = nil
        lastWindowTitle = nil
        lastSemanticFingerprint = nil
        lastPasteboardChangeCount = NSPasteboard.general.changeCount

        sampleContext(force: true)
        appendCaptureModeEvent()
        appendMissingPermissionEvents()
        if permissions.screenRecordingTrusted {
            captureScreenshotSample(reason: "Initial screen sample")
        } else {
            append(ActivityEvent(
                kind: .screenshotCaptured,
                detail: "Screen Recording permission is not enabled, so screenshot and OCR capture were skipped.",
                privacy: .safeMetadata
            ))
        }
        startTimers()
        startEventMonitors()
    }

    func stopRecording() {
        guard isRecording, var session = currentSession else { return }
        stopTimers()
        stopEventMonitors()

        append(ActivityEvent(kind: .recordingStopped, detail: "Recording stopped."))
        session = currentSession ?? session
        session.endedAt = Date()
        session.analysis = analyzer.analyze(session)
        currentSession = session

        do {
            try store.save(session)
            sessions.removeAll { $0.id == session.id }
            sessions.insert(session, at: 0)
            selectedSessionID = session.id
            updateWorkflowMemory(with: session)
            upsertOpportunityWorkspace(with: session, artifact: nil, status: nil)
            currentSession = nil
            isRecording = false
            if settings.useLocalLLM && settings.runLocalLLMAfterRecording {
                Task { await runLocalLLM(for: session) }
            }
        } catch {
            errorMessage = "Could not save recording: \(error.localizedDescription)"
            sessions.removeAll { $0.id == session.id }
            sessions.insert(session, at: 0)
            selectedSessionID = session.id
            currentSession = session
            isRecording = false
        }
    }

    func deleteSelectedSession() {
        guard let session = selectedSession, !isRecording else { return }
        do {
            try store.delete(session)
            sessions.removeAll { $0.id == session.id }
            selectedSessionID = sessions.first?.id
        } catch {
            errorMessage = "Could not delete session: \(error.localizedDescription)"
        }
    }

    func reanalyze(_ session: WorkflowSession) {
        guard !isRecording else { return }
        var updatedSession = session
        updatedSession.analysis = analyzer.analyze(updatedSession)

        do {
            try store.save(updatedSession)
            sessions.removeAll { $0.id == updatedSession.id }
            sessions.append(updatedSession)
            sessions.sort { $0.startedAt > $1.startedAt }
            selectedSessionID = updatedSession.id
        } catch {
            errorMessage = "Could not reanalyze session: \(error.localizedDescription)"
        }
    }

    func runLocalLLM(for session: WorkflowSession) async {
        guard !isRecording else { return }
        guard !isRunningLocalLLM else { return }

        isRunningLocalLLM = true
        localLLMStatus = "Running local LLM..."
        defer {
            isRunningLocalLLM = false
        }

        var promptSession = latestSession(for: session.id) ?? session
        if promptSession.analysis == nil {
            promptSession.analysis = analyzer.analyze(promptSession)
        }
        guard let promptAnalysis = promptSession.analysis else {
            localLLMStatus = nil
            return
        }

        let prompt = WorkflowPromptBuilder.prompt(for: promptSession, analysis: promptAnalysis)
        let insight: LocalLLMInsight
        do {
            let response = try await ollamaService.generate(
                baseURL: settings.ollamaBaseURL,
                model: settings.ollamaModel,
                prompt: prompt
            )
            insight = LocalLLMInsight(
                generatedAt: Date(),
                provider: "Ollama",
                model: settings.ollamaModel,
                promptVersion: WorkflowPromptBuilder.version,
                response: response,
                errorMessage: nil
            )
            localLLMStatus = "Local LLM analysis complete."
        } catch {
            insight = LocalLLMInsight(
                generatedAt: Date(),
                provider: "Ollama",
                model: settings.ollamaModel,
                promptVersion: WorkflowPromptBuilder.version,
                response: "",
                errorMessage: error.localizedDescription
            )
            localLLMStatus = "Local LLM failed."
        }

        var latest = latestSession(for: session.id) ?? promptSession
        var latestAnalysis = latest.analysis ?? analyzer.analyze(latest)
        latestAnalysis.localLLMInsight = insight
        latest.analysis = latestAnalysis
        saveUpdatedSession(latest, errorPrefix: "Could not save local LLM result")
    }

    func updateFrequency(_ session: WorkflowSession, runsPerWeek: Int) {
        guard !isRecording else { return }
        var updatedSession = session
        updatedSession.frequency = FrequencySettings(runsPerWeek: max(0, runsPerWeek))
        updatedSession.analysis = analyzer.analyze(updatedSession)
        saveUpdatedSession(updatedSession, errorPrefix: "Could not update frequency")
    }

    func updateAnnotations(_ session: WorkflowSession, update: (inout WorkflowAnnotations) -> Void) {
        guard !isRecording else { return }
        var updatedSession = session
        var annotations = updatedSession.annotations ?? WorkflowAnnotations()
        update(&annotations)
        updatedSession.annotations = annotations
        saveUpdatedSession(updatedSession, errorPrefix: "Could not update workflow label")
    }

    func startGuidedRecording(from session: WorkflowSession) {
        guard !isRecording else { return }
        refreshPermissions(prompt: false)
        let plan = session.analysis?.guidedRecordingPlan ?? GuidedRecordingPlan(
            title: "Guided pass for \(session.name)",
            instructions: [
                "Repeat the workflow from the first real manual step.",
                "Complete the same loop at least two times.",
                "Stop after the final result is visible."
            ],
            targetEventCount: 20,
            targetCycleCount: 2,
            focusApps: session.analysis?.metrics.uniqueApps ?? [],
            missingEvidence: ["A cleaner repeated loop"]
        )

        var guided = WorkflowSession(
            name: "Guided \(Date().formatted(date: .abbreviated, time: .shortened))",
            startedAt: Date(),
            events: [
                ActivityEvent(
                    kind: .recordingStarted,
                    detail: "Guided recording started from \(session.name).",
                    metadata: [
                        "sourceSessionID": session.id.uuidString,
                        "targetCycleCount": "\(plan.targetCycleCount)",
                        "targetEventCount": "\(plan.targetEventCount)"
                    ]
                )
            ],
            captureSettings: settings.captureSettings,
            annotations: WorkflowAnnotations(
                userLabel: session.annotations?.userLabel.isEmpty == false ? "\(session.annotations?.userLabel ?? "") rerun" : "Guided rerun",
                notes: plan.instructions.joined(separator: " "),
                ignoredApps: []
            )
        )
        guided.events.append(ActivityEvent(
            kind: .contextSample,
            detail: "Guided target: \(plan.title)",
            metadata: [
                "focusApps": plan.focusApps.joined(separator: ", "),
                "missingEvidence": plan.missingEvidence.joined(separator: " | ")
            ],
            privacy: .safeMetadata
        ))

        currentSession = guided
        selectedSessionID = guided.id
        isRecording = true
        lastAppName = nil
        lastWindowTitle = nil
        lastSemanticFingerprint = nil
        lastPasteboardChangeCount = NSPasteboard.general.changeCount

        sampleContext(force: true)
        appendCaptureModeEvent()
        appendMissingPermissionEvents()
        if permissions.screenRecordingTrusted {
            captureScreenshotSample(reason: "Initial guided screen sample")
        }
        startTimers()
        startEventMonitors()
    }

    func dismissOnboarding() {
        updateSettings { settings in
            settings.hasDismissedOnboarding = true
        }
    }

    func addToBacklog(session: WorkflowSession, suggestion: AutomationSuggestion) {
        let item = BacklogItem(
            sourceSessionID: session.id,
            sourceSessionName: session.name,
            tool: suggestion.tool,
            title: suggestion.title,
            reason: suggestion.reason,
            nextSteps: suggestion.nextSteps
        )
        backlogItems.insert(item, at: 0)
        saveBacklog()
    }

    func buildAutomationDraft(session: WorkflowSession, draft: AutomationDraft) {
        do {
            let artifact = try artifactBuilder.buildDraft(session: session, draft: draft)
            upsertOpportunityWorkspace(with: session, artifact: artifact, status: .draftBuilt)
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: artifact.directoryPath)])
            noticeMessage = "\(artifact.summary) Files are in \(artifact.directoryPath)."
        } catch {
            errorMessage = "Could not build automation draft: \(error.localizedDescription)"
        }
    }

    func createSandboxPreview(session: WorkflowSession, draft: AutomationDraft) {
        do {
            let artifact = try artifactBuilder.createSandboxPreview(session: session, draft: draft)
            upsertOpportunityWorkspace(with: session, artifact: artifact, status: .sandboxed)
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: artifact.directoryPath)])
            noticeMessage = "\(artifact.summary) Folder: \(artifact.directoryPath)."
        } catch {
            errorMessage = "Could not create sandbox preview: \(error.localizedDescription)"
        }
    }

    func makeItReal(session: WorkflowSession, draft: AutomationDraft) {
        do {
            let artifact = try artifactBuilder.makeItRealBundle(session: session, draft: draft)
            upsertOpportunityWorkspace(with: session, artifact: artifact, status: .handedOff)
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: artifact.directoryPath)])
            noticeMessage = "\(artifact.summary) Folder: \(artifact.directoryPath)."
        } catch {
            errorMessage = "Could not create Make It Real bundle: \(error.localizedDescription)"
        }
    }

    func createRecipe(session: WorkflowSession, draft: AutomationDraft? = nil) {
        guard let analysis = session.analysis else { return }
        let suggestion = analysis.suggestions.first { $0.title != "No strong automation detected yet" } ?? analysis.suggestions.first
        let selectedDraft = draft ?? analysis.automationDrafts?.first
        let steps = (analysis.workflowSteps ?? []).prefix(8).enumerated().map { index, step in
            AutomationRecipeStep(
                order: index + 1,
                title: step.title,
                detail: step.detail,
                needsHumanApproval: step.kind == .rawInput || step.kind == .clipboard || step.kind == .fileWork
            )
        }
        let recipe = AutomationRecipe(
            sourceSessionID: session.id,
            title: session.annotations?.userLabel.isEmpty == false ? session.annotations?.userLabel ?? session.name : suggestion?.title ?? session.name,
            tool: selectedDraft?.tool ?? suggestion?.tool ?? .shortcuts,
            trigger: "Manual review trigger until tested",
            inputs: recipeInputs(from: analysis),
            outputs: ["Verified result matching the recorded workflow outcome"],
            steps: steps.isEmpty ? [
                AutomationRecipeStep(order: 1, title: "Repeat captured workflow", detail: analysis.summary, needsHumanApproval: true)
            ] : steps,
            humanApprovalPoints: ["Before writing, deleting, submitting, sending, or updating production data"],
            dryRunBehavior: "Print or preview intended actions without changing real data.",
            requiredAppsOrAccounts: analysis.metrics.uniqueApps
        )
        recipes.insert(recipe, at: 0)
        saveRecipes()
        upsertOpportunityWorkspace(with: session, artifact: nil, status: .readyToBuild)
        noticeMessage = "Recipe created for \(recipe.title)."
    }

    func buildRecipeDraft(session: WorkflowSession, recipe: AutomationRecipe) {
        let draft = automationDraft(from: recipe)
        buildAutomationDraft(session: session, draft: draft)
    }

    func createRecipeSandbox(session: WorkflowSession, recipe: AutomationRecipe) {
        let draft = automationDraft(from: recipe)
        createSandboxPreview(session: session, draft: draft)
    }

    func runRecipeLocalTest(session: WorkflowSession, recipe: AutomationRecipe, mode: AutomationRunMode = .dryRun) {
        let draft = automationDraft(from: recipe)
        runLocalTest(session: session, draft: draft, mode: mode)
    }

    func runLocalTest(session: WorkflowSession, draft: AutomationDraft, mode: AutomationRunMode = .dryRun) {
        Task {
            let execution = await testExecutor.run(session: session, draft: draft, mode: mode)
            var checks = localTestChecks(session: session, draft: draft, mode: mode)
            checks.append(ValidationCheck(
                title: "Sandbox execution",
                reason: execution.exitCode == 0
                    ? "\(mode.rawValue) command completed successfully."
                    : "\(mode.rawValue) command exited with code \(execution.exitCode). Review logs.",
                status: execution.exitCode == 0 ? .ready : .needsEvidence
            ))
            let dangerous = checks.contains { $0.status == .blocked }
            let notReady = checks.contains { $0.status == .needsEvidence }
            let status: TestRunStatus = dangerous ? .dangerous : notReady ? .notReady : .ready
            let result = TestRunResult(
                sourceSessionID: session.id,
                tool: draft.tool,
                status: status,
                summary: localTestSummary(status: status, tool: draft.tool),
                checks: checks,
                logs: localTestLogs(session: session, draft: draft, checks: checks) + execution.logs,
                workingDirectory: execution.workingDirectory,
                executedCommand: execution.executedCommand,
                exitCode: execution.exitCode,
                runMode: mode
            )
            testRuns.insert(result, at: 0)
            saveTestRuns()
            noticeMessage = "\(mode.rawValue) complete: \(result.status.rawValue)."
        }
    }

    func createDemoSession() {
        guard !isRecording else { return }
        let startedAt = Date().addingTimeInterval(-126)
        let events = demoEvents(startedAt: startedAt)
        var session = WorkflowSession(
            name: "Demo: Spreadsheet to Browser Form",
            startedAt: startedAt,
            endedAt: Date().addingTimeInterval(-4),
            events: events,
            captureSettings: CaptureSettings(captureBrowserDOM: true, capturePack: .spreadsheet),
            frequency: FrequencySettings(runsPerWeek: 12),
            annotations: WorkflowAnnotations(
                userLabel: "Copy invoice rows into a vendor portal",
                notes: "Synthetic demo session. Shows what Automatowl looks like after a strong recording.",
                ignoredApps: []
            )
        )
        session.analysis = analyzer.analyze(session)
        do {
            try store.save(session)
            sessions.removeAll { $0.id == session.id }
            sessions.insert(session, at: 0)
            selectedSessionID = session.id
            updateWorkflowMemory(with: session)
            upsertOpportunityWorkspace(with: session, artifact: nil, status: .readyToBuild)
            noticeMessage = "Demo session created. Open it to see the replay, score, recipe, and evidence flow."
        } catch {
            errorMessage = "Could not create demo session: \(error.localizedDescription)"
        }
    }

    func createShareBundle(session: WorkflowSession) {
        do {
            let artifact = try artifactBuilder.createShareBundle(session: session)
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: artifact.directoryPath)])
            noticeMessage = "\(artifact.summary) Folder: \(artifact.directoryPath)."
        } catch {
            errorMessage = "Could not create share bundle: \(error.localizedDescription)"
        }
    }

    func redactEvidenceItem(session: WorkflowSession, eventID: UUID) {
        guard !isRecording else { return }
        var updatedSession = session
        updatedSession.events = updatedSession.events.map { event in
            guard event.id == eventID else { return event }
            var redacted = event
            redacted.metadata.removeValue(forKey: "rawText")
            redacted.metadata.removeValue(forKey: "characters")
            redacted.metadata.removeValue(forKey: "charactersIgnoringModifiers")
            redacted.metadata.removeValue(forKey: "ocrPreview")
            redacted.metadata.removeValue(forKey: "text")
            redacted.metadata.removeValue(forKey: "valuePreview")
            redacted.metadata.removeValue(forKey: "selectedPaths")
            redacted.metadata.removeValue(forKey: "downloadNames")
            redacted.detail = "\(event.kind.label) text evidence was redacted."
            redacted.privacy = .safeMetadata
            return redacted
        }
        updatedSession.analysis = analyzer.analyze(updatedSession)
        saveUpdatedSession(updatedSession, errorPrefix: "Could not redact evidence item")
    }

    func deleteEvidenceScreenshot(session: WorkflowSession, eventID: UUID) {
        guard !isRecording else { return }
        var updatedSession = session
        let targetPath = session.events.first(where: { $0.id == eventID })?.metadata["screenshotPath"]
        updatedSession.events = updatedSession.events.map { event in
            guard event.id == eventID || (targetPath != nil && event.metadata["screenshotPath"] == targetPath) else { return event }
            var redacted = event
            redacted.metadata.removeValue(forKey: "screenshotPath")
            redacted.metadata.removeValue(forKey: "ocrPreview")
            if redacted.kind == .ocrExtracted {
                redacted.detail = "OCR text was deleted with its screenshot."
            } else {
                redacted.detail = "Screenshot was deleted from this evidence item."
            }
            redacted.privacy = .safeMetadata
            return redacted
        }
        if let deletedPath = targetPath, FileManager.default.fileExists(atPath: deletedPath) {
            try? FileManager.default.removeItem(atPath: deletedPath)
        }
        updatedSession.analysis = analyzer.analyze(updatedSession)
        saveUpdatedSession(updatedSession, errorPrefix: "Could not delete evidence screenshot")
    }

    func exportRecipeRunbook(session: WorkflowSession, recipe: AutomationRecipe) {
        do {
            let directory = store.sessionDirectoryURL(for: session.id)
                .appending(path: "runbooks", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appending(path: "\(slug(recipe.title))-runbook.md")
            try recipeRunbook(session: session, recipe: recipe).write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            noticeMessage = "Recipe runbook exported to \(url.path)."
        } catch {
            errorMessage = "Could not export recipe runbook: \(error.localizedDescription)"
        }
    }

    func updateOpportunityStatus(_ workspace: OpportunityWorkspace, status: OpportunityStatus) {
        guard let index = opportunityWorkspaces.firstIndex(where: { $0.id == workspace.id }) else { return }
        opportunityWorkspaces[index].status = status
        opportunityWorkspaces[index].updatedAt = Date()
        saveOpportunities()
    }

    func updateRecipe(_ recipe: AutomationRecipe, update: (inout AutomationRecipe) -> Void) {
        guard let index = recipes.firstIndex(where: { $0.id == recipe.id }) else { return }
        var updated = recipes[index]
        update(&updated)
        updated.updatedAt = Date()
        recipes[index] = updated
        recipes.sort { $0.updatedAt > $1.updatedAt }
        saveRecipes()
    }

    func updateRecipeStep(_ recipe: AutomationRecipe, step: AutomationRecipeStep, update: (inout AutomationRecipeStep) -> Void) {
        updateRecipe(recipe) { recipe in
            guard let index = recipe.steps.firstIndex(where: { $0.id == step.id }) else { return }
            var updatedStep = recipe.steps[index]
            update(&updatedStep)
            recipe.steps[index] = updatedStep
        }
    }

    func refreshInfrastructureStatus() {
        sqliteMigration = sqliteMigrationService.ensureDatabase()
        signingStatus = signingStatusService.inspectCurrentBundle()
    }

    func updateBacklogStatus(_ item: BacklogItem, status: BacklogStatus) {
        guard let index = backlogItems.firstIndex(where: { $0.id == item.id }) else { return }
        backlogItems[index].status = status
        saveBacklog()
    }

    func deleteBacklogItem(_ item: BacklogItem) {
        backlogItems.removeAll { $0.id == item.id }
        saveBacklog()
    }

    func redactSensitiveText(_ session: WorkflowSession) {
        guard !isRecording else { return }
        var updatedSession = session
        updatedSession.events = updatedSession.events.map { event in
            var redacted = event
            redacted.metadata.removeValue(forKey: "rawText")
            redacted.metadata.removeValue(forKey: "characters")
            redacted.metadata.removeValue(forKey: "charactersIgnoringModifiers")
            redacted.metadata.removeValue(forKey: "ocrPreview")
            redacted.metadata.removeValue(forKey: "text")
            redacted.metadata.removeValue(forKey: "valuePreview")
            redacted.metadata.removeValue(forKey: "selectedPaths")
            redacted.metadata.removeValue(forKey: "downloadNames")

            if redacted.kind == .rawKeystroke {
                redacted.detail = "Raw keystroke was redacted."
                redacted.privacy = .safeMetadata
            }
            if redacted.kind == .ocrExtracted {
                redacted.detail = "OCR text was redacted."
                redacted.privacy = .safeMetadata
            }
            if redacted.kind == .clipboardChanged {
                redacted.detail = "Clipboard content was redacted. Metadata remains."
                redacted.privacy = .sensitiveMetadata
            }
            if redacted.kind == .browserEvent {
                redacted.detail = "Browser text evidence was redacted. URL and target metadata remain."
                redacted.privacy = .sensitiveMetadata
            }
            if redacted.kind == .semanticAppEvent {
                redacted.detail = "File path evidence was redacted."
                redacted.privacy = .safeMetadata
            }
            return redacted
        }
        updatedSession.analysis = analyzer.analyze(updatedSession)
        saveUpdatedSession(updatedSession, errorPrefix: "Could not redact session")
    }

    func deleteScreenshots(_ session: WorkflowSession) {
        guard !isRecording else { return }
        var updatedSession = session
        updatedSession.events = updatedSession.events.map { event in
            var redacted = event
            if redacted.metadata["screenshotPath"] != nil {
                redacted.metadata.removeValue(forKey: "screenshotPath")
                redacted.metadata.removeValue(forKey: "ocrPreview")
                if redacted.kind == .screenshotCaptured {
                    redacted.detail = "Screenshot was deleted from this session."
                }
                if redacted.kind == .ocrExtracted {
                    redacted.detail = "OCR text was deleted with its screenshot."
                    redacted.privacy = .safeMetadata
                }
            }
            return redacted
        }

        do {
            try store.deleteScreenshots(for: session.id)
            updatedSession.analysis = analyzer.analyze(updatedSession)
            saveUpdatedSession(updatedSession, errorPrefix: "Could not update session after deleting screenshots")
        } catch {
            errorMessage = "Could not delete screenshots: \(error.localizedDescription)"
        }
    }

    func reload() {
        loadSessions()
    }

    func revealSessionFolder(_ session: WorkflowSession) {
        let url = store.sessionDirectoryURL(for: session.id)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func refreshPermissions(prompt: Bool) {
        if prompt {
            let accessibilityOptions = [
                "AXTrustedCheckOptionPrompt": true
            ] as CFDictionary
            AXIsProcessTrustedWithOptions(accessibilityOptions)
        }
        let accessibilityTrusted = AXIsProcessTrusted()

        if prompt && !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        }
        let screenTrusted = CGPreflightScreenCaptureAccess()

        if prompt && IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
            IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        }
        let inputMonitoringTrusted = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted

        permissions = PermissionSnapshot(
            accessibilityTrusted: accessibilityTrusted,
            screenRecordingTrusted: screenTrusted,
            inputMonitoringTrusted: inputMonitoringTrusted
        )
    }

    func requestAllPermissions() {
        refreshPermissions(prompt: true)
        openPrivacyPane(.screenRecording)
    }

    func openPrivacyPane(_ pane: PrivacyPane) {
        guard let url = URL(string: pane.urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    func updateSettings(_ update: (inout AppSettings) -> Void) {
        update(&settings)
        settingsStore.save(settings)
    }

    func refreshOllamaStatus() async {
        ollamaSetup.isChecking = true
        ollamaSetup.status = "Checking Ollama..."
        defer { ollamaSetup.isChecking = false }

        let cliInstalled = await ollamaService.isCLIInstalled()
        var serverReachable = false
        var version: String?
        var modelAvailable = false

        do {
            version = try await ollamaService.version(baseURL: settings.ollamaBaseURL)
            serverReachable = true
            let models = try await ollamaService.installedModels(baseURL: settings.ollamaBaseURL)
            modelAvailable = modelIsAvailable(settings.ollamaModel, in: models)
        } catch {
            serverReachable = false
        }

        ollamaSetup.isCLIInstalled = cliInstalled
        ollamaSetup.isServerReachable = serverReachable
        ollamaSetup.installedVersion = version
        ollamaSetup.isModelAvailable = modelAvailable
        ollamaSetup.status = ollamaStatusText(snapshot: ollamaSetup)
    }

    func setupLocalLLM() async {
        guard !ollamaSetup.isBusy else { return }
        await refreshOllamaStatus()

        if !ollamaSetup.isCLIInstalled {
            ollamaSetup.isInstalling = true
            ollamaSetup.status = "Installing Ollama with Homebrew..."
            do {
                try await ollamaService.installWithHomebrew()
                ollamaSetup.isCLIInstalled = true
            } catch {
                ollamaSetup.status = "Could not install Ollama."
                errorMessage = "Could not install Ollama with Homebrew: \(error.localizedDescription)"
                ollamaSetup.isInstalling = false
                return
            }
            ollamaSetup.isInstalling = false
        }

        if !ollamaSetup.isServerReachable {
            ollamaSetup.isStarting = true
            ollamaSetup.status = "Starting Ollama..."
            do {
                if ollamaServeProcess?.isRunning != true {
                    ollamaServeProcess = try ollamaService.startServerProcess()
                }
                try await Task.sleep(nanoseconds: 1_500_000_000)
            } catch {
                ollamaSetup.status = "Could not start Ollama."
                errorMessage = "Could not start Ollama: \(error.localizedDescription)"
                ollamaSetup.isStarting = false
                return
            }
            ollamaSetup.isStarting = false
        }

        await refreshOllamaStatus()

        if ollamaSetup.isServerReachable && !ollamaSetup.isModelAvailable {
            ollamaSetup.isPullingModel = true
            ollamaSetup.status = "Downloading \(settings.ollamaModel)..."
            do {
                try await ollamaService.pullModel(model: settings.ollamaModel)
            } catch {
                ollamaSetup.status = "Could not download model."
                errorMessage = "Could not download \(settings.ollamaModel): \(error.localizedDescription)"
                ollamaSetup.isPullingModel = false
                return
            }
            ollamaSetup.isPullingModel = false
        }

        await refreshOllamaStatus()
    }

    private func modelIsAvailable(_ model: String, in models: [String]) -> Bool {
        let requested = model.lowercased()
        return models.contains { available in
            let value = available.lowercased()
            return value == requested || value == "\(requested):latest" || value.hasPrefix("\(requested):")
        }
    }

    private func ollamaStatusText(snapshot: OllamaSetupSnapshot) -> String {
        if !snapshot.isCLIInstalled {
            return "Ollama is not installed."
        }
        if !snapshot.isServerReachable {
            return "Ollama is installed but not running."
        }
        if !snapshot.isModelAvailable {
            return "Ollama is running. Model \(settings.ollamaModel) is not downloaded."
        }
        return "Ollama ready\(snapshot.installedVersion.map { " (\($0))" } ?? "")."
    }

    private func loadSessions() {
        do {
            sessions = try store.loadSessions()
            if selectedSessionID == nil {
                selectedSessionID = sessions.first?.id
            }
        } catch {
            errorMessage = "Could not load sessions: \(error.localizedDescription)"
        }
    }

    private func loadBacklog() {
        do {
            backlogItems = try backlogStore.load()
        } catch {
            errorMessage = "Could not load automation backlog: \(error.localizedDescription)"
        }
    }

    private func loadMemory() {
        do {
            memoryItems = try memoryStore.load()
        } catch {
            errorMessage = "Could not load workflow memory: \(error.localizedDescription)"
        }
    }

    private func loadOpportunities() {
        do {
            opportunityWorkspaces = try opportunityStore.load()
        } catch {
            errorMessage = "Could not load opportunity workspaces: \(error.localizedDescription)"
        }
    }

    private func loadRecipes() {
        do {
            recipes = try recipeStore.load()
        } catch {
            errorMessage = "Could not load recipes: \(error.localizedDescription)"
        }
    }

    private func loadTestRuns() {
        do {
            testRuns = try testRunStore.load()
        } catch {
            errorMessage = "Could not load test runs: \(error.localizedDescription)"
        }
    }

    private func latestSession(for id: UUID) -> WorkflowSession? {
        if currentSession?.id == id {
            return currentSession
        }
        if let session = sessions.first(where: { $0.id == id }) {
            return session
        }
        let url = store.fileURL(for: id)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WorkflowSession.self, from: data)
    }

    private func saveBacklog() {
        do {
            try backlogStore.save(backlogItems)
        } catch {
            errorMessage = "Could not save automation backlog: \(error.localizedDescription)"
        }
    }

    private func saveMemory() {
        do {
            try memoryStore.save(memoryItems)
        } catch {
            errorMessage = "Could not save workflow memory: \(error.localizedDescription)"
        }
    }

    private func saveOpportunities() {
        do {
            try opportunityStore.save(opportunityWorkspaces)
        } catch {
            errorMessage = "Could not save opportunity workspaces: \(error.localizedDescription)"
        }
    }

    private func saveRecipes() {
        do {
            try recipeStore.save(recipes)
        } catch {
            errorMessage = "Could not save recipes: \(error.localizedDescription)"
        }
    }

    private func saveTestRuns() {
        do {
            try testRunStore.save(testRuns)
        } catch {
            errorMessage = "Could not save test runs: \(error.localizedDescription)"
        }
    }

    private func recipeInputs(from analysis: AnalysisResult) -> [String] {
        var inputs: [String] = []
        if (analysis.metrics.browserEvents ?? 0) > 0 { inputs.append("Browser page URL, form fields, and stable selectors") }
        if analysis.metrics.clipboardChanges > 0 { inputs.append("Clipboard/source values") }
        if analysis.evidenceDigest?.fileHints?.isEmpty == false { inputs.append("Duplicate files or sample folder") }
        if inputs.isEmpty { inputs.append("Manual input captured from a cleaner recording") }
        return inputs
    }

    private func localTestChecks(session: WorkflowSession, draft: AutomationDraft, mode: AutomationRunMode) -> [ValidationCheck] {
        let analysis = session.analysis
        let quality = analysis.map(workspaceEvidenceQuality) ?? "Weak"
        var checks: [ValidationCheck] = [
            ValidationCheck(
                title: "Run mode",
                reason: mode.description,
                status: mode == .real ? .blocked : .ready
            ),
            ValidationCheck(
                title: "Evidence quality",
                reason: quality == "Strong"
                    ? "Recording has strong enough evidence for local dry-run checks."
                    : "Evidence is not strong yet; prefer guided re-recording before execution.",
                status: quality == "Strong" ? .ready : .needsEvidence
            ),
            ValidationCheck(
                title: "Dry-run guardrail",
                reason: draft.safeTestPlan.isEmpty ? "No safe test plan is attached to this draft." : "Safe test plan is present.",
                status: draft.safeTestPlan.isEmpty ? .blocked : .ready
            ),
            ValidationCheck(
                title: "Sensitive placeholders",
                reason: draft.draft.lowercased().contains("password") || draft.draft.lowercased().contains("token")
                    ? "Draft appears to mention credentials or tokens."
                    : "No obvious credential placeholders were found.",
                status: draft.draft.lowercased().contains("password") || draft.draft.lowercased().contains("token") ? .blocked : .ready
            )
        ]

        switch draft.tool {
        case .python:
            checks.append(ValidationCheck(
                title: "Python dry-run mode",
                reason: draft.draft.contains("dry_run = True") ? "Draft keeps dry_run enabled." : "Python draft should start with dry_run = True.",
                status: draft.draft.contains("dry_run = True") ? .ready : .needsEvidence
            ))
        case .playwright:
            checks.append(ValidationCheck(
                title: "Playwright debug mode",
                reason: "Use headed/debug mode before running unattended.",
                status: .ready
            ))
        default:
            checks.append(ValidationCheck(
                title: "Manual approval",
                reason: "This automation type should keep a human approval point before destructive actions.",
                status: .ready
            ))
        }

        return checks
    }

    private func localTestSummary(status: TestRunStatus, tool: AutomationTool) -> String {
        switch status {
        case .ready:
            return "\(tool.rawValue) draft is ready for a safe dry-run with duplicate data."
        case .notReady:
            return "\(tool.rawValue) draft needs cleaner evidence or stronger guardrails before testing."
        case .dangerous:
            return "\(tool.rawValue) draft is blocked because it may expose credentials or lacks safety checks."
        }
    }

    private func localTestLogs(session: WorkflowSession, draft: AutomationDraft, checks: [ValidationCheck]) -> [String] {
        [
            "Session: \(session.name)",
            "Tool: \(draft.tool.rawValue)",
            "Checks: \(checks.map { "\($0.title)=\($0.status.rawValue)" }.joined(separator: ", "))",
            "No production data was touched. This is a local readiness test."
        ]
    }

    private func automationDraft(from recipe: AutomationRecipe) -> AutomationDraft {
        let draft: String
        let language: String
        switch recipe.tool {
        case .python:
            language = "Python"
            draft = pythonDraft(from: recipe)
        case .playwright:
            language = "TypeScript"
            draft = playwrightDraft(from: recipe)
        case .appleScript:
            language = "AppleScript"
            draft = appleScriptDraft(from: recipe)
        case .keyboardMaestro:
            language = "Macro outline"
            draft = outlineDraft(from: recipe, heading: "Keyboard Maestro Macro")
        case .zapier:
            language = "No-code recipe"
            draft = outlineDraft(from: recipe, heading: "Zapier or Make Scenario")
        case .shortcuts:
            language = "Shortcut outline"
            draft = outlineDraft(from: recipe, heading: "Apple Shortcut")
        }

        return AutomationDraft(
            tool: recipe.tool,
            title: "\(recipe.title) recipe build",
            language: language,
            draft: draft,
            assumptions: [
                "Generated from the edited recipe, not only the original recording.",
                "Review selectors, file paths, accounts, and credentials before any live use."
            ],
            safeTestPlan: [
                recipe.dryRunBehavior,
                "Use duplicate data or a disposable account first.",
                "Keep approval gates before: \(recipe.humanApprovalPoints.joined(separator: ", "))"
            ].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        )
    }

    private func pythonDraft(from recipe: AutomationRecipe) -> String {
        let steps = recipe.steps.sorted { $0.order < $1.order }
            .map { "    print(\"Step \($0.order): \(escapePython($0.title))\")" }
            .joined(separator: "\n")
        return """
        from pathlib import Path

        dry_run = True
        inputs = \(pythonList(recipe.inputs))
        outputs = \(pythonList(recipe.outputs))

        def run():
            print("Recipe: \(escapePython(recipe.title))")
            print("Trigger: \(escapePython(recipe.trigger))")
            print("Dry run:", dry_run)
        \(steps.isEmpty ? "    print(\"No recipe steps yet\")" : steps)
            if dry_run:
                print("Preview only. No production data changed.")

        if __name__ == "__main__":
            run()
        """
    }

    private func playwrightDraft(from recipe: AutomationRecipe) -> String {
        let comments = recipe.steps.sorted { $0.order < $1.order }
            .map { "  // Step \($0.order): \(escapeTypeScript($0.title)) - \(escapeTypeScript($0.detail))" }
            .joined(separator: "\n")
        return """
        import { test, expect } from "@playwright/test";

        test("\(escapeTypeScript(recipe.title))", async ({ page }) => {
          test.skip(process.env.AUTOMATOWL_REAL_RUN === "1", "Real runs stay blocked until reviewed.");
          await page.goto(process.env.AUTOMATOWL_TEST_URL ?? "https://example.test");
        \(comments)
          await expect(page).toHaveTitle(/.+/);
        });
        """
    }

    private func appleScriptDraft(from recipe: AutomationRecipe) -> String {
        let app = recipe.requiredAppsOrAccounts.first ?? "Finder"
        let comments = recipe.steps.sorted { $0.order < $1.order }
            .map { "    -- Step \($0.order): \($0.title) - \($0.detail)" }
            .joined(separator: "\n")
        return """
        display dialog "Dry run for \(recipe.title). No live changes will be made." buttons {"OK"}
        tell application "\(app)"
            activate
        \(comments)
        end tell
        """
    }

    private func outlineDraft(from recipe: AutomationRecipe, heading: String) -> String {
        var lines = [
            "# \(heading)",
            "",
            "Recipe: \(recipe.title)",
            "Trigger: \(recipe.trigger)",
            "Dry run: \(recipe.dryRunBehavior)",
            "",
            "Inputs: \(recipe.inputs.joined(separator: ", "))",
            "Outputs: \(recipe.outputs.joined(separator: ", "))",
            "",
            "Steps:"
        ]
        lines.append(contentsOf: recipe.steps.sorted { $0.order < $1.order }.map { step in
            "\(step.order). \(step.title) - \(step.detail)\(step.needsHumanApproval ? " [approval]" : "")"
        })
        return lines.joined(separator: "\n")
    }

    private func pythonList(_ values: [String]) -> String {
        "[\(values.map { "\"\(escapePython($0))\"" }.joined(separator: ", "))]"
    }

    private func escapePython(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private func escapeTypeScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private func recipeRunbook(session: WorkflowSession, recipe: AutomationRecipe) -> String {
        let readiness = recipeReadinessLines(recipe)
        var lines = [
            "# \(recipe.title) Runbook",
            "",
            "- Source session: \(session.name)",
            "- Tool: \(recipe.tool.rawValue)",
            "- Status: \(recipe.status.rawValue)",
            "- Trigger: \(recipe.trigger)",
            "- Exported: \(Date().formatted(date: .abbreviated, time: .standard))",
            "",
            "## Readiness",
            ""
        ]
        lines.append(contentsOf: readiness.map { "- \($0)" })
        lines.append("")
        lines.append("## Inputs")
        lines.append(contentsOf: recipe.inputs.isEmpty ? ["- None defined yet"] : recipe.inputs.map { "- \($0)" })
        lines.append("")
        lines.append("## Outputs")
        lines.append(contentsOf: recipe.outputs.isEmpty ? ["- None defined yet"] : recipe.outputs.map { "- \($0)" })
        lines.append("")
        lines.append("## Steps")
        lines.append(contentsOf: recipe.steps.sorted { $0.order < $1.order }.map { step in
            "- [ ] \(step.order). \(step.title): \(step.detail)\(step.needsHumanApproval ? " [human approval]" : "")"
        })
        lines.append("")
        lines.append("## Dry Run")
        lines.append("")
        lines.append(recipe.dryRunBehavior)
        lines.append("")
        lines.append("## Human Approval Points")
        lines.append(contentsOf: recipe.humanApprovalPoints.isEmpty ? ["- Before any real data changes"] : recipe.humanApprovalPoints.map { "- \($0)" })
        lines.append("")
        lines.append("## Real Run Policy")
        lines.append("")
        lines.append("Real Run remains locked inside Automatowl. Use this runbook with duplicate data first, then run externally only after reviewing selectors, credentials, accounts, and destructive actions.")
        return lines.joined(separator: "\n")
    }

    private func recipeReadinessLines(_ recipe: AutomationRecipe) -> [String] {
        var lines: [String] = []
        lines.append(recipe.trigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Trigger missing" : "Trigger defined")
        lines.append(recipe.inputs.isEmpty ? "Inputs missing" : "\(recipe.inputs.count) input(s) defined")
        lines.append(recipe.outputs.isEmpty ? "Outputs missing" : "\(recipe.outputs.count) output(s) defined")
        lines.append(recipe.steps.isEmpty ? "Steps missing" : "\(recipe.steps.count) step(s) defined")
        lines.append(recipe.steps.contains(where: \.needsHumanApproval) ? "Human approval gate present" : "No human approval gate yet")
        lines.append(recipe.dryRunBehavior.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Dry-run behavior missing" : "Dry-run behavior defined")
        return lines
    }

    private func slug(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private func upsertOpportunityWorkspace(
        with session: WorkflowSession,
        artifact: AutomationBuildArtifact?,
        status: OpportunityStatus?
    ) {
        guard let analysis = session.analysis else { return }
        let signature = workflowSignature(for: session)
        let title = session.annotations?.userLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? session.annotations?.userLabel ?? session.name
            : analysis.suggestions.first?.title ?? session.name
        let topSuggestion = analysis.suggestions.first { $0.title != "No strong automation detected yet" }
        let quality = workspaceEvidenceQuality(for: analysis)
        let defaultStatus: OpportunityStatus = quality == "Strong" ? .readyToBuild : .capturing
        let nextAction = workspaceNextAction(quality: quality, hasDraft: analysis.automationDrafts?.isEmpty == false, status: status ?? defaultStatus)

        if let index = opportunityWorkspaces.firstIndex(where: { workspace in
            workspace.linkedSessionIDs.contains(session.id) || workspace.title == title || workspace.notes.contains(signature)
        }) {
            var workspace = opportunityWorkspaces[index]
            workspace.title = title
            workspace.updatedAt = Date()
            workspace.capturePack = session.captureSettings?.capturePack ?? settings.capturePack
            if !workspace.linkedSessionIDs.contains(session.id) {
                workspace.linkedSessionIDs.append(session.id)
            }
            workspace.topTool = topSuggestion?.tool
            workspace.evidenceQuality = quality
            workspace.minutesPerWeek = analysis.timeEstimate?.minutesPerWeek ?? workspace.minutesPerWeek
            workspace.nextAction = nextAction
            if let status {
                workspace.status = status
            } else if workspace.status == .capturing {
                workspace.status = defaultStatus
            }
            if let artifact {
                workspace.artifactPaths.append(contentsOf: artifact.files)
                workspace.artifactPaths = Array(NSOrderedSet(array: workspace.artifactPaths)) as? [String] ?? workspace.artifactPaths
            }
            if !workspace.notes.contains(signature) {
                workspace.notes = [workspace.notes, "signature:\(signature)"].filter { !$0.isEmpty }.joined(separator: "\n")
            }
            opportunityWorkspaces[index] = workspace
        } else {
            opportunityWorkspaces.insert(OpportunityWorkspace(
                title: title,
                status: status ?? defaultStatus,
                capturePack: session.captureSettings?.capturePack ?? settings.capturePack,
                linkedSessionIDs: [session.id],
                topTool: topSuggestion?.tool,
                evidenceQuality: quality,
                minutesPerWeek: analysis.timeEstimate?.minutesPerWeek ?? 0,
                nextAction: nextAction,
                notes: "signature:\(signature)",
                artifactPaths: artifact?.files ?? []
            ), at: 0)
        }

        opportunityWorkspaces.sort { $0.updatedAt > $1.updatedAt }
        saveOpportunities()
    }

    private func workspaceEvidenceQuality(for analysis: AnalysisResult) -> String {
        let actionableConfidence = analysis.suggestions
            .filter { $0.title != "No strong automation detected yet" }
            .map(\.confidence)
            .max() ?? 0
        let hasTargetEvidence = (analysis.metrics.browserEvents ?? 0) >= 4
            || analysis.metrics.clipboardChanges >= 3
            || analysis.metrics.screenshots >= 2
            || analysis.evidenceDigest?.fileHints?.isEmpty == false
        let hasLoop = analysis.metrics.estimatedRepeatedCycles >= 2

        if hasLoop && hasTargetEvidence && actionableConfidence >= 0.65 {
            return "Strong"
        }
        if hasLoop || hasTargetEvidence || actionableConfidence >= 0.50 {
            return "Good"
        }
        return "Weak"
    }

    private func workspaceNextAction(quality: String, hasDraft: Bool, status: OpportunityStatus) -> String {
        switch status {
        case .handedOff:
            return "Run the safe test plan on duplicate data."
        case .sandboxed:
            return "Review sandbox output, then create the handoff bundle."
        case .draftBuilt:
            return "Create a safe sandbox before running anything real."
        case .readyToBuild:
            return hasDraft ? "Build the first automation draft." : "Generate a stronger draft from another clean pass."
        case .capturing:
            return quality == "Weak" ? "Record a guided pass with two repetitions." : "Review evidence and choose a build target."
        }
    }

    private func updateWorkflowMemory(with session: WorkflowSession) {
        guard let analysis = session.analysis else { return }
        let signature = workflowSignature(for: session)
        let title = session.annotations?.userLabel.isEmpty == false
            ? session.annotations?.userLabel ?? session.name
            : analysis.suggestions.first?.title ?? session.name
        let topTool = analysis.suggestions.first?.title == "No strong automation detected yet"
            ? nil
            : analysis.suggestions.first?.tool

        if let index = memoryItems.firstIndex(where: { $0.signature == signature }) {
            var item = memoryItems[index]
            if !item.sessionIDs.contains(session.id) {
                item.sessionIDs.append(session.id)
            }
            item.title = title
            item.apps = analysis.metrics.uniqueApps
            item.topTool = topTool
            item.count = item.sessionIDs.count
            item.lastSeenAt = session.startedAt
            item.minutesPerWeek += analysis.timeEstimate?.minutesPerWeek ?? 0
            item.confidence = min(0.95, item.confidence + 0.08)
            memoryItems[index] = item
        } else {
            memoryItems.insert(WorkflowMemoryItem(
                signature: signature,
                title: title,
                apps: analysis.metrics.uniqueApps,
                topTool: topTool,
                sessionIDs: [session.id],
                count: 1,
                lastSeenAt: session.startedAt,
                minutesPerWeek: analysis.timeEstimate?.minutesPerWeek ?? 0,
                confidence: analysis.suggestions.first?.confidence ?? 0.35
            ), at: 0)
        }

        memoryItems.sort { $0.lastSeenAt > $1.lastSeenAt }
        saveMemory()
    }

    private func workflowSignature(for session: WorkflowSession) -> String {
        let analysis = session.analysis
        let apps = analysis?.metrics.uniqueApps.map { $0.lowercased() }.sorted().joined(separator: "+") ?? "unknown"
        let tool = analysis?.suggestions.first?.tool.rawValue.lowercased() ?? "unknown"
        let label = session.annotations?.userLabel.lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-")) ?? ""
        let base = label.isEmpty ? "\(apps)|\(tool)" : "\(label)|\(apps)|\(tool)"
        return base.isEmpty ? session.id.uuidString : base
    }

    private func demoEvents(startedAt: Date) -> [ActivityEvent] {
        func at(_ seconds: TimeInterval) -> Date {
            startedAt.addingTimeInterval(seconds)
        }

        let cycleOne: [ActivityEvent] = [
            ActivityEvent(timestamp: at(4), kind: .appChanged, appName: "Numbers", bundleIdentifier: "com.apple.iWork.Numbers", windowTitle: "Invoices May", detail: "Foreground app is now Numbers."),
            ActivityEvent(timestamp: at(8), kind: .clipboardChanged, appName: "Numbers", windowTitle: "Invoices May", detail: "Clipboard text changed. Stored length and hash only.", metadata: ["contentLength": "42", "contentHash": "demo-row-1"]),
            ActivityEvent(timestamp: at(11), kind: .appChanged, appName: "Google Chrome", bundleIdentifier: "com.google.Chrome", windowTitle: "Vendor Portal", detail: "Foreground app is now Google Chrome."),
            ActivityEvent(timestamp: at(13), kind: .browserEvent, appName: "Google Chrome", windowTitle: "Vendor Portal", detail: "Browser field changed on Vendor Portal.", metadata: ["eventType": "field_change", "title": "Vendor Portal", "url": "https://vendor.example.test/invoices/new", "selector": "input[name='invoice_number']", "text": "Invoice number"]),
            ActivityEvent(timestamp: at(18), kind: .browserEvent, appName: "Google Chrome", windowTitle: "Vendor Portal", detail: "Browser field changed on Vendor Portal.", metadata: ["eventType": "field_change", "title": "Vendor Portal", "url": "https://vendor.example.test/invoices/new", "selector": "input[name='amount']", "text": "Amount"]),
            ActivityEvent(timestamp: at(23), kind: .mouseClick, appName: "Google Chrome", windowTitle: "Vendor Portal", detail: "Mouse click near x:880, y:612.", metadata: ["bucket": "submit-button"]),
            ActivityEvent(timestamp: at(24), kind: .browserEvent, appName: "Google Chrome", windowTitle: "Vendor Portal", detail: "Browser form submitted.", metadata: ["eventType": "form_submit", "title": "Vendor Portal", "url": "https://vendor.example.test/invoices/new", "selector": "button[type='submit']", "text": "Save invoice"])
        ]

        let cycleTwo = cycleOne.enumerated().map { index, event -> ActivityEvent in
            var copy = event
            copy.id = UUID()
            copy.timestamp = at(38 + TimeInterval(index * 5))
            if copy.kind == .clipboardChanged {
                copy.metadata["contentHash"] = "demo-row-2"
            }
            return copy
        }

        return [
            ActivityEvent(timestamp: at(0), kind: .recordingStarted, detail: "Demo recording started locally for goal: copy invoice rows into a vendor portal.", metadata: ["recordingGoal": "Copy invoice rows into a vendor portal"]),
            ActivityEvent(timestamp: at(2), kind: .contextSample, detail: "Private logging mode is enabled. Raw clipboard text and typed characters are not stored.", metadata: ["capturePack": CapturePack.spreadsheet.rawValue, "captureBrowserDOM": "true"]),
            ActivityEvent(timestamp: at(6), kind: .ocrExtracted, appName: "Numbers", windowTitle: "Invoices May", detail: "invoice_number, vendor, amount, due_date", metadata: ["ocrPreview": "invoice_number, vendor, amount, due_date"])
        ] + cycleOne + cycleTwo + [
            ActivityEvent(timestamp: at(96), kind: .screenshotCaptured, appName: "Google Chrome", windowTitle: "Vendor Portal", detail: "Screenshot sample captured locally.", metadata: [:]),
            ActivityEvent(timestamp: at(118), kind: .recordingStopped, detail: "Recording stopped.")
        ]
    }

    private func startBrowserEventReceiver() {
        let receiver = BrowserEventReceiver { [weak self] payload in
            Task { @MainActor in
                self?.captureBrowserEvent(payload)
            }
        }
        receiver.start()
        browserEventReceiver = receiver
    }

    private func saveUpdatedSession(_ updatedSession: WorkflowSession, errorPrefix: String) {
        do {
            try store.save(updatedSession)
            sessions.removeAll { $0.id == updatedSession.id }
            sessions.append(updatedSession)
            sessions.sort { $0.startedAt > $1.startedAt }
            selectedSessionID = updatedSession.id
        } catch {
            errorMessage = "\(errorPrefix): \(error.localizedDescription)"
        }
    }

    private func startTimers() {
        contextTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sampleContext(force: false) }
        }
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sampleClipboard() }
        }
        screenshotTimer = Timer.scheduledTimer(withTimeInterval: 7.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.captureScreenshotSample(reason: "Timed screen sample") }
        }
        autosaveTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.autosaveCurrentSession() }
        }
    }

    private func appendMissingPermissionEvents() {
        if !permissions.accessibilityTrusted {
            append(ActivityEvent(
                kind: .contextSample,
                detail: "Accessibility permission is not enabled. App/window and UI event capture may be incomplete.",
                privacy: .safeMetadata
            ))
        }

        if !permissions.inputMonitoringTrusted {
            append(ActivityEvent(
                kind: .keyboardShortcut,
                detail: "Input Monitoring permission is not enabled. Global mouse/keyboard metadata may be incomplete.",
                privacy: .safeMetadata
            ))
        }
    }

    private func appendCaptureModeEvent() {
        let sensitiveText = settings.expectsSensitiveData
            ? "Sensitive data is expected; review the Privacy Control Center before exporting."
            : "Sensitive data was not marked as expected."
        if settings.captureSettings.deepLoggingEnabled {
            append(ActivityEvent(
                kind: .contextSample,
                detail: "Deep logging is enabled for this session. Raw clipboard text and/or raw keystrokes may be stored locally. \(sensitiveText)",
                metadata: [
                    "captureRawClipboardText": "\(settings.captureRawClipboardText)",
                    "captureRawKeystrokes": "\(settings.captureRawKeystrokes)",
                    "captureBrowserDOM": "\(settings.captureBrowserDOM)",
                    "capturePack": settings.capturePack.rawValue,
                    "expectsSensitiveData": "\(settings.expectsSensitiveData)"
                ],
                privacy: .userContent
            ))
        } else {
            append(ActivityEvent(
                kind: .contextSample,
                detail: "Private logging mode is enabled. Raw clipboard text and typed characters are not stored. \(sensitiveText)",
                metadata: [
                    "captureRawClipboardText": "false",
                    "captureRawKeystrokes": "false",
                    "captureBrowserDOM": "\(settings.captureBrowserDOM)",
                    "capturePack": settings.capturePack.rawValue,
                    "expectsSensitiveData": "\(settings.expectsSensitiveData)"
                ],
                privacy: .safeMetadata
            ))
        }
    }

    private func stopTimers() {
        contextTimer?.invalidate()
        clipboardTimer?.invalidate()
        screenshotTimer?.invalidate()
        autosaveTimer?.invalidate()
        contextTimer = nil
        clipboardTimer = nil
        screenshotTimer = nil
        autosaveTimer = nil
    }

    private func startEventMonitors() {
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            Task { @MainActor in self?.captureMouse(event) }
        }

        keyboardMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            Task { @MainActor in self?.captureKeyboard(event) }
        }
    }

    private func stopEventMonitors() {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
        if let keyboardMonitor {
            NSEvent.removeMonitor(keyboardMonitor)
        }
        mouseMonitor = nil
        keyboardMonitor = nil
    }

    private func sampleContext(force: Bool) {
        guard isRecording else { return }
        let frontmost = NSWorkspace.shared.frontmostApplication
        let appName = frontmost?.localizedName ?? "Unknown App"
        let bundleIdentifier = frontmost?.bundleIdentifier
        let windowTitle = activeWindowTitle(for: frontmost)

        if force || appName != lastAppName {
            append(ActivityEvent(
                kind: .appChanged,
                appName: appName,
                bundleIdentifier: bundleIdentifier,
                windowTitle: windowTitle,
                detail: "Foreground app is now \(appName)."
            ))
            lastAppName = appName
        }

        if let windowTitle, !windowTitle.isEmpty, force || windowTitle != lastWindowTitle {
            append(ActivityEvent(
                kind: .windowChanged,
                appName: appName,
                bundleIdentifier: bundleIdentifier,
                windowTitle: windowTitle,
                detail: "Active window: \(windowTitle)."
            ))
            lastWindowTitle = windowTitle
        }

        sampleSemanticAppState(appName: appName, bundleIdentifier: bundleIdentifier, windowTitle: windowTitle)
    }

    private func sampleSemanticAppState(appName: String, bundleIdentifier: String?, windowTitle: String?) {
        let lowercasedAppName = appName.lowercased()
        var metadata: [String: String] = [:]
        var detail: String?

        if lowercasedAppName.contains("finder") {
            let selected = semanticSampler.finderSelection()
            if !selected.isEmpty {
                metadata["semanticType"] = "finderSelection"
                metadata["selectedPaths"] = selected.prefix(12).joined(separator: "\n")
                detail = "Finder selection captured: \(selected.prefix(3).map { URL(filePath: $0).lastPathComponent }.joined(separator: ", "))."
            }
        } else if lowercasedAppName.contains("safari")
                    || lowercasedAppName.contains("chrome")
                    || lowercasedAppName.contains("arc")
                    || lowercasedAppName.contains("brave")
                    || lowercasedAppName.contains("edge") {
            let downloads = semanticSampler.downloadsSnapshot(limit: 5)
            if !downloads.isEmpty {
                metadata["semanticType"] = "recentDownloads"
                metadata["downloadNames"] = downloads.joined(separator: "\n")
                detail = "Recent Downloads snapshot captured for browser workflow context."
            }
        }

        guard let detail else { return }
        let fingerprint = "\(appName)|\(metadata.values.sorted().joined(separator: "|"))"
        guard fingerprint != lastSemanticFingerprint else { return }
        lastSemanticFingerprint = fingerprint

        append(ActivityEvent(
            kind: .semanticAppEvent,
            appName: appName,
            bundleIdentifier: bundleIdentifier,
            windowTitle: windowTitle,
            detail: detail,
            metadata: metadata,
            privacy: .sensitiveMetadata
        ))
    }

    private func activeWindowTitle(for app: NSRunningApplication?) -> String? {
        guard let app else { return nil }
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        return windowInfo.first { info in
            let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t
            let layer = info[kCGWindowLayer as String] as? Int
            return ownerPID == app.processIdentifier && layer == 0
        }.flatMap { info in
            info[kCGWindowName as String] as? String
        }
    }

    private func sampleClipboard() {
        guard isRecording else { return }
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastPasteboardChangeCount else { return }
        lastPasteboardChangeCount = pasteboard.changeCount

        let types = pasteboard.types?.map(\.rawValue).sorted().joined(separator: ", ") ?? "Unknown"
        let text = pasteboard.string(forType: .string)
        var metadata = [
            "types": types,
            "changeCount": "\(pasteboard.changeCount)"
        ]

        if let text {
            metadata["characterCount"] = "\(text.count)"
            metadata["sha256"] = SHA256.hash(data: Data(text.utf8)).compactMap {
                String(format: "%02x", $0)
            }.joined()
            if settings.captureRawClipboardText {
                metadata["rawText"] = text
            }
        }

        append(ActivityEvent(
            kind: .clipboardChanged,
            appName: NSWorkspace.shared.frontmostApplication?.localizedName,
            bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            windowTitle: activeWindowTitle(for: NSWorkspace.shared.frontmostApplication),
            detail: clipboardDetail(hasText: text != nil),
            metadata: metadata,
            privacy: settings.captureRawClipboardText && text != nil ? .userContent : .sensitiveMetadata
        ))
    }

    private func clipboardDetail(hasText: Bool) -> String {
        if !hasText {
            return "Clipboard changed. Stored metadata only."
        }
        if settings.captureRawClipboardText {
            return "Clipboard text changed. Raw text stored locally because deep logging is enabled."
        }
        return "Clipboard text changed. Stored length and hash only."
    }

    private func captureMouse(_ event: NSEvent) {
        guard isRecording else { return }
        let location = event.locationInWindow
        let bucketX = Int(location.x / 50.0) * 50
        let bucketY = Int(location.y / 50.0) * 50
        append(ActivityEvent(
            kind: .mouseClick,
            appName: NSWorkspace.shared.frontmostApplication?.localizedName,
            bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            windowTitle: activeWindowTitle(for: NSWorkspace.shared.frontmostApplication),
            detail: "Mouse click near x:\(Int(location.x)), y:\(Int(location.y)).",
            metadata: [
                "button": event.type == .rightMouseDown ? "right" : "left",
                "x": "\(Int(location.x))",
                "y": "\(Int(location.y))",
                "bucket": "\(bucketX),\(bucketY)"
            ]
        ))
    }

    private func captureKeyboard(_ event: NSEvent) {
        guard isRecording else { return }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if settings.captureRawKeystrokes {
            captureRawKeystroke(event, modifiers: modifiers)
        }

        let hasCommandLikeModifier = modifiers.contains(.command)
            || modifiers.contains(.control)
            || modifiers.contains(.option)
        guard hasCommandLikeModifier else { return }

        append(ActivityEvent(
            kind: .keyboardShortcut,
            appName: NSWorkspace.shared.frontmostApplication?.localizedName,
            bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            windowTitle: activeWindowTitle(for: NSWorkspace.shared.frontmostApplication),
            detail: "Keyboard shortcut metadata captured. Typed text was not stored.",
            metadata: [
                "keyCode": "\(event.keyCode)",
                "modifiers": modifierDescription(modifiers)
            ],
            privacy: .safeMetadata
        ))
    }

    private func captureRawKeystroke(_ event: NSEvent, modifiers: NSEvent.ModifierFlags) {
        append(ActivityEvent(
            kind: .rawKeystroke,
            appName: NSWorkspace.shared.frontmostApplication?.localizedName,
            bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            windowTitle: activeWindowTitle(for: NSWorkspace.shared.frontmostApplication),
            detail: "Raw keystroke captured locally because deep logging is enabled.",
            metadata: [
                "characters": event.characters ?? "",
                "charactersIgnoringModifiers": event.charactersIgnoringModifiers ?? "",
                "keyCode": "\(event.keyCode)",
                "modifiers": modifierDescription(modifiers),
                "isARepeat": "\(event.isARepeat)"
            ],
            privacy: .userContent
        ))
    }

    private func captureBrowserEvent(_ payload: BrowserCapturePayload) {
        guard isRecording, settings.captureBrowserDOM else { return }
        let frontmost = NSWorkspace.shared.frontmostApplication
        var metadata: [String: String] = [
            "eventType": payload.eventType
        ]
        if let url = payload.url { metadata["url"] = url }
        if let title = payload.title { metadata["title"] = title }
        if let tagName = payload.tagName { metadata["tagName"] = tagName }
        if let selector = payload.selector { metadata["selector"] = selector }
        if let text = payload.text, !text.isEmpty { metadata["text"] = text }
        if let valuePreview = payload.valuePreview, !valuePreview.isEmpty { metadata["valuePreview"] = valuePreview }
        if let fieldName = payload.fieldName { metadata["fieldName"] = fieldName }

        let target = [
            payload.tagName,
            payload.selector,
            payload.text?.isEmpty == false ? "\"\(payload.text ?? "")\"" : nil
        ]
            .compactMap { $0 }
            .prefix(3)
            .joined(separator: " ")

        append(ActivityEvent(
            kind: .browserEvent,
            appName: frontmost?.localizedName ?? "Browser",
            bundleIdentifier: frontmost?.bundleIdentifier,
            windowTitle: payload.title ?? activeWindowTitle(for: frontmost),
            detail: target.isEmpty
                ? "Browser \(payload.eventType) captured."
                : "Browser \(payload.eventType) captured near \(target).",
            metadata: metadata,
            privacy: (metadata["text"] != nil || metadata["valuePreview"] != nil) ? .userContent : .safeMetadata
        ))
    }

    private func captureScreenshotSample(reason: String) {
        guard isRecording, !isCapturingScreenshot else { return }
        guard permissions.screenRecordingTrusted else { return }
        guard let sessionID = currentSession?.id else { return }
        let frontmost = NSWorkspace.shared.frontmostApplication
        let appName = frontmost?.localizedName
        let bundleIdentifier = frontmost?.bundleIdentifier
        let windowTitle = activeWindowTitle(for: frontmost)

        isCapturingScreenshot = true
        let timestamp = Date()

        Task.detached {
            let result = ScreenshotCaptureWorker.capture(
                sessionID: sessionID,
                timestamp: timestamp,
                reason: reason,
                store: self.store,
                ocrService: self.ocrService
            )

            await MainActor.run {
                self.finishScreenshotCapture(
                    result: result,
                    timestamp: timestamp,
                    appName: appName,
                    bundleIdentifier: bundleIdentifier,
                    windowTitle: windowTitle
                )
            }
        }
    }

    private func finishScreenshotCapture(
        result: ScreenshotCaptureWorker.Result,
        timestamp: Date,
        appName: String?,
        bundleIdentifier: String?,
        windowTitle: String?
    ) {
        defer { isCapturingScreenshot = false }

        switch result {
        case .success(let payload):
            var metadata = [
                "screenshotPath": payload.path,
                "width": "\(payload.width)",
                "height": "\(payload.height)",
                "ocrLineCount": "\(payload.lineCount)",
                "ocrMeaningfulLineCount": "\(payload.meaningfulLineCount)",
                "ocrAverageConfidence": String(format: "%.2f", payload.averageConfidence)
            ]

            if !payload.preview.isEmpty {
                metadata["ocrPreview"] = String(payload.preview.prefix(700))
            }

            append(ActivityEvent(
                timestamp: timestamp,
                kind: .screenshotCaptured,
                appName: appName,
                bundleIdentifier: bundleIdentifier,
                windowTitle: windowTitle,
                detail: payload.meaningfulLineCount == 0
                    ? "\(payload.reason). Screenshot saved locally; no readable text found."
                    : "\(payload.reason). Screenshot saved locally; OCR found \(payload.meaningfulLineCount) useful text snippet(s).",
                metadata: metadata,
                privacy: .userContent
            ))

            if !payload.preview.isEmpty {
                append(ActivityEvent(
                    timestamp: timestamp.addingTimeInterval(0.001),
                    kind: .ocrExtracted,
                    appName: appName,
                    bundleIdentifier: bundleIdentifier,
                    windowTitle: windowTitle,
                    detail: String(payload.preview.prefix(220)),
                    metadata: [
                        "screenshotPath": payload.path,
                        "ocrLineCount": "\(payload.lineCount)",
                        "ocrMeaningfulLineCount": "\(payload.meaningfulLineCount)",
                        "ocrAverageConfidence": String(format: "%.2f", payload.averageConfidence)
                    ],
                    privacy: .userContent
                ))
            }
        case .failure(let message):
            append(ActivityEvent(
                kind: .screenshotCaptured,
                appName: appName,
                bundleIdentifier: bundleIdentifier,
                windowTitle: windowTitle,
                detail: "Screenshot capture failed: \(message)",
                privacy: .safeMetadata
            ))
        }
    }

    private func modifierDescription(_ flags: NSEvent.ModifierFlags) -> String {
        var values: [String] = []
        if flags.contains(.command) { values.append("command") }
        if flags.contains(.control) { values.append("control") }
        if flags.contains(.option) { values.append("option") }
        if flags.contains(.shift) { values.append("shift") }
        return values.joined(separator: "+")
    }

    private func append(_ event: ActivityEvent) {
        guard currentSession != nil else { return }
        currentSession?.events.append(event)
    }

    private func autosaveCurrentSession() {
        guard let currentSession else { return }
        do {
            try store.save(currentSession)
            lastAutosaveError = nil
        } catch {
            let message = "Autosave failed: \(error.localizedDescription)"
            guard lastAutosaveError != message else { return }
            lastAutosaveError = message
            errorMessage = message
        }
    }
}

private enum ScreenshotCaptureWorker {
    struct Payload: Sendable {
        var reason: String
        var path: String
        var width: Int
        var height: Int
        var lineCount: Int
        var meaningfulLineCount: Int
        var averageConfidence: Float
        var preview: String
    }

    enum Result: Sendable {
        case success(Payload)
        case failure(String)
    }

    static func capture(
        sessionID: UUID,
        timestamp: Date,
        reason: String,
        store: RecordingStore,
        ocrService: ScreenOCRService
    ) -> Result {
        guard let image = CGDisplayCreateImage(CGMainDisplayID()) else {
            return .failure("Could not capture the main display.")
        }

        do {
            let url = try store.saveScreenshot(image, sessionID: sessionID, timestamp: timestamp)
            let ocr = ocrService.recognizeText(in: image)
            return .success(Payload(
                reason: reason,
                path: url.path,
                width: image.width,
                height: image.height,
                lineCount: ocr.lines.count,
                meaningfulLineCount: ocr.meaningfulLines.count,
                averageConfidence: ocr.averageConfidence,
                preview: ocr.preview
            ))
        } catch {
            return .failure(error.localizedDescription)
        }
    }
}

enum PrivacyPane {
    case accessibility
    case screenRecording
    case inputMonitoring

    var urlString: String {
        switch self {
        case .accessibility:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .screenRecording:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .inputMonitoring:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        }
    }
}
