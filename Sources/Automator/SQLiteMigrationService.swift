import Foundation

struct SQLiteMigrationService {
    var rootURL: URL

    private var databaseURL: URL {
        rootURL.appending(path: "Automatowl.sqlite")
    }

    func ensureDatabase() -> SQLiteMigrationSnapshot {
        do {
            try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
            let sql = """
            PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY,
                applied_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS sessions (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                started_at TEXT NOT NULL,
                json_path TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS opportunity_workspaces (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                status TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS automation_recipes (
                id TEXT PRIMARY KEY,
                source_session_id TEXT NOT NULL,
                title TEXT NOT NULL,
                status TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );
            INSERT OR IGNORE INTO schema_migrations(version, applied_at)
            VALUES (1, datetime('now'));
            """
            let result = runSQLite(sql: sql)
            guard result.exitCode == 0 else {
                return SQLiteMigrationSnapshot(
                    isReady: false,
                    databasePath: databaseURL.path,
                    schemaVersion: 0,
                    status: result.logs.joined(separator: "\n")
                )
            }
            return SQLiteMigrationSnapshot(
                isReady: true,
                databasePath: databaseURL.path,
                schemaVersion: 1,
                status: "SQLite catalog ready. JSON stores remain authoritative during migration."
            )
        } catch {
            return SQLiteMigrationSnapshot(
                isReady: false,
                databasePath: databaseURL.path,
                schemaVersion: 0,
                status: error.localizedDescription
            )
        }
    }

    private func runSQLite(sql: String) -> (exitCode: Int32, logs: [String]) {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sqlite3")
        process.arguments = [databaseURL.path]

        let input = Pipe()
        let output = Pipe()
        let error = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = error

        do {
            try process.run()
            input.fileHandleForWriting.write(Data(sql.utf8))
            input.fileHandleForWriting.closeFile()
            process.waitUntilExit()
        } catch {
            return (127, ["Could not launch sqlite3: \(error.localizedDescription)"])
        }

        let stdout = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: error.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (process.terminationStatus, [stdout, stderr].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    }
}

struct SigningStatusService {
    func inspectCurrentBundle() -> SigningStatusSnapshot {
        let bundleURL = Bundle.main.bundleURL
        let bundleID = Bundle.main.bundleIdentifier ?? "com.localfirst.automatowl"
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/codesign")
        process.arguments = ["-dv", bundleURL.path]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return SigningStatusSnapshot(
                bundleIdentifier: bundleID,
                signingAuthority: "Unavailable",
                isAdHoc: true,
                status: "Could not inspect signature: \(error.localizedDescription)"
            )
        }

        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let authority = output
            .split(separator: "\n")
            .first { $0.contains("Authority=") }
            .map { String($0).replacingOccurrences(of: "Authority=", with: "") }
            ?? "Ad-hoc"
        let isAdHoc = output.contains("Signature=adhoc") || authority == "Ad-hoc"
        return SigningStatusSnapshot(
            bundleIdentifier: bundleID,
            signingAuthority: authority,
            isAdHoc: isAdHoc,
            status: isAdHoc
                ? "Ad-hoc signed. Use Developer ID signing to reduce permission churn."
                : "Developer-signed bundle detected."
        )
    }
}
