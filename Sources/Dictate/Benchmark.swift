import Foundation
import AVFoundation
import Speech

enum Benchmark {
    // One audio path and human reference per line, separated by a tab.
    @MainActor static func run(_ args: [String]) async throws {
        guard let path = args.first else { throw FlowError("Usage: Dictate --benchmark manifest.tsv [locale] [Dictation|Speech] [--install]") }
        let url = URL(fileURLWithPath: path)
        let lines = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
        guard !lines.isEmpty else { throw FlowError("The benchmark manifest is empty.") }
        let locale = Locale(identifier: args.dropFirst().first ?? "en-US")
        let requested = args.dropFirst(2).filter { $0 != "--install" }
        guard requested.count <= 1, requested.allSatisfy({ EngineChoice(rawValue: $0) != nil }) else {
            throw FlowError("Choose Dictation or Speech as the benchmark recognizer.")
        }
        let engines = requested.first.flatMap(EngineChoice.init(rawValue:)).map { [$0] } ?? EngineChoice.allCases
        for choice in engines {
            var edits = 0, count = 0
            for (index, line) in lines.enumerated() {
                let fields = line.split(separator: "\t", maxSplits: 1)
                guard fields.count == 2 else { throw FlowError("Expected audio path and reference on row \(index + 1).") }
                let recognizer = try await Recognizer.make(choice, locale: locale)
                if args.contains("--install"), let request = try await AssetInventory.assetInstallationRequest(supporting: [recognizer.module]) {
                    try await request.downloadAndInstall()
                }
                guard await AssetInventory.status(forModules: [recognizer.module]) == .installed else {
                    throw FlowError("Install the \(choice.rawValue) language model in Dictate before benchmarking.")
                }
                let audio = URL(fileURLWithPath: String(fields[0]), relativeTo: url.deletingLastPathComponent())
                let file = try AVAudioFile(forReading: audio)
                let begin = ContinuousClock.now
                let analyzer = try await SpeechAnalyzer(inputAudioFile: file, modules: [recognizer.module], finishAfterFile: true)
                let text = try await recognizer.read { _ in }
                withExtendedLifetime(analyzer) {}
                let reference = words(String(fields[1]))
                let errors = distance(reference, words(text))
                edits += errors
                count += reference.count
                print("\(choice.rawValue)\trow \(index + 1)\t\(errors) edits\t\(begin.duration(to: .now))")
            }
            print("\(choice.rawValue) WER: \(String(format: "%.2f", 100 * Double(edits) / Double(max(1, count))))% (\(count) reference words)")
        }
    }

    static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func distance(_ reference: [String], _ actual: [String]) -> Int {
        var row = Array(0...actual.count)
        for (i, word) in reference.enumerated() {
            var next = [i + 1]
            for (j, received) in actual.enumerated() {
                next.append(min(row[j] + (word == received ? 0 : 1), next[j] + 1, row[j + 1] + 1))
            }
            row = next
        }
        return row[actual.count]
    }
}
