import PureLayout
import UIKit

nonisolated struct DashboardStat: Hashable {
    let title: String
    let value: String
}

/// A row of up to four equal-width stats: a small uppercase caption over a bold value.
class DashboardStatsTableViewCell: UITableViewCell, Reusable {

    var stats: [DashboardStat] = [] {
        didSet { configureCell() }
    }

    private let stackView: UIStackView = {
        let stackView = UIStackView(forAutoLayout: ())
        stackView.axis = .horizontal
        stackView.distribution = .fillEqually
        stackView.alignment = .top
        stackView.spacing = 8
        return stackView
    }()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        selectionStyle = .none
        contentView.addSubview(stackView)
        stackView.autoPinEdgesToSuperviewMargins()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureCell() {
        for view in stackView.arrangedSubviews {
            view.removeFromSuperview()
        }
        for stat in stats {
            stackView.addArrangedSubview(Self.column(for: stat))
        }
    }

    private static func column(for stat: DashboardStat) -> UIView {
        let title = UILabel(forAutoLayout: ())
        title.text = stat.title.uppercased()
        title.font = UIFont.preferredFont(forTextStyle: .caption2)
        title.textColor = .secondaryLabel
        title.adjustsFontForContentSizeCategory = true

        let value = UILabel(forAutoLayout: ())
        value.text = stat.value
        let base = UIFont.preferredFont(forTextStyle: .title3)
        value.font = UIFontMetrics(forTextStyle: .title3).scaledFont(
            for: .systemFont(ofSize: base.pointSize, weight: .semibold)
        )
        value.adjustsFontForContentSizeCategory = true
        value.numberOfLines = 2
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.7

        let column = UIStackView(arrangedSubviews: [title, value])
        column.axis = .vertical
        column.spacing = 2
        return column
    }

}
