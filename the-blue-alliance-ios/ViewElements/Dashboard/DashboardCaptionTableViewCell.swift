import PureLayout
import UIKit

/// A thin uppercase label row that titles the rows below it inside a card.
class DashboardCaptionTableViewCell: UITableViewCell, Reusable {

    var caption: String? {
        didSet { captionLabel.text = caption?.uppercased() }
    }

    private let captionLabel: UILabel = {
        let label = UILabel(forAutoLayout: ())
        label.font = UIFont.preferredFont(forTextStyle: .caption1)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        selectionStyle = .none
        contentView.addSubview(captionLabel)
        captionLabel.autoPinEdgesToSuperviewMargins(
            with: UIEdgeInsets(top: 4, left: 0, bottom: 0, right: 0)
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

}
