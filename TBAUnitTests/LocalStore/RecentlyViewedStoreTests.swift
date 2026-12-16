import Foundation
import Testing

@testable import The_Blue_Alliance

@MainActor
struct RecentlyViewedStoreTests {

    private static func fileURL() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("recently-viewed.json")
    }

    @Test func recordMovesTheKeyToTheFrontAndCountsVisits() {
        let url = Self.fileURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = RecentlyViewedStore(fileURL: url)

        store.record(.team, key: "frc254", at: Date(timeIntervalSince1970: 1))
        store.record(.event, key: "2026casj", at: Date(timeIntervalSince1970: 2))
        store.record(.team, key: "frc254", at: Date(timeIntervalSince1970: 3))

        #expect(store.entries.map(\.key) == ["frc254", "2026casj"])
        #expect(store.entries.first?.viewCount == 2)
        #expect(store.entries.first?.lastViewed == Date(timeIntervalSince1970: 3))
    }

    @Test func keepsOnlyTheMostRecent() {
        let url = Self.fileURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = RecentlyViewedStore(fileURL: url)

        let total = RecentlyViewedStore.maxCount + 5
        for number in 0..<total {
            store.record(.team, key: "frc\(number)")
        }

        #expect(store.entries.count == RecentlyViewedStore.maxCount)
        #expect(store.entries.first?.key == "frc\(total - 1)")
    }

    @Test func persistsAcrossLaunches() async {
        let url = Self.fileURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = RecentlyViewedStore(fileURL: url)

        store.record(.team, key: "frc254", at: Date(timeIntervalSince1970: 1))
        store.record(.event, key: "2026casj", at: Date(timeIntervalSince1970: 2))
        await store.flush()

        #expect(RecentlyViewedStore(fileURL: url).entries == store.entries)
    }

    @Test func clearRemovesEverything() async {
        let url = Self.fileURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = RecentlyViewedStore(fileURL: url)

        store.record(.team, key: "frc254")
        await store.flush()
        store.clear()
        await store.flush()

        #expect(store.entries.isEmpty)
        #expect(RecentlyViewedStore(fileURL: url).entries.isEmpty)
    }

}
