import Foundation
import TBAAPI
import Testing

@testable import The_Blue_Alliance

@MainActor
struct DashboardRowsTests {

    private static let now = APIFixtures.date("2026-03-20T15:00:00Z")
    private static let live = APIFixtures.event(
        key: "2026wk3",
        startDate: "2026-03-19",
        endDate: "2026-03-21",
        week: 2,
        name: "Kearsley"
    )
    private static let nextWeek = APIFixtures.event(
        key: "2026wk4",
        startDate: "2026-03-26",
        endDate: "2026-03-28",
        week: 3,
        name: "California Northern"
    )

    @Test func hero_headerStatsAndCaptionedMatches() {
        let hero = TeamAtEventCard(
            team: APIFixtures.team(254, nickname: "The Cheesy Poofs"),
            event: Self.live,
            status: TeamEventStatus(
                qual: .init(
                    numTeams: 41,
                    ranking: .init(record: .init(losses: 1, wins: 11, ties: 0), rank: 2)
                ),
                alliance: .init(number: 1, pick: 0),
                pitLocation: "B2"
            ),
            nextMatch: APIFixtures.match(key: "2026wk3_qm40", matchNumber: 40),
            lastMatch: APIFixtures.match(key: "2026wk3_qm31", matchNumber: 31),
            avatarBase64: nil
        )
        let (section, items) = DashboardRows.rows(for: .teamAtEvent(hero), now: Self.now)

        #expect(section.title == "Competing Now")
        guard case .stats(_, let stats)? = items.dropFirst().first else {
            Issue.record("Expected a stats row after the header, got \(items)")
            return
        }
        #expect(stats.map(\.title) == ["Rank of 41", "Record", "Alliance 1", "Pit"])
        #expect(stats.map(\.value) == ["2nd", "11-1-0", "Captain", "B2"])
        #expect(items.count == 6)
        if case .caption(_, let caption) = items[2] { #expect(caption == "Next match") }
        if case .caption(_, let caption) = items[4] { #expect(caption == "Last match") }
    }

    @Test func upNext_groupsTeamsHeadedToTheSameEvent() {
        let card = UpNextCard(entries: [
            .init(team: APIFixtures.team(254, nickname: "The Cheesy Poofs"), event: Self.nextWeek),
            .init(team: APIFixtures.team(1678, nickname: "Citrus Circuits"), event: Self.nextWeek),
            .init(team: nil, event: Self.live),
        ])
        let (_, items) = DashboardRows.rows(for: .upNext(card), now: Self.now)

        #expect(items.count == 2)
        guard case .upNext(let event, let teamKeys, let viewModel)? = items.first else {
            Issue.record("Expected an up-next row, got \(items)")
            return
        }
        #expect(event.key == "2026wk4")
        #expect(teamKeys == ["frc254", "frc1678"])
        #expect(viewModel.month == "Mar")
        #expect(viewModel.day == "26")
        #expect(viewModel.detail == "254, 1678")
        #expect(viewModel.relative == "In 6 days")
    }

    @Test func upNext_singleTeamShowsItsNickname() {
        let card = UpNextCard(entries: [
            .init(team: APIFixtures.team(254, nickname: "The Cheesy Poofs"), event: Self.nextWeek)
        ])
        let (_, items) = DashboardRows.rows(for: .upNext(card), now: Self.now)
        guard case .upNext(_, let teamKeys, let viewModel)? = items.first else { return }
        #expect(teamKeys == ["frc254"])
        #expect(viewModel.detail == "254 The Cheesy Poofs")
    }

    @Test func season_countsDownToKickoffInDays() {
        let kickoff = APIFixtures.date("2027-01-09T17:00:00Z")
        let (_, items) = DashboardRows.rows(
            for: .season(.preKickoff(season: 2027, kickoff: kickoff)),
            now: APIFixtures.date("2026-12-01T17:00:00Z")
        )
        guard case .season(let viewModel, let tab)? = items.first else { return }
        #expect(viewModel.headline == "39 days")
        #expect(viewModel.title == "until 2027 Kickoff")
        #expect(tab == nil)
    }

    @Test func season_competitionShowsWeekAndProgress() {
        let (section, items) = DashboardRows.rows(
            for: .season(.competition(season: 2026, week: 2, weekLabel: "Week 3", totalWeeks: 6)),
            now: Self.now
        )
        #expect(section.title == "2026 Season")
        guard case .season(let viewModel, let tab)? = items.first else { return }
        #expect(viewModel.headline == "Week 3")
        #expect(viewModel.progress == 0.5)
        #expect(tab == .events)
    }

    @Test func thisWeek_capsTheListWithASeeAllRow() {
        let events = (1...12).map {
            APIFixtures.event(key: "2026e\($0)", startDate: "2026-03-19", endDate: "2026-03-21")
        }
        let (_, items) = DashboardRows.rows(
            for: .thisWeekEvents(ThisWeekEventsCard(events: events)),
            now: Self.now
        )
        #expect(items.count == DashboardRows.thisWeekLimit + 1)
        #expect(items.last == .link(id: "thisWeek-more", title: "See all 12 events", tab: .events))
    }

    @Test func getStarted_offersSignInWhenSignedOut() {
        let (_, signedOut) = DashboardRows.rows(for: .getStarted(signedIn: false), now: Self.now)
        guard case .message(_, let viewModel, let tab)? = signedOut.first else { return }
        #expect(viewModel.buttonTitle == "Sign In")
        #expect(tab == .myTBA)

        let (_, signedIn) = DashboardRows.rows(for: .getStarted(signedIn: true), now: Self.now)
        guard case .message(_, let viewModel, _)? = signedIn.first else { return }
        #expect(viewModel.buttonTitle == "Open myTBA")
    }

}
