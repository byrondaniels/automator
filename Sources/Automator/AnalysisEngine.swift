import Foundation

struct AnalysisEngine {
    private let patternLibrary = WorkflowPatternLibrary()

    func analyze(_ session: WorkflowSession) -> AnalysisResult {
        let events = analysisEvents(from: session.events)
        let appSwitches = events.filter { $0.kind == .appChanged }.count
        let clipboardChanges = events.filter { $0.kind == .clipboardChanged }.count
        let mouseClicks = events.filter { $0.kind == .mouseClick }.count
        let keyboardShortcuts = events.filter { $0.kind == .keyboardShortcut }.count
        let screenshots = events.filter {
            $0.kind == .screenshotCaptured && $0.metadata["screenshotPath"] != nil
        }.count
        let browserEvents = events.filter { $0.kind == .browserEvent }.count
        let ocrTextEvents = events.filter {
            $0.kind == .ocrExtracted && !$0.detail.isEmpty
        }.count
        let apps = Array(Set(events.compactMap(\.appName))).sorted()
        let evidence = evidenceProfile(events: events, apps: apps)
        let workflowSteps = groupWorkflowSteps(from: events)
        let cycleAnalysis = detectCycles(in: workflowSteps)
        let durationSeconds = max(1, Int(session.duration.rounded()))
        let cycleEstimate = max(estimateCycles(events: events), cycleAnalysis.repeatedCycleCount)
        let frequency = session.frequency ?? FrequencySettings()
        let timeEstimate = estimateTime(durationSeconds: durationSeconds, frequency: frequency)
        let wastedMinutes = max(1, timeEstimate.secondsPerRun / 60)

        let metrics = WorkflowMetrics(
            durationSeconds: durationSeconds,
            eventCount: events.count,
            appSwitches: appSwitches,
            clipboardChanges: clipboardChanges,
            mouseClicks: mouseClicks,
            keyboardShortcuts: keyboardShortcuts,
            screenshots: screenshots,
            ocrTextEvents: ocrTextEvents,
            uniqueApps: apps,
            browserEvents: browserEvents,
            estimatedRepeatedCycles: cycleEstimate,
            estimatedMinutesWastedPerRun: wastedMinutes
        )

        let signals = repetitiveSignals(
            events: events,
            apps: apps,
            appSwitches: appSwitches,
            clipboardChanges: clipboardChanges,
            mouseClicks: mouseClicks,
            keyboardShortcuts: keyboardShortcuts,
            screenshots: screenshots,
            browserEvents: browserEvents,
            ocrTextEvents: ocrTextEvents,
            evidence: evidence,
            cycleEstimate: cycleEstimate
        )

        let suggestions = suggestions(for: apps, metrics: metrics, signals: signals, evidence: evidence)
        let drafts = automationDrafts(for: suggestions, evidence: evidence, apps: apps)
        let validationChecks = validationChecks(for: metrics, suggestions: suggestions, evidence: evidence)
        let guidedPlan = guidedRecordingPlan(for: session, metrics: metrics, evidence: evidence, validationChecks: validationChecks)
        let summary = summary(for: apps, metrics: metrics, signals: signals, suggestions: suggestions, evidence: evidence)
        let digest = evidenceDigest(events: events, apps: apps, evidence: evidence)
        let strongEvidence = hasStrongAutomationEvidence(metrics: metrics, apps: apps, evidence: evidence)
        let sourceTarget = inferSourceTarget(events: events, apps: apps, evidence: evidence)
        let score = opportunityScore(
            metrics: metrics,
            suggestions: suggestions,
            evidence: evidence,
            sourceTarget: sourceTarget,
            validationChecks: validationChecks
        )
        var result = AnalysisResult(
            generatedAt: Date(),
            summary: summary,
            metrics: metrics,
            evidenceDigest: digest,
            workflowSteps: workflowSteps,
            cycleAnalysis: cycleAnalysis,
            timeEstimate: timeEstimate,
            automationDrafts: drafts,
            validationChecks: validationChecks,
            guidedRecordingPlan: guidedPlan,
            matchedPatterns: nil,
            opportunityScore: score,
            sourceTargetInference: sourceTarget,
            repetitiveSignals: signals,
            suggestions: suggestions,
            implementationChecklist: checklist(for: suggestions, strongEvidence: strongEvidence)
        )
        result.matchedPatterns = patternLibrary.matches(analysis: result, session: session)
        return result
    }

    private func analysisEvents(from events: [ActivityEvent]) -> [ActivityEvent] {
        events.filter { event in
            guard let appName = event.appName?.lowercased() else { return true }
            return appName != "automator"
                && appName != "automatowl"
                && appName != "usernotificationcenter"
                && appName != "system settings"
        }
    }

    private func groupWorkflowSteps(from events: [ActivityEvent]) -> [WorkflowStep] {
        let sortedEvents = events.sorted { $0.timestamp < $1.timestamp }
        guard !sortedEvents.isEmpty else { return [] }

        var groups: [[ActivityEvent]] = []
        for event in sortedEvents {
            if var lastGroup = groups.last,
               let lastEvent = lastGroup.last,
               shouldGroup(event, with: lastEvent) {
                lastGroup.append(event)
                groups[groups.count - 1] = lastGroup
            } else {
                groups.append([event])
            }
        }

        return groups.compactMap { group in
            guard let first = group.first, let last = group.last else { return nil }
            let kind = workflowStepKind(for: group)
            let appName = group.compactMap(\.appName).last
            let evidence = stepEvidence(from: group)
            return WorkflowStep(
                startedAt: first.timestamp,
                endedAt: last.timestamp,
                kind: kind,
                title: stepTitle(kind: kind, group: group),
                detail: stepDetail(kind: kind, group: group),
                appName: appName,
                eventCount: group.count,
                evidence: evidence
            )
        }
    }

    private func shouldGroup(_ event: ActivityEvent, with previous: ActivityEvent) -> Bool {
        let gap = event.timestamp.timeIntervalSince(previous.timestamp)
        guard gap <= 3.0 else { return false }

        if event.kind == previous.kind {
            return true
        }

        let inputKinds: Set<ActivityEventKind> = [.mouseClick, .keyboardShortcut, .rawKeystroke, .browserEvent]
        if inputKinds.contains(event.kind), inputKinds.contains(previous.kind), event.appName == previous.appName {
            return true
        }

        let visualKinds: Set<ActivityEventKind> = [.screenshotCaptured, .ocrExtracted]
        if visualKinds.contains(event.kind), visualKinds.contains(previous.kind), event.appName == previous.appName {
            return true
        }

        return false
    }

    private func workflowStepKind(for group: [ActivityEvent]) -> WorkflowStepKind {
        let kinds = Set(group.map(\.kind))
        if kinds.contains(.browserEvent) { return .browserInteraction }
        if kinds.contains(.semanticAppEvent) { return .fileWork }
        if kinds.contains(.rawKeystroke) { return .rawInput }
        if kinds.contains(.clipboardChanged) { return .clipboard }
        if kinds.contains(.mouseClick) { return .mouseInput }
        if kinds.contains(.keyboardShortcut) { return .keyboardInput }
        if kinds.contains(.ocrExtracted) || kinds.contains(.screenshotCaptured) { return .screenReading }
        if group.contains(where: { event in
            event.appName.map { containsFileTool([$0]) } == true
        }) {
            return .fileWork
        }
        if kinds.contains(.windowChanged) { return .windowNavigation }
        if kinds.contains(.appChanged) { return .appNavigation }
        return .context
    }

    private func stepTitle(kind: WorkflowStepKind, group: [ActivityEvent]) -> String {
        let app = group.compactMap(\.appName).last
        switch kind {
        case .appNavigation:
            return app.map { "Switched to \($0)" } ?? "Switched apps"
        case .windowNavigation:
            return group.compactMap(\.windowTitle).last.map { "Focused \($0)" } ?? "Changed windows"
        case .browserInteraction:
            let eventTypes = group.compactMap { $0.metadata["eventType"] }
            if eventTypes.contains("form_submit") { return "Submitted browser form" }
            if eventTypes.contains("field_change") { return "Changed browser fields" }
            if eventTypes.contains("page_view") || eventTypes.contains("navigation") { return "Navigated browser page" }
            let count = group.filter { $0.kind == .browserEvent }.count
            return count > 1 ? "Used browser \(count) times" : "Used browser"
        case .clipboard:
            return "Changed clipboard"
        case .mouseInput:
            let count = group.filter { $0.kind == .mouseClick }.count
            return count > 1 ? "Clicked \(count) times" : "Clicked"
        case .keyboardInput:
            let count = group.filter { $0.kind == .keyboardShortcut }.count
            return count > 1 ? "Used \(count) shortcuts" : "Used keyboard shortcut"
        case .screenReading:
            return "Captured screen context"
        case .rawInput:
            let count = group.filter { $0.kind == .rawKeystroke }.count
            return count > 1 ? "Typed \(count) keystrokes" : "Typed keystroke"
        case .fileWork:
            return "Worked with files"
        case .context:
            return "Recorded context"
        }
    }

    private func stepDetail(kind: WorkflowStepKind, group: [ActivityEvent]) -> String {
        switch kind {
        case .browserInteraction:
            let pages = Array(NSOrderedSet(array: group.compactMap { $0.metadata["title"] ?? $0.metadata["url"] })) as? [String] ?? []
            let eventTypes = Array(NSOrderedSet(array: group.compactMap { $0.metadata["eventType"] })) as? [String] ?? []
            return "Browser events: \(eventTypes.prefix(4).joined(separator: ", ")). \(pages.first.map { "Page: \($0)" } ?? "")"
        case .clipboard:
            if group.contains(where: { $0.metadata["rawText"] != nil }) {
                return "Raw clipboard text was captured because deep logging was enabled."
            }
            return "Clipboard metadata was captured without storing text."
        case .screenReading:
            let screenshotCount = group.filter { $0.kind == .screenshotCaptured && $0.metadata["screenshotPath"] != nil }.count
            let ocrCount = group.filter { $0.kind == .ocrExtracted }.count
            return "\(screenshotCount) screenshot sample(s), \(ocrCount) OCR text sample(s)."
        case .rawInput:
            return "Raw typed characters were captured because deep logging was enabled."
        case .fileWork:
            return group.map(\.detail).prefix(2).joined(separator: " ")
        default:
            return group.map(\.detail).prefix(2).joined(separator: " ")
        }
    }

    private func stepEvidence(from group: [ActivityEvent]) -> [String] {
        let values = group.flatMap { event in
            [
                event.windowTitle,
                event.metadata["ocrPreview"],
                event.metadata["rawText"],
                event.metadata["url"],
                event.metadata["title"],
                event.metadata["text"],
                event.metadata["valuePreview"],
                event.metadata["selectedPaths"],
                event.metadata["downloadNames"],
                event.kind == .rawKeystroke ? event.metadata["characters"] : nil
            ].compactMap { $0 }
        }
        let unique = Array(NSOrderedSet(array: values.map(cleanSnippet))) as? [String] ?? []
        return Array(unique.prefix(4))
    }

    private func detectCycles(in steps: [WorkflowStep]) -> CycleAnalysis {
        let tokens = steps.map(stepToken)
        guard tokens.count >= 4 else {
            return CycleAnalysis(
                repeatedCycleCount: 0,
                averageCycleSeconds: 0,
                confidence: 0.10,
                repeatedPattern: [],
                explanation: "Not enough grouped steps to detect a repeated cycle."
            )
        }

        var bestPattern: [String] = []
        var bestCount = 0

        for length in 2...min(6, tokens.count / 2) {
            for start in 0...(tokens.count - length) {
                let pattern = Array(tokens[start..<(start + length)])
                var count = 0
                var index = 0
                while index + length <= tokens.count {
                    if Array(tokens[index..<(index + length)]) == pattern {
                        count += 1
                        index += length
                    } else {
                        index += 1
                    }
                }
                if count > bestCount {
                    bestCount = count
                    bestPattern = pattern
                }
            }
        }

        guard bestCount >= 2 else {
            return CycleAnalysis(
                repeatedCycleCount: 0,
                averageCycleSeconds: 0,
                confidence: 0.20,
                repeatedPattern: [],
                explanation: "Grouped steps did not repeat in a clear sequence."
            )
        }

        let averageSeconds = estimateAverageCycleSeconds(steps: steps, patternLength: bestPattern.count, count: bestCount)
        return CycleAnalysis(
            repeatedCycleCount: bestCount,
            averageCycleSeconds: averageSeconds,
            confidence: min(0.9, 0.35 + Double(bestCount) * 0.18),
            repeatedPattern: bestPattern,
            explanation: "Detected a repeated sequence of \(bestPattern.count) step type(s) occurring \(bestCount) times."
        )
    }

    private func stepToken(_ step: WorkflowStep) -> String {
        let app = step.appName?.lowercased() ?? "unknown"
        let title = step.title
            .lowercased()
            .replacingOccurrences(of: #"\d+"#, with: "#", options: .regularExpression)
            .replacingOccurrences(of: #"x:\d+, y:\d+"#, with: "x:#, y:#", options: .regularExpression)
        if step.kind == .browserInteraction || step.kind == .fileWork {
            return "\(step.kind.rawValue):\(title)"
        }
        return "\(step.kind.rawValue):\(app)"
    }

    private func estimateAverageCycleSeconds(steps: [WorkflowStep], patternLength: Int, count: Int) -> Int {
        guard patternLength > 0, count > 0 else { return 0 }
        let cycleSpans = stride(from: 0, to: min(steps.count - patternLength + 1, patternLength * count), by: patternLength).compactMap { index -> TimeInterval? in
            guard index + patternLength - 1 < steps.count else { return nil }
            return steps[index + patternLength - 1].endedAt.timeIntervalSince(steps[index].startedAt)
        }
        guard !cycleSpans.isEmpty else { return 0 }
        return max(1, Int((cycleSpans.reduce(0, +) / Double(cycleSpans.count)).rounded()))
    }

    private func estimateTime(durationSeconds: Int, frequency: FrequencySettings) -> TimeEstimate {
        let secondsPerRun = max(1, durationSeconds)
        let weeklySeconds = secondsPerRun * max(0, frequency.runsPerWeek)
        let minutesPerWeek = Int((Double(weeklySeconds) / 60.0).rounded())
        let hoursPerMonth = Double(weeklySeconds) * 4.33 / 3600.0
        return TimeEstimate(
            secondsPerRun: secondsPerRun,
            runsPerWeek: frequency.runsPerWeek,
            minutesPerWeek: minutesPerWeek,
            hoursPerMonth: (hoursPerMonth * 10).rounded() / 10,
            explanation: "Based on this recording duration and \(frequency.runsPerWeek) run(s) per week."
        )
    }

    private func estimateCycles(events: [ActivityEvent]) -> Int {
        let appChanged = events.filter { $0.kind == .appChanged }.map { $0.appName ?? "" }
        let clipboardCount = events.filter { $0.kind == .clipboardChanged }.count
        let clickBuckets = Dictionary(grouping: events.filter { $0.kind == .mouseClick }) { event in
            event.metadata["bucket"] ?? event.detail
        }
        let repeatedClickCount = clickBuckets.values.map(\.count).max() ?? 0

        var appPairRepeats = 0
        if appChanged.count >= 4 {
            let pairs = stride(from: 0, to: appChanged.count - 1, by: 2).map {
                "\(appChanged[$0])->\(appChanged[$0 + 1])"
            }
            appPairRepeats = Dictionary(grouping: pairs, by: { $0 }).values.map(\.count).max() ?? 0
        }

        return max(appPairRepeats, clipboardCount / 2, repeatedClickCount / 3)
    }

    private func repetitiveSignals(
        events: [ActivityEvent],
        apps: [String],
        appSwitches: Int,
        clipboardChanges: Int,
        mouseClicks: Int,
        keyboardShortcuts: Int,
        screenshots: Int,
        browserEvents: Int,
        ocrTextEvents: Int,
        evidence: EvidenceProfile,
        cycleEstimate: Int
    ) -> [String] {
        var signals: [String] = []

        if appSwitches >= 4 {
            signals.append("Frequent app switching suggests a cross-app transfer or lookup workflow.")
        }

        if clipboardChanges >= 3 {
            signals.append("Multiple clipboard changes suggest repeated copy/paste or data transfer.")
        }

        if mouseClicks >= 12 {
            signals.append("Many mouse clicks were captured, which often points to form filling or UI macro potential.")
        }

        if keyboardShortcuts >= 5 && cycleEstimate >= 2 {
            signals.append("Repeated keyboard shortcuts may be good candidates for Keyboard Maestro or AppleScript.")
        }

        if screenshots > 0 {
            signals.append("\(screenshots) local screenshot sample(s) were captured for visual workflow context.")
        }

        if browserEvents > 0 {
            signals.append("\(browserEvents) browser DOM event(s) were captured locally, giving stronger page and form evidence than screenshots alone.")
        }

        if ocrTextEvents > 0 {
            signals.append("Local OCR extracted visible screen text from \(ocrTextEvents) sample(s), which can help identify forms, tables, and repeated labels.")
        }

        if evidence.hasStructuredData {
            signals.append("OCR saw structured data such as JSON, CSV, tables, links, or file-like records.")
        }

        if evidence.hasPDFLinks {
            signals.append("OCR saw PDF filenames or links, which can indicate a file/link processing workflow.")
        }

        if evidence.hasFilePaths {
            signals.append("File paths or document names appeared in the evidence, which points toward file automation or Finder scripting.")
        }

        if cycleEstimate >= 2 {
            signals.append("The session appears to contain roughly \(cycleEstimate) repeated cycles.")
        }

        if (containsBrowser(apps) || evidence.hasBrowserDOM) && apps.count <= 1 {
            signals.append("The workflow stayed inside a browser, which is usually a strong Playwright candidate.")
        }

        if containsBrowser(apps) && containsSpreadsheet(apps) {
            signals.append("The workflow moved between a spreadsheet and browser, a common automation pattern.")
        }

        if containsFileTool(apps) {
            signals.append("Finder or file-related activity suggests a possible file automation script.")
        }

        if signals.isEmpty && !events.isEmpty {
            signals.append("A short workflow was captured. Record a longer run with at least two repetitions for stronger pattern detection.")
        }

        return signals
    }

    private func suggestions(
        for apps: [String],
        metrics: WorkflowMetrics,
        signals: [String],
        evidence: EvidenceProfile
    ) -> [AutomationSuggestion] {
        var suggestions: [AutomationSuggestion] = []
        let strongEvidence = hasStrongAutomationEvidence(metrics: metrics, apps: apps, evidence: evidence)

        if !strongEvidence {
            suggestions.append(AutomationSuggestion(
                tool: .shortcuts,
                title: "No strong automation detected yet",
                reason: "This recording captured useful context, but it did not show enough repetition, copy/paste volume, or a clear start-to-finish loop to recommend building an automation yet.",
                difficulty: .low,
                confidence: 0.30,
                nextSteps: [
                    "Record a clean workflow with at least two full repetitions.",
                    "Start before the first manual step and stop after the final result is visible.",
                    "Avoid permission setup, app testing, or unrelated navigation during the sample."
                ]
            ))
        }

        if containsBrowser(apps) || evidence.hasBrowserDOM {
            let browserOnly = metrics.uniqueApps.count <= 1 || evidence.hasBrowserDOM
            let browserWithStructuredSource = containsSpreadsheet(apps)
            let browserConfidence = strongEvidence && (browserOnly || browserWithStructuredSource) ? 0.82 : 0.48
            suggestions.append(AutomationSuggestion(
                tool: .playwright,
                title: evidence.hasBrowserDOM ? "Draft a Playwright flow from page evidence" : "Automate repeated browser steps",
                reason: evidence.hasBrowserDOM
                    ? "The browser bridge captured page, target, and form metadata, which is enough to start a selector-based Playwright draft."
                    : browserOnly || browserWithStructuredSource
                    ? "Browser activity was observed, and repeated clicks or copy/paste steps can often be converted into a Playwright script."
                    : "A browser appeared in the workflow, but the session also moved through several other apps, so browser automation is only a partial fit.",
                difficulty: browserOnly ? .medium : .high,
                confidence: browserConfidence,
                nextSteps: [
                    "Record one clean example from start to finish.",
                    "Identify the page URLs, form fields, and submit buttons involved.",
                    "Create a Playwright script that reads input data and performs the browser actions.",
                    "Run it against a test account or disposable data first."
                ]
            ))
        }

        if containsSpreadsheet(apps) || metrics.clipboardChanges >= 3 || evidence.hasStructuredData || evidence.hasPDFLinks || evidence.hasFilePaths {
            let confidence: Double
            if strongEvidence && containsSpreadsheet(apps) {
                confidence = 0.78
            } else if strongEvidence && (evidence.hasStructuredData || evidence.hasPDFLinks) {
                confidence = 0.70
            } else if evidence.hasStructuredData || evidence.hasPDFLinks {
                confidence = 0.46
            } else {
                confidence = 0.62
            }

            suggestions.append(AutomationSuggestion(
                tool: .python,
                title: (evidence.hasPDFLinks || evidence.hasFilePaths) ? "Process files or links with a script" : "Move or transform data with a script",
                reason: evidence.hasStructuredData || evidence.hasPDFLinks || evidence.hasFilePaths
                    ? "OCR saw structured records, filenames, or links. If this is part of a repeated cleanup/download/validation task, Python is likely a better fit than UI automation."
                    : "Clipboard-heavy or spreadsheet workflows are often faster and safer as Python scripts that read structured data directly.",
                difficulty: .medium,
                confidence: confidence,
                nextSteps: [
                    "Locate the source file or export the data in a structured format.",
                    "Define the exact repeated operation: validate, rename, download, transform, or upload.",
                    "Prototype a Python script with a dry-run mode.",
                    "Only automate once a repeated manual loop is confirmed."
                ]
            ))
        }

        if strongEvidence && (metrics.uniqueApps.count >= 2 || metrics.keyboardShortcuts >= 5) {
            suggestions.append(AutomationSuggestion(
                tool: .keyboardMaestro,
                title: "Create a local UI macro",
                reason: "Cross-app work with repeated shortcuts and clicks is a good fit for a local macro when APIs are unavailable.",
                difficulty: .low,
                confidence: metrics.uniqueApps.count >= 3 ? 0.82 : 0.72,
                nextSteps: [
                    "Define the trigger, such as a hotkey or palette command.",
                    "Replace repeated copy/paste and app switching with macro actions.",
                    "Add pauses or image checks only where the UI is slow.",
                    "Keep a manual confirmation step before destructive actions."
                ]
            ))
        }

        if strongEvidence && containsScriptableMacApp(apps) {
            suggestions.append(AutomationSuggestion(
                tool: .appleScript,
                title: "Script native Mac app actions",
                reason: "Some observed Mac apps expose scriptable actions that can avoid fragile click automation.",
                difficulty: .medium,
                confidence: 0.58,
                nextSteps: [
                    "Check whether the target app has an AppleScript dictionary.",
                    "Prefer direct app commands over coordinate-based clicking.",
                    "Use Shortcuts or Keyboard Maestro as a wrapper if a hotkey trigger is useful."
                ]
            ))
        }

        if strongEvidence && containsSaaSLikeWorkflow(apps: apps, signals: signals) {
            suggestions.append(AutomationSuggestion(
                tool: .zapier,
                title: "Connect cloud apps with trigger/action automation",
                reason: "If the repeated work moves records between SaaS tools, Zapier or Make may remove the manual browser work entirely.",
                difficulty: .low,
                confidence: 0.52,
                nextSteps: [
                    "List the source app, trigger event, target app, and fields being copied.",
                    "Check whether both apps have Zapier or Make integrations.",
                    "Build a trigger/action prototype using test records.",
                    "Add filters to prevent duplicate or accidental runs."
                ]
            ))
        }

        suggestions.sort {
            if !strongEvidence {
                if $0.title == "No strong automation detected yet" { return true }
                if $1.title == "No strong automation detected yet" { return false }
            }
            if $0.confidence == $1.confidence {
                return difficultyRank($0.difficulty) < difficultyRank($1.difficulty)
            }
            return $0.confidence > $1.confidence
        }

        if suggestions.isEmpty {
            suggestions.append(AutomationSuggestion(
                tool: .shortcuts,
                title: "Capture a longer sample before automating",
                reason: "The session was captured, but there is not enough repetition yet to make a strong recommendation.",
                difficulty: .low,
                confidence: 0.35,
                nextSteps: [
                    "Record a longer example with at least two full repetitions.",
                    "Include the setup step and the final result.",
                    "Avoid unrelated app switching during the sample."
                ]
            ))
        }

        return suggestions
    }

    private func automationDrafts(
        for suggestions: [AutomationSuggestion],
        evidence: EvidenceProfile,
        apps: [String]
    ) -> [AutomationDraft] {
        let actionable = suggestions
            .filter { $0.title != "No strong automation detected yet" }
            .prefix(3)

        return actionable.map { suggestion in
            switch suggestion.tool {
            case .playwright:
                return AutomationDraft(
                    tool: .playwright,
                    title: "Playwright starter flow",
                    language: "TypeScript",
                    draft: playwrightDraft(evidence: evidence),
                    assumptions: [
                        "Use the captured page titles and URLs to replace placeholders.",
                        "Prefer stable selectors such as labels, roles, names, and data-testid attributes.",
                        "Run against a test account or duplicate records first."
                    ],
                    safeTestPlan: [
                        "Run in headed mode and pause before submit/save.",
                        "Assert that the expected page title or success text is visible.",
                        "Add a dry-run input row before processing real data."
                    ]
                )
            case .python:
                return AutomationDraft(
                    tool: .python,
                    title: "Python dry-run processor",
                    language: "Python",
                    draft: pythonDraft(evidence: evidence),
                    assumptions: [
                        "The repeated work can be represented as files, rows, URLs, or text records.",
                        "Manual UI steps are a symptom; the real source data should be read directly when possible."
                    ],
                    safeTestPlan: [
                        "Start with dry_run=True and print intended changes.",
                        "Write outputs to a new folder before overwriting anything.",
                        "Keep a CSV log of every record touched."
                    ]
                )
            case .appleScript:
                return AutomationDraft(
                    tool: .appleScript,
                    title: "AppleScript native-app shell",
                    language: "AppleScript",
                    draft: appleScriptDraft(apps: apps),
                    assumptions: [
                        "At least one observed app exposes an AppleScript dictionary.",
                        "Direct app commands are preferred over coordinate clicks."
                    ],
                    safeTestPlan: [
                        "Run on a duplicate document or test folder.",
                        "Add dialogs before destructive actions.",
                        "Use Script Editor's event log to confirm commands."
                    ]
                )
            case .keyboardMaestro:
                return AutomationDraft(
                    tool: .keyboardMaestro,
                    title: "Keyboard Maestro macro outline",
                    language: "Macro outline",
                    draft: keyboardMaestroDraft(),
                    assumptions: [
                        "A local macro is useful when no direct API exists.",
                        "The workflow needs human-visible control rather than unattended background processing."
                    ],
                    safeTestPlan: [
                        "Bind the macro to a temporary hotkey.",
                        "Use pauses and visual checks where screens load slowly.",
                        "Stop before the final save/delete until verified."
                    ]
                )
            case .zapier:
                return AutomationDraft(
                    tool: .zapier,
                    title: "Zapier or Make scenario outline",
                    language: "No-code recipe",
                    draft: zapierDraft(),
                    assumptions: [
                        "The browser work maps to records moving between SaaS apps.",
                        "Both source and target apps expose usable triggers/actions."
                    ],
                    safeTestPlan: [
                        "Use test records and filters.",
                        "Add duplicate detection.",
                        "Turn on notifications for first live runs."
                    ]
                )
            case .shortcuts:
                return AutomationDraft(
                    tool: .shortcuts,
                    title: "Shortcuts capture checklist",
                    language: "Shortcut outline",
                    draft: shortcutsDraft(),
                    assumptions: [
                        "The next useful step is a cleaner recording or a small local helper."
                    ],
                    safeTestPlan: [
                        "Keep the shortcut manual-triggered first.",
                        "Show a result preview before changing data."
                    ]
                )
            }
        }
    }

    private func validationChecks(
        for metrics: WorkflowMetrics,
        suggestions: [AutomationSuggestion],
        evidence: EvidenceProfile
    ) -> [ValidationCheck] {
        [
            ValidationCheck(
                title: "Clean repeated loop",
                reason: metrics.estimatedRepeatedCycles >= 2
                    ? "The recording contains enough repeated structure to compare an automation against."
                    : "Record at least two full repetitions so Automatowl can validate the loop shape.",
                status: metrics.estimatedRepeatedCycles >= 2 ? .ready : .needsEvidence
            ),
            ValidationCheck(
                title: "Automation target evidence",
                reason: evidence.hasBrowserDOM || evidence.hasStructuredData || evidence.hasFilePaths
                    ? "The recording contains page, data, or file evidence that a draft can be based on."
                    : "The recording mostly contains generic UI events; capture DOM, OCR, clipboard, or file evidence next.",
                status: evidence.hasBrowserDOM || evidence.hasStructuredData || evidence.hasFilePaths ? .ready : .needsEvidence
            ),
            ValidationCheck(
                title: "Safe first run",
                reason: suggestions.first?.title == "No strong automation detected yet"
                    ? "No automation should be run until the workflow evidence is stronger."
                    : "Use duplicate data, dry-run mode, or a manual confirmation before real writes.",
                status: suggestions.first?.title == "No strong automation detected yet" ? .blocked : .ready
            )
        ]
    }

    private func guidedRecordingPlan(
        for session: WorkflowSession,
        metrics: WorkflowMetrics,
        evidence: EvidenceProfile,
        validationChecks: [ValidationCheck]
    ) -> GuidedRecordingPlan {
        var missing = validationChecks
            .filter { $0.status != .ready }
            .map(\.title)

        if !evidence.hasBrowserDOM && containsBrowser(metrics.uniqueApps) {
            missing.append("Browser DOM events from the extension bridge")
        }
        if metrics.estimatedRepeatedCycles < 2 {
            missing.append("Two full repetitions of the same loop")
        }
        if !evidence.hasFilePaths && containsFileTool(metrics.uniqueApps) {
            missing.append("Finder selections or file paths")
        }

        let cleanMissing = Array(NSOrderedSet(array: missing)) as? [String] ?? missing
        let label = session.annotations?.userLabel.isEmpty == false
            ? session.annotations?.userLabel ?? "workflow"
            : "this workflow"

        return GuidedRecordingPlan(
            title: "Clean pass for \(label)",
            instructions: [
                "Start before the first real manual step.",
                "Perform the same loop at least two times without permission setup or app testing.",
                "Pause briefly after the final result so OCR and semantic samplers can see the output.",
                "Stop immediately after the repeated work is done."
            ],
            targetEventCount: max(20, metrics.eventCount * 2),
            targetCycleCount: max(2, metrics.estimatedRepeatedCycles),
            focusApps: metrics.uniqueApps,
            missingEvidence: Array(cleanMissing.prefix(5))
        )
    }

    private func playwrightDraft(evidence: EvidenceProfile) -> String {
        let url = evidence.browserPages.first { $0.lowercased().hasPrefix("http") } ?? "https://example.test"
        return """
        import { test, expect } from "@playwright/test";

        test("recorded workflow draft", async ({ page }) => {
          await page.goto("\(url)");

          // Replace these placeholders with captured labels, roles, or data-testid selectors.
          await page.getByRole("textbox").first().fill("TEST VALUE");
          await page.getByRole("button", { name: /save|submit|continue/i }).click();

          await expect(page).toHaveTitle(/.+/);
        });
        """
    }

    private func pythonDraft(evidence: EvidenceProfile) -> String {
        let hint = evidence.fileHints.first.map { "# Captured file hint for review only: \($0)" } ?? "# No captured file hint."
        return """
        from pathlib import Path

        dry_run = True
        source = Path("input.csv")
        \(hint)

        def process_record(record: str) -> str:
            # TODO: replace with the repeated transform observed in the recording.
            return record.strip()

        for line in source.read_text().splitlines():
            output = process_record(line)
            if dry_run:
                print({"input": line, "output": output})
        """
    }

    private func appleScriptDraft(apps: [String]) -> String {
        let app = apps.first ?? "Finder"
        return """
        tell application "\(app)"
            activate
            -- TODO: replace with commands from the app's AppleScript dictionary.
        end tell
        """
    }

    private func keyboardMaestroDraft() -> String {
        """
        Trigger: Hot Key or palette item
        1. Activate the first app in the workflow.
        2. Copy or read the source value.
        3. Switch to the target app or window.
        4. Paste/type the transformed value.
        5. Pause for UI load, verify visible state, then continue.
        6. Stop before destructive action until tested.
        """
    }

    private func zapierDraft() -> String {
        """
        Trigger: New or updated source record
        Filter: Only records matching the manual workflow criteria
        Action 1: Transform or map fields
        Action 2: Create/update the target record
        Guardrail: Search for an existing target record before creating a new one
        """
    }

    private func shortcutsDraft() -> String {
        """
        1. Receive selected files/text or ask for input.
        2. Extract the needed fields.
        3. Preview the planned result.
        4. Run the local action only after confirmation.
        """
    }

    private func inferSourceTarget(
        events: [ActivityEvent],
        apps: [String],
        evidence: EvidenceProfile
    ) -> SourceTargetInference {
        let browserTargets = events
            .filter { $0.kind == .browserEvent }
            .compactMap { event in event.metadata["title"] ?? event.metadata["url"] }
            .map(cleanSnippet)
        let semanticFiles = evidence.fileHints
        let clipboardCount = events.filter { $0.kind == .clipboardChanged }.count

        let source: String
        if containsSpreadsheet(apps) {
            source = "Spreadsheet rows or copied table values"
        } else if !semanticFiles.isEmpty {
            source = "Local files: \(semanticFiles.prefix(2).joined(separator: ", "))"
        } else if clipboardCount > 0 {
            source = "Clipboard values copied during the workflow"
        } else if evidence.hasStructuredData {
            source = "Structured text visible on screen"
        } else {
            source = apps.first.map { "Foreground app: \($0)" } ?? "Unknown source"
        }

        let target: String
        if let browser = browserTargets.first {
            target = "Browser page: \(browser)"
        } else if containsFileTool(apps), semanticFiles.count > 1 {
            target = "Renamed, moved, or reviewed local files"
        } else if apps.count >= 2 {
            target = "Target app: \(apps.suffix(1).first ?? apps[0])"
        } else {
            target = "Final state in the same app"
        }

        let transferType: String
        if containsSpreadsheet(apps) && (containsBrowser(apps) || evidence.hasBrowserDOM) {
            transferType = "Spreadsheet to browser form"
        } else if evidence.hasFilePaths {
            transferType = "File processing"
        } else if clipboardCount >= 2 {
            transferType = "Copy/paste transfer"
        } else if evidence.hasBrowserDOM {
            transferType = "Browser interaction"
        } else {
            transferType = "Manual UI workflow"
        }

        var evidenceLines: [String] = []
        if !apps.isEmpty { evidenceLines.append("Apps: \(apps.joined(separator: ", "))") }
        if clipboardCount > 0 { evidenceLines.append("\(clipboardCount) clipboard event(s)") }
        if !browserTargets.isEmpty { evidenceLines.append("Browser evidence: \(browserTargets.prefix(2).joined(separator: ", "))") }
        if !semanticFiles.isEmpty { evidenceLines.append("File hints: \(semanticFiles.prefix(2).joined(separator: ", "))") }
        if evidence.hasStructuredData { evidenceLines.append("Structured text or records detected") }

        let confidence = min(0.92, 0.25
            + (apps.count >= 2 ? 0.18 : 0)
            + (clipboardCount >= 2 ? 0.18 : 0)
            + (evidence.hasBrowserDOM ? 0.20 : 0)
            + (evidence.hasFilePaths || evidence.hasStructuredData ? 0.14 : 0))

        return SourceTargetInference(
            source: source,
            target: target,
            transferType: transferType,
            confidence: confidence,
            evidence: Array(evidenceLines.prefix(5))
        )
    }

    private func opportunityScore(
        metrics: WorkflowMetrics,
        suggestions: [AutomationSuggestion],
        evidence: EvidenceProfile,
        sourceTarget: SourceTargetInference,
        validationChecks: [ValidationCheck]
    ) -> OpportunityScore {
        let topConfidence = suggestions
            .filter { $0.title != "No strong automation detected yet" }
            .map(\.confidence)
            .max() ?? 0

        var score = 0
        var reasons: [String] = []
        var risks: [String] = []

        if metrics.estimatedRepeatedCycles >= 2 {
            score += 24
            reasons.append("Repeated loop detected")
        } else {
            risks.append("Needs at least two clean repetitions")
        }

        if metrics.estimatedMinutesWastedPerRun >= 2 || metrics.durationSeconds >= 90 {
            score += 16
            reasons.append("Meaningful time waste per run")
        }

        if metrics.clipboardChanges >= 3 {
            score += 14
            reasons.append("Copy/paste volume is high")
        }

        if evidence.hasBrowserDOM || evidence.hasStructuredData || evidence.hasFilePaths {
            score += 18
            reasons.append("Strong source/target evidence")
        } else {
            risks.append("Source and target are still fuzzy")
        }

        if topConfidence >= 0.70 {
            score += 18
            reasons.append("Clear automation tool fit")
        } else if topConfidence >= 0.50 {
            score += 10
            reasons.append("Possible automation tool fit")
        }

        if sourceTarget.confidence >= 0.70 {
            score += 10
            reasons.append("Source and target are inferable")
        }

        if validationChecks.contains(where: { $0.status == .blocked }) {
            score = max(0, score - 18)
            risks.append("Safety checks are currently blocked")
        }

        score = min(100, score)
        let label: String
        if score >= 75 {
            label = "Great automation candidate"
        } else if score >= 50 {
            label = "Promising candidate"
        } else if score >= 30 {
            label = "Needs cleaner evidence"
        } else {
            label = "Discovery only"
        }

        if reasons.isEmpty {
            reasons.append("Recording captured baseline workflow context")
        }

        return OpportunityScore(
            score: score,
            label: label,
            reasons: Array(reasons.prefix(5)),
            risks: Array(risks.prefix(4))
        )
    }

    private func difficultyRank(_ difficulty: Difficulty) -> Int {
        switch difficulty {
        case .low: 0
        case .medium: 1
        case .high: 2
        }
    }

    private func summary(
        for apps: [String],
        metrics: WorkflowMetrics,
        signals: [String],
        suggestions: [AutomationSuggestion],
        evidence: EvidenceProfile
    ) -> String {
        let appText = apps.isEmpty ? "No foreground apps were identified" : "Observed apps: \(apps.joined(separator: ", "))"
        let topSuggestion = suggestions.first
        let visualText = metrics.screenshots > 0
            ? " It also captured \(metrics.screenshots) screenshot sample(s) and \(metrics.ocrTextEvents) OCR text sample(s) locally."
            : ""
        let evidenceText = evidence.hasStructuredData
            ? " OCR saw structured on-screen content."
            : ""

        if topSuggestion?.title == "No strong automation detected yet" {
            return "\(appText). The recording captured \(metrics.eventCount) events over \(metrics.durationSeconds) seconds.\(visualText)\(evidenceText) It did not show enough repetition to recommend building an automation yet."
        }

        let topTool = topSuggestion?.tool.rawValue ?? "automation"
        return "\(appText). The recording captured \(metrics.eventCount) events over \(metrics.durationSeconds) seconds.\(visualText)\(evidenceText) It found \(signals.count) repetitive signal(s), with an estimated \(metrics.estimatedMinutesWastedPerRun) minute(s) spent per run. The strongest next automation candidate is \(topTool)."
    }

    private func checklist(for suggestions: [AutomationSuggestion], strongEvidence: Bool) -> [String] {
        var items = [
            "Record one clean workflow with two or more repetitions.",
            "Mark sensitive fields and decide what should never be stored.",
            "Confirm the true source of data and the desired final output."
        ]

        if strongEvidence, let top = suggestions.first {
            items.append("Prototype the first automation using \(top.tool.rawValue).")
            items.append("Test the automation on disposable or duplicate data.")
            items.append("Add a manual review step before any destructive action.")
        } else {
            items.append("Look for a repeated manual loop before choosing an automation tool.")
            items.append("Record again after permissions are all green if screenshots or OCR were skipped.")
        }

        return items
    }

    private func containsBrowser(_ apps: [String]) -> Bool {
        apps.contains { app in
            let value = app.lowercased()
            return value.contains("safari")
                || value.contains("chrome")
                || value.contains("firefox")
                || value.contains("edge")
                || value.contains("arc")
                || value.contains("brave")
        }
    }

    private func containsSpreadsheet(_ apps: [String]) -> Bool {
        apps.contains { app in
            let value = app.lowercased()
            return value.contains("excel")
                || value.contains("numbers")
                || value.contains("sheets")
                || value.contains("spreadsheet")
        }
    }

    private func containsFileTool(_ apps: [String]) -> Bool {
        apps.contains { app in
            let value = app.lowercased()
            return value.contains("finder")
                || value.contains("preview")
                || value.contains("acrobat")
                || value.contains("pdf")
        }
    }

    private func containsScriptableMacApp(_ apps: [String]) -> Bool {
        apps.contains { app in
            let value = app.lowercased()
            return value.contains("finder")
                || value.contains("mail")
                || value.contains("calendar")
                || value.contains("messages")
                || value.contains("numbers")
                || value.contains("excel")
        }
    }

    private func containsSaaSLikeWorkflow(apps: [String], signals: [String]) -> Bool {
        containsBrowser(apps) && (signals.contains { $0.lowercased().contains("copy/paste") } || apps.count >= 2)
    }

    private func hasStrongAutomationEvidence(metrics: WorkflowMetrics, apps: [String], evidence: EvidenceProfile) -> Bool {
        metrics.estimatedRepeatedCycles >= 2
            || metrics.clipboardChanges >= 3
            || metrics.mouseClicks >= 12
            || (metrics.appSwitches >= 6 && metrics.clipboardChanges >= 2)
            || (containsBrowser(apps) && containsSpreadsheet(apps))
            || (evidence.hasStructuredData && metrics.clipboardChanges >= 2)
            || (evidence.hasBrowserDOM && (metrics.browserEvents ?? 0) >= 4)
            || (evidence.hasFilePaths && metrics.clipboardChanges >= 1)
    }

    private func evidenceProfile(events: [ActivityEvent], apps: [String]) -> EvidenceProfile {
        let text = events
            .filter { $0.kind == .ocrExtracted || $0.kind == .screenshotCaptured || $0.kind == .windowChanged || $0.kind == .browserEvent || $0.kind == .semanticAppEvent }
            .flatMap { event in
                [
                    event.detail,
                    event.windowTitle,
                    event.metadata["ocrPreview"],
                    event.metadata["url"],
                    event.metadata["title"],
                    event.metadata["selector"],
                    event.metadata["text"],
                    event.metadata["valuePreview"],
                    event.metadata["selectedPaths"],
                    event.metadata["downloadNames"]
                ].compactMap { $0 }
            }
            .joined(separator: "\n")
            .lowercased()

        let browserPages = Array(NSOrderedSet(array: events
            .filter { $0.kind == .browserEvent }
            .compactMap { event in
                event.metadata["title"] ?? event.metadata["url"]
            }
            .map(cleanSnippet))) as? [String] ?? []

        let fileHints = fileHints(from: events)

        let hasURL = text.contains("http://") || text.contains("https://") || text.contains("www.")
        let hasPDF = text.contains(".pdf")
        let hasDataFile = text.contains(".json")
            || text.contains(".csv")
            || text.contains(".xlsx")
            || text.contains(".tsv")
        let hasJSONLikeText = text.contains("\"filename\"")
            || text.contains("\"link\"")
            || text.contains("{")
            || text.contains("}")
        let hasFormLanguage = text.contains("submit")
            || text.contains("save")
            || text.contains("upload")
            || text.contains("download")
            || text.contains("form")

        return EvidenceProfile(
            hasStructuredData: hasDataFile || hasJSONLikeText || (hasURL && hasPDF),
            hasURLs: hasURL,
            hasPDFLinks: hasURL && hasPDF,
            hasFormLanguage: hasFormLanguage,
            hasCodeOrDataApp: apps.contains { app in
                let value = app.lowercased()
                return value.contains("code")
                    || value.contains("xcode")
                    || value.contains("textedit")
                    || value.contains("sublime")
                    || value.contains("cursor")
            },
            hasBrowserDOM: events.contains { $0.kind == .browserEvent },
            hasFilePaths: !fileHints.isEmpty || hasPDF || hasDataFile,
            browserPages: Array(browserPages.prefix(8)),
            fileHints: Array(fileHints.prefix(8))
        )
    }

    private func evidenceDigest(events: [ActivityEvent], apps: [String], evidence: EvidenceProfile) -> EvidenceDigest {
        let windowTitles = Array(NSOrderedSet(array: events.compactMap(\.windowTitle))) as? [String] ?? []
        let ocrSnippets = topOCRSnippets(from: events)

        var contentTypes: [String] = []
        if evidence.hasStructuredData { contentTypes.append("Structured data") }
        if evidence.hasURLs { contentTypes.append("URLs") }
        if evidence.hasPDFLinks { contentTypes.append("PDF links") }
        if evidence.hasFormLanguage { contentTypes.append("Form/action language") }
        if evidence.hasCodeOrDataApp { contentTypes.append("Code or data editor") }
        if evidence.hasBrowserDOM { contentTypes.append("Browser DOM") }
        if evidence.hasFilePaths { contentTypes.append("Files or paths") }

        var observations: [String] = []
        if !apps.isEmpty {
            observations.append("Observed foreground work in \(apps.joined(separator: ", ")).")
        }
        if !windowTitles.isEmpty {
            observations.append("Window context included \(windowTitles.prefix(3).joined(separator: ", ")).")
        }
        if evidence.hasStructuredData {
            observations.append("Screen text looked like structured records or file/link data.")
        }
        if evidence.hasPDFLinks {
            observations.append("Screen text included PDF filenames or URLs.")
        }
        if evidence.hasBrowserDOM {
            observations.append("Browser page and target metadata was captured through the local extension bridge.")
        }
        if !evidence.fileHints.isEmpty {
            observations.append("File hints included \(evidence.fileHints.prefix(3).joined(separator: ", ")).")
        }
        if ocrSnippets.isEmpty {
            observations.append("No useful OCR snippets survived filtering.")
        }

        return EvidenceDigest(
            observations: observations,
            apps: apps,
            windowTitles: Array(windowTitles.prefix(8)),
            ocrSnippets: ocrSnippets,
            detectedContentTypes: contentTypes,
            browserPages: evidence.browserPages,
            fileHints: evidence.fileHints
        )
    }

    private func fileHints(from events: [ActivityEvent]) -> [String] {
        let joined = events.flatMap { event in
            [
                event.detail,
                event.windowTitle,
                event.metadata["ocrPreview"],
                event.metadata["rawText"],
                event.metadata["url"],
                event.metadata["text"],
                event.metadata["valuePreview"],
                event.metadata["selectedPaths"],
                event.metadata["downloadNames"]
            ].compactMap { $0 }
        }
            .joined(separator: "\n")

        let patterns = [
            #"/Users/[^\s,\)\"']+"#,
            #"~/[^\s,\)\"']+"#,
            #"[A-Za-z0-9_\- ]+\.(pdf|csv|xlsx|json|tsv|txt|docx|png|jpg|jpeg)"#
        ]

        let matches = patterns.flatMap { pattern -> [String] in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
            let range = NSRange(joined.startIndex..., in: joined)
            return regex.matches(in: joined, range: range).compactMap { match in
                guard let swiftRange = Range(match.range, in: joined) else { return nil }
                return cleanSnippet(String(joined[swiftRange]))
            }
        }
        let unique = Array(NSOrderedSet(array: matches)) as? [String] ?? []
        return unique
    }

    private func topOCRSnippets(from events: [ActivityEvent]) -> [String] {
        let snippets = events
            .filter { $0.kind == .ocrExtracted || $0.kind == .screenshotCaptured }
            .flatMap { event in
                [
                    event.metadata["ocrPreview"],
                    event.kind == .ocrExtracted ? event.detail : nil
                ].compactMap { $0 }
            }
            .map(cleanSnippet)
            .filter { !$0.isEmpty }

        let unique = Array(NSOrderedSet(array: snippets)) as? [String] ?? []
        return unique
            .sorted { snippetScore($0) > snippetScore($1) }
            .prefix(8)
            .map { String($0.prefix(240)) }
    }

    private func cleanSnippet(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func snippetScore(_ value: String) -> Int {
        let text = value.lowercased()
        var score = min(value.count, 120)
        if text.contains("http://") || text.contains("https://") { score += 80 }
        if text.contains(".pdf") { score += 60 }
        if text.contains(".json") || text.contains(".csv") || text.contains(".xlsx") { score += 50 }
        if text.contains("filename") || text.contains("link") { score += 40 }
        if text.contains("submit") || text.contains("save") || text.contains("download") { score += 25 }
        return score
    }
}

private struct EvidenceProfile {
    var hasStructuredData: Bool
    var hasURLs: Bool
    var hasPDFLinks: Bool
    var hasFormLanguage: Bool
    var hasCodeOrDataApp: Bool
    var hasBrowserDOM: Bool
    var hasFilePaths: Bool
    var browserPages: [String]
    var fileHints: [String]
}
