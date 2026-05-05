import Foundation

enum WorkflowPromptBuilder {
    static let version = "local-llm-json-v2"

    static func prompt(for session: WorkflowSession, analysis: AnalysisResult) -> String {
        var lines: [String] = []
        lines.append("You are Automatowl, a local-first workflow automation analyst.")
        lines.append("Use only the evidence below. Do not invent apps, steps, accounts, fields, or repeated cycles.")
        lines.append("If the evidence does not show a real repeated workflow, say so plainly.")
        lines.append("Return one JSON object followed by concise Markdown.")
        lines.append("The JSON object must use this schema:")
        lines.append(#"{"workflow_summary":"","repetition_evidence":[],"automation_opportunities":[{"tool":"","title":"","confidence":0.0,"why":"","first_draft_step":""}],"missing_evidence":[],"safety_notes":[]}"#)
        lines.append("After the JSON, add Markdown sections: Workflow Summary, Evidence-Based Repetition, Automation Opportunities, Best Next Recording.")
        lines.append("")
        lines.append("Session:")
        lines.append("- Name: \(session.name)")
        lines.append("- Duration seconds: \(Int(session.duration.rounded()))")
        lines.append("- Deep logging: \(session.captureSettings?.deepLoggingEnabled == true)")
        lines.append("")
        lines.append("Rule Summary:")
        lines.append(analysis.summary)
        lines.append("")
        lines.append("Metrics:")
        lines.append("- Events: \(analysis.metrics.eventCount)")
        lines.append("- App switches: \(analysis.metrics.appSwitches)")
        lines.append("- Clipboard changes: \(analysis.metrics.clipboardChanges)")
        lines.append("- Mouse clicks: \(analysis.metrics.mouseClicks)")
        lines.append("- Keyboard shortcuts: \(analysis.metrics.keyboardShortcuts)")
        lines.append("- Browser DOM events: \(analysis.metrics.browserEvents ?? 0)")
        lines.append("- Screenshots: \(analysis.metrics.screenshots)")
        lines.append("- OCR samples: \(analysis.metrics.ocrTextEvents)")
        lines.append("- Apps: \(analysis.metrics.uniqueApps.joined(separator: ", "))")
        lines.append("")

        if let score = analysis.opportunityScore {
            lines.append("Opportunity Score:")
            lines.append("- Score: \(score.score)%")
            lines.append("- Label: \(score.label)")
            lines.append("- Reasons: \(score.reasons.joined(separator: "; "))")
            if !score.risks.isEmpty {
                lines.append("- Risks: \(score.risks.joined(separator: "; "))")
            }
            lines.append("")
        }

        if let inference = analysis.sourceTargetInference {
            lines.append("Source/Target Inference:")
            lines.append("- Source: \(inference.source)")
            lines.append("- Target: \(inference.target)")
            lines.append("- Transfer type: \(inference.transferType)")
            lines.append("- Confidence: \(Int(inference.confidence * 100))%")
            lines.append("- Evidence: \(inference.evidence.joined(separator: "; "))")
            lines.append("")
        }

        if let cycle = analysis.cycleAnalysis {
            lines.append("Cycle Detection:")
            lines.append("- Count: \(cycle.repeatedCycleCount)")
            lines.append("- Confidence: \(Int(cycle.confidence * 100))%")
            lines.append("- Explanation: \(cycle.explanation)")
            if !cycle.repeatedPattern.isEmpty {
                lines.append("- Pattern: \(cycle.repeatedPattern.joined(separator: " -> "))")
            }
            lines.append("")
        }

        if let digest = analysis.evidenceDigest {
            lines.append("Screen Evidence:")
            if !digest.detectedContentTypes.isEmpty {
                lines.append("- Content types: \(digest.detectedContentTypes.joined(separator: ", "))")
            }
            for observation in digest.observations.prefix(8) {
                lines.append("- \(observation)")
            }
            if !digest.ocrSnippets.isEmpty {
                lines.append("OCR snippets:")
                for snippet in digest.ocrSnippets.prefix(8) {
                    lines.append("- \(snippet)")
                }
            }
            if let browserPages = digest.browserPages, !browserPages.isEmpty {
                lines.append("Browser pages:")
                for page in browserPages.prefix(8) {
                    lines.append("- \(page)")
                }
            }
            if let fileHints = digest.fileHints, !fileHints.isEmpty {
                lines.append("File hints:")
                for hint in fileHints.prefix(8) {
                    lines.append("- \(hint)")
                }
            }
            lines.append("")
        }

        if let steps = analysis.workflowSteps, !steps.isEmpty {
            lines.append("Grouped Workflow Steps:")
            for step in steps.prefix(40) {
                lines.append("- \(step.kind.rawValue): \(step.title) [\(step.appName ?? "unknown app")]")
                lines.append("  Detail: \(step.detail)")
                for evidence in step.evidence.prefix(2) {
                    lines.append("  Evidence: \(evidence)")
                }
            }
            lines.append("")
        }

        lines.append("Rule Suggestions:")
        for suggestion in analysis.suggestions {
            lines.append("- \(suggestion.tool.rawValue): \(suggestion.title) (\(Int(suggestion.confidence * 100))%)")
            lines.append("  Why: \(suggestion.reason)")
        }

        if let drafts = analysis.automationDrafts, !drafts.isEmpty {
            lines.append("")
            lines.append("Rule Drafts:")
            for draft in drafts.prefix(3) {
                lines.append("- \(draft.tool.rawValue): \(draft.title)")
                lines.append("  Assumptions: \(draft.assumptions.joined(separator: "; "))")
            }
        }

        return lines.joined(separator: "\n")
    }
}
