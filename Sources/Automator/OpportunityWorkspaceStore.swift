import Foundation

struct OpportunityWorkspaceStore {
    var rootURL: URL

    private var fileURL: URL {
        rootURL.appending(path: "opportunity-workspaces.json")
    }

    func load() throws -> [OpportunityWorkspace] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LossyDecodableArray<OpportunityWorkspace>.self, from: data).elements
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ workspaces: [OpportunityWorkspace]) throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(workspaces.sorted { $0.updatedAt > $1.updatedAt })
        try data.write(to: fileURL, options: [.atomic])
    }
}
