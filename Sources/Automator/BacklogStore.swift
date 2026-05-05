import Foundation

struct BacklogStore {
    var rootURL: URL

    static var live: BacklogStore {
        BacklogStore(rootURL: RecordingStore.live.rootURL)
    }

    private var fileURL: URL {
        rootURL.appending(path: "automation-backlog.json")
    }

    func load() throws -> [BacklogItem] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LossyDecodableArray<BacklogItem>.self, from: data).elements
            .sorted { $0.createdAt > $1.createdAt }
    }

    func save(_ items: [BacklogItem]) throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(items.sorted { $0.createdAt > $1.createdAt })
        try data.write(to: fileURL, options: [.atomic])
    }
}
