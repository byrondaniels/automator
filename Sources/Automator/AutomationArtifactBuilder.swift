import Foundation

struct AutomationArtifactBuilder {
    var store: RecordingStore

    func buildDraft(session: WorkflowSession, draft: AutomationDraft) throws -> AutomationBuildArtifact {
        let directory = automationDirectory(sessionID: session.id, draft: draft)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let draftURL = directory.appending(path: draftFileName(for: draft))
        let readmeURL = directory.appending(path: "README.md")
        let manifestURL = directory.appending(path: "manifest.json")

        try draft.draft.write(to: draftURL, atomically: true, encoding: .utf8)
        try readme(for: session, draft: draft).write(to: readmeURL, atomically: true, encoding: .utf8)
        try manifest(for: session, draft: draft).write(to: manifestURL, atomically: true, encoding: .utf8)

        return AutomationBuildArtifact(
            createdAt: Date(),
            directoryPath: directory.path,
            files: [draftURL.path, readmeURL.path, manifestURL.path],
            summary: "Generated \(draft.tool.rawValue) draft files."
        )
    }

    func createSandboxPreview(session: WorkflowSession, draft: AutomationDraft) throws -> AutomationBuildArtifact {
        let directory = sandboxDirectory(sessionID: session.id, draft: draft)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let previewURL = directory.appending(path: "SAFE_PREVIEW.md")
        let sampleInputURL = directory.appending(path: "sample-input.txt")
        let dryRunURL = directory.appending(path: "dry-run-command.txt")
        let draftURL = directory.appending(path: draftFileName(for: draft))

        try draft.draft.write(to: draftURL, atomically: true, encoding: .utf8)
        try sandboxPreview(for: session, draft: draft).write(to: previewURL, atomically: true, encoding: .utf8)
        try "Replace this file with duplicate or disposable input before testing.\n".write(to: sampleInputURL, atomically: true, encoding: .utf8)
        try dryRunCommand(for: draft).write(to: dryRunURL, atomically: true, encoding: .utf8)

        return AutomationBuildArtifact(
            createdAt: Date(),
            directoryPath: directory.path,
            files: [draftURL.path, previewURL.path, sampleInputURL.path, dryRunURL.path],
            summary: "Created a safe preview sandbox for \(draft.tool.rawValue)."
        )
    }

    func makeItRealBundle(session: WorkflowSession, draft: AutomationDraft) throws -> AutomationBuildArtifact {
        let directory = handoffDirectory(sessionID: session.id, draft: draft)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let draftURL = directory.appending(path: draftFileName(for: draft))
        let readmeURL = directory.appending(path: "README.md")
        let sandboxURL = directory.appending(path: "SAFE_TEST_PLAN.md")
        let checksURL = directory.appending(path: "STATIC_CHECKS.md")
        let testDataURL = directory.appending(path: "test-data.json")
        let handoffURL = directory.appending(path: "HANDOFF.md")

        try draft.draft.write(to: draftURL, atomically: true, encoding: .utf8)
        try readme(for: session, draft: draft).write(to: readmeURL, atomically: true, encoding: .utf8)
        try sandboxPreview(for: session, draft: draft).write(to: sandboxURL, atomically: true, encoding: .utf8)
        try staticChecks(for: draft).write(to: checksURL, atomically: true, encoding: .utf8)
        try testData(for: session, draft: draft).write(to: testDataURL, atomically: true, encoding: .utf8)
        try handoff(for: session, draft: draft).write(to: handoffURL, atomically: true, encoding: .utf8)

        return AutomationBuildArtifact(
            createdAt: Date(),
            directoryPath: directory.path,
            files: [draftURL.path, readmeURL.path, sandboxURL.path, checksURL.path, testDataURL.path, handoffURL.path],
            summary: "Created a Make It Real handoff bundle for \(draft.tool.rawValue)."
        )
    }

    func createShareBundle(session: WorkflowSession) throws -> ShareBundleArtifact {
        let directory = store.sessionDirectoryURL(for: session.id)
            .appending(path: "share", directoryHint: .isDirectory)
            .appending(path: "sanitized-\(Self.fileSafeTimestamp(Date()))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let sanitized = sanitizedSession(session)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let jsonURL = directory.appending(path: "sanitized-session.json")
        let markdownURL = directory.appending(path: "sanitized-plan.md")
        let readmeURL = directory.appending(path: "README.md")

        try encoder.encode(sanitized).write(to: jsonURL, options: [.atomic])
        try MarkdownExporter.markdown(for: sanitized).write(to: markdownURL, atomically: true, encoding: .utf8)
        try shareReadme(for: sanitized).write(to: readmeURL, atomically: true, encoding: .utf8)

        return ShareBundleArtifact(
            createdAt: Date(),
            directoryPath: directory.path,
            files: [jsonURL.path, markdownURL.path, readmeURL.path],
            summary: "Created sanitized share bundle."
        )
    }

    private func automationDirectory(sessionID: UUID, draft: AutomationDraft) -> URL {
        store.sessionDirectoryURL(for: sessionID)
            .appending(path: "generated", directoryHint: .isDirectory)
            .appending(path: slug("\(draft.tool.rawValue)-\(draft.title)"), directoryHint: .isDirectory)
    }

    private func sandboxDirectory(sessionID: UUID, draft: AutomationDraft) -> URL {
        store.sessionDirectoryURL(for: sessionID)
            .appending(path: "sandbox", directoryHint: .isDirectory)
            .appending(path: slug("\(draft.tool.rawValue)-\(draft.title)"), directoryHint: .isDirectory)
    }

    private func handoffDirectory(sessionID: UUID, draft: AutomationDraft) -> URL {
        store.sessionDirectoryURL(for: sessionID)
            .appending(path: "handoff", directoryHint: .isDirectory)
            .appending(path: slug("\(draft.tool.rawValue)-\(draft.title)"), directoryHint: .isDirectory)
    }

    private func sanitizedSession(_ session: WorkflowSession) -> WorkflowSession {
        var sanitized = session
        sanitized.events = session.events.map { event in
            var copy = event
            copy.metadata.removeValue(forKey: "rawText")
            copy.metadata.removeValue(forKey: "characters")
            copy.metadata.removeValue(forKey: "charactersIgnoringModifiers")
            copy.metadata.removeValue(forKey: "ocrPreview")
            copy.metadata.removeValue(forKey: "text")
            copy.metadata.removeValue(forKey: "valuePreview")
            copy.metadata.removeValue(forKey: "screenshotPath")
            copy.metadata.removeValue(forKey: "selectedPaths")
            copy.metadata.removeValue(forKey: "downloadNames")
            if copy.privacy == .userContent {
                copy.privacy = .sensitiveMetadata
            }
            if copy.kind == .rawKeystroke {
                copy.detail = "Raw keystroke redacted for sharing."
            }
            if copy.kind == .ocrExtracted || copy.kind == .screenshotCaptured {
                copy.detail = "Visual text/screenshot evidence redacted for sharing."
            }
            if copy.kind == .browserEvent {
                copy.detail = "Browser content redacted; structural metadata retained."
            }
            return copy
        }
        if var analysis = sanitized.analysis {
            analysis.evidenceDigest = analysis.evidenceDigest.map { digest in
                EvidenceDigest(
                    observations: digest.observations.map(sanitizedDetail),
                    apps: digest.apps,
                    windowTitles: digest.windowTitles,
                    ocrSnippets: [],
                    detectedContentTypes: digest.detectedContentTypes,
                    browserPages: digest.browserPages,
                    fileHints: []
                )
            }
            analysis.workflowSteps = analysis.workflowSteps?.map { step in
                WorkflowStep(
                    id: step.id,
                    startedAt: step.startedAt,
                    endedAt: step.endedAt,
                    kind: step.kind,
                    title: step.title,
                    detail: sanitizedDetail(step.detail),
                    appName: step.appName,
                    eventCount: step.eventCount,
                    evidence: []
                )
            }
            if let insight = analysis.localLLMInsight {
                analysis.localLLMInsight = LocalLLMInsight(
                    generatedAt: insight.generatedAt,
                    provider: insight.provider,
                    model: insight.model,
                    promptVersion: insight.promptVersion,
                    response: "Local LLM response redacted for sharing.",
                    errorMessage: insight.errorMessage
                )
            }
            analysis.automationDrafts = analysis.automationDrafts?.map { draft in
                AutomationDraft(
                    id: draft.id,
                    tool: draft.tool,
                    title: draft.title,
                    language: draft.language,
                    draft: "Draft body redacted for sharing.",
                    assumptions: draft.assumptions,
                    safeTestPlan: draft.safeTestPlan
                )
            }
            if let inference = analysis.sourceTargetInference {
                analysis.sourceTargetInference = SourceTargetInference(
                    source: sanitizedDetail(inference.source),
                    target: sanitizedDetail(inference.target),
                    transferType: inference.transferType,
                    confidence: inference.confidence,
                    evidence: []
                )
            }
            sanitized.analysis = analysis
        }
        return sanitized
    }

    private func shareReadme(for session: WorkflowSession) -> String {
        """
        # Sanitized Automatowl Share Bundle

        This bundle preserves workflow structure, metrics, recommendations, patterns, and missing-evidence guidance while removing screenshots, OCR snippets, raw clipboard text, raw keystrokes, browser text, and file paths.

        Source session: \(session.name)

        Files:
        - `sanitized-session.json`
        - `sanitized-plan.md`
        """
    }

    private func draftFileName(for draft: AutomationDraft) -> String {
        switch draft.language.lowercased() {
        case "typescript": "automation.spec.ts"
        case "python": "automation_dry_run.py"
        case "applescript": "automation.applescript"
        default: "automation-outline.md"
        }
    }

    private func readme(for session: WorkflowSession, draft: AutomationDraft) -> String {
        var lines = [
            "# \(draft.title)",
            "",
            "- Source session: \(session.name)",
            "- Tool: \(draft.tool.rawValue)",
            "- Language: \(draft.language)",
            "- Created: \(Date().formatted(date: .abbreviated, time: .standard))",
            "",
            "## Assumptions",
            ""
        ]
        lines.append(contentsOf: draft.assumptions.map { "- \($0)" })
        lines.append("")
        lines.append("## Safe Test Plan")
        lines.append("")
        lines.append(contentsOf: draft.safeTestPlan.map { "- [ ] \($0)" })
        lines.append("")
        lines.append("## Privacy")
        lines.append("")
        lines.append("Generated locally from this Mac's recording evidence. Review selectors, paths, credentials, and destructive actions before running.")
        return lines.joined(separator: "\n")
    }

    private func manifest(for session: WorkflowSession, draft: AutomationDraft) -> String {
        encodeJSONString(ManifestArtifact(
            sourceSessionID: session.id.uuidString,
            sourceSessionName: session.name,
            tool: draft.tool.rawValue,
            title: draft.title,
            language: draft.language,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            safeByDefault: true
        ))
    }

    private func sandboxPreview(for session: WorkflowSession, draft: AutomationDraft) -> String {
        var lines = [
            "# Safe Preview Sandbox",
            "",
            "This folder is a non-executing preview for `\(draft.title)`.",
            "",
            "## What Would Be Tested",
            "",
            "- Source session: \(session.name)",
            "- Automation target: \(draft.tool.rawValue)",
            "- Draft language: \(draft.language)",
            "",
            "## Guardrails",
            ""
        ]
        lines.append(contentsOf: draft.safeTestPlan.map { "- \($0)" })
        lines.append("")
        lines.append("## First Real Test")
        lines.append("")
        lines.append("Use duplicate files, a test account, or disposable input. Do not run against production data until each guardrail passes.")
        return lines.joined(separator: "\n")
    }

    private func dryRunCommand(for draft: AutomationDraft) -> String {
        switch draft.language.lowercased() {
        case "typescript":
            "npx playwright test automation.spec.ts --list\n"
        case "python":
            "python3 -m py_compile automation_dry_run.py\n"
        case "applescript":
            "osacompile -o compiled.scpt automation.applescript\n"
        default:
            "Review automation-outline.md manually before building an executable version.\n"
        }
    }

    private func staticChecks(for draft: AutomationDraft) -> String {
        var checks = [
            "# Static Checks",
            "",
            "- [ ] Confirm all selectors, file paths, and app names are placeholders or disposable test values.",
            "- [ ] Confirm no credentials, tokens, or production account identifiers are embedded.",
            "- [ ] Confirm destructive actions require manual approval or dry-run mode.",
            "- [ ] Confirm the first run uses duplicate data, a test account, or sample files."
        ]

        switch draft.tool {
        case .playwright:
            checks.append("- [ ] Run `npx playwright test automation.spec.ts --list` before any headed/browser execution.")
        case .python:
            checks.append("- [ ] Keep `dry_run = True` until the printed plan is correct.")
        case .appleScript:
            checks.append("- [ ] Run on duplicate documents and confirm app dictionary commands.")
        case .keyboardMaestro:
            checks.append("- [ ] Bind to a temporary hotkey and stop before final save/delete.")
        case .zapier:
            checks.append("- [ ] Use test records and duplicate prevention filters.")
        case .shortcuts:
            checks.append("- [ ] Preview output before any write/delete action.")
        }

        return checks.joined(separator: "\n")
    }

    private func testData(for session: WorkflowSession, draft: AutomationDraft) -> String {
        encodeJSONString(TestDataArtifact(
            sourceSessionID: session.id.uuidString,
            draftTool: draft.tool.rawValue,
            dryRun: true,
            records: [
                TestDataRecord(
                    id: "sample-1",
                    input: "Replace with duplicate or disposable input",
                    expectedOutput: "Describe the expected result before running"
                )
            ]
        ))
    }

    private func handoff(for session: WorkflowSession, draft: AutomationDraft) -> String {
        var lines = [
            "# Make It Real Handoff",
            "",
            "## Source",
            "",
            "- Session: \(session.name)",
            "- Tool: \(draft.tool.rawValue)",
            "- Language: \(draft.language)",
            "",
            "## Next Action",
            "",
            "Run the safe test plan against duplicate data. Do not use production data until each check passes.",
            "",
            "## Assumptions",
            ""
        ]
        lines.append(contentsOf: draft.assumptions.map { "- \($0)" })
        lines.append("")
        lines.append("## Safe Test Plan")
        lines.append("")
        lines.append(contentsOf: draft.safeTestPlan.map { "- [ ] \($0)" })
        return lines.joined(separator: "\n")
    }

    private func slug(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private func sanitizedDetail(_ value: String) -> String {
        let lowercased = value.lowercased()
        if lowercased.contains("raw")
            || lowercased.contains("ocr")
            || lowercased.contains("/users/")
            || lowercased.contains("~/")
            || lowercased.contains("file hints included")
            || lowercased.contains("browser page:")
            || lowercased.contains("http://")
            || lowercased.contains("https://") {
            return "Sensitive evidence redacted for sharing."
        }
        return value
    }

    private func encodeJSONString<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }

    private static func fileSafeTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
    }
}

private struct ManifestArtifact: Encodable {
    var sourceSessionID: String
    var sourceSessionName: String
    var tool: String
    var title: String
    var language: String
    var createdAt: String
    var safeByDefault: Bool
}

private struct TestDataArtifact: Encodable {
    var sourceSessionID: String
    var draftTool: String
    var dryRun: Bool
    var records: [TestDataRecord]
}

private struct TestDataRecord: Encodable {
    var id: String
    var input: String
    var expectedOutput: String
}
