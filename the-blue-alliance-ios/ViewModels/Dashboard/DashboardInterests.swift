import Foundation
import MyTBAKit

/// A team or event the Dashboard looks up, and why.
nonisolated struct DashboardInterest: Hashable {

    enum Reason: Int, Hashable, Comparable {
        case favorite
        case subscribed
        case recentlyViewed

        static func < (lhs: Reason, rhs: Reason) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let key: String
    var reasons: Set<Reason>
    var lastViewed: Date?

    var strongestReason: Reason { reasons.min() ?? .recentlyViewed }

    /// Only viewed, never followed: worth showing while something is happening, not otherwise.
    var isViewedOnly: Bool { reasons == [.recentlyViewed] }

}

/// myTBA favorites and subscriptions, then what the user has opened lately.
nonisolated struct DashboardInterests: Hashable {

    static let viewedWindow: TimeInterval = 7 * 24 * 60 * 60
    static let maxViewedTeams = 5
    static let maxViewedEvents = 3

    var teams: [DashboardInterest]
    var events: [DashboardInterest]

    var isEmpty: Bool { teams.isEmpty && events.isEmpty }

    var isFollowingAnything: Bool { (teams + events).contains { !$0.isViewedOnly } }

    init(teams: [DashboardInterest] = [], events: [DashboardInterest] = []) {
        self.teams = teams
        self.events = events
    }

    /// Views of something already followed only add a reason; the caps count viewed-only keys.
    init(
        favorites: [MyTBAFavorite],
        subscriptions: [MyTBASubscription],
        recentlyViewed: [RecentlyViewedStore.Entry],
        now: Date
    ) {
        var teams = OrderedInterests()
        var events = OrderedInterests()
        let followed =
            favorites.map { ($0.modelType, $0.modelKey, DashboardInterest.Reason.favorite) }
            + subscriptions.map { ($0.modelType, $0.modelKey, DashboardInterest.Reason.subscribed) }
        for (type, key, reason) in followed {
            switch type {
            case .team: teams.follow(key, reason: reason)
            case .event: events.follow(key, reason: reason)
            default: break
            }
        }
        let cutoff = now.addingTimeInterval(-Self.viewedWindow)
        for entry in recentlyViewed.sorted(by: { $0.lastViewed > $1.lastViewed })
        where entry.lastViewed >= cutoff {
            switch entry.kind {
            case .team: teams.view(entry.key, at: entry.lastViewed, limit: Self.maxViewedTeams)
            case .event: events.view(entry.key, at: entry.lastViewed, limit: Self.maxViewedEvents)
            }
        }
        self.init(teams: teams.interests, events: events.interests)
    }

    init(follows: DashboardFeedBuilder.Follows) {
        self.init(
            favorites: follows.teamKeys.map { MyTBAFavorite(modelKey: $0, modelType: .team) }
                + follows.eventKeys.map { MyTBAFavorite(modelKey: $0, modelType: .event) },
            subscriptions: [],
            recentlyViewed: [],
            now: Date()
        )
    }

}

nonisolated private struct OrderedInterests {

    private(set) var interests: [DashboardInterest] = []
    private var indices: [String: Int] = [:]
    private var viewedOnlyCount = 0

    mutating func follow(_ key: String, reason: DashboardInterest.Reason) {
        if let index = indices[key] {
            interests[index].reasons.insert(reason)
        } else {
            indices[key] = interests.count
            interests.append(DashboardInterest(key: key, reasons: [reason]))
        }
    }

    mutating func view(_ key: String, at date: Date, limit: Int) {
        if let index = indices[key] {
            interests[index].reasons.insert(.recentlyViewed)
            interests[index].lastViewed = max(interests[index].lastViewed ?? date, date)
        } else if viewedOnlyCount < limit {
            viewedOnlyCount += 1
            indices[key] = interests.count
            interests.append(
                DashboardInterest(key: key, reasons: [.recentlyViewed], lastViewed: date)
            )
        }
    }

}
