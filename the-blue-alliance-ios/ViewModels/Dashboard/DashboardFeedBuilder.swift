import Foundation
import TBAAPI

/// Every fetch is best-effort: a failed request drops its team or event, never the feed.
nonisolated struct DashboardFeedBuilder {

    struct Follows {
        var teamKeys: [String] = []
        var eventKeys: [String] = []

        var isEmpty: Bool { teamKeys.isEmpty && eventKeys.isEmpty }
    }

    struct Context {
        var phase: DashboardPhase
        /// Events for `phase.season`.
        var seasonEvents: [Event]
        var isSignedIn: Bool
        var now: Date = Date()
        var calendar: Calendar = .current
    }

    static let upcomingWindow: TimeInterval = 14 * 24 * 60 * 60
    static let recentWindow: TimeInterval = 48 * 60 * 60
    static let topRankings = 8

    let api: any TBAAPIProtocol

    // MARK: - Loading

    func load(
        interests: DashboardInterests,
        status: AppStatus,
        isSignedIn: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async -> DashboardFeed {
        let currentSeason = status.currentSeason
        let currentEvents = (try? await api.eventsByYear(currentSeason)) ?? []
        let nextEvents: [Event] =
            status.maxSeason > currentSeason
            ? (try? await api.eventsByYear(status.maxSeason)) ?? [] : []

        let phase = DashboardPhase.resolve(
            .init(
                now: now,
                currentSeason: currentSeason,
                maxSeason: status.maxSeason,
                kickoff: status.kickoffDate,
                currentSeasonEvents: currentEvents,
                nextSeasonEvents: nextEvents,
                calendar: calendar
            )
        )
        return await feed(
            interests: interests,
            context: Context(
                phase: phase,
                seasonEvents: phase.season == currentSeason ? currentEvents : nextEvents,
                isSignedIn: isSignedIn,
                now: now,
                calendar: calendar
            )
        )
    }

    func load(
        follows: Follows,
        status: AppStatus,
        isSignedIn: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async -> (phase: DashboardPhase, cards: [DashboardCard]) {
        let feed = await load(
            interests: DashboardInterests(follows: follows),
            status: status,
            isSignedIn: isSignedIn,
            now: now,
            calendar: calendar
        )
        return (feed.phase, DashboardCard.cards(for: feed))
    }

    func build(follows: Follows, context: Context) async -> [DashboardCard] {
        DashboardCard.cards(
            for: await feed(interests: DashboardInterests(follows: follows), context: context)
        )
    }

    func feed(interests: DashboardInterests, context: Context) async -> DashboardFeed {
        // Unstructured handles rather than a task group or async let: see #996.
        let teamHandles = interests.teams.map { interest in
            Task { await team(interest, context: context) }
        }
        let interestedTeamKeys = Set(interests.teams.map(\.key))
        let eventHandles = interests.events.map { interest in
            Task { await event(interest, highlighting: interestedTeamKeys, now: context.now) }
        }

        var teams: [DashboardTeam] = []
        for handle in teamHandles {
            if let team = await handle.value { teams.append(team) }
        }
        var followedEvents: [DashboardEvent] = []
        for handle in eventHandles {
            if let event = await handle.value { followedEvents.append(event) }
        }

        return DashboardFeed(
            phase: context.phase,
            now: context.now,
            isSignedIn: context.isSignedIn,
            interests: interests,
            teams: teams.sorted { $0.rank < $1.rank },
            events: Self.events(followed: followedEvents, teams: teams, now: context.now)
                .sorted { $0.rank < $1.rank },
            thisWeek: Self.eventsThisWeek(
                in: context.seasonEvents,
                now: context.now,
                calendar: context.calendar
            )
        )
    }

    // MARK: - Teams

    private func team(_ interest: DashboardInterest, context: Context) async -> DashboardTeam? {
        let season = context.phase.season
        guard let team = try? await api.team(key: interest.key),
            let events = try? await api.teamEventsByYear(key: interest.key, year: season)
        else { return nil }

        let seasonEvents = events.sorted(by: Self.startOrder)
        let activity = await activity(teamKey: interest.key, events: seasonEvents, now: context.now)
        if interest.isViewedOnly, !activity.isHappening {
            return nil
        }

        let media = try? await api.teamMediaByYear(teamKey: interest.key, year: season)
        return DashboardTeam(
            team: team,
            interest: interest,
            activity: activity,
            seasonEvents: seasonEvents,
            avatarBase64: media?.first { $0.type == .avatar }?.avatarBase64Image
        )
    }

    private func activity(
        teamKey: String,
        events: [Event],
        now: Date
    ) async -> DashboardTeam.Activity {
        let liveHandles = events.filter { Self.isLive($0, now: now) }.map { event in
            Task { await teamAtEvent(teamKey: teamKey, event: event) }
        }
        var live: [DashboardTeamAtEvent] = []
        for handle in liveHandles {
            live.append(await handle.value)
        }
        if let current = Self.currentEvent(live) {
            return .competing(current)
        }

        let ended = events.filter { Self.endedRecently($0, now: now) }
            .max { ($0.endOfEventDay ?? .distantPast) < ($1.endOfEventDay ?? .distantPast) }
        if let ended {
            return .justCompeted(await teamAtEvent(teamKey: teamKey, event: ended))
        }
        if let next = events.first(where: { ($0.startDateParsed ?? .distantPast) > now }) {
            return Self.isUpcoming(next, now: now) ? .upcoming(next) : .later(next)
        }
        if let last = events.last {
            return .seasonOver(lastEvent: last)
        }
        return .noEvents
    }

    private func teamAtEvent(teamKey: String, event: Event) async -> DashboardTeamAtEvent {
        let status = try? await api.teamEventStatus(teamKey: teamKey, eventKey: event.key)
        return DashboardTeamAtEvent(
            event: event,
            status: status,
            nextMatch: await match(key: status?.nextMatchKey),
            lastMatch: await match(key: status?.lastMatchKey)
        )
    }

    private func match(key: String?) async -> Match? {
        guard let key else { return nil }
        return try? await api.match(key: key)
    }

    /// A division and its parent (Einstein, or a divided district championship) overlap. Same
    /// pick as Android's widget: the one with a match left to play, then the parent.
    static func currentEvent(_ candidates: [DashboardTeamAtEvent]) -> DashboardTeamAtEvent? {
        candidates.min { lhs, rhs in
            let lhsHasNext = lhs.status?.nextMatchKey != nil
            let rhsHasNext = rhs.status?.nextMatchKey != nil
            if lhsHasNext != rhsHasNext { return lhsHasNext }
            let lhsIsParent = !lhs.event.divisionKeys.isEmpty
            let rhsIsParent = !rhs.event.divisionKeys.isEmpty
            if lhsIsParent != rhsIsParent { return lhsIsParent }
            return startOrder(lhs.event, rhs.event)
        }
    }

    // MARK: - Events

    private func event(
        _ interest: DashboardInterest,
        highlighting teamKeys: Set<String>,
        now: Date
    ) async -> DashboardEvent? {
        guard let event = try? await api.event(key: interest.key),
            let timing = Self.timing(of: event, now: now)
        else { return nil }

        var rankings: [EventRanking.RankingsPayloadPayload] = []
        var alliances: [EliminationAlliance]?
        if timing != .upcoming {
            rankings = (try? await api.eventRankings(key: event.key))?.rankings ?? []
            alliances = (try? await api.eventAlliances(key: event.key)) ?? nil
        }
        return DashboardEvent(
            event: event,
            timing: timing,
            interest: interest,
            teamKeys: [],
            rankings: Self.highlightRankings(rankings, followedTeamKeys: teamKeys),
            alliances: alliances
        )
    }

    private static func events(
        followed: [DashboardEvent],
        teams: [DashboardTeam],
        now: Date
    ) -> [DashboardEvent] {
        var events = Dictionary(followed.map { ($0.event.key, $0) }) { first, _ in first }
        var attending: [String: [Team]] = [:]
        for team in teams {
            for event in team.seasonEvents {
                guard let timing = timing(of: event, now: now) else { continue }
                attending[event.key, default: []].append(team.team)
                if events[event.key] == nil {
                    events[event.key] = DashboardEvent(
                        event: event,
                        timing: timing,
                        interest: nil,
                        teamKeys: [],
                        rankings: [],
                        alliances: nil
                    )
                }
            }
        }
        return events.values.map { event in
            DashboardEvent(
                event: event.event,
                timing: event.timing,
                interest: event.interest,
                teamKeys: (attending[event.event.key] ?? [])
                    .sorted { $0.teamNumber < $1.teamNumber }
                    .map(\.key),
                rankings: event.rankings,
                alliances: event.alliances
            )
        }
    }

    /// The top of the table plus any followed team's row, in rank order.
    static func highlightRankings(
        _ rankings: [EventRanking.RankingsPayloadPayload],
        followedTeamKeys: Set<String>
    ) -> [EventRanking.RankingsPayloadPayload] {
        let sorted = rankings.sorted { $0.rank < $1.rank }
        var kept = Array(sorted.prefix(topRankings))
        kept += sorted.dropFirst(topRankings).filter { followedTeamKeys.contains($0.teamKey) }
        return kept
    }

    // MARK: - Date rules

    static func startOrder(_ lhs: Event, _ rhs: Event) -> Bool {
        let l = lhs.startDateParsed ?? .distantFuture
        let r = rhs.startDateParsed ?? .distantFuture
        if l != r { return l < r }
        return lhs.key < rhs.key
    }

    static func timing(of event: Event, now: Date) -> DashboardEvent.Timing? {
        if isLive(event, now: now) { return .live }
        if endedRecently(event, now: now) { return .justEnded }
        if isUpcoming(event, now: now) { return .upcoming }
        return nil
    }

    static func isLive(_ event: Event, now: Date) -> Bool {
        guard let start = event.startDateParsed, let end = event.endOfEventDay else { return false }
        return now >= start && now <= end
    }

    static func isUpcoming(_ event: Event, now: Date) -> Bool {
        guard let start = event.startDateParsed else { return false }
        return start > now && start <= now.addingTimeInterval(upcomingWindow)
    }

    static func endedRecently(_ event: Event, now: Date) -> Bool {
        guard let end = event.endOfEventDay else { return false }
        return end < now && end >= now.addingTimeInterval(-recentWindow)
    }

    // Same window as the website's home page: the user's Monday-through-Sunday week.
    static func eventsThisWeek(in events: [Event], now: Date, calendar: Calendar) -> [Event] {
        var weekCalendar = calendar
        weekCalendar.firstWeekday = 2
        guard let week = weekCalendar.dateInterval(of: .weekOfYear, for: now) else { return [] }
        return
            events
            .filter { event in
                guard let start = event.startDateParsed, let end = event.endOfEventDay else {
                    return false
                }
                return start < week.end && end >= week.start
            }
            .sorted { lhs, rhs in
                let l = lhs.startDateParsed ?? .distantFuture
                let r = rhs.startDateParsed ?? .distantFuture
                if l != r { return l < r }
                return lhs.safeShortName.localizedCaseInsensitiveCompare(rhs.safeShortName)
                    == .orderedAscending
            }
    }

}

// MARK: - Ranking

nonisolated extension DashboardTeam {
    /// What the team is doing, then how the user follows it, then how soon (or how recently),
    /// then when the user last opened it, then team number.
    fileprivate var rank: (Int, Int, Double, Double, Int) {
        let order: (group: Int, time: Double) =
            switch activity {
            case .competing(let atEvent):
                (0, atEvent.nextMatch?.startTime.map(Double.init) ?? .greatestFiniteMagnitude)
            case .justCompeted(let atEvent):
                (1, -(atEvent.event.endOfEventDay?.timeIntervalSince1970 ?? 0))
            case .upcoming(let event):
                (2, event.startDateParsed?.timeIntervalSince1970 ?? 0)
            case .later(let event):
                (3, event.startDateParsed?.timeIntervalSince1970 ?? 0)
            case .seasonOver:
                (4, 0)
            case .noEvents:
                (5, 0)
            }
        return (
            order.group,
            interest.strongestReason.rawValue,
            order.time,
            -(interest.lastViewed?.timeIntervalSince1970 ?? 0),
            team.teamNumber
        )
    }
}

nonisolated extension DashboardEvent {
    /// Live, then just ended, then upcoming; followed before attended; more interested teams first.
    fileprivate var rank: (Int, Int, Int, Double, String) {
        let time =
            switch timing {
            case .live, .upcoming: event.startDateParsed?.timeIntervalSince1970 ?? 0
            case .justEnded: -(event.endOfEventDay?.timeIntervalSince1970 ?? 0)
            }
        return (
            timing.rawValue,
            interest?.strongestReason.rawValue ?? .max,
            -teamKeys.count,
            time,
            event.key
        )
    }
}
