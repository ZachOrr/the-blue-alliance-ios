import Foundation
import TBAAPI

/// What's relevant to the user at one moment, ranked, with no presentation decisions.
nonisolated struct DashboardFeed: Hashable {

    let phase: DashboardPhase
    let now: Date
    let isSignedIn: Bool
    let interests: DashboardInterests
    /// Most relevant first. Viewed-only teams are dropped unless `activity.isHappening`.
    let teams: [DashboardTeam]
    /// Followed or viewed events, plus events the teams above are at, just left, or start soon.
    /// Most relevant first.
    let events: [DashboardEvent]
    /// Every event in `phase.season` overlapping this Monday through Sunday.
    let thisWeek: [Event]

}

nonisolated struct DashboardTeam: Hashable {

    enum Activity: Hashable {
        case competing(DashboardTeamAtEvent)
        /// Ended within `DashboardFeedBuilder.recentWindow`.
        case justCompeted(DashboardTeamAtEvent)
        /// Starts within `DashboardFeedBuilder.upcomingWindow`.
        case upcoming(Event)
        case later(Event)
        case seasonOver(lastEvent: Event)
        case noEvents

        var isHappening: Bool {
            switch self {
            case .competing, .justCompeted, .upcoming: true
            case .later, .seasonOver, .noEvents: false
            }
        }
    }

    let team: Team
    let interest: DashboardInterest
    let activity: Activity
    /// The team's events in the feed's season, by start date.
    let seasonEvents: [Event]
    let avatarBase64: String?

}

nonisolated struct DashboardTeamAtEvent: Hashable {

    enum Stage: Hashable {
        case notStarted
        case qualifying
        /// Waiting on alliance selection, or not picked.
        case qualsComplete
        case playoffs
        case eliminated
        case won
    }

    let event: Event
    let status: TeamEventStatus?
    let nextMatch: Match?
    let lastMatch: Match?

    var stage: Stage {
        switch status?.playoff?.status {
        case .won: return .won
        case .eliminated: return .eliminated
        case .playing: return .playoffs
        case nil: break
        }
        switch status?.qual?.status {
        case "completed"?: return .qualsComplete
        case "playing"?: return .qualifying
        default: return lastMatch == nil ? .notStarted : .qualifying
        }
    }

}

nonisolated struct DashboardEvent: Hashable {

    enum Timing: Int, Hashable, Comparable {
        case live
        case justEnded
        case upcoming

        static func < (lhs: Timing, rhs: Timing) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let event: Event
    let timing: Timing
    /// `nil` when the event is here only because interested teams are attending.
    let interest: DashboardInterest?
    /// Interested teams attending, by team number.
    let teamKeys: [String]
    /// The top of the table plus interested teams' rows. Loaded only for followed or viewed
    /// events that are live or just ended.
    let rankings: [EventRanking.RankingsPayloadPayload]
    let alliances: [EliminationAlliance]?

}
