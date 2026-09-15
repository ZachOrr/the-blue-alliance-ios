import PureLayout
import UIKit

nonisolated struct DashboardSeasonViewModel: Hashable {
    /// The big line: a count of days, a week label, or an event name.
    let headline: String
    let title: String
    let subtitle: String?
    /// 0...1 when the season has a measurable progress, like the current week of the total.
    let progress: Double?
    let isTappable: Bool
}

class DashboardSeasonTableViewCell: UITableViewCell, Reusable {

    var viewModel: DashboardSeasonViewModel? {
        didSet { configureCell() }
    }

    private let headlineLabel: UILabel = {
        let label = UILabel(forAutoLayout: ())
        let base = UIFont.preferredFont(forTextStyle: .largeTitle)
        label.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(
            for: .systemFont(ofSize: base.pointSize, weight: .bold)
        )
        label.textColor = .highlightColor
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 2
        return label
    }()

    private let titleLabel: UILabel = {
        let label = UILabel(forAutoLayout: ())
        label.font = UIFont.preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 2
        return label
    }()

    private let subtitleLabel: UILabel = {
        let label = UILabel(forAutoLayout: ())
        label.font = UIFont.preferredFont(forTextStyle: .subheadline)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let progressView: UIProgressView = {
        let progressView = UIProgressView(progressViewStyle: .default)
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.progressTintColor = .highlightColor
        return progressView
    }()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        let stackView = UIStackView(arrangedSubviews: [
            headlineLabel, titleLabel, subtitleLabel, progressView,
        ])
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.spacing = 4
        stackView.setCustomSpacing(12, after: subtitleLabel)

        contentView.addSubview(stackView)
        stackView.autoPinEdgesToSuperviewMargins(
            with: UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureCell() {
        guard let viewModel else { return }
        headlineLabel.text = viewModel.headline
        titleLabel.text = viewModel.title
        subtitleLabel.text = viewModel.subtitle
        subtitleLabel.isHidden = viewModel.subtitle == nil
        if let progress = viewModel.progress {
            progressView.isHidden = false
            progressView.progress = Float(progress)
        } else {
            progressView.isHidden = true
        }
        accessoryType = viewModel.isTappable ? .disclosureIndicator : .none
        selectionStyle = viewModel.isTappable ? .default : .none
    }

}
