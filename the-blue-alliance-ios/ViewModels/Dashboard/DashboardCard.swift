import Foundation
import TBAAPI

/// One card on the Dashboard, in the order they're shown.
nonisolated enum DashboardCard: Hashable {
    case teamAtEvent(TeamAtEventCard)
    case followedEventLive(EventLiveCard)
    case upNext(UpNextCard)
    case recentResults(RecentResultsCard)
    case thisWeekEvents(ThisWeekEventsCard)
    case season(DashboardPhase)
    case getStarted(signedIn: Bool)
}

nonisolated struct TeamAtEventCard: Hashable {
    let team: Team
    let event: Event
    let status: TeamEventStatus?
    let nextMatch: Match?
    let lastMatch: Match?
    /// The team's avatar for the season, base64 PNG as the API sends it.
    let avatarBase64: String?
}

/// A followed event in progress: the top of the rankings plus any followed teams' rows.
nonisolated struct EventLiveCard: Hashable {
    let event: Event
    let rankings: [EventRanking.RankingsPayloadPayload]
    let followedTeamKeys: Set<String>
    let alliances: [EliminationAlliance]?
}

nonisolated struct UpNextCard: Hashable {
    struct Entry: Hashable {
        /// `nil` when the entry is a followed event rather than a followed team's event.
        let team: Team?
        let event: Event
    }
    let entries: [Entry]
}

nonisolated struct RecentResultsCard: Hashable {
    struct Entry: Hashable {
        let team: Team
        let event: Event
        let match: Match
    }
    let entries: [Entry]
}

nonisolated struct ThisWeekEventsCard: Hashable {
    let events: [Event]
}

nonisolated extension DashboardCard {

    /// The card layout predates the feed; it shows followed teams and events only.
    static func cards(for feed: DashboardFeed) -> [DashboardCard] {
        var heroes: [TeamAtEventCard] = []
        var upNext: [UpNextCard.Entry] = []
        var recent: [RecentResultsCard.Entry] = []
        for team in feed.teams where !team.interest.isViewedOnly {
            switch team.activity {
            case .competing(let atEvent):
                heroes.append(
                    TeamAtEventCard(
                        team: team.team,
                        event: atEvent.event,
                        status: atEvent.status,
                        nextMatch: atEvent.nextMatch,
                        lastMatch: atEvent.lastMatch,
                        avatarBase64: team.avatarBase64
                    )
                )
            case .justCompeted(let atEvent):
                if let match = atEvent.lastMatch {
                    recent.append(.init(team: team.team, event: atEvent.event, match: match))
                }
            case .upcoming, .later, .seasonOver, .noEvents:
                break
            }
            upNext += team.seasonEvents
                .filter { DashboardFeedBuilder.isUpcoming($0, now: feed.now) }
                .map { UpNextCard.Entry(team: team.team, event: $0) }
        }

        let followedTeamKeys = Set(
            feed.interests.teams.filter { !$0.isViewedOnly }.map(\.key)
        )
        let followedEvents = feed.events.filter { $0.interest?.isViewedOnly == false }
        upNext += followedEvents.filter { $0.timing == .upcoming }
            .map { UpNextCard.Entry(team: nil, event: $0.event) }

        var cards = heroes.map(DashboardCard.teamAtEvent)
        cards += followedEvents.filter { $0.timing == .live }
            .sorted { DashboardFeedBuilder.startOrder($0.event, $1.event) }
            .map {
                .followedEventLive(
                    EventLiveCard(
                        event: $0.event,
                        rankings: $0.rankings,
                        followedTeamKeys: followedTeamKeys,
                        alliances: $0.alliances
                    )
                )
            }
        if !upNext.isEmpty {
            let sorted = upNext.sorted { DashboardFeedBuilder.startOrder($0.event, $1.event) }
            cards.append(.upNext(UpNextCard(entries: sorted)))
        }
        if !recent.isEmpty {
            let sorted = recent.sorted { ($0.match.time ?? 0) > ($1.match.time ?? 0) }
            cards.append(.recentResults(RecentResultsCard(entries: sorted)))
        }
        if !feed.thisWeek.isEmpty {
            cards.append(.thisWeekEvents(ThisWeekEventsCard(events: feed.thisWeek)))
        }
        cards.append(.season(feed.phase))
        if !feed.interests.isFollowingAnything {
            cards.append(.getStarted(signedIn: feed.isSignedIn))
        }
        return cards
    }

}
