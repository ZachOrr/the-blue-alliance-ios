import Foundation
import Observation

/// Teams and events the user has opened, most recent first. iOS doesn't hand engagement back to
/// apps, so the Dashboard keeps its own record. Lives in the App Group so widgets can read it.
@Observable
final class RecentlyViewedStore {

    nonisolated struct Entry: Codable, Hashable {
        enum Kind: String, Codable, Hashable {
            case team
            case event
        }

        let kind: Kind
        let key: String
        let lastViewed: Date
        let viewCount: Int
    }

    static let maxCount = 50

    private(set) var entries: [Entry]
    @ObservationIgnored private let file: JSONFileStore<[Entry]>

    init(fileURL: URL = RecentlyViewedStore.defaultFileURL) {
        self.file = JSONFileStore(url: fileURL)
        self.entries = file.load() ?? []
    }

    func record(_ kind: Entry.Kind, key: String, at date: Date = Date()) {
        var updated = entries
        let previousCount =
            updated.firstIndex { $0.kind == kind && $0.key == key }
            .map { updated.remove(at: $0).viewCount } ?? 0
        updated.insert(
            Entry(kind: kind, key: key, lastViewed: date, viewCount: previousCount + 1),
            at: 0
        )
        entries = Array(updated.prefix(Self.maxCount))
        file.save(entries)
    }

    func clear() {
        entries = []
        file.delete()
    }

    func flush() async {
        await file.flush()
    }

    // A missing App Group entitlement degrades to device-local history instead of crashing launch.
    nonisolated static var defaultFileURL: URL {
        let base =
            FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: AppGroup.identifier
            )
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("recently-viewed.json")
    }

}
