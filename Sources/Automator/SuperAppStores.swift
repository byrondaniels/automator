import Foundation

struct AutomationRecipeStore {
    var rootURL: URL

    private var fileURL: URL {
        rootURL.appending(path: "automation-recipes.json")
    }

    func load() throws -> [AutomationRecipe] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LossyDecodableArray<AutomationRecipe>.self, from: data).elements
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ recipes: [AutomationRecipe]) throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(recipes.sorted { $0.updatedAt > $1.updatedAt })
        try data.write(to: fileURL, options: [.atomic])
    }
}

struct TestRunStore {
    var rootURL: URL

    private var fileURL: URL {
        rootURL.appending(path: "test-runs.json")
    }

    func load() throws -> [TestRunResult] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LossyDecodableArray<TestRunResult>.self, from: data).elements
            .sorted { $0.createdAt > $1.createdAt }
    }

    func save(_ results: [TestRunResult]) throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(results.sorted { $0.createdAt > $1.createdAt })
        try data.write(to: fileURL, options: [.atomic])
    }
}
