import Foundation
import MyTBAKit
import Testing

@testable import The_Blue_Alliance

@MainActor
struct DashboardInterestsTests {

    private static let now = APIFixtures.date("2026-03-20T15:00:00Z")

    private static func viewed(
        _ kind: RecentlyViewedStore.Entry.Kind,
        _ key: String,
        hoursAgo: Double
    ) -> RecentlyViewedStore.Entry {
        .init(kind: kind, key: key, lastViewed: now.addingTimeInterval(-hoursAgo * 3600), viewCount: 1)
    }

    @Test func followsComeFirstAndShareReasons() {
        let interests = DashboardInterests(
            favorites: [
                MyTBAFavorite(modelKey: "frc254", modelType: .team),
                MyTBAFavorite(modelKey: "2026casj", modelType: .event),
                MyTBAFavorite(modelKey: "2026casj_qm1", modelType: .match),
            ],
            subscriptions: [
                MyTBASubscription(modelKey: "frc1678", modelType: .team, notifications: []),
                MyTBASubscription(modelKey: "frc254", modelType: .team, notifications: [.upcomingMatch]),
            ],
            recentlyViewed: [Self.viewed(.team, "frc254", hoursAgo: 2)],
            now: Self.now
        )

        #expect(interests.teams.map(\.key) == ["frc254", "frc1678"])
        #expect(interests.teams.first?.reasons == [.favorite, .subscribed, .recentlyViewed])
        #expect(interests.teams.first?.lastViewed == Self.now.addingTimeInterval(-7200))
        #expect(interests.teams.last?.strongestReason == .subscribed)
        #expect(interests.events.map(\.key) == ["2026casj"])
        #expect(interests.isFollowingAnything)
    }

    @Test func viewsAddRecentKeysUpToTheCaps() {
        let teams = (1...8).map { Self.viewed(.team, "frc\($0)", hoursAgo: Double($0)) }
        let events = (1...5).map { Self.viewed(.event, "2026e\($0)", hoursAgo: Double($0)) }
        let stale = Self.viewed(.team, "frc9999", hoursAgo: 24 * 8)

        let interests = DashboardInterests(
            favorites: [],
            subscriptions: [],
            recentlyViewed: [stale] + teams.reversed() + events,
            now: Self.now
        )

        #expect(interests.teams.map(\.key) == ["frc1", "frc2", "frc3", "frc4", "frc5"])
        #expect(interests.events.map(\.key) == ["2026e1", "2026e2", "2026e3"])
        #expect(interests.teams.allSatisfy { $0.isViewedOnly })
        #expect(!interests.isFollowingAnything)
    }

    @Test func viewsOfFollowedTeamsDontCountTowardTheCap() {
        let interests = DashboardInterests(
            favorites: (1...5).map { MyTBAFavorite(modelKey: "frc\($0)", modelType: .team) },
            subscriptions: [],
            recentlyViewed: (1...7).map { Self.viewed(.team, "frc\($0)", hoursAgo: Double($0)) },
            now: Self.now
        )
        #expect(interests.teams.map(\.key) == (1...7).map { "frc\($0)" })
    }

    @Test func followsDeduplicate() {
        let interests = DashboardInterests(follows: .init(teamKeys: ["frc254", "frc254"]))
        #expect(interests.teams.map(\.key) == ["frc254"])
    }

}
