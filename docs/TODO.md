# Local-First Workflow Recorder Todo

Build a macOS-first workflow recorder that helps people discover what to automate:

> Record boring work. Get a private automation plan. Nothing leaves your computer.

## Product Principles

- Local-first by default: recordings, screenshots, clipboard metadata, OCR, and analysis remain on-device.
- Automation discovery before automation generation: V1 should confidently explain what happened and what is worth automating.
- User trust beats cleverness: make captured data visible, redactable, and deletable.
- Prefer structured evidence over guesses: every recommendation should be traceable to session events.
- Make the first session useful in under five minutes.

## V1: Private Automation Plan MVP

### V1 Outcomes

- A user can record a repetitive task, stop recording, and receive a useful local automation plan.
- The app can identify app-switch loops, clipboard-heavy workflows, browser/spreadsheet/file patterns, repeated clicks, and time spent.
- The app stores sessions locally and lets the user review or delete them.
- The app exports a concise Markdown automation plan.

### V1 Non-Goals

- No automatic execution of generated automations.
- No cloud sync or hosted accounts.
- No team collaboration.
- No background always-on surveillance.
- No raw keystroke text logging.
- No guarantee that generated scripts are runnable without user review.

### V1 Platform

- macOS native app.
- SwiftUI interface.
- AppKit and macOS Accessibility APIs for local event capture.
- Apple Vision OCR once screenshots are captured.
- JSON or SQLite local persistence.

### V1 Milestone 1: App Foundation

- Create macOS app scaffold.
- Add home screen with Record, Stop, timer, and privacy copy.
- Add recording state model.
- Add session model with id, name, start time, end time, duration, events, analysis, and storage metadata.
- Add activity event model with timestamp, event kind, app name, window title, confidence, and privacy flags.
- Add local JSON persistence.
- Add recording history list.
- Add session detail screen.
- Add delete session action.
- Add basic error state model.

### V1 Milestone 2: Permission Onboarding

- Detect Accessibility permission.
- Request Accessibility permission.
- Detect Screen Recording permission.
- Request Screen Recording permission.
- Explain why each permission is needed.
- Show permission status in the app.
- Continue with degraded capture if a permission is missing.
- Add troubleshooting copy for missing permissions.

### V1 Milestone 3: Core Recording

- Capture active app changes.
- Capture active window title when Screen Recording permission allows it.
- Capture app-switch timestamps.
- Capture global mouse click metadata.
- Capture global keyboard shortcut metadata without storing typed text.
- Capture clipboard change events.
- Store clipboard length, type, and hash by default.
- Add optional setting for storing clipboard previews.
- Add pause and resume recording.
- Add event throttling to avoid noisy duplicate samples.
- Add session autosave during recording.

### V1 Milestone 4: Screenshot Sampling

- Capture screenshot samples at configurable intervals.
- Store screenshots locally under the session directory.
- Downscale screenshots for review thumbnails.
- Add option to disable screenshot retention.
- Add option to delete screenshots after OCR.
- Associate screenshots with active app/window events.
- Add manual redaction/delete per screenshot.
- Avoid capturing while secure input is active where detectable.

### V1 Milestone 5: OCR and Visual Context

- Run Apple Vision OCR locally.
- Extract visible text from screenshot samples.
- Associate OCR text with timestamp and app/window.
- Detect likely buttons, form labels, table headers, filenames, and page titles.
- Store OCR text locally.
- Add redaction for OCR snippets.
- Add confidence values to extracted context.
- Build a compact context summary per session.

### V1 Milestone 6: Workflow Timeline

- Normalize raw events into user-readable timeline entries.
- Group nearby events into probable actions.
- Collapse duplicate app/window samples.
- Highlight app-switch chains.
- Highlight copy/paste moments.
- Highlight repeated click locations.
- Highlight long pauses and wait time.
- Show timeline with timestamps, app icons when available, event types, and evidence.
- Add filters for apps, event types, and sensitive events.

### V1 Milestone 7: Analysis Engine

- Summarize apps used.
- Summarize total duration and active segments.
- Count app switches.
- Count clipboard events.
- Count repeated click coordinates.
- Detect repeated event sequences.
- Detect browser-only workflows.
- Detect spreadsheet-to-browser workflows.
- Detect file organization workflows.
- Detect email/message composition workflows.
- Detect SaaS-to-SaaS transfer workflows.
- Detect menu/shortcut-heavy workflows.
- Estimate cycle count.
- Estimate average cycle time.
- Ask for frequency when needed.
- Estimate weekly/monthly time wasted.
- Generate confidence score for each finding.

### V1 Milestone 8: Recommendation Engine

- Recommend Playwright for repeated browser UI workflows.
- Recommend AppleScript for scriptable Mac app workflows.
- Recommend Keyboard Maestro for UI macro, hotkey, and cross-app glue workflows.
- Recommend Python for file, spreadsheet, data cleanup, API, and scraping workflows.
- Recommend Zapier or Make for SaaS-to-SaaS trigger/action workflows.
- Recommend Apple Shortcuts for simple personal Mac/iOS workflows.
- Provide why the tool fits.
- Provide automation outline.
- Provide required inputs and accounts.
- Provide risk/difficulty estimate.
- Provide expected time saved.
- Provide a "build this next" checklist.

### V1 Milestone 9: Export

- Export workflow summary as Markdown.
- Export analysis as JSON.
- Copy automation plan to clipboard.
- Add "prompt for coding assistant" export.
- Add "implementation ticket" export.
- Include privacy note in exported artifacts.

### V1 Milestone 10: Privacy and Safety

- Add local-only privacy screen.
- Add "show captured data" panel.
- Add one-click delete all recordings.
- Add per-session delete.
- Add redaction for clipboard metadata, OCR snippets, and screenshots.
- Add setting to avoid storing screenshots permanently.
- Add setting to avoid clipboard previews.
- Add local storage location picker or reveal action.
- Add clear disclosure that automation suggestions are heuristic.

### V1 Milestone 11: Product Polish

- Add recording history search.
- Add session rename.
- Add empty states.
- Add first-run onboarding.
- Add status indicators while analyzing.
- Add failure recovery for missing permissions.
- Add keyboard shortcuts for Record, Stop, Pause, and Export.
- Add app icon.
- Add basic crash-safe session recovery.
- Test against 10 representative workflows.

### V1 Milestone 12: Validation

- Test spreadsheet-to-web-form workflow.
- Test browser admin workflow.
- Test invoice download and rename workflow.
- Test CRM copy/paste workflow.
- Test email triage workflow.
- Test file cleanup workflow.
- Test repeated menu command workflow.
- Test no-permission degraded workflow.
- Test screenshot retention disabled workflow.
- Test delete/export flows.

## V2: Automation Builder and Rich Capture

### V2 Outcomes

- The app moves from "automation plan" to "automation draft."
- The user can generate starter scripts/macros/playbooks locally.
- The app can capture richer browser, file, and application semantics.
- The user can validate, edit, and safely hand off generated automations.

### V2 Milestone 1: Local LLM Integration

- Add optional local model provider abstraction.
- Support Ollama.
- Support MLX or Core ML model backend where practical.
- Keep remote LLM providers disabled by default.
- Add explicit opt-in for any non-local provider.
- Add prompt templates for workflow summarization.
- Add prompt templates for recommendation generation.
- Add evidence-grounded output format.
- Add hallucination guardrails: cite event evidence for every claim.
- Add local model health checks.

### V2 Milestone 2: Browser Semantic Capture

- Add Safari extension or helper where feasible.
- Add Chrome/Chromium extension.
- Capture URL, title, DOM labels, form names, and clicked element selectors.
- Capture submitted form metadata without sensitive values by default.
- Capture repeated pages and route patterns.
- Map browser actions to Playwright selectors.
- Generate Playwright automation draft.
- Add browser permission onboarding.

### V2 Milestone 3: File and Finder Intelligence

- Capture Finder selection metadata.
- Detect file rename/move/copy loops.
- Detect download-folder cleanup workflows.
- Detect PDF/image/spreadsheet batch operations.
- Generate Python or shell script drafts for file workflows.
- Add dry-run preview for generated file scripts.
- Add local sandbox test folder.

### V2 Milestone 4: Spreadsheet Intelligence

- Detect Excel, Numbers, Google Sheets, and CSV workflows.
- Infer repeated row/column transformations.
- Detect copy from one column into forms.
- Detect lookup/merge/cleanup patterns.
- Generate Python/pandas script draft.
- Generate spreadsheet formula suggestions.
- Export a transformation spec.

### V2 Milestone 5: Email and Messaging Workflows

- Detect repetitive message drafting.
- Detect attachment/download/upload loops.
- Detect triage patterns.
- Recommend AppleScript, Shortcuts, rules, or API automation.
- Generate reusable templates.
- Avoid storing message contents by default.

### V2 Milestone 6: Automation Code Generation

- Generate AppleScript drafts.
- Generate Python scripts.
- Generate Playwright scripts.
- Generate Keyboard Maestro macro outlines or importable XML if feasible.
- Generate Zapier/Make setup instructions.
- Generate Shortcuts setup instructions.
- Add editable code preview.
- Add risk warnings for destructive actions.
- Add prerequisite checklist.

### V2 Milestone 7: Validation and Simulation

- Add replay-free validation based on recorded evidence.
- Add script linting where possible.
- Add Playwright dry-run against a test browser profile.
- Add Python dry-run for file workflows.
- Add generated script checklist.
- Add "needs human decision" markers.
- Add confidence and risk badges.

### V2 Milestone 8: Human-in-the-Loop Builder

- Let the user label a repeated cycle.
- Let the user mark sensitive steps.
- Let the user choose the recommended automation target.
- Let the user add credentials/API availability notes.
- Let the user edit generated plan sections.
- Let the user approve script generation.
- Let the user create implementation tasks from the plan.

### V2 Milestone 9: Knowledge Base

- Save workflow patterns locally.
- Compare new recordings to previous workflows.
- Detect recurring automation opportunities.
- Track accepted/rejected recommendations.
- Learn preferred tools locally.
- Add search over past sessions.
- Add "automation backlog" view.

### V2 Milestone 10: Packaging and Distribution

- Create signed macOS app.
- Add notarization.
- Add auto-update channel.
- Add local database migration system.
- Add privacy policy that matches local-first behavior.
- Add onboarding video or sample session.
- Add diagnostics export with sensitive data excluded.

### V2 Milestone 11: Pro Features

- Add configurable capture profiles.
- Add project/workspace organization.
- Add team-safe export with redaction.
- Add local network share or encrypted sync option.
- Add plugin architecture for recommendation providers.
- Add marketplace of automation recipes.
- Add enterprise controls for allowed providers and data retention.

## Architecture Backlog

- Define event schema versioning.
- Define session storage layout.
- Decide JSON vs SQLite transition point.
- Add migration system.
- Add analysis pipeline interfaces.
- Add capture provider interfaces.
- Add recommendation provider interfaces.
- Add privacy policy enforcement at model boundaries.
- Add test fixtures for recorded sessions.
- Add deterministic analysis snapshots.
- Add performance budget for long recordings.
- Add storage cleanup jobs.

## Immediate Build Slice

- [x] Scaffold native macOS SwiftUI app.
- [x] Add Record/Stop UI.
- [x] Capture active app/window samples.
- [x] Capture clipboard metadata changes.
- [x] Capture mouse/keyboard metadata where permission allows.
- [x] Persist sessions to local JSON.
- [x] Generate a first-pass heuristic analysis.
- [x] Show summary, repeated signals, and recommendations.
- [x] Export Markdown plan.
- [x] Add permissions request/status workflow.
- [x] Add screenshot sampling and local OCR.
- [x] Add optional deep logging for raw clipboard text and keystrokes, off by default.
- [x] Add local Ollama setup/status/run controls.
- [x] Rename/package as Automatowl with robot owl branding.
- [x] Add browser/DOM local capture bridge scaffold.
- [x] Add richer cycle detection, workflow steps, time estimates, and evidence digest.
- [x] Add automation draft generator for Playwright, Python, AppleScript, Keyboard Maestro, Zapier, and Shortcuts.
- [x] Add captured-data review actions for redaction, screenshots, and session folder reveal.
- [x] Add structured local LLM prompt contract.
- [x] Add workflow labels and notes.
- [x] Add local automation backlog.
- [x] Add file/Finder evidence detection.
- [x] Add replay-free validation checks.
- [x] Add first-run onboarding checklist.
- [x] Add one-click generated automation draft files.
- [x] Add guided re-recording mode.
- [x] Add local workflow memory and opportunity inbox.
- [x] Add semantic app sampling for Finder selections and recent downloads.
- [x] Add safe local sandbox preview folders.
- [x] Simplify the UI around Record -> Review -> Build.
- [x] Add one primary action button that changes with session state.
- [x] Add recording goal prompt and live coach copy.
- [x] Add evidence quality score.
- [x] Replace dense top-level analysis with recommendation cards.
- [x] Add privacy control center.
- [x] Consolidate build actions into an automation workspace.
- [x] Add new-recording wizard capture packs.
- [x] Add live recording HUD with stop-readiness coaching.
- [x] Add durable opportunity workspaces.
- [x] Add capture-pack defaults for browser/files/spreadsheets/messages/mixed workflows.
- [x] Add Make It Real handoff bundle generation.
- [x] Add automation recipe studio.
- [x] Add local draft readiness test runner.
- [x] Add workflow pattern library matching.
- [x] Add redacted sanitized sharing mode.
- [x] Add automation health dashboard.
- [x] Add editable recipe studio controls.
- [x] Add local sandbox execution for generated drafts.
- [x] Add SQLite migration/catalog foundation.
- [x] Add signing identity status and build-script identity support.
- [x] Add visual evidence browser filters.
- [x] Add session replay view.
- [x] Add automation opportunity scoring.
- [x] Add one-click improve-recording coach.
- [x] Add recipe-to-draft regeneration.
- [x] Add explicit Dry Run, Sandbox Run, and locked Real Run modes.
- [x] Add source/target inference.
- [x] Add built-in demo session.
- [x] Add next-action command center.
- [x] Add similar-recording comparison.
- [x] Add item-level evidence redaction and screenshot deletion.
- [x] Add recipe readiness scoring.
- [x] Add recipe runbook export.
- [x] Add repo smoke-test script for toolchains without XCTest/Swift Testing.
- [x] Fix deep logging privacy override.
- [x] Fix stale Local LLM saves overwriting newer session edits.
- [x] Fix item screenshot deletion leaving OCR sibling evidence behind.
- [x] Make local generated-code tests static/preflight-only by default.
- [x] Unify app alert handling.
- [x] Move screenshot save/OCR work off the main actor.
- [x] Surface autosave failures.
- [x] Add lossy aggregate-store loading.
