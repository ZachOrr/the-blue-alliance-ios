import Foundation
import MyTBAKit
import Observation
import TBAAPI
import TBAUtils
import UIKit

protocol DashboardViewControllerDelegate: AnyObject {
    func phaseUpdated(_ phase: DashboardPhase)
    func teamAtEventSelected(teamKey: String, eventKey: EventKey)
    func eventSelected(_ event: Event)
    func matchSelected(_ match: Match, teamKey: String?)
    func tabSelected(_ type: RootType)
}

nonisolated struct DashboardSection: Hashable {
    let id: String
    let title: String?
}

extension DashboardSection: TableSectionTitleProviding {
    var headerTitle: String? { title }
}

nonisolated enum DashboardItem: Hashable {
    case teamHeader(TeamAtEventCard)
    case stats(id: String, [DashboardStat])
    case caption(id: String, String)
    case event(Event, teamKey: String?)
    case detail(id: String, title: String, value: String)
    case match(Match, event: Event, teamKey: String?)
    case ranking(EventRanking.RankingsPayloadPayload, event: Event, highlighted: Bool)
    case upNext(event: Event, teamKeys: [String], DashboardUpNextViewModel)
    case season(DashboardSeasonViewModel, tab: RootType?)
    case message(id: String, DashboardMessageViewModel, tab: RootType?)
    case link(id: String, title: String, tab: RootType)
}

class DashboardViewController: TBATableViewController, Refreshable {

    weak var delegate: (any DashboardViewControllerDelegate)?

    #if DEBUG
        let debugOverrides = DashboardDebugOverrides(arguments: ProcessInfo.processInfo.arguments)
    #endif

    private static let thisWeekLimit = 10

    private lazy var dataSource: TableViewDataSource<DashboardSection, DashboardItem> =
        makeDataSource()
    private var statusObservation: Task<Void, Never>?
    private var favoritesObservation: Task<Void, Never>?
    private var foregroundObserver: NotificationCenter.ObservationToken?

    init(dependencies: Dependencies) {
        super.init(style: .insetGrouped, dependencies: dependencies)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - View Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        tableView.registerReusableCell(DashboardTeamHeaderTableViewCell.self)
        tableView.registerReusableCell(DashboardStatsTableViewCell.self)
        tableView.registerReusableCell(DashboardCaptionTableViewCell.self)
        tableView.registerReusableCell(DashboardUpNextTableViewCell.self)
        tableView.registerReusableCell(DashboardSeasonTableViewCell.self)
        tableView.registerReusableCell(DashboardMessageTableViewCell.self)
        tableView.registerReusableCell(EventTableViewCell.self)
        tableView.registerReusableCell(ReverseSubtitleTableViewCell.self)
        tableView.registerReusableCell(MatchTableViewCell.self)
        tableView.registerReusableCell(RankingTableViewCell.self)
        tableView.registerReusableCell(InfoTableViewCell.self)

        tableView.dataSource = dataSource

        observeRefreshTriggers()
    }

    isolated deinit {
        statusObservation?.cancel()
        favoritesObservation?.cancel()
    }

    // MARK: - Navigatable

    #if DEBUG
        override var additionalRightBarButtonItems: [UIBarButtonItem] {
            [
                UIBarButtonItem(
                    image: UIImage(systemName: "ladybug"),
                    primaryAction: UIAction { [weak self] _ in self?.presentDebugInspector() }
                )
            ]
        }

        private func presentDebugInspector() {
            let inspector = DashboardDebugViewController(
                overrides: debugOverrides,
                onChange: { [weak self] in self?.refresh() },
                dependencies: dependencies
            )
            present(UINavigationController(rootViewController: inspector), animated: true)
        }
    #endif

    // MARK: - Refreshable

    var isDataSourceEmpty: Bool { dataSource.isDataSourceEmpty }

    func refresh() {
        runRefresh { [weak self] in
            guard let self else { return }
            let now = now
            let result = await DashboardFeedBuilder(api: dependencies.api).load(
                follows: follows,
                status: statusService.status,
                isSignedIn: isSignedIn,
                now: now
            )
            delegate?.phaseUpdated(result.phase)
            apply(result.cards, now: now)
        }
    }

    private var follows: DashboardFeedBuilder.Follows {
        #if DEBUG
            return debugOverrides.effectiveFollows(favorites: myTBAStores.favorites)
        #else
            return .init(favorites: myTBAStores.favorites.favorites)
        #endif
    }

    private var isSignedIn: Bool {
        #if DEBUG
            return debugOverrides.effectiveSignedIn(authService: dependencies.authService)
        #else
            return dependencies.authService.isSignedIn
        #endif
    }

    private var now: Date {
        #if DEBUG
            return debugOverrides.effectiveNow()
        #else
            return Date()
        #endif
    }

    // The first load usually races the launch-time /status fetch, and the season depends on it.
    // Favorites change when myTBA syncs on sign-in or foreground, and the day may have rolled over
    // while the app was in the background.
    private func observeRefreshTriggers() {
        let statusService = dependencies.statusService
        statusObservation = Task { [weak self] in
            for await _ in Observations({ statusService.status }) {
                self?.refresh()
            }
        }
        let favoritesStore = myTBAStores.favorites
        favoritesObservation = Task { [weak self] in
            for await _ in Observations({ favoritesStore.favorites }) {
                self?.refresh()
            }
        }
        foregroundObserver = NotificationCenter.default.addForegroundObserver { [weak self] in
            self?.refresh()
        }
    }

    var noDataText: String? { "Nothing here yet. Use Search to find teams and events." }

    // MARK: - Snapshot

    private func apply(_ cards: [DashboardCard], now: Date) {
        var snapshot = NSDiffableDataSourceSnapshot<DashboardSection, DashboardItem>()
        for card in cards {
            let (section, items) = DashboardRows.rows(for: card, now: now)
            guard !items.isEmpty else { continue }
            snapshot.appendSections([section])
            snapshot.appendItems(items, toSection: section)
        }
        dataSource.applySnapshotUsingReloadData(snapshot)
    }

    // MARK: - Data Source

    private func makeDataSource() -> TableViewDataSource<DashboardSection, DashboardItem> {
        let dataSource = TableViewDataSource<DashboardSection, DashboardItem>(tableView: tableView)
        {
            [weak self] tableView, indexPath, item in
            switch item {
            case .teamHeader(let hero):
                let cell =
                    tableView.dequeueReusableCell(indexPath: indexPath)
                    as DashboardTeamHeaderTableViewCell
                cell.viewModel = DashboardTeamHeaderViewModel(
                    teamNumber: hero.team.teamNumber,
                    nickname: hero.team.displayNickname,
                    eventName: hero.event.safeShortName,
                    eventDetail: [hero.event.dateString, hero.event.locationString]
                        .compactMap { $0 }.joined(separator: " · "),
                    avatar: hero.avatarBase64.flatMap { Data(base64Encoded: $0) }
                        .flatMap(UIImage.init(data:))
                )
                return cell
            case .stats(_, let stats):
                let cell =
                    tableView.dequeueReusableCell(indexPath: indexPath)
                    as DashboardStatsTableViewCell
                cell.stats = stats
                return cell
            case .caption(_, let caption):
                let cell =
                    tableView.dequeueReusableCell(indexPath: indexPath)
                    as DashboardCaptionTableViewCell
                cell.caption = caption
                return cell
            case .event(let event, let teamKey):
                let cell = tableView.dequeueReusableCell(indexPath: indexPath) as EventTableViewCell
                let name =
                    teamKey.map { "\($0.trimPrefix) · \(event.safeShortName)" }
                    ?? event.safeShortName
                cell.viewModel = EventCellViewModel(
                    name: name,
                    location: event.locationString,
                    dateString: event.dateString
                )
                cell.accessoryType = .disclosureIndicator
                return cell
            case .detail(_, let title, let value):
                let cell =
                    tableView.dequeueReusableCell(indexPath: indexPath)
                    as ReverseSubtitleTableViewCell
                cell.titleLabel.text = title
                cell.subtitleLabel.text = value
                cell.accessoryType = .none
                cell.selectionStyle = .none
                return cell
            case .match(let match, let event, let teamKey):
                let cell = tableView.dequeueReusableCell(indexPath: indexPath) as MatchTableViewCell
                cell.viewModel = MatchViewModel(
                    match: match,
                    event: event,
                    baseTeamKeys: teamKey.map { [$0] } ?? []
                )
                return cell
            case .ranking(let ranking, _, let highlighted):
                let cell =
                    tableView.dequeueReusableCell(indexPath: indexPath) as RankingTableViewCell
                cell.viewModel = RankingCellViewModel(ranking: ranking, detailText: nil)
                cell.accessoryType = highlighted ? .checkmark : .disclosureIndicator
                return cell
            case .upNext(_, _, let viewModel):
                let cell =
                    tableView.dequeueReusableCell(indexPath: indexPath)
                    as DashboardUpNextTableViewCell
                cell.viewModel = viewModel
                return cell
            case .season(let viewModel, _):
                let cell =
                    tableView.dequeueReusableCell(indexPath: indexPath)
                    as DashboardSeasonTableViewCell
                cell.viewModel = viewModel
                return cell
            case .message(_, let viewModel, let tab):
                let cell =
                    tableView.dequeueReusableCell(indexPath: indexPath)
                    as DashboardMessageTableViewCell
                cell.viewModel = viewModel
                cell.buttonTapped = tab.map { tab in { self?.delegate?.tabSelected(tab) } }
                return cell
            case .link(_, let title, _):
                let cell = tableView.dequeueReusableCell(indexPath: indexPath) as InfoTableViewCell
                cell.viewModel = InfoCellViewModel(nameString: title, subtitleStrings: [])
                cell.accessoryType = .disclosureIndicator
                return cell
            }
        }
        dataSource.noDataDelegate = self
        return dataSource
    }

    // MARK: - Table View Delegate

    // Keep the standard grouped headers; the base class paints the app's plain-table bands.
    override func tableView(
        _ tableView: UITableView,
        willDisplayHeaderView view: UIView,
        forSection section: Int
    ) {}

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        switch item {
        case .teamHeader(let hero):
            delegate?.teamAtEventSelected(teamKey: hero.team.key, eventKey: hero.event.key)
        case .event(let event, let teamKey):
            if let teamKey {
                delegate?.teamAtEventSelected(teamKey: teamKey, eventKey: event.key)
            } else {
                delegate?.eventSelected(event)
            }
        case .match(let match, _, let teamKey):
            delegate?.matchSelected(match, teamKey: teamKey)
        case .ranking(let ranking, let event, _):
            delegate?.teamAtEventSelected(teamKey: ranking.teamKey, eventKey: event.key)
        case .upNext(let event, let teamKeys, _):
            if teamKeys.count == 1, let teamKey = teamKeys.first {
                delegate?.teamAtEventSelected(teamKey: teamKey, eventKey: event.key)
            } else {
                delegate?.eventSelected(event)
            }
        case .season(_, let tab), .message(_, _, let tab):
            if let tab { delegate?.tabSelected(tab) }
        case .link(_, _, let tab):
            delegate?.tabSelected(tab)
        case .stats, .caption, .detail:
            break
        }
    }

}

extension DashboardFeedBuilder.Follows {
    init(favorites: [MyTBAFavorite]) {
        self.init(
            teamKeys: favorites.filter { $0.modelType == .team }.map(\.modelKey),
            eventKeys: favorites.filter { $0.modelType == .event }.map(\.modelKey)
        )
    }
}
