import Foundation
import TBAAPI
import TBAUtils

/// Turns a card into the table section and rows that draw it.
enum DashboardRows {

    static let thisWeekLimit = 10

    static func rows(for card: DashboardCard, now: Date) -> (DashboardSection, [DashboardItem]) {
        switch card {
        case .teamAtEvent(let hero):
            return heroRows(hero)
        case .followedEventLive(let live):
            return liveRows(live)
        case .upNext(let upNext):
            let section = DashboardSection(id: "upNext", title: "Up Next")
            return (section, upNextRows(upNext, now: now))
        case .recentResults(let recent):
            let section = DashboardSection(id: "recent", title: "Recent Results")
            return (
                section,
                recent.entries.map { .match($0.match, event: $0.event, teamKey: $0.team.key) }
            )
        case .thisWeekEvents(let week):
            let section = DashboardSection(id: "thisWeek", title: "This Week")
            var items: [DashboardItem] = week.events.prefix(thisWeekLimit).map {
                .event($0, teamKey: nil)
            }
            if week.events.count > thisWeekLimit {
                items.append(
                    .link(
                        id: "thisWeek-more",
                        title: "See all \(week.events.count) events",
                        tab: .events
                    )
                )
            }
            return (section, items)
        case .season(let phase):
            let section = DashboardSection(id: "season", title: "\(phase.season) Season")
            let (viewModel, tab) = seasonViewModel(for: phase, now: now)
            return (section, [.season(viewModel, tab: tab)])
        case .getStarted(let signedIn):
            let section = DashboardSection(id: "getStarted", title: nil)
            let viewModel = DashboardMessageViewModel(
                title: "Follow your teams",
                body: signedIn
                    ? "Favorite teams and events in myTBA and they'll show up here."
                    : "Sign in to myTBA and favorite teams and events to see them here.",
                buttonTitle: signedIn ? "Open myTBA" : "Sign In"
            )
            return (section, [.message(id: section.id, viewModel, tab: .myTBA)])
        }
    }

    // MARK: - Cards

    private static func heroRows(_ hero: TeamAtEventCard) -> (DashboardSection, [DashboardItem]) {
        let section = DashboardSection(
            id: "hero-\(hero.team.key)-\(hero.event.key)",
            title: "Competing Now"
        )
        var items: [DashboardItem] = [.teamHeader(hero)]

        var stats: [DashboardStat] = []
        if let ranking = hero.status?.qual?.ranking, let rank = ranking.rank {
            let total = hero.status?.qual?.numTeams.map { " of \($0)" } ?? ""
            stats.append(DashboardStat(title: "Rank\(total)", value: "\(rank)\(rank.suffix)"))
            if let record = ranking.record {
                stats.append(
                    DashboardStat(
                        title: "Record",
                        value: "\(record.wins)-\(record.losses)-\(record.ties)"
                    )
                )
            }
        }
        if let alliance = hero.status?.alliance {
            stats.append(
                DashboardStat(
                    title: "Alliance \(alliance.number)",
                    value: alliance.pick == 0 ? "Captain" : "Pick \(alliance.pick)"
                )
            )
        }
        if let pit = hero.status?.pitLocation, !pit.isEmpty {
            stats.append(DashboardStat(title: "Pit", value: pit))
        }
        if !stats.isEmpty {
            items.append(.stats(id: section.id, stats))
        }

        if let next = hero.nextMatch {
            items.append(.caption(id: "\(section.id)-next", "Next match"))
            items.append(.match(next, event: hero.event, teamKey: hero.team.key))
        }
        if let last = hero.lastMatch {
            items.append(.caption(id: "\(section.id)-last", "Last match"))
            items.append(.match(last, event: hero.event, teamKey: hero.team.key))
        }
        return (section, items)
    }

    private static func liveRows(_ live: EventLiveCard) -> (DashboardSection, [DashboardItem]) {
        let section = DashboardSection(id: "live-\(live.event.key)", title: "Happening Now")
        var items: [DashboardItem] = [.event(live.event, teamKey: nil)]
        if !live.rankings.isEmpty {
            items.append(.caption(id: "\(section.id)-rankings", "Rankings"))
            items += live.rankings.map {
                .ranking(
                    $0,
                    event: live.event,
                    highlighted: live.followedTeamKeys.contains($0.teamKey)
                )
            }
        }
        if let alliances = live.alliances, !alliances.isEmpty {
            items.append(
                .detail(id: section.id, title: "Alliances", value: "\(alliances.count) selected")
            )
        }
        return (section, items)
    }

    // MARK: - View models

    // Followed teams headed to the same event share one row.
    private static func upNextRows(_ upNext: UpNextCard, now: Date) -> [DashboardItem] {
        var order: [EventKey] = []
        var grouped: [EventKey: (event: Event, teams: [Team])] = [:]
        for entry in upNext.entries {
            if grouped[entry.event.key] == nil {
                order.append(entry.event.key)
                grouped[entry.event.key] = (entry.event, [])
            }
            if let team = entry.team {
                grouped[entry.event.key]?.teams.append(team)
            }
        }
        return order.compactMap { key in
            guard let (event, teams) = grouped[key] else { return nil }
            let start = event.startDateParsed
            let who: String? = {
                switch teams.count {
                case 0: return nil
                case 1: return "\(teams[0].teamNumber) \(teams[0].displayNickname)"
                default: return teams.map { String($0.teamNumber) }.joined(separator: ", ")
                }
            }()
            let viewModel = DashboardUpNextViewModel(
                month: start?.formatted(monthStyle) ?? "",
                day: start?.formatted(dayStyle) ?? "",
                name: event.safeShortName,
                detail: [who, event.locationString].compactMap { $0 }.joined(separator: " · "),
                relative: start.map { relative(to: $0, from: now) }
            )
            return .upNext(event: event, teamKeys: teams.map(\.key), viewModel)
        }
    }

    private static func seasonViewModel(for phase: DashboardPhase, now: Date) -> (
        DashboardSeasonViewModel, RootType?
    ) {
        switch phase {
        case .offseason(let season):
            return (
                DashboardSeasonViewModel(
                    headline: "Offseason",
                    title: "The \(season) season is a wrap",
                    subtitle: "Kickoff for \(season + 1) is coming.",
                    progress: nil,
                    isTappable: false
                ), nil
            )
        case .preKickoff(let season, let kickoff):
            return (
                DashboardSeasonViewModel(
                    headline: countdown(to: kickoff, from: now),
                    title: "until \(season) Kickoff",
                    subtitle: kickoff.formatted(kickoffStyle),
                    progress: nil,
                    isTappable: false
                ), nil
            )
        case .kickoff(let season, let kickoff):
            return (
                DashboardSeasonViewModel(
                    headline: "Kickoff",
                    title: "The \(season) season starts now",
                    subtitle: kickoff.formatted(kickoffStyle),
                    progress: nil,
                    isTappable: false
                ), nil
            )
        case .buildSeason(let season, let firstEventStart):
            guard let firstEventStart else {
                return (
                    DashboardSeasonViewModel(
                        headline: "Build season",
                        title: "\(season) events haven't been scheduled yet",
                        subtitle: nil,
                        progress: nil,
                        isTappable: true
                    ), .events
                )
            }
            return (
                DashboardSeasonViewModel(
                    headline: countdown(to: firstEventStart, from: now),
                    title: "until the first \(season) events",
                    subtitle: "Week 1 starts \(firstEventStart.formatted(eventDayStyle)).",
                    progress: nil,
                    isTappable: true
                ), .events
            )
        case .competition(let season, let week, let weekLabel, let totalWeeks):
            return (
                DashboardSeasonViewModel(
                    headline: weekLabel,
                    title: "\(season) competition season",
                    subtitle: "See this week's events.",
                    progress: totalWeeks > 0 ? Double(week + 1) / Double(totalWeeks) : nil,
                    isTappable: true
                ), .events
            )
        case .championship:
            return (
                DashboardSeasonViewModel(
                    headline: "Championship",
                    title: "FIRST Championship is live",
                    subtitle: "Divisions and Einstein.",
                    progress: nil,
                    isTappable: true
                ), .events
            )
        }
    }

    // MARK: - Dates

    private static func countdown(to date: Date, from now: Date) -> String {
        let days = daysUntil(date, from: now)
        return days == 1 ? "1 day" : "\(days) days"
    }

    private static func relative(to date: Date, from now: Date) -> String {
        switch daysUntil(date, from: now) {
        case ..<1: return "Today"
        case 1: return "Tomorrow"
        case let days: return "In \(days) days"
        }
    }

    // Kickoff is an instant and event dates are UTC calendar days, so compare calendar days:
    // the user's today against the date's own day.
    private static func daysUntil(_ date: Date, from now: Date) -> Int {
        let calendar = Calendar.utc
        let today = calendar.date(
            from: Calendar.current.dateComponents([.year, .month, .day], from: now)
        )!
        let target = calendar.date(
            from: calendar.dateComponents([.year, .month, .day], from: date)
        )!
        return calendar.dateComponents([.day], from: today, to: target).day ?? 0
    }

    private static let monthStyle = Date.FormatStyle(timeZone: .gmt).month(.abbreviated)
    private static let dayStyle = Date.FormatStyle(timeZone: .gmt).day()
    private static let eventDayStyle = Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day()
    private static let kickoffStyle = Date.FormatStyle().weekday(.wide).month(.abbreviated).day()
        .hour().minute()

}
