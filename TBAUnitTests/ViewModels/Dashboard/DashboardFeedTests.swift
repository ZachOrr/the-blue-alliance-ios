import Foundation
import TBAAPI
import Testing

@testable import The_Blue_Alliance

@MainActor
struct DashboardFeedTests {

    // Friday afternoon of Week 3, 2026.
    private static let now = APIFixtures.date("2026-03-20T15:00:00Z")

    private static let live = APIFixtures.event(key: "2026wk3", startDate: "2026-03-19", endDate: "2026-03-21", week: 2)
    private static let justEnded = APIFixtures.event(key: "2026wk3b", startDate: "2026-03-17", endDate: "2026-03-18", week: 2)
    private static let lastWeek = APIFixtures.event(key: "2026wk2", startDate: "2026-03-12", endDate: "2026-03-14", week: 1)
    private static let nextWeek = APIFixtures.event(key: "2026wk4", startDate: "2026-03-26", endDate: "2026-03-28", week: 3)
    private static let champs = APIFixtures.event(key: "2026cur", eventType: .championshipDivision, startDate: "2026-04-29", endDate: "2026-05-02")

    private static func context() -> DashboardFeedBuilder.Context {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        return .init(
            phase: .competition(season: 2026, week: 2, weekLabel: "Week 3", totalWeeks: 6),
            seasonEvents: [live, justEnded, lastWeek, nextWeek, champs],
            isSignedIn: true,
            now: now,
            calendar: utc
        )
    }

    /// 254 is competing, 118 won yesterday, 1678 starts next week, 604 waits for Championship,
    /// and 971 is done for the season.
    private static func makeAPI() -> MockTBAAPI {
        let api = MockTBAAPI()
        api.teamsByKey = [254, 118, 1678, 604, 971].reduce(into: [:]) { teams, number in
            teams["frc\(number)"] = APIFixtures.team(number)
        }
        api.teamEventsByTeam = [
            "frc254": [live, champs],
            "frc118": [justEnded],
            "frc1678": [lastWeek, nextWeek],
            "frc604": [champs],
            "frc971": [lastWeek],
        ]
        api.teamEventStatuses = [
            "frc254@2026wk3": APIFixtures.status(nextMatchKey: "2026wk3_qm40", lastMatchKey: "2026wk3_qm31", qualStatus: "playing"),
            "frc118@2026wk3b": APIFixtures.status(lastMatchKey: "2026wk3b_f1m2", qualStatus: "completed", playoffStatus: .won),
        ]
        api.matchesByKey = [
            "2026wk3_qm40": APIFixtures.match(key: "2026wk3_qm40", matchNumber: 40, red: ["frc254"], predictedTime: 1_774_020_000),
            "2026wk3_qm31": APIFixtures.match(key: "2026wk3_qm31", matchNumber: 31, red: ["frc254"], time: 1_774_010_000),
            "2026wk3b_f1m2": APIFixtures.match(key: "2026wk3b_f1m2", compLevel: .f, matchNumber: 2, blue: ["frc118"], time: 1_773_860_000),
        ]
        api.eventsByKey = ["2026wk3": live, "2026wk4": nextWeek, "2026cur": champs]
        return api
    }

    private static func feed(_ interests: DashboardInterests, api: MockTBAAPI = makeAPI()) async -> DashboardFeed {
        await DashboardFeedBuilder(api: api).feed(interests: interests, context: context())
    }

    private static func interest(
        _ key: String,
        _ reasons: Set<DashboardInterest.Reason> = [.favorite],
        lastViewed: Date? = nil
    ) -> DashboardInterest {
        DashboardInterest(key: key, reasons: reasons, lastViewed: lastViewed)
    }

    private static func favoriteTeams(_ numbers: [Int]) -> DashboardInterests {
        DashboardInterests(teams: numbers.map { interest("frc\($0)") })
    }

    // MARK: - Teams

    @Test func eachTeamSaysWhatItIsDoing() async {
        let feed = await Self.feed(Self.favoriteTeams([254, 118, 1678, 604, 971]))
        let activity = Dictionary(uniqueKeysWithValues: feed.teams.map { ($0.team.key, $0.activity) })

        guard case .competing(let competing)? = activity["frc254"],
            case .justCompeted(let finished)? = activity["frc118"]
        else {
            Issue.record("Expected 254 competing and 118 just finished, got \(activity)")
            return
        }
        #expect(competing.event == Self.live)
        #expect(competing.nextMatch?.matchNumber == 40)
        #expect(competing.lastMatch?.matchNumber == 31)
        #expect(competing.stage == .qualifying)
        #expect(finished.event == Self.justEnded)
        #expect(finished.stage == .won)
        #expect(activity["frc1678"] == .upcoming(Self.nextWeek))
        #expect(activity["frc604"] == .later(Self.champs))
        #expect(activity["frc971"] == .seasonOver(lastEvent: Self.lastWeek))
    }

    @Test func aTeamWithNoEventsThisSeason() async {
        let api = Self.makeAPI()
        api.teamsByKey["frc9000"] = APIFixtures.team(9000)
        api.teamEventsByTeam["frc9000"] = []
        let feed = await Self.feed(Self.favoriteTeams([9000]), api: api)
        #expect(feed.teams.map(\.activity) == [.noEvents])
    }

    @Test func teamsRankByWhatTheyAreDoing() async {
        let feed = await Self.feed(Self.favoriteTeams([971, 604, 1678, 118, 254]))
        #expect(feed.teams.map(\.team.teamNumber) == [254, 118, 1678, 604, 971])
    }

    @Test func favoritesOutrankViewedTeamsDoingTheSameThing() async {
        let api = Self.makeAPI()
        api.teamEventsByTeam["frc604"] = [Self.nextWeek]
        let feed = await Self.feed(
            DashboardInterests(teams: [
                Self.interest("frc604", [.recentlyViewed], lastViewed: Self.now),
                Self.interest("frc1678"),
            ]),
            api: api
        )
        #expect(feed.teams.map(\.team.teamNumber) == [1678, 604])
    }

    @Test func viewedOnlyTeamsShowOnlyWhileSomethingIsHappening() async {
        let feed = await Self.feed(
            DashboardInterests(
                teams: [118, 604, 971].map { Self.interest("frc\($0)", [.recentlyViewed], lastViewed: Self.now) }
            )
        )
        #expect(feed.teams.map(\.team.teamNumber) == [118])
    }

    // MARK: - Current event

    @Test func currentEvent_prefersAMatchLeftToPlayThenTheParentEvent() {
        let division = APIFixtures.event(key: "2026cur", eventType: .championshipDivision, startDate: "2026-04-29", endDate: "2026-05-02", parentEventKey: "2026cmptx")
        let einstein = APIFixtures.event(key: "2026cmptx", eventType: .championshipFinals, startDate: "2026-05-02", endDate: "2026-05-02", divisionKeys: ["2026cur"])
        func atEvent(_ event: Event, nextMatchKey: String? = nil) -> DashboardTeamAtEvent {
            DashboardTeamAtEvent(event: event, status: APIFixtures.status(nextMatchKey: nextMatchKey), nextMatch: nil, lastMatch: nil)
        }

        let divisionWithMatches = [atEvent(einstein), atEvent(division, nextMatchKey: "2026cur_qm90")]
        #expect(DashboardFeedBuilder.currentEvent(divisionWithMatches)?.event == division)
        let neitherWithMatches = [atEvent(division), atEvent(einstein)]
        #expect(DashboardFeedBuilder.currentEvent(neitherWithMatches)?.event == einstein)
    }

    @Test func stageFollowsTheStatus() {
        func stage(
            qual: String? = nil,
            playoff: Components.Schemas.TeamEventStatusPlayoff.StatusPayload? = nil,
            lastMatch: Match? = nil
        ) -> DashboardTeamAtEvent.Stage {
            DashboardTeamAtEvent(
                event: Self.live,
                status: APIFixtures.status(qualStatus: qual, playoffStatus: playoff),
                nextMatch: nil,
                lastMatch: lastMatch
            ).stage
        }

        #expect(stage() == .notStarted)
        #expect(stage(qual: "not_started") == .notStarted)
        #expect(stage(lastMatch: APIFixtures.match(key: "2026wk3_qm1")) == .qualifying)
        #expect(stage(qual: "playing") == .qualifying)
        #expect(stage(qual: "completed") == .qualsComplete)
        #expect(stage(qual: "completed", playoff: .playing) == .playoffs)
        #expect(stage(qual: "completed", playoff: .eliminated) == .eliminated)
        #expect(stage(qual: "completed", playoff: .won) == .won)
    }

    // MARK: - Events

    @Test func eventsCoverWhereInterestedTeamsAre() async {
        let feed = await Self.feed(Self.favoriteTeams([1678, 118, 254]))
        #expect(feed.events.map(\.event.key) == ["2026wk3", "2026wk3b", "2026wk4"])
        #expect(feed.events.map(\.timing) == [.live, .justEnded, .upcoming])
        #expect(feed.events.map(\.teamKeys) == [["frc254"], ["frc118"], ["frc1678"]])
        #expect(feed.events.allSatisfy { $0.interest == nil && $0.rankings.isEmpty })
    }

    @Test func aFollowedEventKeepsItsReasonAndGainsAttendingTeams() async {
        let api = Self.makeAPI()
        api.rankingsByEvent["2026wk3"] = EventRanking(
            rankings: (1...10).map { APIFixtures.ranking(rank: $0, teamKey: $0 == 10 ? "frc254" : "frc\($0)") },
            extraStatsInfo: [],
            sortOrderInfo: []
        )
        let feed = await Self.feed(
            DashboardInterests(teams: [Self.interest("frc254")], events: [Self.interest("2026wk3", [.subscribed])]),
            api: api
        )
        #expect(feed.events.count == 1)
        #expect(feed.events.first?.interest?.reasons == [.subscribed])
        #expect(feed.events.first?.teamKeys == ["frc254"])
        #expect(feed.events.first?.rankings.map(\.rank) == [1, 2, 3, 4, 5, 6, 7, 8, 10])
    }

    @Test func followedEventsOutsideTheWindowAreLeftOut() async {
        let feed = await Self.feed(DashboardInterests(events: [Self.interest("2026cur")]))
        #expect(feed.events.isEmpty)
    }

    @Test func eventsRankFollowedBeforeAttended() async {
        let api = Self.makeAPI()
        let other = APIFixtures.event(key: "2026wk3c", startDate: "2026-03-19", endDate: "2026-03-21", week: 2)
        api.eventsByKey["2026wk3c"] = other
        let feed = await Self.feed(
            DashboardInterests(teams: [Self.interest("frc254")], events: [Self.interest("2026wk3c")]),
            api: api
        )
        #expect(feed.events.map(\.event.key) == ["2026wk3c", "2026wk3"])
    }

    // MARK: - Cards

    @Test func cardsLeaveOutViewedOnlyTeams() async {
        let feed = await Self.feed(
            DashboardInterests(teams: [Self.interest("frc254", [.recentlyViewed], lastViewed: Self.now)])
        )
        #expect(feed.teams.count == 1)
        let cards = DashboardCard.cards(for: feed)
        #expect(!cards.contains { if case .teamAtEvent = $0 { true } else { false } })
        #expect(cards.last == .getStarted(signedIn: true))
    }

}
