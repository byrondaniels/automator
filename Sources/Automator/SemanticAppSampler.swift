import AppKit
import Foundation

struct SemanticAppSampler {
    func finderSelection() -> [String] {
        let script = """
        tell application "Finder"
            set selectedItems to selection
            set output to ""
            repeat with selectedItem in selectedItems
                try
                    set output to output & POSIX path of (selectedItem as alias) & linefeed
                end try
            end repeat
            return output
        end tell
        """
        guard let appleScript = NSAppleScript(source: script) else { return [] }
        var error: NSDictionary?
        let result = appleScript.executeAndReturnError(&error)
        guard error == nil else { return [] }
        return (result.stringValue ?? "")
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    func downloadsSnapshot(limit: Int = 6) -> [String] {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads", directoryHint: .isDirectory)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: downloads,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return urls
            .sorted {
                let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return left > right
            }
            .prefix(limit)
            .map(\.lastPathComponent)
    }
}
