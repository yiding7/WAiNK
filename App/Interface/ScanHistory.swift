import Foundation
import Combine
import OSLog

enum Discovery: Codable, Equatable {
    case vehicle(ScanResult)
    case landmark(Landmark)

    var title: String {
        switch self {
        case .vehicle(let result): result.displayTitle
        case .landmark(let place): place.name.display
        }
    }
}

struct ScanEntry: Codable, Equatable, Identifiable {
    let id: UUID
    let date: Date
    let discovery: Discovery
}

@MainActor final class ScanHistory: ObservableObject {
    @Published private(set) var entries: [ScanEntry]
    private let file: URL
    private let log = Logger(subsystem: "app.waink.scanner", category: "history")

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("scan-history.json")) {
        self.file = file
        do {
            entries = try JSONDecoder().decode([ScanEntry].self, from: Data(contentsOf: file))
        } catch {
            entries = []
            if (error as NSError).code != NSFileReadNoSuchFileError {
                log.error("Could not read scan history: \(error.localizedDescription)")
            }
        }
    }

    func record(_ item: Discovery) {
        if case .vehicle(let vehicle) = item, !vehicle.identified { return }
        entries.insert(ScanEntry(id: UUID(), date: Date(), discovery: item), at: 0)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(entries).write(to: file, options: .atomic)
        } catch {
            log.error("Could not save scan history: \(error.localizedDescription)")
        }
    }
}
