import Foundation

struct WorkflowMemoryStore {
    var rootURL: URL

    private var fileURL: URL {
        rootURL.appending(path: "workflow-memory.json")
    }

    func load() throws -> [WorkflowMemoryItem] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LossyDecodableArray<WorkflowMemoryItem>.self, from: data).elements
            .sorted { $0.lastSeenAt > $1.lastSeenAt }
    }

    func save(_ items: [WorkflowMemoryItem]) throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(items.sorted { $0.lastSeenAt > $1.lastSeenAt })
        try data.write(to: fileURL, options: [.atomic])
    }
}
