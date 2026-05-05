import AppKit
import Foundation

struct RecordingStore {
    var rootURL: URL

    static var live: RecordingStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return RecordingStore(rootURL: base.appending(path: "Automatowl", directoryHint: .isDirectory))
    }

    var sessionsURL: URL {
        rootURL.appending(path: "sessions", directoryHint: .isDirectory)
    }

    func ensureDirectories() throws {
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)
    }

    func save(_ session: WorkflowSession) throws {
        try ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(session)
        try data.write(to: fileURL(for: session.id), options: [.atomic])
    }

    func loadSessions() throws -> [WorkflowSession] {
        try ensureDirectories()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = try FileManager.default.contentsOfDirectory(
            at: sessionsURL,
            includingPropertiesForKeys: nil
        )
        var sessions: [WorkflowSession] = []
        for url in files where url.pathExtension == "json" {
            do {
                let data = try Data(contentsOf: url)
                sessions.append(try decoder.decode(WorkflowSession.self, from: data))
            } catch {
                let quarantineURL = url.deletingPathExtension().appendingPathExtension("invalid.json")
                try? FileManager.default.moveItem(at: url, to: quarantineURL)
                NSLog("Automatowl could not decode session \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return sessions.sorted { $0.startedAt > $1.startedAt }
    }

    func delete(_ session: WorkflowSession) throws {
        let url = fileURL(for: session.id)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let directory = sessionDirectoryURL(for: session.id)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func fileURL(for id: UUID) -> URL {
        sessionsURL.appending(path: "\(id.uuidString).json")
    }

    func sessionDirectoryURL(for id: UUID) -> URL {
        sessionsURL.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    func screenshotsDirectoryURL(for id: UUID) -> URL {
        sessionDirectoryURL(for: id).appending(path: "screenshots", directoryHint: .isDirectory)
    }

    func deleteScreenshots(for sessionID: UUID) throws {
        let directory = screenshotsDirectoryURL(for: sessionID)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func saveScreenshot(_ image: CGImage, sessionID: UUID, timestamp: Date) throws -> URL {
        let directory = screenshotsDirectoryURL(for: sessionID)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let fileName = "screenshot-\(Self.fileSafeTimestamp(timestamp)).png"
        let url = directory.appending(path: fileName)
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: [.atomic])
        return url
    }

    private static func fileSafeTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
    }
}
