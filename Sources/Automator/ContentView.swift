import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 320)
                .background(.regularMaterial)

            Divider()

            SessionDetailView(session: recorder.selectedSession)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Automatowl", isPresented: activeAlertPresented) {
            Button("OK") {
                clearActiveAlert()
            }
        } message: {
            Text(activeAlert?.message ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            recorder.refreshPermissions(prompt: false)
        }
    }

    private var activeAlertPresented: Binding<Bool> {
        Binding(
            get: { activeAlert != nil },
            set: { value in
                if !value { clearActiveAlert() }
            }
        )
    }

    private var activeAlert: AppAlert? {
        if let message = recorder.errorMessage {
            return AppAlert(kind: .error, message: message)
        }
        if let message = recorder.noticeMessage {
            return AppAlert(kind: .notice, message: message)
        }
        return nil
    }

    private func clearActiveAlert() {
        if recorder.errorMessage != nil {
            recorder.errorMessage = nil
        } else {
            recorder.noticeMessage = nil
        }
    }
}

private struct AppAlert: Identifiable, Equatable {
    enum Kind: String {
        case error
        case notice
    }

    var kind: Kind
    var message: String
    var id: String { "\(kind.rawValue)-\(message)" }
}

private struct SidebarView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RecorderControlsView()

                if !recorder.settings.hasDismissedOnboarding {
                    OnboardingPanel()
                }

                Divider()

                Text("Recordings")
                    .font(.headline)

                if recorder.sessions.isEmpty && !recorder.isRecording {
                    Text("No recordings yet.")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        if let current = recorder.currentSession {
                            SessionSelectionRow(session: current, isRecording: true, isSelected: true) {
                                recorder.selectedSessionID = current.id
                            }
                        }

                        ForEach(recorder.sessions) { session in
                            SessionSelectionRow(
                                session: session,
                                isRecording: false,
                                isSelected: recorder.selectedSessionID == session.id && !recorder.isRecording
                            ) {
                                if !recorder.isRecording {
                                    recorder.selectedSessionID = session.id
                                }
                            }
                            .disabled(recorder.isRecording)
                            .opacity(recorder.isRecording ? 0.55 : 1)
                        }
                    }
                }

                BacklogSidebarView()

                WorkflowMemorySidebarView()

                OpportunityWorkspaceSidebarView()

                Spacer(minLength: 12)
            }
            .padding()
        }
    }
}

private struct RecorderControlsView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                RobotOwlLogoView()

                VStack(alignment: .leading, spacing: 1) {
                    Text("Automatowl")
                        .font(.title2.bold())
                    Text("Workflow Recorder")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("Record boring work. Get a private automation plan. Nothing leaves your computer.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            StartHereCard()

            PrimaryActionButton()

            RecordingCoachCard()

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    RecordingGoalField()

                    CapturePackPicker()

                    Button {
                        recorder.requestAllPermissions()
                    } label: {
                        Label("Request Permissions", systemImage: "lock.shield")
                    }

                    DeepLoggingControls()

                    LocalLLMControls()
                }
                .padding(.top, 6)
            } label: {
                Label("Options", systemImage: "slider.horizontal.3")
                    .font(.callout.bold())
            }

            PermissionStatusView()
        }
    }
}

private struct StartHereCard: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: recorder.isRecording ? "stop.circle.fill" : "1.circle.fill")
                .font(.title2)
                .foregroundStyle(recorder.isRecording ? .red : Color.accentColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(recorder.isRecording ? "Recording now" : "Start here")
                    .font(.headline)
                Text(recorder.isRecording ? "Do the boring task once or twice, then click Stop." : "Click Record, do the boring task, then click Stop. Ignore the other panels for now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct CapturePackPicker: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Capture Pack")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            Picker("Capture Pack", selection: capturePackBinding) {
                ForEach(CapturePack.allCases) { pack in
                    Label(pack.rawValue, systemImage: pack.icon)
                        .tag(pack)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .disabled(recorder.isRecording)

            Text(recorder.settings.capturePack.description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(isOn: sensitiveBinding) {
                Label("Sensitive data likely", systemImage: "exclamationmark.shield")
            }
            .font(.caption)
            .disabled(recorder.isRecording)
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var capturePackBinding: Binding<CapturePack> {
        Binding(
            get: { recorder.settings.capturePack },
            set: { pack in
                recorder.updateSettings { settings in
                    settings.capturePack = pack
                    if pack == .browser {
                        settings.captureBrowserDOM = true
                    }
                    if pack == .files || pack == .messages {
                        settings.captureRawClipboardText = false
                        settings.captureRawKeystrokes = false
                    }
                }
            }
        )
    }

    private var sensitiveBinding: Binding<Bool> {
        Binding(
            get: { recorder.settings.expectsSensitiveData },
            set: { value in
                recorder.updateSettings { settings in
                    settings.expectsSensitiveData = value
                    if value {
                        settings.captureRawClipboardText = false
                        settings.captureRawKeystrokes = false
                    }
                }
            }
        )
    }
}

private struct RecordingGoalField: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What are you trying to automate?")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            TextField("Example: Copy invoices into a web form", text: goalBinding)
                .textFieldStyle(.roundedBorder)
                .disabled(recorder.isRecording)
        }
    }

    private var goalBinding: Binding<String> {
        Binding(
            get: { recorder.settings.recordingGoal },
            set: { value in
                recorder.updateSettings { settings in
                    settings.recordingGoal = value
                }
            }
        )
    }
}

private struct PrimaryActionButton: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        Button {
            perform()
        } label: {
            Label(title, systemImage: icon)
                .font(.title3.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(tint)
        .controlSize(.large)
        .disabled(isDisabled)
    }

    private var selectedSession: WorkflowSession? {
        recorder.selectedSession
    }

    private var title: String {
        recorder.isRecording ? "Stop" : "Record"
    }

    private var icon: String {
        recorder.isRecording ? "stop.fill" : "record.circle"
    }

    private var tint: Color {
        recorder.isRecording ? .red : .accentColor
    }

    private var isDisabled: Bool {
        false
    }

    private func perform() {
        if recorder.isRecording {
            recorder.stopRecording()
            return
        }
        recorder.startRecording()
    }
}

private struct RecordingCoachCard: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon)
                .font(.caption.bold())
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var title: String {
        if recorder.isRecording { return "Recording Coach" }
        if recorder.selectedSession?.analysis != nil { return "After Recording" }
        return "Before You Record"
    }

    private var icon: String {
        recorder.isRecording ? "waveform.path" : "sparkles"
    }

    private var message: String {
        if let current = recorder.currentSession, recorder.isRecording {
            let cyclesHint = current.events.filter { $0.kind == .clipboardChanged || $0.kind == .browserEvent }.count >= 2
            return cyclesHint
                ? "Nice. Complete the same loop one more time, then stop after the result is visible."
                : "Start before the first manual step, complete one full loop, then repeat it once."
        }

        guard let analysis = recorder.selectedSession?.analysis else {
            return recorder.settings.recordingGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Give the workflow a short goal first. Cleaner inputs make cleaner automations."
                : "Record two clean repetitions. Skip permissions setup and unrelated app switching."
        }

        switch EvidenceQuality(analysis: analysis) {
        case .strong:
            return "Review the score and replay. Build/sandbox actions are inside the selected recording on the right."
        case .good:
            return "This is usable, but a cleaner pass may improve the plan. The main Record button always starts a new recording."
        case .weak:
            return "This recording was weak. Use Record Better Pass inside the review if you want to retry it."
        }
    }
}

private struct OnboardingPanel: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("First Run", systemImage: "sparkles")
                    .font(.caption.bold())
                Spacer()
                Button {
                    recorder.dismissOnboarding()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("Hide onboarding")
            }

            Label("Allow the three permissions", systemImage: permissionIcon)
            Label("Record two clean repetitions", systemImage: recorder.sessions.isEmpty ? "circle" : "checkmark.circle.fill")
            Label("Review sensitive data before export", systemImage: "checkmark.shield")
            Label("Optional: enable Local LLM", systemImage: recorder.settings.useLocalLLM ? "checkmark.circle.fill" : "circle")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var permissionIcon: String {
        recorder.permissions.missingPermissions.isEmpty ? "checkmark.circle.fill" : "circle"
    }
}

private struct DeepLoggingControls: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: deepLoggingBinding) {
                Label("Deep Logging", systemImage: "eye.trianglebadge.exclamationmark")
            }
            .toggleStyle(.switch)
            .disabled(recorder.isRecording || deepLoggingLocked)

            Text(deepLoggingLocked ? "Unavailable while sensitive data is marked likely or a privacy-preserving capture pack is selected." : "Off by default. When enabled, raw clipboard text and typed keystrokes are stored locally for dogfooding.")
                .font(.caption)
                .foregroundStyle(recorder.settings.captureSettings.deepLoggingEnabled ? .orange : .secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(isOn: browserDOMBinding) {
                Label("Browser DOM Bridge", systemImage: "safari")
            }
            .toggleStyle(.switch)
            .disabled(recorder.isRecording)

            Text("On by default. The optional browser extension can send local URL, title, click, and form metadata.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var deepLoggingBinding: Binding<Bool> {
        Binding(
            get: { !deepLoggingLocked && recorder.settings.captureSettings.deepLoggingEnabled },
            set: { isEnabled in
                recorder.updateSettings { settings in
                    let allowed = !settings.expectsSensitiveData
                        && settings.capturePack != .files
                        && settings.capturePack != .messages
                    settings.captureRawClipboardText = isEnabled && allowed
                    settings.captureRawKeystrokes = isEnabled && allowed
                }
            }
        )
    }

    private var deepLoggingLocked: Bool {
        recorder.settings.expectsSensitiveData
            || recorder.settings.capturePack == .files
            || recorder.settings.capturePack == .messages
    }

    private var browserDOMBinding: Binding<Bool> {
        Binding(
            get: { recorder.settings.captureBrowserDOM },
            set: { isEnabled in
                recorder.updateSettings { settings in
                    settings.captureBrowserDOM = isEnabled
                }
            }
        )
    }
}

private struct LocalLLMControls: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: localLLMBinding) {
                Label("Local LLM", systemImage: "brain")
            }
            .toggleStyle(.switch)
            .disabled(recorder.isRecording)

            if recorder.settings.useLocalLLM {
                HStack {
                    Button {
                        Task {
                            await recorder.setupLocalLLM()
                        }
                    } label: {
                        Label(setupButtonTitle, systemImage: "arrow.down.circle")
                    }
                    .disabled(recorder.ollamaSetup.isBusy || recorder.isRecording)

                    Button {
                        Task {
                            await recorder.refreshOllamaStatus()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(recorder.ollamaSetup.isBusy)
                    .help("Refresh Ollama status")
                }

                Label(recorder.ollamaSetup.status, systemImage: statusIcon)
                    .font(.caption)
                    .foregroundStyle(statusColor)

                Toggle(isOn: autoRunBinding) {
                    Text("Run after recording")
                }
                .font(.caption)
                .disabled(recorder.isRecording)

                TextField("Model", text: modelBinding)
                    .textFieldStyle(.roundedBorder)
                    .disabled(recorder.isRecording)

                TextField("Ollama URL", text: baseURLBinding)
                    .textFieldStyle(.roundedBorder)
                    .disabled(recorder.isRecording)
            }

            Text("Optional. Uses local Ollama only; nothing is sent to a hosted model.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        .task {
            if recorder.settings.useLocalLLM {
                await recorder.refreshOllamaStatus()
            }
        }
    }

    private var setupButtonTitle: String {
        if recorder.ollamaSetup.isInstalling { return "Installing" }
        if recorder.ollamaSetup.isStarting { return "Starting" }
        if recorder.ollamaSetup.isPullingModel { return "Downloading Model" }
        return "Setup Local LLM"
    }

    private var statusIcon: String {
        recorder.ollamaSetup.isServerReachable && recorder.ollamaSetup.isModelAvailable
            ? "checkmark.circle.fill"
            : "exclamationmark.triangle.fill"
    }

    private var statusColor: Color {
        recorder.ollamaSetup.isServerReachable && recorder.ollamaSetup.isModelAvailable
            ? .green
            : .orange
    }

    private var localLLMBinding: Binding<Bool> {
        Binding(
            get: { recorder.settings.useLocalLLM },
            set: { value in
                recorder.updateSettings { $0.useLocalLLM = value }
                if value {
                    Task {
                        await recorder.refreshOllamaStatus()
                    }
                }
            }
        )
    }

    private var autoRunBinding: Binding<Bool> {
        Binding(
            get: { recorder.settings.runLocalLLMAfterRecording },
            set: { value in recorder.updateSettings { $0.runLocalLLMAfterRecording = value } }
        )
    }

    private var modelBinding: Binding<String> {
        Binding(
            get: { recorder.settings.ollamaModel },
            set: { value in recorder.updateSettings { $0.ollamaModel = value } }
        )
    }

    private var baseURLBinding: Binding<String> {
        Binding(
            get: { recorder.settings.ollamaBaseURL },
            set: { value in recorder.updateSettings { $0.ollamaBaseURL = value } }
        )
    }
}

private struct PermissionStatusView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PermissionBadge(
                title: "Accessibility",
                isGranted: recorder.permissions.accessibilityTrusted
            )
            PermissionBadge(
                title: "Screen Recording",
                isGranted: recorder.permissions.screenRecordingTrusted
            )
            PermissionBadge(
                title: "Input Monitoring",
                isGranted: recorder.permissions.inputMonitoringTrusted
            )

            if !recorder.permissions.missingPermissions.isEmpty {
                Text("Missing permissions reduce capture quality, but recording still works in degraded mode.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("If you just enabled a toggle, quit and reopen Automatowl.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Running from: \(Bundle.main.bundlePath)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(3)
                    .textSelection(.enabled)
                VStack(alignment: .leading, spacing: 4) {
                    if !recorder.permissions.accessibilityTrusted {
                        Button("Open Accessibility") {
                            recorder.openPrivacyPane(.accessibility)
                        }
                    }
                    if !recorder.permissions.screenRecordingTrusted {
                        Button("Open Screen Recording") {
                            recorder.openPrivacyPane(.screenRecording)
                        }
                    }
                    if !recorder.permissions.inputMonitoringTrusted {
                        Button("Open Input Monitoring") {
                            recorder.openPrivacyPane(.inputMonitoring)
                        }
                    }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }
}

private struct PermissionBadge: View {
    var title: String
    var isGranted: Bool

    var body: some View {
        Label(
            isGranted ? "\(title) allowed" : "\(title) needed",
            systemImage: isGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        )
        .font(.caption)
        .foregroundStyle(isGranted ? .green : .orange)
    }
}

private struct SessionRow: View {
    var session: WorkflowSession
    var isRecording: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(session.name)
                    .font(.headline)
                    .lineLimit(1)
                if isRecording {
                    Text("REC")
                        .font(.caption2.bold())
                        .foregroundStyle(.red)
                }
            }
            Text("\(session.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(formatDuration(session.duration))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct SessionSelectionRow: View {
    var session: WorkflowSession
    var isRecording: Bool
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            SessionRow(session: session, isRecording: isRecording)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(isSelected ? Color.accentColor.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

private struct BacklogSidebarView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        if !recorder.backlogItems.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Automation Backlog")
                    .font(.headline)

                ForEach(recorder.backlogItems.prefix(4)) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.title)
                                .font(.caption.bold())
                                .lineLimit(2)
                            Spacer()
                            Button(role: .destructive) {
                                recorder.deleteBacklogItem(item)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .help("Remove from backlog")
                        }
                        Picker("", selection: statusBinding(for: item)) {
                            ForEach(BacklogStatus.allCases, id: \.self) { status in
                                Text(status.rawValue).tag(status)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(maxWidth: 180)
                        Text(item.tool.rawValue)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(8)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func statusBinding(for item: BacklogItem) -> Binding<BacklogStatus> {
        Binding(
            get: { recorder.backlogItems.first(where: { $0.id == item.id })?.status ?? item.status },
            set: { recorder.updateBacklogStatus(item, status: $0) }
        )
    }
}

private struct WorkflowMemorySidebarView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        let recurringItems = recorder.memoryItems.filter { $0.count >= 2 || $0.minutesPerWeek >= 20 }
        if !recurringItems.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Opportunity Inbox")
                    .font(.headline)

                ForEach(recurringItems.prefix(4)) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.caption.bold())
                            .lineLimit(2)
                        Text("\(item.count) recording(s) · \(item.minutesPerWeek) min/week")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if let tool = item.topTool {
                            Label(tool.rawValue, systemImage: "wand.and.stars")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(8)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}

private struct OpportunityWorkspaceSidebarView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        if !recorder.opportunityWorkspaces.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Workspaces")
                    .font(.headline)

                ForEach(recorder.opportunityWorkspaces.prefix(4)) { workspace in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Label(workspace.capturePack.rawValue, systemImage: workspace.capturePack.icon)
                                .font(.caption2.bold())
                            Spacer()
                            Text(workspace.evidenceQuality)
                                .font(.caption2.bold())
                                .foregroundStyle(qualityColor(workspace.evidenceQuality))
                        }
                        Text(workspace.title)
                            .font(.caption.bold())
                            .lineLimit(2)
                        Picker("", selection: statusBinding(for: workspace)) {
                            ForEach(OpportunityStatus.allCases, id: \.self) { status in
                                Text(status.rawValue).tag(status)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(maxWidth: 190)
                        Text(workspace.nextAction)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(8)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func statusBinding(for workspace: OpportunityWorkspace) -> Binding<OpportunityStatus> {
        Binding(
            get: {
                recorder.opportunityWorkspaces.first(where: { $0.id == workspace.id })?.status ?? workspace.status
            },
            set: { recorder.updateOpportunityStatus(workspace, status: $0) }
        )
    }

    private func qualityColor(_ quality: String) -> Color {
        switch quality {
        case "Strong": .green
        case "Good": .orange
        default: .red
        }
    }
}

private struct SessionDetailView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession?

    var body: some View {
        Group {
            if let session {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        FlowProgressView(session: session)
                        HeaderView(session: session)
                        SessionReplayView(session: session)
                        SessionComparisonView(session: session)

                        if let analysis = session.analysis {
                            AnalysisView(session: session, analysis: analysis)
                        } else if recorder.isRecording {
                            LiveRecordingView(session: session)
                        } else {
                            Text("No analysis available.")
                                .foregroundStyle(.secondary)
                        }

                        VisualEvidenceBrowserView(session: session)

                        CapturedDataReviewView(session: session)

                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 18) {
                                WorkflowLabelView(session: session)
                                FrequencyEstimateControl(session: session)
                                TimelineView(events: session.events)
                            }
                            .padding(.top, 8)
                        } label: {
                            Label("Full Evidence Timeline", systemImage: "list.bullet.rectangle")
                                .font(.title3.bold())
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .safeAreaInset(edge: .bottom) {
                    DetailToolbar(session: session)
                }
            } else {
                EmptyRecordingView()
            }
        }
    }
}

private struct FlowProgressView: View {
    var session: WorkflowSession?

    var body: some View {
        HStack(spacing: 10) {
            FlowStep(title: "Record", icon: "record.circle", state: recordState)
            FlowConnector()
            FlowStep(title: "Review", icon: "doc.text.magnifyingglass", state: reviewState)
            FlowConnector()
            FlowStep(title: "Build", icon: "hammer", state: buildState)
        }
        .frame(maxWidth: 520, alignment: .leading)
    }

    private var recordState: FlowStepState {
        session == nil ? .current : .done
    }

    private var reviewState: FlowStepState {
        guard let session else { return .upcoming }
        if session.endedAt == nil { return .current }
        return session.analysis == nil ? .current : .done
    }

    private var buildState: FlowStepState {
        guard let analysis = session?.analysis else { return .upcoming }
        return EvidenceQuality(analysis: analysis) == .strong ? .current : .upcoming
    }
}

private enum FlowStepState {
    case done
    case current
    case upcoming
}

private struct FlowStep: View {
    var title: String
    var icon: String
    var state: FlowStepState

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: state == .done ? "checkmark.circle.fill" : icon)
            Text(title)
        }
        .font(.caption.bold())
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(background, in: Capsule())
    }

    private var color: Color {
        switch state {
        case .done: .green
        case .current: .accentColor
        case .upcoming: .secondary
        }
    }

    private var background: Color {
        switch state {
        case .done: .green.opacity(0.12)
        case .current: .accentColor.opacity(0.14)
        case .upcoming: .secondary.opacity(0.10)
        }
    }
}

private struct FlowConnector: View {
    var body: some View {
        Rectangle()
            .fill(.secondary.opacity(0.25))
            .frame(width: 28, height: 1)
    }
}

private struct WorkflowLabelView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession

    var body: some View {
        SectionBlock(title: "Workflow Label") {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Example: Invoice follow-up triage", text: labelBinding)
                    .textFieldStyle(.roundedBorder)
                    .disabled(recorder.isRecording)

                TextField("Notes, edge cases, source data, success criteria", text: notesBinding, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
                    .disabled(recorder.isRecording)
            }
        }
    }

    private var labelBinding: Binding<String> {
        Binding(
            get: { session.annotations?.userLabel ?? "" },
            set: { value in
                recorder.updateAnnotations(session) { annotations in
                    annotations.userLabel = value
                }
            }
        )
    }

    private var notesBinding: Binding<String> {
        Binding(
            get: { session.annotations?.notes ?? "" },
            set: { value in
                recorder.updateAnnotations(session) { annotations in
                    annotations.notes = value
                }
            }
        )
    }
}

private struct FrequencyEstimateControl: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession

    var body: some View {
        SectionBlock(title: "Frequency") {
            HStack(spacing: 14) {
                Stepper(value: runsPerWeekBinding, in: 0...100) {
                    Text("\(session.frequency?.runsPerWeek ?? 5) run(s) per week")
                        .font(.body)
                }
                .disabled(recorder.isRecording)

                Text("Used for time-wasted estimates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var runsPerWeekBinding: Binding<Int> {
        Binding(
            get: { session.frequency?.runsPerWeek ?? 5 },
            set: { recorder.updateFrequency(session, runsPerWeek: $0) }
        )
    }
}

private struct EmptyRecordingView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: "record.circle")
                    .font(.system(size: 68))
                    .foregroundStyle(.red)

                Text("Automation Health")
                    .font(.largeTitle.bold())

                Text("Record a repetitive task or jump into the opportunities already waiting.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)

                DashboardGrid()

                NextActionCommandCenter()

                InfrastructureStatusView()

                Button {
                    recorder.startRecording()
                } label: {
                    Label("Record Workflow", systemImage: "record.circle")
                        .font(.title3.bold())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    recorder.createDemoSession()
                } label: {
                    Label("Load Demo Session", systemImage: "play.rectangle")
                }
                .disabled(recorder.isRecording)
            }
            .frame(maxWidth: .infinity, minHeight: 620)
            .padding()
        }
    }
}

private struct DashboardGrid: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
            DashboardTile(title: "Recurring", value: "\(recurringCount)", detail: "opportunities", icon: "repeat")
            DashboardTile(title: "Time Waste", value: "\(totalMinutes)", detail: "min/week", icon: "clock")
            DashboardTile(title: "Need Cleaner Pass", value: "\(weakCount)", detail: "workspaces", icon: "scope")
            DashboardTile(title: "Drafts Ready", value: "\(readyCount)", detail: "workspaces", icon: "hammer")
            DashboardTile(title: "Tests", value: "\(recorder.testRuns.count)", detail: "local checks", icon: "checkmark.seal")
            DashboardTile(title: "Privacy", value: privacyValue, detail: "review status", icon: "lock.shield")
            DashboardTile(title: "Database", value: recorder.sqliteMigration.isReady ? "Ready" : "Check", detail: "schema v\(recorder.sqliteMigration.schemaVersion)", icon: "cylinder.split.1x2")
            DashboardTile(title: "Signing", value: recorder.signingStatus.isAdHoc ? "Ad Hoc" : "Signed", detail: recorder.signingStatus.bundleIdentifier, icon: "signature")
        }
        .frame(maxWidth: 760)
    }

    private var recurringCount: Int {
        recorder.memoryItems.filter { $0.count >= 2 || $0.minutesPerWeek >= 20 }.count
    }

    private var totalMinutes: Int {
        recorder.opportunityWorkspaces.map(\.minutesPerWeek).reduce(0, +)
    }

    private var weakCount: Int {
        recorder.opportunityWorkspaces.filter { $0.evidenceQuality != "Strong" }.count
    }

    private var readyCount: Int {
        recorder.opportunityWorkspaces.filter { $0.status == .readyToBuild || $0.status == .draftBuilt }.count
    }

    private var privacyValue: String {
        recorder.settings.expectsSensitiveData ? "Review" : "OK"
    }
}

private struct InfrastructureStatusView: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        SectionBlock(title: "App Infrastructure") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    InfrastructureCard(
                        title: "SQLite Catalog",
                        status: recorder.sqliteMigration.isReady ? "Ready" : "Needs Attention",
                        detail: recorder.sqliteMigration.status,
                        footer: recorder.sqliteMigration.databasePath,
                        icon: "cylinder.split.1x2",
                        tint: recorder.sqliteMigration.isReady ? .green : .orange
                    )

                    InfrastructureCard(
                        title: "Bundle Identity",
                        status: recorder.signingStatus.isAdHoc ? "Ad Hoc Signed" : "Developer Signed",
                        detail: recorder.signingStatus.status,
                        footer: recorder.signingStatus.signingAuthority,
                        icon: "signature",
                        tint: recorder.signingStatus.isAdHoc ? .orange : .green
                    )
                }

                Button {
                    recorder.refreshInfrastructureStatus()
                } label: {
                    Label("Refresh Infrastructure Status", systemImage: "arrow.clockwise")
                }
            }
        }
        .frame(maxWidth: 760)
    }
}

private struct InfrastructureCard: View {
    var title: String
    var status: String
    var detail: String
    var footer: String
    var icon: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
            Text(status)
                .font(.headline)
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(footer)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .padding(14)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct DashboardTile: View {
    var title: String
    var value: String
    var detail: String
    var icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            Text(value)
                .font(.title2.bold())
            Text(title)
                .font(.caption.bold())
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct NextActionCommandCenter: View {
    @EnvironmentObject private var recorder: RecorderEngine

    var body: some View {
        SectionBlock(title: "Next Actions") {
            VStack(alignment: .leading, spacing: 10) {
                if actions.isEmpty {
                    Label("No urgent actions. Record a workflow or load the demo session.", systemImage: "checkmark.seal")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(actions.prefix(5)) { action in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: action.icon)
                                .foregroundStyle(action.tint)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(action.title)
                                    .font(.callout.bold())
                                Text(action.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            if let sessionID = action.sessionID {
                                Button("Open") {
                                    recorder.selectedSessionID = sessionID
                                }
                            }
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .frame(maxWidth: 760)
    }

    private var actions: [NextActionItem] {
        var items: [NextActionItem] = []

        if !recorder.permissions.missingPermissions.isEmpty {
            items.append(NextActionItem(
                id: "permissions",
                title: "Finish permissions",
                detail: "Missing permissions reduce evidence quality: \(recorder.permissions.missingPermissions.joined(separator: ", ")).",
                icon: "lock.shield",
                tint: .orange,
                sessionID: nil
            ))
        }

        if let weak = recorder.opportunityWorkspaces.first(where: { $0.evidenceQuality != "Strong" }) {
            items.append(NextActionItem(
                id: "clean-pass-\(weak.id.uuidString)",
                title: "Record cleaner pass",
                detail: weak.nextAction,
                icon: "scope",
                tint: .orange,
                sessionID: weak.linkedSessionIDs.first
            ))
        }

        if let highScore = recorder.sessions.first(where: { ($0.analysis?.opportunityScore?.score ?? 0) >= 70 && !hasRecipe(for: $0.id) }) {
            items.append(NextActionItem(
                id: "create-recipe-\(highScore.id.uuidString)",
                title: "Create recipe",
                detail: "\(highScore.name) looks ready but has no editable recipe yet.",
                icon: "list.bullet.clipboard",
                tint: .green,
                sessionID: highScore.id
            ))
        }

        if let recipe = recorder.recipes.first(where: { recipeReadiness($0).score < 80 }) {
            items.append(NextActionItem(
                id: "complete-recipe-\(recipe.id.uuidString)",
                title: "Complete recipe",
                detail: "\(recipe.title) is \(recipeReadiness(recipe).score)% ready. Fill missing trigger, inputs, outputs, approvals, or dry-run behavior.",
                icon: "checklist",
                tint: .teal,
                sessionID: recipe.sourceSessionID
            ))
        }

        if let failed = recorder.testRuns.first(where: { $0.status != .ready }) {
            items.append(NextActionItem(
                id: "failed-test-\(failed.id.uuidString)",
                title: "Review failed test",
                detail: failed.summary,
                icon: "exclamationmark.triangle",
                tint: .red,
                sessionID: failed.sourceSessionID
            ))
        }

        return items
    }

    private func hasRecipe(for sessionID: UUID) -> Bool {
        recorder.recipes.contains { $0.sourceSessionID == sessionID }
    }
}

private struct NextActionItem: Identifiable {
    var id: String
    var title: String
    var detail: String
    var icon: String
    var tint: Color
    var sessionID: UUID?
}

private struct HeaderView: View {
    var session: WorkflowSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(session.name)
                .font(.largeTitle.bold())
            Text("\(session.startedAt.formatted(date: .complete, time: .shortened)) · \(formatDuration(session.duration))")
                .foregroundStyle(.secondary)
            Text("Captured locally. Clipboard contents are not stored; only metadata, length, and hash are kept.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("If Screen Recording is allowed, screenshots and OCR snippets are saved only inside this Mac's local session folder.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if session.captureSettings?.deepLoggingEnabled == true {
                Text("Deep logging was enabled for this recording. Raw clipboard text and/or typed keystrokes may be present in the timeline and export.")
                    .font(.callout.bold())
                    .foregroundStyle(.orange)
            }
        }
    }
}

private struct LiveRecordingView: View {
    var session: WorkflowSession

    var body: some View {
        SectionBlock(title: "Live Recording HUD") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    HUDTile(title: "Events", value: "\(session.events.count)", icon: "waveform.path")
                    HUDTile(title: "Apps", value: "\(uniqueApps.count)", icon: "macwindow")
                    HUDTile(title: "Loops", value: loopHint, icon: "repeat")
                    HUDTile(title: "Evidence", value: evidenceHint, icon: "checkmark.seal")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Label(coachLine, systemImage: isSafeToStop ? "checkmark.circle.fill" : "scope")
                        .foregroundStyle(isSafeToStop ? .green : .orange)
                    if !uniqueApps.isEmpty {
                        Text("Seen: \(uniqueApps.prefix(4).joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                ProgressView(value: min(Double(session.events.count), 40), total: 40)
                    .frame(maxWidth: 360)
            }
        }
    }

    private var uniqueApps: [String] {
        Array(Set(session.events.compactMap(\.appName))).sorted()
    }

    private var repeatedSignals: Int {
        session.events.filter { $0.kind == .clipboardChanged || $0.kind == .browserEvent || $0.kind == .semanticAppEvent }.count
    }

    private var loopHint: String {
        repeatedSignals >= 4 ? "2+" : repeatedSignals >= 2 ? "1" : "0"
    }

    private var evidenceHint: String {
        isSafeToStop ? "Enough" : "Collecting"
    }

    private var isSafeToStop: Bool {
        session.events.count >= 20 && repeatedSignals >= 3
    }

    private var coachLine: String {
        if isSafeToStop {
            return "Safe to stop. You captured enough shape for a useful review."
        }
        if repeatedSignals >= 2 {
            return "Good. Complete the same loop once more, then stop."
        }
        return "Complete one full loop, then repeat it once without extra setup."
    }
}

private struct SessionReplayView: View {
    var session: WorkflowSession

    var body: some View {
        SectionBlock(title: "Session Replay") {
            VStack(alignment: .leading, spacing: 12) {
                Text("A readable reconstruction of the workflow from captured local evidence.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if replaySteps.isEmpty {
                    Label("No replay steps yet.", systemImage: "tray")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(replaySteps.prefix(8).enumerated()), id: \.element.id) { index, step in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(index + 1)")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(Color.accentColor, in: Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(step.title)
                                        .font(.callout.bold())
                                    Text(step.kind.rawValue)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Text(step.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let appName = step.appName {
                                    Text(appName)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                ForEach(step.evidence.prefix(2), id: \.self) { evidence in
                                    Text(evidence)
                                        .font(.caption2)
                                        .lineLimit(2)
                                        .padding(6)
                                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                            Spacer()
                            Text(step.startedAt.formatted(date: .omitted, time: .standard))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Divider()
                    }
                }
            }
        }
    }

    private var replaySteps: [WorkflowStep] {
        if let steps = session.analysis?.workflowSteps, !steps.isEmpty {
            return steps
        }
        return session.events.prefix(20).map { event in
            WorkflowStep(
                startedAt: event.timestamp,
                endedAt: event.timestamp,
                kind: stepKind(for: event.kind),
                title: event.kind.label,
                detail: event.detail,
                appName: event.appName,
                eventCount: 1,
                evidence: event.metadata.values.map { String($0.prefix(120)) }
            )
        }
    }

    private func stepKind(for kind: ActivityEventKind) -> WorkflowStepKind {
        switch kind {
        case .appChanged: .appNavigation
        case .windowChanged: .windowNavigation
        case .browserEvent: .browserInteraction
        case .clipboardChanged: .clipboard
        case .mouseClick: .mouseInput
        case .keyboardShortcut: .keyboardInput
        case .screenshotCaptured, .ocrExtracted: .screenReading
        case .rawKeystroke: .rawInput
        case .semanticAppEvent: .fileWork
        default: .context
        }
    }
}

private struct SessionComparisonView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession

    var body: some View {
        let matches = similarSessions.prefix(3)
        if !matches.isEmpty {
            SectionBlock(title: "Compare Recordings") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Use this to compare multiple takes of the same workflow and decide which one has the cleanest evidence.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                        ForEach(Array(matches), id: \.session.id) { match in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("\(match.score)% similar")
                                        .font(.headline)
                                    Spacer()
                                    Text(match.session.analysis?.opportunityScore.map { "\($0.score)%" } ?? "No score")
                                        .font(.caption.bold())
                                        .foregroundStyle(.secondary)
                                }
                                Text(match.session.name)
                                    .font(.callout.bold())
                                    .lineLimit(2)
                                Text(match.reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack {
                                    Label("\(match.session.events.count)", systemImage: "waveform.path")
                                    Label("\(match.session.analysis?.metrics.estimatedRepeatedCycles ?? 0)", systemImage: "repeat")
                                    Label(formatDuration(match.session.duration), systemImage: "clock")
                                }
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                Button("Open Recording") {
                                    recorder.selectedSessionID = match.session.id
                                }
                            }
                            .padding(12)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
    }

    private var similarSessions: [SessionMatch] {
        recorder.sessions
            .filter { $0.id != session.id }
            .compactMap { other -> SessionMatch? in
                let score = similarityScore(session, other)
                guard score >= 35 else { return nil }
                return SessionMatch(session: other, score: score, reason: similarityReason(session, other))
            }
            .sorted { $0.score > $1.score }
    }

    private func similarityScore(_ lhs: WorkflowSession, _ rhs: WorkflowSession) -> Int {
        let leftApps = Set(lhs.analysis?.metrics.uniqueApps.map { $0.lowercased() } ?? lhs.events.compactMap { $0.appName?.lowercased() })
        let rightApps = Set(rhs.analysis?.metrics.uniqueApps.map { $0.lowercased() } ?? rhs.events.compactMap { $0.appName?.lowercased() })
        let overlap = leftApps.intersection(rightApps).count
        let union = max(1, leftApps.union(rightApps).count)
        var score = Int((Double(overlap) / Double(union)) * 55)

        if lhs.captureSettings?.capturePack == rhs.captureSettings?.capturePack {
            score += 15
        }
        if lhs.analysis?.sourceTargetInference?.transferType == rhs.analysis?.sourceTargetInference?.transferType {
            score += 15
        }
        if labelToken(lhs) == labelToken(rhs), !labelToken(lhs).isEmpty {
            score += 20
        }
        return min(100, score)
    }

    private func similarityReason(_ lhs: WorkflowSession, _ rhs: WorkflowSession) -> String {
        let leftApps = Set(lhs.analysis?.metrics.uniqueApps ?? [])
        let rightApps = Set(rhs.analysis?.metrics.uniqueApps ?? [])
        let overlap = leftApps.intersection(rightApps).sorted()
        if !overlap.isEmpty {
            return "Shared apps: \(overlap.prefix(3).joined(separator: ", "))."
        }
        if lhs.analysis?.sourceTargetInference?.transferType == rhs.analysis?.sourceTargetInference?.transferType {
            return "Same transfer pattern: \(lhs.analysis?.sourceTargetInference?.transferType ?? "workflow")."
        }
        return "Similar capture profile and workflow metadata."
    }

    private func labelToken(_ value: WorkflowSession) -> String {
        (value.annotations?.userLabel ?? value.name)
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
}

private struct SessionMatch {
    var session: WorkflowSession
    var score: Int
    var reason: String
}

private struct HUDTile: View {
    var title: String
    var value: String
    var icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
            Text(value)
                .font(.title3.bold())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 112, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.40), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct AnalysisView: View {
    var session: WorkflowSession
    var analysis: AnalysisResult

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            RecommendationCardsView(session: session, analysis: analysis)

            if let inference = analysis.sourceTargetInference {
                SourceTargetInferenceView(inference: inference)
            }

            if let score = analysis.opportunityScore, let plan = analysis.guidedRecordingPlan {
                ImproveRecordingCoachView(session: session, score: score, plan: plan)
            }

            if let patterns = analysis.matchedPatterns, !patterns.isEmpty {
                PatternLibraryView(patterns: patterns)
            }

            if let plan = analysis.guidedRecordingPlan {
                GuidedRecordingPlanView(session: session, plan: plan)
            }

            AutomationWorkspaceView(session: session, analysis: analysis)

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 20) {
                    Text(analysis.summary)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)

                    MetricsGrid(metrics: analysis.metrics)

                    if let timeEstimate = analysis.timeEstimate {
                        TimeEstimateView(timeEstimate: timeEstimate)
                    }

                    if let cycleAnalysis = analysis.cycleAnalysis {
                        CycleAnalysisView(cycleAnalysis: cycleAnalysis)
                    }

                    if let workflowSteps = analysis.workflowSteps, !workflowSteps.isEmpty {
                        WorkflowStepsView(steps: workflowSteps)
                    }

                    if let digest = analysis.evidenceDigest {
                        EvidenceDigestView(digest: digest)
                    }

                    if let validationChecks = analysis.validationChecks, !validationChecks.isEmpty {
                        ValidationChecksView(checks: validationChecks)
                    }

                    if let insight = analysis.localLLMInsight {
                        LocalLLMInsightView(insight: insight)
                    }

                    SectionBlock(title: "Repetitive Signals") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(analysis.repetitiveSignals, id: \.self) { signal in
                                Label(signal, systemImage: "repeat")
                            }
                        }
                    }

                    SectionBlock(title: "All Suggestions") {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(analysis.suggestions) { suggestion in
                                SuggestionView(session: session, suggestion: suggestion)
                            }
                        }
                    }

                    if let drafts = analysis.automationDrafts, !drafts.isEmpty {
                        AutomationDraftsView(session: session, drafts: drafts)
                    }

                    SectionBlock(title: "Build Checklist") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(analysis.implementationChecklist, id: \.self) { item in
                                Label(item, systemImage: "square")
                            }
                        }
                    }
                }
                .padding(.top, 8)
            } label: {
                Label("Evidence Details", systemImage: "rectangle.stack")
                    .font(.title3.bold())
            }
        }
    }
}

private struct PatternLibraryView: View {
    var patterns: [WorkflowPattern]

    var body: some View {
        SectionBlock(title: "Pattern Library") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                ForEach(patterns) { pattern in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(pattern.category.rawValue, systemImage: pattern.category.icon)
                                .font(.caption.bold())
                            Spacer()
                            Text("\(Int(pattern.confidence * 100))%")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(pattern.name)
                            .font(.headline)
                        Text(pattern.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Label(pattern.recommendedTool.rawValue, systemImage: "wand.and.stars")
                            .font(.caption)
                    }
                    .padding(12)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}

private struct RecommendationCardsView: View {
    var session: WorkflowSession
    var analysis: AnalysisResult

    var body: some View {
        SectionBlock(title: "Review") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                ReviewCard(
                    icon: "gauge.with.dots.needle.bottom.50percent",
                    title: "Evidence",
                    value: EvidenceQuality(analysis: analysis).rawValue,
                    detail: EvidenceQuality(analysis: analysis).explanation,
                    tint: EvidenceQuality(analysis: analysis).color
                )

                ReviewCard(
                    icon: "wand.and.stars",
                    title: "Best Automation",
                    value: topSuggestion?.tool.rawValue ?? "Keep Recording",
                    detail: topSuggestion?.title ?? "No strong automation target yet.",
                    tint: .accentColor
                )

                ReviewCard(
                    icon: "clock.arrow.circlepath",
                    title: "Time Saved",
                    value: timeValue,
                    detail: analysis.timeEstimate?.explanation ?? "Set frequency to improve this estimate.",
                    tint: .teal
                )

                ReviewCard(
                    icon: "target",
                    title: "Worth Automating",
                    value: scoreValue,
                    detail: analysis.opportunityScore?.label ?? "Score this recording after reanalysis.",
                    tint: scoreTint
                )
            }
        }
    }

    private var topSuggestion: AutomationSuggestion? {
        analysis.suggestions.first { $0.title != "No strong automation detected yet" }
            ?? analysis.suggestions.first
    }

    private var timeValue: String {
        guard let estimate = analysis.timeEstimate else { return "Unknown" }
        return "\(estimate.minutesPerWeek) min/week"
    }

    private var scoreValue: String {
        guard let score = analysis.opportunityScore else { return "Unknown" }
        return "\(score.score)%"
    }

    private var scoreTint: Color {
        guard let score = analysis.opportunityScore?.score else { return .secondary }
        if score >= 75 { return .green }
        if score >= 50 { return .teal }
        if score >= 30 { return .orange }
        return .red
    }
}

private struct SourceTargetInferenceView: View {
    var inference: SourceTargetInference

    var body: some View {
        SectionBlock(title: "Source and Target") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    InferenceTile(title: "Source", value: inference.source, icon: "tray.and.arrow.up")
                    InferenceTile(title: "Target", value: inference.target, icon: "tray.and.arrow.down")
                    InferenceTile(title: "Transfer", value: inference.transferType, icon: "arrow.left.arrow.right")
                }

                HStack(spacing: 10) {
                    Label("\(Int(inference.confidence * 100))% confidence", systemImage: "gauge.with.dots.needle.bottom.50percent")
                        .foregroundStyle(inference.confidence >= 0.70 ? .green : .orange)
                    ForEach(inference.evidence.prefix(3), id: \.self) { item in
                        Text(item)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .font(.caption)
            }
        }
    }
}

private struct InferenceTile: View {
    var title: String
    var value: String
    var icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.bold())
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ImproveRecordingCoachView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession
    var score: OpportunityScore
    var plan: GuidedRecordingPlan

    var body: some View {
        SectionBlock(title: "Improve Recording") {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: score.score >= 75 ? "checkmark.seal.fill" : "scope")
                    .font(.title2)
                    .foregroundStyle(score.score >= 75 ? .green : .orange)

                VStack(alignment: .leading, spacing: 8) {
                    Text(score.label)
                        .font(.headline)
                    Text(primaryAdvice)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        ForEach(score.reasons.prefix(3), id: \.self) { reason in
                            Text(reason)
                                .font(.caption.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.tertiary, in: Capsule())
                        }
                    }

                    if !plan.missingEvidence.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(plan.missingEvidence.prefix(3), id: \.self) { missing in
                                Label(missing, systemImage: "plus.magnifyingglass")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Spacer()

                Button {
                    recorder.startGuidedRecording(from: session)
                } label: {
                    Label("Record Better Pass", systemImage: "record.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(recorder.isRecording)
            }
        }
    }

    private var primaryAdvice: String {
        if score.score >= 75 {
            return "This is ready to turn into a recipe or safe sandbox. Record again only if you want cleaner selectors or file evidence."
        }
        return plan.missingEvidence.first.map { "Best next capture: \($0)." }
            ?? "Record two clean repetitions and keep the source and final result visible."
    }
}

private struct ReviewCard: View {
    var icon: String
    var title: String
    var value: String
    var detail: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(tint)
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
                .lineLimit(2)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 142, alignment: .topLeading)
        .padding(14)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct AutomationWorkspaceView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession
    var analysis: AnalysisResult
    @State private var runMode: AutomationRunMode = .dryRun

    var body: some View {
        SectionBlock(title: "Automation Workspace") {
            VStack(alignment: .leading, spacing: 12) {
                if let suggestion {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "hammer.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(suggestion.title)
                                .font(.headline)
                            Text("\(suggestion.tool.rawValue) · \(Int(suggestion.confidence * 100))% confidence · \(suggestion.difficulty.rawValue) difficulty")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(suggestion.reason)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    Label("No automation workspace yet. Record a cleaner repeated pass first.", systemImage: "tray")
                        .foregroundStyle(.secondary)
                }

                if let draft {
                    SafeRunModeControl(runMode: $runMode)

                    HStack {
                        Button {
                            recorder.createRecipe(session: session, draft: draft)
                        } label: {
                            Label("Create Recipe", systemImage: "list.bullet.clipboard")
                        }

                        Button {
                            recorder.buildAutomationDraft(session: session, draft: draft)
                        } label: {
                            Label("Build Draft", systemImage: "hammer")
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            recorder.createSandboxPreview(session: session, draft: draft)
                        } label: {
                            Label("Create Sandbox", systemImage: "shippingbox")
                        }

                        Button {
                            recorder.makeItReal(session: session, draft: draft)
                        } label: {
                            Label("Make It Real", systemImage: "checkmark.seal")
                        }

                        Button {
                            recorder.runLocalTest(session: session, draft: draft, mode: runMode)
                        } label: {
                            Label(runMode.rawValue, systemImage: runMode == .real ? "lock.fill" : "play.circle")
                        }
                        .disabled(runMode == .real)

                        if let suggestion {
                            Button {
                                recorder.addToBacklog(session: session, suggestion: suggestion)
                            } label: {
                                Label("Add to Backlog", systemImage: "tray.and.arrow.down")
                            }
                        }
                    }
                    .disabled(recorder.isRecording)
                }

                if let draft {
                    DisclosureGroup {
                        Text(draft.draft)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: 760, alignment: .leading)
                            .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                    } label: {
                        Label("Preview Draft", systemImage: "doc.text")
                            .font(.callout.bold())
                    }
                }

                RecipeStudioInlineView(session: session)
                TestRunnerInlineView(session: session)
            }
            .padding(14)
            .background(.quaternary.opacity(0.30), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var suggestion: AutomationSuggestion? {
        analysis.suggestions.first { $0.title != "No strong automation detected yet" }
    }

    private var draft: AutomationDraft? {
        analysis.automationDrafts?.first
    }
}

private struct SafeRunModeControl: View {
    @Binding var runMode: AutomationRunMode

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("Safe Run Mode", systemImage: "shield.lefthalf.filled")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)

                Picker("Run Mode", selection: $runMode) {
                    ForEach(AutomationRunMode.runnableModes) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 360)
            }

            Text(runMode.description)
                .font(.caption)
                .foregroundStyle(runMode == .real ? .orange : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct RecipeStudioInlineView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession

    var body: some View {
        let recipes = recorder.recipes.filter { $0.sourceSessionID == session.id }
        if !recipes.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(recipes.prefix(3)) { recipe in
                        RecipeEditorCard(session: session, recipe: recipe)
                    }
                }
                .padding(.top, 6)
            } label: {
                Label("Recipe Studio", systemImage: "list.bullet.clipboard")
                    .font(.callout.bold())
            }
        }
    }
}

private struct RecipeEditorCard: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession
    var recipe: AutomationRecipe
    @State private var runMode: AutomationRunMode = .dryRun

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                TextField("Recipe title", text: titleBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.bold())

                Picker("Status", selection: statusBinding) {
                    ForEach(RecipeStatus.allCases, id: \.self) { status in
                        Text(status.rawValue).tag(status)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
            }

            HStack(spacing: 10) {
                Label(recipe.tool.rawValue, systemImage: "wand.and.stars")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Updated \(currentRecipe.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            TextField("Trigger", text: triggerBinding)
                .textFieldStyle(.roundedBorder)
            TextField("Dry-run behavior", text: dryRunBinding, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...3)

            HStack(spacing: 10) {
                TextField("Inputs, comma-separated", text: inputsBinding)
                    .textFieldStyle(.roundedBorder)
                TextField("Outputs, comma-separated", text: outputsBinding)
                    .textFieldStyle(.roundedBorder)
            }

            RecipeReadinessView(recipe: currentRecipe)

            VStack(alignment: .leading, spacing: 8) {
                Text("Steps")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                ForEach(currentRecipe.steps.prefix(5)) { step in
                    RecipeStepEditor(recipe: currentRecipe, step: step)
                }
            }

            Divider()

            HStack {
                Picker("Run Mode", selection: $runMode) {
                    ForEach(AutomationRunMode.runnableModes) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 150)

                Button {
                    recorder.buildRecipeDraft(session: session, recipe: currentRecipe)
                } label: {
                    Label("Build From Recipe", systemImage: "hammer")
                }

                Button {
                    recorder.createRecipeSandbox(session: session, recipe: currentRecipe)
                } label: {
                    Label("Sandbox Recipe", systemImage: "shippingbox")
                }

                Button {
                    recorder.exportRecipeRunbook(session: session, recipe: currentRecipe)
                } label: {
                    Label("Export Runbook", systemImage: "doc.text")
                }

                Button {
                    recorder.runRecipeLocalTest(session: session, recipe: currentRecipe, mode: runMode)
                } label: {
                    Label(runMode.rawValue, systemImage: runMode == .real ? "lock.fill" : "play.circle")
                }
                .disabled(runMode == .real)
            }
            .disabled(recorder.isRecording)

            Text(runMode.description)
                .font(.caption2)
                .foregroundStyle(runMode == .real ? .orange : .secondary)
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var currentRecipe: AutomationRecipe {
        recorder.recipes.first(where: { $0.id == recipe.id }) ?? recipe
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { currentRecipe.title },
            set: { value in recorder.updateRecipe(recipe) { $0.title = value } }
        )
    }

    private var statusBinding: Binding<RecipeStatus> {
        Binding(
            get: { currentRecipe.status },
            set: { value in recorder.updateRecipe(recipe) { $0.status = value } }
        )
    }

    private var triggerBinding: Binding<String> {
        Binding(
            get: { currentRecipe.trigger },
            set: { value in recorder.updateRecipe(recipe) { $0.trigger = value } }
        )
    }

    private var dryRunBinding: Binding<String> {
        Binding(
            get: { currentRecipe.dryRunBehavior },
            set: { value in recorder.updateRecipe(recipe) { $0.dryRunBehavior = value } }
        )
    }

    private var inputsBinding: Binding<String> {
        Binding(
            get: { currentRecipe.inputs.joined(separator: ", ") },
            set: { value in recorder.updateRecipe(recipe) { $0.inputs = splitList(value) } }
        )
    }

    private var outputsBinding: Binding<String> {
        Binding(
            get: { currentRecipe.outputs.joined(separator: ", ") },
            set: { value in recorder.updateRecipe(recipe) { $0.outputs = splitList(value) } }
        )
    }

    private func splitList(_ value: String) -> [String] {
        value.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

private struct RecipeStepEditor: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var recipe: AutomationRecipe
    var step: AutomationRecipeStep

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(step.order).")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 22, alignment: .leading)
                TextField("Step title", text: titleBinding)
                    .textFieldStyle(.roundedBorder)
                Toggle(isOn: approvalBinding) {
                    Image(systemName: "hand.raised")
                }
                .toggleStyle(.checkbox)
                .help("Requires human approval")
            }

            TextField("Step detail", text: detailBinding, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
                .padding(.leading, 30)
        }
    }

    private var currentStep: AutomationRecipeStep {
        recorder.recipes.first(where: { $0.id == recipe.id })?
            .steps.first(where: { $0.id == step.id }) ?? step
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { currentStep.title },
            set: { value in recorder.updateRecipeStep(recipe, step: step) { $0.title = value } }
        )
    }

    private var detailBinding: Binding<String> {
        Binding(
            get: { currentStep.detail },
            set: { value in recorder.updateRecipeStep(recipe, step: step) { $0.detail = value } }
        )
    }

    private var approvalBinding: Binding<Bool> {
        Binding(
            get: { currentStep.needsHumanApproval },
            set: { value in recorder.updateRecipeStep(recipe, step: step) { $0.needsHumanApproval = value } }
        )
    }
}

private struct RecipeReadinessView: View {
    var recipe: AutomationRecipe

    var body: some View {
        let readiness = recipeReadiness(recipe)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Recipe Readiness", systemImage: readiness.score >= 80 ? "checkmark.seal.fill" : "checklist")
                    .font(.caption.bold())
                    .foregroundStyle(readiness.score >= 80 ? .green : .orange)
                Text("\(readiness.score)%")
                    .font(.caption.bold())
                    .foregroundStyle(readiness.score >= 80 ? .green : .orange)
            }
            ProgressView(value: Double(readiness.score), total: 100)
                .frame(maxWidth: 360)
            if !readiness.missing.isEmpty {
                HStack(spacing: 6) {
                    ForEach(readiness.missing.prefix(4), id: \.self) { item in
                        Text(item)
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.orange.opacity(0.16), in: Capsule())
                    }
                }
            } else {
                Text("Ready for dry-run and sandbox testing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.30), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct TestRunnerInlineView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession

    var body: some View {
        let runs = recorder.testRuns.filter { $0.sourceSessionID == session.id }
        if !runs.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(runs.prefix(3)) { run in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(run.status.rawValue, systemImage: icon(for: run.status))
                                    .foregroundStyle(color(for: run.status))
                                Text(run.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let mode = run.runMode {
                                    Text(mode.rawValue)
                                        .font(.caption.bold())
                                        .foregroundStyle(mode == .real ? .orange : .secondary)
                                }
                            }
                            Text(run.summary)
                                .font(.caption)
                            if let command = run.executedCommand, !command.isEmpty {
                                Label(command, systemImage: "terminal")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            if let workingDirectory = run.workingDirectory, !workingDirectory.isEmpty {
                                Label(workingDirectory, systemImage: "folder")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                            }
                            if let exitCode = run.exitCode {
                                Text("Exit code: \(exitCode)")
                                    .font(.caption2)
                                    .foregroundStyle(exitCode == 0 ? .green : .orange)
                            }
                            ForEach(run.checks.prefix(4)) { check in
                                Text("\(check.status.rawValue): \(check.title)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if !run.logs.isEmpty {
                                DisclosureGroup {
                                    Text(run.logs.prefix(30).joined(separator: "\n"))
                                        .font(.system(.caption2, design: .monospaced))
                                        .textSelection(.enabled)
                                        .padding(8)
                                        .frame(maxWidth: 720, alignment: .leading)
                                        .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                                } label: {
                                    Label("Execution Logs", systemImage: "doc.plaintext")
                                        .font(.caption.bold())
                                }
                            }
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.top, 6)
            } label: {
                Label("Local Test Runner", systemImage: "play.circle")
                    .font(.callout.bold())
            }
        }
    }

    private func icon(for status: TestRunStatus) -> String {
        switch status {
        case .ready: "checkmark.circle.fill"
        case .notReady: "exclamationmark.triangle.fill"
        case .dangerous: "xmark.octagon.fill"
        }
    }

    private func color(for status: TestRunStatus) -> Color {
        switch status {
        case .ready: .green
        case .notReady: .orange
        case .dangerous: .red
        }
    }
}

private struct LocalLLMInsightView: View {
    var insight: LocalLLMInsight

    var body: some View {
        SectionBlock(title: "Local LLM") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(insight.provider) · \(insight.model)")
                        .font(.caption.bold())
                    Text(insight.generatedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let error = insight.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                } else {
                    Text(insight.response)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct ValidationChecksView: View {
    var checks: [ValidationCheck]

    var body: some View {
        SectionBlock(title: "Replay-Free Validation") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(checks) { check in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: icon(for: check.status))
                            .foregroundStyle(color(for: check.status))
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(check.title)
                                .font(.callout.bold())
                            Text(check.reason)
                                .foregroundStyle(.secondary)
                            Text(check.status.rawValue)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    private func icon(for status: ValidationStatus) -> String {
        switch status {
        case .ready: "checkmark.circle.fill"
        case .needsEvidence: "circle.dashed"
        case .blocked: "exclamationmark.octagon.fill"
        }
    }

    private func color(for status: ValidationStatus) -> Color {
        switch status {
        case .ready: .green
        case .needsEvidence: .orange
        case .blocked: .red
        }
    }
}

private struct TimeEstimateView: View {
    var timeEstimate: TimeEstimate

    var body: some View {
        SectionBlock(title: "Time Estimate") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                MetricTile(label: "Per Run", value: formatDuration(TimeInterval(timeEstimate.secondsPerRun)))
                MetricTile(label: "Runs / Week", value: "\(timeEstimate.runsPerWeek)")
                MetricTile(label: "Minutes / Week", value: "\(timeEstimate.minutesPerWeek)")
                MetricTile(label: "Hours / Month", value: String(format: "%.1f", timeEstimate.hoursPerMonth))
            }
            Text(timeEstimate.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct CycleAnalysisView: View {
    var cycleAnalysis: CycleAnalysis

    var body: some View {
        SectionBlock(title: "Cycle Detection") {
            VStack(alignment: .leading, spacing: 8) {
                Label(cycleAnalysis.explanation, systemImage: cycleAnalysis.repeatedCycleCount > 0 ? "repeat" : "repeat.slash")
                HStack(spacing: 10) {
                    Text("Cycles: \(cycleAnalysis.repeatedCycleCount)")
                    Text("Confidence: \(Int(cycleAnalysis.confidence * 100))%")
                    if cycleAnalysis.averageCycleSeconds > 0 {
                        Text("Avg: \(formatDuration(TimeInterval(cycleAnalysis.averageCycleSeconds)))")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if !cycleAnalysis.repeatedPattern.isEmpty {
                    Text(cycleAnalysis.repeatedPattern.joined(separator: " -> "))
                        .font(.caption)
                        .lineLimit(3)
                        .padding(8)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}

private struct GuidedRecordingPlanView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession
    var plan: GuidedRecordingPlan

    var body: some View {
        SectionBlock(title: "Guided Re-Recording") {
            VStack(alignment: .leading, spacing: 10) {
                Text(plan.title)
                    .font(.callout.bold())
                HStack(spacing: 10) {
                    Label("\(plan.targetCycleCount) target cycles", systemImage: "repeat")
                    Label("\(plan.targetEventCount)+ target events", systemImage: "waveform.path")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if !plan.focusApps.isEmpty {
                    Text("Focus apps: \(plan.focusApps.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(plan.instructions, id: \.self) { instruction in
                        Label(instruction, systemImage: "scope")
                    }
                }

                if !plan.missingEvidence.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Try to capture")
                            .font(.caption.bold())
                        ForEach(plan.missingEvidence, id: \.self) { item in
                            Label(item, systemImage: "plus.magnifyingglass")
                                .font(.caption)
                        }
                    }
                }

                Button {
                    recorder.startGuidedRecording(from: session)
                } label: {
                    Label("Record Guided Pass", systemImage: "record.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(recorder.isRecording)
            }
        }
    }
}

private struct WorkflowStepsView: View {
    var steps: [WorkflowStep]

    var body: some View {
        SectionBlock(title: "Workflow Steps") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(steps.prefix(40).map { $0 }, id: \.id) { step in
                    HStack(alignment: .top, spacing: 10) {
                        Text(step.startedAt.formatted(date: .omitted, time: .standard))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 82, alignment: .leading)
                        Image(systemName: icon(for: step.kind))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(step.title)
                                .font(.callout.bold())
                            Text(step.detail)
                                .foregroundStyle(.secondary)
                            if let appName = step.appName {
                                Text(appName)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            ForEach(step.evidence.prefix(2), id: \.self) { evidence in
                                Text(evidence)
                                    .font(.caption)
                                    .lineLimit(2)
                                    .padding(6)
                                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                    Divider()
                }
            }
        }
    }

    private func icon(for kind: WorkflowStepKind) -> String {
        switch kind {
        case .appNavigation: "macwindow"
        case .windowNavigation: "rectangle.on.rectangle"
        case .browserInteraction: "safari"
        case .clipboard: "clipboard"
        case .mouseInput: "cursorarrow.click"
        case .keyboardInput: "keyboard"
        case .screenReading: "text.viewfinder"
        case .rawInput: "text.cursor"
        case .fileWork: "folder"
        case .context: "scope"
        }
    }
}

private enum EvidenceBrowserFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case screenshots = "Screens"
    case text = "Text"
    case browser = "Browser"
    case files = "Files"
    case sensitive = "Sensitive"

    var id: String { rawValue }
}

private struct VisualEvidenceBrowserView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession
    @State private var filter: EvidenceBrowserFilter = .all

    var body: some View {
        SectionBlock(title: "Visual Evidence Browser") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Picker("Evidence", selection: $filter) {
                        ForEach(EvidenceBrowserFilter.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 560)

                    Spacer()

                    Button {
                        recorder.redactSensitiveText(session)
                    } label: {
                        Label("Redact Text", systemImage: "text.redaction")
                    }
                    .disabled(recorder.isRecording || !hasSensitiveText)

                    Button(role: .destructive) {
                        recorder.deleteScreenshots(session)
                    } label: {
                        Label("Delete Screens", systemImage: "photo.badge.minus")
                    }
                    .disabled(recorder.isRecording || !hasScreenshots)
                }

                if filteredEvents.isEmpty {
                    Label("No evidence in this filter.", systemImage: "tray")
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                        ForEach(filteredEvents.prefix(36)) { event in
                            EvidenceBrowserCard(session: session, event: event)
                        }
                    }
                }
            }
        }
    }

    private var filteredEvents: [ActivityEvent] {
        session.events.filter { event in
            switch filter {
            case .all:
                return isEvidence(event)
            case .screenshots:
                return event.metadata["screenshotPath"] != nil || event.kind == .screenshotCaptured
            case .text:
                return event.kind == .ocrExtracted
                    || event.kind == .rawKeystroke
                    || event.metadata["ocrPreview"] != nil
                    || event.metadata["rawText"] != nil
                    || event.metadata["text"] != nil
                    || event.metadata["valuePreview"] != nil
            case .browser:
                return event.kind == .browserEvent
            case .files:
                return event.metadata["selectedPaths"] != nil || event.metadata["downloadNames"] != nil
            case .sensitive:
                return isSensitive(event)
            }
        }
    }

    private var hasScreenshots: Bool {
        session.events.contains { $0.metadata["screenshotPath"] != nil }
    }

    private var hasSensitiveText: Bool {
        session.events.contains(where: isSensitive)
    }

    private func isEvidence(_ event: ActivityEvent) -> Bool {
        event.metadata["screenshotPath"] != nil
            || event.metadata["ocrPreview"] != nil
            || event.metadata["rawText"] != nil
            || event.metadata["text"] != nil
            || event.metadata["valuePreview"] != nil
            || event.metadata["selectedPaths"] != nil
            || event.metadata["downloadNames"] != nil
            || event.kind == .browserEvent
            || event.kind == .semanticAppEvent
            || event.kind == .ocrExtracted
            || event.kind == .rawKeystroke
    }

    private func isSensitive(_ event: ActivityEvent) -> Bool {
        event.metadata["rawText"] != nil
            || event.metadata["characters"] != nil
            || event.metadata["ocrPreview"] != nil
            || event.metadata["text"] != nil
            || event.metadata["valuePreview"] != nil
            || event.kind == .ocrExtracted
            || event.kind == .rawKeystroke
    }
}

private struct EvidenceBrowserCard: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession
    var event: ActivityEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.kind.label)
                        .font(.callout.bold())
                    Text(event.timestamp.formatted(date: .omitted, time: .standard))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isSensitive {
                    Image(systemName: "exclamationmark.shield")
                        .foregroundStyle(.orange)
                        .help("May contain sensitive local evidence")
                }
            }

            Text(event.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)

            if let screenshotPath = event.metadata["screenshotPath"] {
                ScreenshotThumbnail(path: screenshotPath)
            }

            if let preview {
                Text(preview)
                    .font(.caption)
                    .lineLimit(5)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            }

            if event.kind == .browserEvent {
                BrowserEventMetadataView(event: event)
            }

            if event.kind == .semanticAppEvent {
                SemanticEventMetadataView(event: event)
            }

            if let appName = event.appName {
                Text([appName, event.windowTitle].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }

            HStack {
                Button {
                    recorder.redactEvidenceItem(session: session, eventID: event.id)
                } label: {
                    Label("Redact Item", systemImage: "text.redaction")
                }
                .disabled(recorder.isRecording || !isSensitive)

                Button(role: .destructive) {
                    recorder.deleteEvidenceScreenshot(session: session, eventID: event.id)
                } label: {
                    Label("Delete Screenshot", systemImage: "photo.badge.minus")
                }
                .disabled(recorder.isRecording || event.metadata["screenshotPath"] == nil)
            }
            .font(.caption)
        }
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var preview: String? {
        let keys = ["ocrPreview", "rawText", "text", "valuePreview", "characters", "selectedPaths", "downloadNames", "url"]
        return keys.compactMap { key in
            event.metadata[key]?.isEmpty == false ? event.metadata[key] : nil
        }.first
    }

    private var isSensitive: Bool {
        event.metadata["rawText"] != nil
            || event.metadata["characters"] != nil
            || event.metadata["ocrPreview"] != nil
            || event.metadata["text"] != nil
            || event.metadata["valuePreview"] != nil
            || event.kind == .ocrExtracted
            || event.kind == .rawKeystroke
    }

    private var icon: String {
        switch event.kind {
        case .screenshotCaptured: "camera.viewfinder"
        case .ocrExtracted: "text.viewfinder"
        case .clipboardChanged: "clipboard"
        case .rawKeystroke: "text.cursor"
        case .browserEvent: "safari"
        case .semanticAppEvent: "folder"
        case .mouseClick: "cursorarrow.click"
        case .keyboardShortcut: "keyboard"
        default: "waveform.path"
        }
    }

    private var tint: Color {
        isSensitive ? .orange : .accentColor
    }
}

private struct CapturedDataReviewView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession

    private var hasScreenshots: Bool {
        session.events.contains { $0.metadata["screenshotPath"] != nil }
    }

    private var hasSensitiveText: Bool {
        session.events.contains {
            $0.metadata["rawText"] != nil
                || $0.metadata["characters"] != nil
                || $0.metadata["ocrPreview"] != nil
                || $0.metadata["text"] != nil
                || $0.metadata["valuePreview"] != nil
                || $0.kind == .ocrExtracted
        }
    }

    private var browserEventCount: Int {
        session.events.filter { $0.kind == .browserEvent }.count
    }

    private var screenshotCount: Int {
        session.events.filter { $0.metadata["screenshotPath"] != nil }.count
    }

    private var ocrCount: Int {
        session.events.filter { $0.kind == .ocrExtracted || $0.metadata["ocrPreview"] != nil }.count
    }

    private var clipboardTextCount: Int {
        session.events.filter { $0.metadata["rawText"] != nil }.count
    }

    private var keystrokeCount: Int {
        session.events.filter { $0.kind == .rawKeystroke }.count
    }

    private var semanticEventCount: Int {
        session.events.filter { $0.kind == .semanticAppEvent }.count
    }

    var body: some View {
        SectionBlock(title: "Privacy Control Center") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Everything below is local. Review, redact, reveal, or delete captured evidence before sharing an export.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    PrivacyTile(title: "Screenshots", count: screenshotCount, icon: "photo", isSensitive: hasScreenshots)
                    PrivacyTile(title: "OCR/Text", count: ocrCount, icon: "text.viewfinder", isSensitive: ocrCount > 0)
                    PrivacyTile(title: "Clipboard Text", count: clipboardTextCount, icon: "clipboard", isSensitive: clipboardTextCount > 0)
                    PrivacyTile(title: "Keystrokes", count: keystrokeCount, icon: "keyboard", isSensitive: keystrokeCount > 0)
                    PrivacyTile(title: "Browser Events", count: browserEventCount, icon: "safari", isSensitive: browserEventCount > 0)
                    PrivacyTile(title: "App Semantics", count: semanticEventCount, icon: "app.connected.to.app.below.fill", isSensitive: semanticEventCount > 0)
                }

                HStack {
                    Button {
                        recorder.redactSensitiveText(session)
                    } label: {
                        Label("Redact Text Evidence", systemImage: "text.redaction")
                    }
                    .disabled(recorder.isRecording || !hasSensitiveText)

                    Button(role: .destructive) {
                        recorder.deleteScreenshots(session)
                    } label: {
                        Label("Delete Screenshots", systemImage: "photo.badge.minus")
                    }
                    .disabled(recorder.isRecording || !hasScreenshots)

                    Button {
                        recorder.revealSessionFolder(session)
                    } label: {
                        Label("Reveal Folder", systemImage: "folder")
                    }
                    .disabled(recorder.isRecording)

                    Button {
                        recorder.createShareBundle(session: session)
                    } label: {
                        Label("Sanitized Share Bundle", systemImage: "square.and.arrow.up")
                    }
                    .disabled(recorder.isRecording)
                }
            }
        }
    }
}

private struct PrivacyTile: View {
    var title: String
    var count: Int
    var icon: String
    var isSensitive: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(isSensitive ? .orange : .green)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.bold())
                Text(count == 0 ? "None" : "\(count) captured")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct EvidenceDigestView: View {
    var digest: EvidenceDigest

    var body: some View {
        SectionBlock(title: "Screen Evidence") {
            VStack(alignment: .leading, spacing: 12) {
                if !digest.detectedContentTypes.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(digest.detectedContentTypes, id: \.self) { contentType in
                            Text(contentType)
                                .font(.caption.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.tertiary, in: Capsule())
                        }
                    }
                }

                if !digest.observations.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(digest.observations, id: \.self) { observation in
                            Label(observation, systemImage: "eye")
                        }
                    }
                }

                if !digest.ocrSnippets.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Useful OCR snippets")
                            .font(.subheadline.bold())
                        ForEach(digest.ocrSnippets, id: \.self) { snippet in
                            Text(snippet)
                                .font(.caption)
                                .lineLimit(3)
                                .padding(8)
                                .frame(maxWidth: 680, alignment: .leading)
                                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }

                if let browserPages = digest.browserPages, !browserPages.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Browser pages")
                            .font(.subheadline.bold())
                        ForEach(browserPages, id: \.self) { page in
                            Label(page, systemImage: "safari")
                                .font(.caption)
                                .lineLimit(2)
                        }
                    }
                }

                if let fileHints = digest.fileHints, !fileHints.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("File hints")
                            .font(.subheadline.bold())
                        ForEach(fileHints, id: \.self) { hint in
                            Label(hint, systemImage: "doc")
                                .font(.caption)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
    }
}

private struct MetricsGrid: View {
    var metrics: WorkflowMetrics

    var body: some View {
        SectionBlock(title: "Metrics") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                MetricTile(label: "Events", value: "\(metrics.eventCount)")
                MetricTile(label: "App Switches", value: "\(metrics.appSwitches)")
                MetricTile(label: "Clipboard", value: "\(metrics.clipboardChanges)")
                MetricTile(label: "Clicks", value: "\(metrics.mouseClicks)")
                MetricTile(label: "Shortcuts", value: "\(metrics.keyboardShortcuts)")
                MetricTile(label: "Browser DOM", value: "\(metrics.browserEvents ?? 0)")
                MetricTile(label: "Screenshots", value: "\(metrics.screenshots)")
                MetricTile(label: "OCR Text", value: "\(metrics.ocrTextEvents)")
                MetricTile(label: "Cycles", value: "\(metrics.estimatedRepeatedCycles)")
            }
        }
    }
}

private struct MetricTile: View {
    var label: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title2.bold())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct SuggestionView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession
    var suggestion: AutomationSuggestion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(suggestion.tool.rawValue)
                    .font(.headline)
                Text(suggestion.difficulty.rawValue)
                    .font(.caption.bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.tertiary, in: Capsule())
                Spacer()
                Text("\(Int(suggestion.confidence * 100))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(suggestion.title)
                .font(.subheadline.bold())
            Text(suggestion.reason)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 5) {
                ForEach(suggestion.nextSteps, id: \.self) { step in
                    Label(step, systemImage: "arrow.right")
                        .font(.callout)
                }
            }

            Button {
                recorder.addToBacklog(session: session, suggestion: suggestion)
            } label: {
                Label("Add to Backlog", systemImage: "tray.and.arrow.down")
            }
            .disabled(recorder.isRecording || suggestion.title == "No strong automation detected yet")
        }
        .padding(14)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct AutomationDraftsView: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession
    var drafts: [AutomationDraft]

    var body: some View {
        SectionBlock(title: "Automation Drafts") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(drafts) { draft in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(draft.draft)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(10)
                                .frame(maxWidth: 760, alignment: .leading)
                                .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))

                            if !draft.assumptions.isEmpty {
                                Text("Assumptions")
                                    .font(.caption.bold())
                                ForEach(draft.assumptions, id: \.self) { item in
                                    Label(item, systemImage: "questionmark.circle")
                                        .font(.caption)
                                }
                            }

                            if !draft.safeTestPlan.isEmpty {
                                Text("Safe test plan")
                                    .font(.caption.bold())
                                ForEach(draft.safeTestPlan, id: \.self) { item in
                                    Label(item, systemImage: "checkmark.shield")
                                        .font(.caption)
                                }
                            }

                            HStack {
                                Button {
                                    recorder.buildAutomationDraft(session: session, draft: draft)
                                } label: {
                                    Label("Build Files", systemImage: "hammer")
                                }

                                Button {
                                    recorder.createSandboxPreview(session: session, draft: draft)
                                } label: {
                                    Label("Create Safe Sandbox", systemImage: "shippingbox")
                                }

                                Button {
                                    recorder.makeItReal(session: session, draft: draft)
                                } label: {
                                    Label("Make It Real", systemImage: "checkmark.seal")
                                }
                            }
                            .disabled(recorder.isRecording)
                        }
                        .padding(.top, 8)
                    } label: {
                        HStack {
                            Text(draft.title)
                                .font(.callout.bold())
                            Text(draft.tool.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(draft.language)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(12)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}

private struct TimelineView: View {
    var events: [ActivityEvent]

    var body: some View {
        SectionBlock(title: "Timeline") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(events.suffix(80)) { event in
                    HStack(alignment: .top, spacing: 10) {
                        Text(event.timestamp.formatted(date: .omitted, time: .standard))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 82, alignment: .leading)
                        Image(systemName: icon(for: event.kind))
                            .foregroundStyle(color(for: event.kind))
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.kind.label)
                                .font(.callout.bold())
                            Text(event.detail)
                                .foregroundStyle(.secondary)
                            if let screenshotPath = event.metadata["screenshotPath"] {
                                ScreenshotThumbnail(path: screenshotPath)
                                    .padding(.top, 6)
                            }
                            if let ocrPreview = event.metadata["ocrPreview"], !ocrPreview.isEmpty {
                                Text(ocrPreview)
                                    .font(.caption)
                                    .lineLimit(4)
                                    .padding(8)
                                    .frame(maxWidth: 560, alignment: .leading)
                                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                            }
                            if event.kind == .rawKeystroke || event.metadata["rawText"] != nil {
                                RawContentDisclosure(event: event)
                                    .padding(.top, 6)
                            }
                            if event.kind == .browserEvent {
                                BrowserEventMetadataView(event: event)
                                    .padding(.top, 6)
                            }
                            if event.kind == .semanticAppEvent {
                                SemanticEventMetadataView(event: event)
                                    .padding(.top, 6)
                            }
                            if let appName = event.appName {
                                Text([appName, event.windowTitle].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    Divider()
                }
            }
        }
    }

    private func icon(for kind: ActivityEventKind) -> String {
        switch kind {
        case .recordingStarted: "record.circle"
        case .recordingStopped: "stop.circle"
        case .appChanged: "macwindow"
        case .windowChanged: "rectangle.on.rectangle"
        case .contextSample: "scope"
        case .screenshotCaptured: "camera.viewfinder"
        case .ocrExtracted: "text.viewfinder"
        case .clipboardChanged: "clipboard"
        case .mouseClick: "cursorarrow.click"
        case .keyboardShortcut: "keyboard"
        case .rawKeystroke: "text.cursor"
        case .browserEvent: "safari"
        case .semanticAppEvent: "app.connected.to.app.below.fill"
        }
    }

    private func color(for kind: ActivityEventKind) -> Color {
        switch kind {
        case .recordingStarted: .red
        case .recordingStopped: .secondary
        case .clipboardChanged: .blue
        case .screenshotCaptured: .teal
        case .ocrExtracted: .mint
        case .mouseClick: .purple
        case .keyboardShortcut: .orange
        case .rawKeystroke: .orange
        case .browserEvent: .cyan
        case .semanticAppEvent: .green
        default: .accentColor
        }
    }
}

private struct SemanticEventMetadataView: View {
    var event: ActivityEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let selectedPaths = event.metadata["selectedPaths"], !selectedPaths.isEmpty {
                Text(selectedPaths)
                    .font(.caption)
                    .lineLimit(5)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: 560, alignment: .leading)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            }
            if let downloadNames = event.metadata["downloadNames"], !downloadNames.isEmpty {
                Text(downloadNames)
                    .font(.caption)
                    .lineLimit(5)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: 560, alignment: .leading)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

private struct BrowserEventMetadataView: View {
    var event: ActivityEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let url = event.metadata["url"] {
                Text(url)
                    .font(.caption)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            if let selector = event.metadata["selector"], !selector.isEmpty {
                Text("Selector: \(selector)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            if let text = event.metadata["text"], !text.isEmpty {
                Text(text)
                    .font(.caption)
                    .lineLimit(3)
                    .padding(8)
                    .frame(maxWidth: 560, alignment: .leading)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                    .textSelection(.enabled)
            }
        }
    }
}

private struct RawContentDisclosure: View {
    var event: ActivityEvent

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                if let rawText = event.metadata["rawText"] {
                    Text(rawText)
                        .textSelection(.enabled)
                }
                if event.kind == .rawKeystroke {
                    Text("Characters: \(event.metadata["characters"] ?? "")")
                        .textSelection(.enabled)
                    Text("Key code: \(event.metadata["keyCode"] ?? "")")
                    Text("Modifiers: \(event.metadata["modifiers"] ?? "")")
                }
            }
            .font(.caption)
            .padding(.top, 4)
        } label: {
            Label("Raw captured content", systemImage: "exclamationmark.lock")
                .font(.caption.bold())
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: 560, alignment: .leading)
    }
}

private struct ScreenshotThumbnail: View {
    var path: String

    var body: some View {
        if let image = NSImage(contentsOfFile: path) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: 240, height: 135)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.quaternary, lineWidth: 1)
                }
        } else {
            Label("Screenshot file missing", systemImage: "photo.badge.exclamationmark")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct DetailToolbar: View {
    @EnvironmentObject private var recorder: RecorderEngine
    var session: WorkflowSession

    var body: some View {
        HStack {
            Text("Stored locally in Application Support")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()

            if recorder.isRecording, recorder.currentSession?.id == session.id {
                Button {
                    recorder.stopRecording()
                } label: {
                    Label("Stop Recording", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }

            Button {
                Task {
                    await recorder.runLocalLLM(for: session)
                }
            } label: {
                Label(recorder.isRunningLocalLLM ? "Running LLM" : "Run Local LLM", systemImage: "brain")
            }
            .disabled(recorder.isRecording || recorder.isRunningLocalLLM || !recorder.settings.useLocalLLM)

            Button {
                recorder.reanalyze(session)
            } label: {
                Label("Reanalyze", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(recorder.isRecording)

            Button {
                export(session)
            } label: {
                Label("Export Markdown", systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                recorder.deleteSelectedSession()
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .disabled(recorder.isRecording)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func export(_ session: WorkflowSession) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "\(session.name.replacingOccurrences(of: " ", with: "-")).md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try MarkdownExporter.markdown(for: session).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            recorder.errorMessage = "Could not export Markdown: \(error.localizedDescription)"
        }
    }
}

private struct SectionBlock<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.bold())
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private enum EvidenceQuality: String {
    case weak = "Weak"
    case good = "Good"
    case strong = "Strong"

    init(analysis: AnalysisResult) {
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
            self = .strong
        } else if hasLoop || hasTargetEvidence || actionableConfidence >= 0.50 {
            self = .good
        } else {
            self = .weak
        }
    }

    var explanation: String {
        switch self {
        case .strong:
            "Enough repetition and target evidence to build safely."
        case .good:
            "Useful signal, but one cleaner pass would reduce guesswork."
        case .weak:
            "Needs clearer repetition, source data, or target evidence."
        }
    }

    var color: Color {
        switch self {
        case .strong: .green
        case .good: .orange
        case .weak: .red
        }
    }
}

private struct RecipeReadiness {
    var score: Int
    var missing: [String]
}

private func recipeReadiness(_ recipe: AutomationRecipe) -> RecipeReadiness {
    var score = 0
    var missing: [String] = []

    if recipe.trigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        missing.append("trigger")
    } else {
        score += 15
    }

    if recipe.inputs.isEmpty {
        missing.append("inputs")
    } else {
        score += 15
    }

    if recipe.outputs.isEmpty {
        missing.append("outputs")
    } else {
        score += 15
    }

    if recipe.steps.isEmpty {
        missing.append("steps")
    } else {
        score += 20
    }

    if recipe.steps.contains(where: \.needsHumanApproval) || !recipe.humanApprovalPoints.isEmpty {
        score += 15
    } else {
        missing.append("approval gate")
    }

    if recipe.dryRunBehavior.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        missing.append("dry run")
    } else {
        score += 15
    }

    if recipe.status == .ready || recipe.status == .testing {
        score += 5
    }

    return RecipeReadiness(score: min(score, 100), missing: missing)
}

private func formatDuration(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded()))
    let minutes = total / 60
    let remainder = total % 60
    if minutes == 0 {
        return "\(remainder)s"
    }
    return "\(minutes)m \(remainder)s"
}
