import PureLayout
import UIKit

nonisolated struct DashboardMessageViewModel: Hashable {
    let title: String
    let body: String?
    let buttonTitle: String?
}

/// Prose with an optional filled button, for the get-started and season messages.
class DashboardMessageTableViewCell: UITableViewCell, Reusable {

    var viewModel: DashboardMessageViewModel? {
        didSet { configureCell() }
    }

    var buttonTapped: (() -> Void)?

    private let titleLabel: UILabel = {
        let label = UILabel(forAutoLayout: ())
        label.font = UIFont.preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let bodyLabel: UILabel = {
        let label = UILabel(forAutoLayout: ())
        label.font = UIFont.preferredFont(forTextStyle: .subheadline)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private lazy var button: UIButton = {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = .highlightColor
        configuration.cornerStyle = .medium
        let button = UIButton(configuration: configuration)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addAction(UIAction { [weak self] _ in self?.buttonTapped?() }, for: .touchUpInside)
        return button
    }()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        selectionStyle = .none

        let buttonRow = UIStackView(arrangedSubviews: [button, UIView(forAutoLayout: ())])
        buttonRow.axis = .horizontal

        let stackView = UIStackView(arrangedSubviews: [titleLabel, bodyLabel, buttonRow])
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.spacing = 4
        stackView.setCustomSpacing(12, after: bodyLabel)

        contentView.addSubview(stackView)
        stackView.autoPinEdgesToSuperviewMargins(
            with: UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        buttonTapped = nil
    }

    private func configureCell() {
        guard let viewModel else { return }
        titleLabel.text = viewModel.title
        bodyLabel.text = viewModel.body
        bodyLabel.isHidden = viewModel.body == nil
        button.configuration?.title = viewModel.buttonTitle
        button.superview?.isHidden = viewModel.buttonTitle == nil
    }

}
