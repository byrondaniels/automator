import Foundation

struct TestExecutionReport {
    var workingDirectory: String
    var executedCommand: String
    var exitCode: Int32
    var logs: [String]
}

struct LocalTestExecutor {
    var store: RecordingStore

    func run(session: WorkflowSession, draft: AutomationDraft, mode: AutomationRunMode = .dryRun) async -> TestExecutionReport {
        await Task.detached {
            do {
                if mode == .real {
                    return TestExecutionReport(
                        workingDirectory: "",
                        executedCommand: "real-run-blocked",
                        exitCode: 3,
                        logs: [
                            "Real Run is intentionally blocked inside Automatowl.",
                            "Create a Make It Real handoff bundle, review credentials/selectors/paths, then run outside the recorder when ready."
                        ]
                    )
                }
                let directory = try prepareDirectory(session: session, draft: draft)
                switch draft.tool {
                case .python:
                    return try runPythonDraft(draft, in: directory, mode: mode)
                case .playwright:
                    return try runPlaywrightPreflight(draft, in: directory, mode: mode)
                case .appleScript:
                    return try runAppleScriptCompile(draft, in: directory, mode: mode)
                default:
                    return try runStaticPreview(draft, in: directory, mode: mode)
                }
            } catch {
                return TestExecutionReport(
                    workingDirectory: "",
                    executedCommand: "setup",
                    exitCode: 1,
                    logs: ["Local test setup failed: \(error.localizedDescription)"]
                )
            }
        }.value
    }

    private func prepareDirectory(session: WorkflowSession, draft: AutomationDraft) throws -> URL {
        let directory = store.sessionDirectoryURL(for: session.id)
            .appending(path: "test-runs", directoryHint: .isDirectory)
            .appending(path: "\(Self.fileSafeTimestamp(Date()))-\(slug(draft.tool.rawValue))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try draft.draft.write(to: directory.appending(path: draftFileName(for: draft)), atomically: true, encoding: .utf8)
        try "sample\n".write(to: directory.appending(path: "input.csv"), atomically: true, encoding: .utf8)
        try "Duplicate or disposable test data only.\n".write(to: directory.appending(path: "README.txt"), atomically: true, encoding: .utf8)
        return directory
    }

    private func runPythonDraft(_ draft: AutomationDraft, in directory: URL, mode: AutomationRunMode) throws -> TestExecutionReport {
        let fileName = draftFileName(for: draft)
        var logs: [String] = []
        let compile = runProcess("/usr/bin/python3", ["-m", "py_compile", fileName], in: directory)
        logs.append("Mode: \(mode.rawValue)")
        logs.append("Compile command: python3 -m py_compile \(fileName)")
        logs.append(contentsOf: compile.logs)

        guard compile.exitCode == 0 else {
            return TestExecutionReport(
                workingDirectory: directory.path,
                executedCommand: "python3 -m py_compile \(fileName)",
                exitCode: compile.exitCode,
                logs: logs
            )
        }

        return TestExecutionReport(
            workingDirectory: directory.path,
            executedCommand: "python3 -m py_compile \(fileName)",
            exitCode: compile.exitCode,
            logs: logs
        )
    }

    private func runPlaywrightPreflight(_ draft: AutomationDraft, in directory: URL, mode: AutomationRunMode) throws -> TestExecutionReport {
        let fileName = draftFileName(for: draft)
        let result = runProcess("/usr/bin/env", ["npx", "playwright", "--version"], in: directory)
        var logs = [
            "Mode: \(mode.rawValue)",
            "Wrote Playwright draft: \(fileName)",
            "Prepared static check command: npx playwright test \(fileName) --list",
            "Preflight command: npx playwright --version"
        ]
        logs.append(contentsOf: result.logs)
        return TestExecutionReport(
            workingDirectory: directory.path,
            executedCommand: "npx playwright --version",
            exitCode: result.exitCode,
            logs: logs
        )
    }

    private func runAppleScriptCompile(_ draft: AutomationDraft, in directory: URL, mode: AutomationRunMode) throws -> TestExecutionReport {
        let fileName = draftFileName(for: draft)
        let result = runProcess("/usr/bin/osacompile", ["-o", "compiled.scpt", fileName], in: directory)
        var logs = [
            "Mode: \(mode.rawValue)",
            "Compile command: osacompile -o compiled.scpt \(fileName)"
        ]
        logs.append(contentsOf: result.logs)
        return TestExecutionReport(
            workingDirectory: directory.path,
            executedCommand: "osacompile -o compiled.scpt \(fileName)",
            exitCode: result.exitCode,
            logs: logs
        )
    }

    private func runStaticPreview(_ draft: AutomationDraft, in directory: URL, mode: AutomationRunMode) throws -> TestExecutionReport {
        let fileName = draftFileName(for: draft)
        return TestExecutionReport(
            workingDirectory: directory.path,
            executedCommand: "static-preview \(fileName)",
            exitCode: 0,
            logs: [
                "Mode: \(mode.rawValue)",
                "Wrote draft preview: \(fileName)",
                "No executable runner exists for \(draft.tool.rawValue) yet.",
                "Manual approval points and safe test plan should be reviewed before external execution."
            ]
        )
    }

    private func runProcess(_ executable: String, _ arguments: [String], in directory: URL) -> TestExecutionReport {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        do {
            try process.run()
        } catch {
            return TestExecutionReport(
                workingDirectory: directory.path,
                executedCommand: ([executable] + arguments).joined(separator: " "),
                exitCode: 127,
                logs: ["Could not launch command: \(error.localizedDescription)"]
            )
        }

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        if finished.wait(timeout: .now() + 12) == .timedOut {
            process.terminate()
        }

        let stdout = String(data: outputPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        var logs: [String] = []
        if !stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            logs.append("stdout:\n\(stdout)")
        }
        if !stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            logs.append("stderr:\n\(stderr)")
        }
        if logs.isEmpty {
            logs.append("Command produced no output.")
        }

        return TestExecutionReport(
            workingDirectory: directory.path,
            executedCommand: ([executable] + arguments).joined(separator: " "),
            exitCode: process.terminationStatus,
            logs: logs
        )
    }

    private func draftFileName(for draft: AutomationDraft) -> String {
        switch draft.language.lowercased() {
        case "typescript": "automation.spec.ts"
        case "python": "automation_dry_run.py"
        case "applescript": "automation.applescript"
        default: "automation-outline.md"
        }
    }

    private func slug(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private static func fileSafeTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
    }
}
