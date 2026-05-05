import CoreGraphics
import Foundation
import Vision

struct ScreenOCRResult {
    var lines: [String]
    var meaningfulLines: [String]
    var averageConfidence: Float

    var preview: String {
        meaningfulLines
            .prefix(8)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ScreenOCRService {
    func recognizeText(in image: CGImage) -> ScreenOCRResult {
        var recognizedLines: [(text: String, confidence: Float)] = []
        let request = VNRecognizeTextRequest { request, _ in
            guard let observations = request.results as? [VNRecognizedTextObservation] else { return }
            recognizedLines = observations.compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return (candidate.string, candidate.confidence)
            }
        }

        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.012

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return ScreenOCRResult(lines: [], meaningfulLines: [], averageConfidence: 0)
        }

        let highConfidenceLines = recognizedLines
            .filter { $0.confidence >= 0.35 }
            .map(\.text)
            .map(cleanLine)
            .filter { !$0.isEmpty }

        let uniqueLines = Array(NSOrderedSet(array: highConfidenceLines)) as? [String] ?? []
        let meaningfulLines = uniqueLines
            .filter(isMeaningfulLine)
            .sorted { score($0) > score($1) }

        let average = recognizedLines.isEmpty
            ? 0
            : recognizedLines.map(\.confidence).reduce(0, +) / Float(recognizedLines.count)

        return ScreenOCRResult(lines: uniqueLines, meaningfulLines: meaningfulLines, averageConfidence: average)
    }

    private func cleanLine(_ line: String) -> String {
        line
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isMeaningfulLine(_ line: String) -> Bool {
        let value = line.lowercased()
        guard line.count >= 3 else { return false }

        let menuNoise = [
            "file edit view window help",
            "mon may",
            "tue may",
            "wed may",
            "thu may",
            "fri may",
            "sat may",
            "sun may",
            "cookie preferences",
            "chatgpt can make mistakes"
        ]
        if menuNoise.contains(where: { value.contains($0) }) {
            return false
        }

        let tinyChrome = ["file", "edit", "view", "window", "help", "search", "settings", "upgrade"]
        if tinyChrome.contains(value) {
            return false
        }

        return true
    }

    private func score(_ line: String) -> Int {
        let value = line.lowercased()
        var score = min(line.count, 80)
        if value.contains("http://") || value.contains("https://") { score += 80 }
        if value.contains(".json") || value.contains(".csv") || value.contains(".xlsx") { score += 50 }
        if value.contains(".pdf") || value.contains("filename") || value.contains("link") { score += 45 }
        if value.contains("{") || value.contains("}") || value.contains(":") { score += 25 }
        if value.contains("submit") || value.contains("save") || value.contains("download") { score += 20 }
        return score
    }
}
