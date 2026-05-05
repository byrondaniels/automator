import Foundation

struct WorkflowPatternLibrary {
    func matches(analysis: AnalysisResult, session: WorkflowSession) -> [WorkflowPattern] {
        let apps = analysis.metrics.uniqueApps.map { $0.lowercased() }
        let signals = analysis.repetitiveSignals.joined(separator: " ").lowercased()
        let digestTypes = analysis.evidenceDigest?.detectedContentTypes.joined(separator: " ").lowercased() ?? ""
        var matches: [WorkflowPattern] = []

        if (analysis.metrics.browserEvents ?? 0) >= 3 || apps.contains(where: isBrowser) {
            matches.append(pattern(
                name: "Browser Admin Update",
                category: .browser,
                tool: .playwright,
                confidence: (analysis.metrics.browserEvents ?? 0) >= 4 ? 0.82 : 0.58,
                signals: ["Browser events", "Page or form evidence", "Repeatable UI path"]
            ))
        }

        if apps.contains(where: isSpreadsheet) && (apps.contains(where: isBrowser) || analysis.metrics.clipboardChanges >= 2) {
            matches.append(pattern(
                name: "Spreadsheet to Form",
                category: .spreadsheet,
                tool: .playwright,
                confidence: 0.78,
                signals: ["Spreadsheet source", "Browser target", "Clipboard transfer"]
            ))
        }

        if digestTypes.contains("files") || digestTypes.contains("pdf") || apps.contains(where: isFileApp) {
            matches.append(pattern(
                name: "Download and Rename",
                category: .files,
                tool: .python,
                confidence: 0.72,
                signals: ["File evidence", "Finder/download context", "Batchable file operation"]
            ))
        }

        if apps.contains(where: isMessageApp) || signals.contains("message") || signals.contains("email") {
            matches.append(pattern(
                name: "Inbox Triage",
                category: .messages,
                tool: .shortcuts,
                confidence: 0.62,
                signals: ["Message/email app", "Repeated review or compose flow", "Human approval likely"]
            ))
        }

        if analysis.metrics.clipboardChanges >= 3 && analysis.metrics.appSwitches >= 4 {
            matches.append(pattern(
                name: "CRM Copy/Paste",
                category: .mixed,
                tool: .keyboardMaestro,
                confidence: 0.68,
                signals: ["Cross-app switching", "Repeated clipboard changes", "Local macro candidate"]
            ))
        }

        if matches.isEmpty {
            matches.append(pattern(
                name: "Discovery Recording",
                category: session.captureSettings?.capturePack ?? .mixed,
                tool: .shortcuts,
                confidence: 0.30,
                signals: ["Needs cleaner repetition", "Useful early evidence"]
            ))
        }

        return matches.sorted { $0.confidence > $1.confidence }.prefix(4).map { $0 }
    }

    private func pattern(
        name: String,
        category: CapturePack,
        tool: AutomationTool,
        confidence: Double,
        signals: [String]
    ) -> WorkflowPattern {
        WorkflowPattern(
            name: name,
            category: category,
            description: description(for: name),
            recommendedTool: tool,
            confidence: confidence,
            signals: signals
        )
    }

    private func description(for name: String) -> String {
        switch name {
        case "Browser Admin Update":
            "Repeated browser administration, form filling, or web-app updates that can become a selector-based Playwright flow."
        case "Spreadsheet to Form":
            "Rows or fields move from a spreadsheet-like source into a browser or app target."
        case "Download and Rename":
            "Files, PDFs, or downloads are handled repeatedly and should be tested as a dry-run file script."
        case "Inbox Triage":
            "Messages or emails are repeatedly reviewed, sorted, drafted, or routed with human judgment points."
        case "CRM Copy/Paste":
            "Repeated cross-app transfer where a local macro may be useful if APIs are unavailable."
        default:
            "Early workflow evidence that needs a cleaner pass before choosing a durable automation."
        }
    }

    private func isBrowser(_ app: String) -> Bool {
        app.contains("safari") || app.contains("chrome") || app.contains("firefox") || app.contains("edge") || app.contains("arc") || app.contains("brave")
    }

    private func isSpreadsheet(_ app: String) -> Bool {
        app.contains("excel") || app.contains("numbers") || app.contains("sheets") || app.contains("spreadsheet")
    }

    private func isFileApp(_ app: String) -> Bool {
        app.contains("finder") || app.contains("preview") || app.contains("acrobat") || app.contains("pdf")
    }

    private func isMessageApp(_ app: String) -> Bool {
        app.contains("mail") || app.contains("messages") || app.contains("outlook") || app.contains("slack") || app.contains("telegram")
    }
}
