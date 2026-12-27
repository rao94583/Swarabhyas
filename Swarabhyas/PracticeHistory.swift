import Foundation
import Observation
import SwarabhyasCore

/// The tracked practice sessions, saved as JSON in Application Support
/// whenever they change. Nil `url` keeps them in memory only (demo mode).
@Observable
final class PracticeHistory {
    private(set) var log = PracticeLog()
    @ObservationIgnored private let url: URL?

    init(url: URL? = PracticeHistory.defaultURL) {
        self.url = url
        guard let url, let data = try? Data(contentsOf: url) else { return }
        do {
            log = try Self.decoder.decode(PracticeLog.self, from: data)
        } catch {
            // Keep the unreadable file rather than overwrite it on the next save.
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("unreadable"))
        }
    }

    static var defaultURL: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true)
            .appendingPathComponent("practice-log.json")
    }

    func add(_ record: PracticeRecord) {
        log.add(record)
        save()
    }

    func remove(id: UUID) {
        log.remove(id: id)
        save()
    }

    func contains(id: UUID) -> Bool { log.records.contains { $0.id == id } }

    private func save() {
        guard let url else { return }
        do {
            try Self.encoder.encode(log).write(to: url, options: .atomic)
        } catch {
            print("Could not save the practice log: \(error)")
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
