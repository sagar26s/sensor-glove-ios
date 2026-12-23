import Foundation
import Combine

/// Persistent message log, newest first, capped at 500 entries.
final class MessageLogStore: ObservableObject {
    private static let capacity = 500

    @Published private(set) var entries: [LogEntry] = []
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? MessageLogStore.defaultFileURL()
        load()
    }

    func append(_ entry: LogEntry) {
        var updated = entries
        let index = updated.firstIndex { $0.date <= entry.date } ?? updated.endIndex
        updated.insert(entry, at: index)
        if updated.count > MessageLogStore.capacity {
            updated.removeLast(updated.count - MessageLogStore.capacity)
        }
        entries = updated
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("message_log.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([LogEntry].self, from: data) else { return }
        let sorted = decoded.sorted { $0.date > $1.date }
        entries = Array(sorted.prefix(MessageLogStore.capacity))
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try encoder.encode(entries)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("MessageLogStore: save failed: \(error)")
        }
    }
}
