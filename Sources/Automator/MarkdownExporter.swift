import Foundation

enum MarkdownExporter {
    static func markdown(for session: WorkflowSession) -> String {
        let analysis = session.analysis
        var lines: [String] = [
            "# Workflow Automation Plan",
            "",
            "- Session: \(session.name)",
            "- Started: \(session.startedAt.formatted(date: .abbreviated, time: .standard))",
            "- Duration: \(formatDuration(session.duration))",
            "- Privacy: Recorded and analyzed locally on this Mac.",
            "- Capture mode: \(captureModeText(session.captureSettings))",
            ""
        ]

        if let annotations = session.annotations,
           !annotations.userLabel.isEmpty || !annotations.notes.isEmpty {
            lines.append("## Workflow Label")
            lines.append("")
            if !annotations.userLabel.isEmpty {
                lines.append("- Label: \(annotations.userLabel)")
            }
            if !annotations.notes.isEmpty {
                lines.append("- Notes: \(annotations.notes)")
            }
            lines.append("")
        }

        if let analysis {
            lines.append("## Summary")
            lines.append("")
            lines.append(analysis.summary)
            lines.append("")
            lines.append("## Metrics")
            lines.append("")
            lines.append("- Events captured: \(analysis.metrics.eventCount)")
            lines.append("- App switches: \(analysis.metrics.appSwitches)")
            lines.append("- Clipboard changes: \(analysis.metrics.clipboardChanges)")
            lines.append("- Mouse clicks: \(analysis.metrics.mouseClicks)")
            lines.append("- Keyboard shortcuts: \(analysis.metrics.keyboardShortcuts)")
            lines.append("- Browser DOM events: \(analysis.metrics.browserEvents ?? 0)")
            lines.append("- Screenshot samples: \(analysis.metrics.screenshots)")
            lines.append("- OCR text samples: \(analysis.metrics.ocrTextEvents)")
            lines.append("- Apps observed: \(analysis.metrics.uniqueApps.joined(separator: ", "))")
            lines.append("- Estimated repeated cycles: \(analysis.metrics.estimatedRepeatedCycles)")
            lines.append("- Estimated minutes wasted per run: \(analysis.metrics.estimatedMinutesWastedPerRun)")
            lines.append("")

            if let score = analysis.opportunityScore {
                lines.append("## Automation Opportunity Score")
                lines.append("")
                lines.append("- Score: \(score.score)%")
                lines.append("- Label: \(score.label)")
                if !score.reasons.isEmpty {
                    lines.append("- Reasons: \(score.reasons.joined(separator: "; "))")
                }
                if !score.risks.isEmpty {
                    lines.append("- Risks: \(score.risks.joined(separator: "; "))")
                }
                lines.append("")
            }

            if let inference = analysis.sourceTargetInference {
                lines.append("## Source and Target")
                lines.append("")
                lines.append("- Source: \(inference.source)")
                lines.append("- Target: \(inference.target)")
                lines.append("- Transfer type: \(inference.transferType)")
                lines.append("- Confidence: \(Int(inference.confidence * 100))%")
                if !inference.evidence.isEmpty {
                    lines.append("- Evidence: \(inference.evidence.joined(separator: "; "))")
                }
                lines.append("")
            }

            if let timeEstimate = analysis.timeEstimate {
                lines.append("## Time Estimate")
                lines.append("")
                lines.append("- Seconds per run: \(timeEstimate.secondsPerRun)")
                lines.append("- Runs per week: \(timeEstimate.runsPerWeek)")
                lines.append("- Minutes per week: \(timeEstimate.minutesPerWeek)")
                lines.append("- Hours per month: \(String(format: "%.1f", timeEstimate.hoursPerMonth))")
                lines.append("- Basis: \(timeEstimate.explanation)")
                lines.append("")
            }

            if let cycleAnalysis = analysis.cycleAnalysis {
                lines.append("## Cycle Detection")
                lines.append("")
                lines.append("- Repeated cycles: \(cycleAnalysis.repeatedCycleCount)")
                lines.append("- Average cycle seconds: \(cycleAnalysis.averageCycleSeconds)")
                lines.append("- Confidence: \(Int(cycleAnalysis.confidence * 100))%")
                lines.append("- Explanation: \(cycleAnalysis.explanation)")
                if !cycleAnalysis.repeatedPattern.isEmpty {
                    lines.append("- Pattern: \(cycleAnalysis.repeatedPattern.joined(separator: " -> "))")
                }
                lines.append("")
            }

            if let plan = analysis.guidedRecordingPlan {
                lines.append("## Guided Re-Recording")
                lines.append("")
                lines.append("- Title: \(plan.title)")
                lines.append("- Target cycles: \(plan.targetCycleCount)")
                lines.append("- Target events: \(plan.targetEventCount)")
                if !plan.focusApps.isEmpty {
                    lines.append("- Focus apps: \(plan.focusApps.joined(separator: ", "))")
                }
                lines.append("")
                lines.append("Instructions:")
                lines.append(contentsOf: plan.instructions.map { "- \($0)" })
                if !plan.missingEvidence.isEmpty {
                    lines.append("")
                    lines.append("Missing evidence to capture:")
                    lines.append(contentsOf: plan.missingEvidence.map { "- \($0)" })
                }
                lines.append("")
            }

            if let workflowSteps = analysis.workflowSteps, !workflowSteps.isEmpty {
                lines.append("## Workflow Steps")
                lines.append("")
                for step in workflowSteps.prefix(60) {
                    lines.append("- \(step.startedAt.formatted(date: .omitted, time: .standard)) \(step.kind.rawValue): \(step.title)")
                    lines.append("  - \(step.detail)")
                    if let appName = step.appName {
                        lines.append("  - App: \(appName)")
                    }
                    for evidence in step.evidence.prefix(2) {
                        lines.append("  - Evidence: \(evidence)")
                    }
                }
                lines.append("")
            }

            if !analysis.repetitiveSignals.isEmpty {
                lines.append("## Repetitive Signals")
                lines.append("")
                lines.append(contentsOf: analysis.repetitiveSignals.map { "- \($0)" })
                lines.append("")
            }

            if let digest = analysis.evidenceDigest {
                lines.append("## Screen Evidence")
                lines.append("")
                if !digest.detectedContentTypes.isEmpty {
                    lines.append("- Detected content: \(digest.detectedContentTypes.joined(separator: ", "))")
                }
                if !digest.observations.isEmpty {
                    lines.append(contentsOf: digest.observations.map { "- \($0)" })
                }
                if !digest.ocrSnippets.isEmpty {
                    lines.append("")
                    lines.append("OCR snippets:")
                    lines.append(contentsOf: digest.ocrSnippets.map { "- \($0)" })
                }
                if let browserPages = digest.browserPages, !browserPages.isEmpty {
                    lines.append("")
                    lines.append("Browser pages:")
                    lines.append(contentsOf: browserPages.map { "- \($0)" })
                }
                if let fileHints = digest.fileHints, !fileHints.isEmpty {
                    lines.append("")
                    lines.append("File hints:")
                    lines.append(contentsOf: fileHints.map { "- \($0)" })
                }
                lines.append("")
            }

            if let insight = analysis.localLLMInsight {
                lines.append("## Local LLM Analysis")
                lines.append("")
                lines.append("- Provider: \(insight.provider)")
                lines.append("- Model: \(insight.model)")
                lines.append("- Prompt version: \(insight.promptVersion)")
                lines.append("- Generated: \(insight.generatedAt.formatted(date: .abbreviated, time: .standard))")
                lines.append("")
                if let error = insight.errorMessage {
                    lines.append("Local LLM failed: \(error)")
                } else {
                    lines.append(insight.response)
                }
                lines.append("")
            }

            if let validationChecks = analysis.validationChecks, !validationChecks.isEmpty {
                lines.append("## Replay-Free Validation")
                lines.append("")
                for check in validationChecks {
                    lines.append("- [\(check.status.rawValue)] \(check.title): \(check.reason)")
                }
                lines.append("")
            }

            if !analysis.suggestions.isEmpty {
                lines.append("## Suggested Automations")
                lines.append("")
                for suggestion in analysis.suggestions {
                    lines.append("### \(suggestion.tool.rawValue): \(suggestion.title)")
                    lines.append("")
                    lines.append("- Difficulty: \(suggestion.difficulty.rawValue)")
                    lines.append("- Confidence: \(Int(suggestion.confidence * 100))%")
                    lines.append("- Why: \(suggestion.reason)")
                    lines.append("")
                    lines.append("Next steps:")
                    lines.append(contentsOf: suggestion.nextSteps.map { "- \($0)" })
                    lines.append("")
                }
            }

            if let drafts = analysis.automationDrafts, !drafts.isEmpty {
                lines.append("## Automation Drafts")
                lines.append("")
                for draft in drafts {
                    lines.append("### \(draft.tool.rawValue): \(draft.title)")
                    lines.append("")
                    lines.append("- Language: \(draft.language)")
                    lines.append("")
                    lines.append("```\(codeFenceLanguage(draft.language))")
                    lines.append(draft.draft)
                    lines.append("```")
                    lines.append("")
                    if !draft.assumptions.isEmpty {
                        lines.append("Assumptions:")
                        lines.append(contentsOf: draft.assumptions.map { "- \($0)" })
                        lines.append("")
                    }
                    if !draft.safeTestPlan.isEmpty {
                        lines.append("Safe test plan:")
                        lines.append(contentsOf: draft.safeTestPlan.map { "- \($0)" })
                        lines.append("")
                    }
                }
            }

            if !analysis.implementationChecklist.isEmpty {
                lines.append("## Build Checklist")
                lines.append("")
                lines.append(contentsOf: analysis.implementationChecklist.map { "- [ ] \($0)" })
                lines.append("")
            }
        } else {
            lines.append("No analysis has been generated for this session yet.")
            lines.append("")
        }

        lines.append("## Timeline")
        lines.append("")
        for event in session.events {
            let app = event.appName.map { " [\($0)]" } ?? ""
            lines.append("- \(event.timestamp.formatted(date: .omitted, time: .standard))\(app) \(event.kind.label): \(event.detail)")
            if let screenshotPath = event.metadata["screenshotPath"] {
                lines.append("  - Screenshot: `\(screenshotPath)`")
            }
            if let ocrPreview = event.metadata["ocrPreview"], !ocrPreview.isEmpty {
                lines.append("  - OCR preview: \(ocrPreview)")
            }
            if let rawText = event.metadata["rawText"] {
                lines.append("  - Raw clipboard text: \(rawText)")
            }
            if event.kind == .rawKeystroke {
                lines.append("  - Raw keystroke characters: \(event.metadata["characters"] ?? "")")
                lines.append("  - Key code: \(event.metadata["keyCode"] ?? "")")
                lines.append("  - Modifiers: \(event.metadata["modifiers"] ?? "")")
            }
            if event.kind == .browserEvent {
                if let url = event.metadata["url"] {
                    lines.append("  - URL: \(url)")
                }
                if let selector = event.metadata["selector"] {
                    lines.append("  - Selector: \(selector)")
                }
                if let text = event.metadata["text"] {
                    lines.append("  - Text: \(text)")
                }
            }
            if event.kind == .semanticAppEvent {
                if let selectedPaths = event.metadata["selectedPaths"] {
                    lines.append("  - Selected paths: \(selectedPaths)")
                }
                if let downloadNames = event.metadata["downloadNames"] {
                    lines.append("  - Recent downloads: \(downloadNames)")
                }
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func captureModeText(_ settings: CaptureSettings?) -> String {
        guard let settings, settings.deepLoggingEnabled else {
            if settings?.captureBrowserDOM == true {
                return "Private logging; raw clipboard text and typed characters were not stored. Browser DOM metadata capture was enabled."
            }
            return "Private logging; raw clipboard text and typed characters were not stored."
        }

        var enabled: [String] = []
        if settings.captureRawClipboardText { enabled.append("raw clipboard text") }
        if settings.captureRawKeystrokes { enabled.append("raw keystrokes") }
        if settings.captureBrowserDOM { enabled.append("browser DOM metadata") }
        return "Deep logging enabled; \(enabled.joined(separator: " and ")) may be stored locally."
    }

    private static func codeFenceLanguage(_ language: String) -> String {
        switch language.lowercased() {
        case "typescript": "ts"
        case "python": "python"
        case "applescript": "applescript"
        default: ""
        }
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let minutes = total / 60
        let remainder = total % 60
        if minutes == 0 {
            return "\(remainder)s"
        }
        return "\(minutes)m \(remainder)s"
    }
}
