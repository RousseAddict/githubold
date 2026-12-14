import UIKit

/// Issue / PR row, laid out like github.com's lists: a state glyph, the title, label chips,
/// then "#123 opened 3d ago by someone · 4 comments".
final class IssueCell: UITableViewCell {

    static let reuseID = "IssueCell"

    private let stateIcon = UIImageView()
    private let titleLabel = UILabel()
    private let chips = UIStackView()
    private let metaLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        stateIcon.translatesAutoresizingMaskIntoConstraints = false
        stateIcon.contentMode = .center

        titleLabel.font = Theme.font(.body, weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 3

        chips.axis = .horizontal
        chips.spacing = 4
        chips.alignment = .leading

        metaLabel.font = Theme.font(.footnote)
        metaLabel.adjustsFontForContentSizeCategory = true
        metaLabel.numberOfLines = 2

        // The chips sit in a row that may be narrower than they are: the trailing spacer
        // takes the slack, and the chips truncate before the row overflows.
        let chipRow = UIStackView(arrangedSubviews: [chips, UIView()])
        chipRow.axis = .horizontal

        let column = UIStackView(arrangedSubviews: [titleLabel, chipRow, metaLabel])
        column.axis = .vertical
        column.spacing = 5
        column.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stateIcon)
        contentView.addSubview(column)
        let m = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stateIcon.leadingAnchor.constraint(equalTo: m.leadingAnchor),
            stateIcon.widthAnchor.constraint(equalToConstant: 20),
            stateIcon.heightAnchor.constraint(equalToConstant: 20),
            stateIcon.centerYAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor, constant: -5),
            column.leadingAnchor.constraint(equalTo: stateIcon.trailingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: m.trailingAnchor),
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 11),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -11),
        ])
        accessoryType = .disclosureIndicator
        separatorInset = UIEdgeInsets(top: 0, left: 48, bottom: 0, right: 0)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(with issue: Issue) {
        let c = Theme.ui
        Theme.style(self)
        stateIcon.image = IssueCell.icon(for: issue).image(20)
        stateIcon.tintColor = IssueCell.color(for: issue)
        titleLabel.text = issue.title
        titleLabel.textColor = c.label

        chips.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for l in issue.labels.prefix(3) { chips.addArrangedSubview(IssueCell.chip(for: l)) }
        chips.superview?.isHidden = issue.labels.isEmpty

        var parts = ["#\(issue.number)"]
        if let d = issue.updatedAt { parts.append("updated \(Util.relativeTime(d))") }
        if !issue.authorLogin.isEmpty { parts.append("by \(issue.authorLogin)") }
        var meta = parts.joined(separator: " ")
        if issue.commentCount > 0 {
            meta += "  ·  \(issue.commentCount) comment\(issue.commentCount == 1 ? "" : "s")"
        }
        metaLabel.text = meta
        metaLabel.textColor = c.secondaryLabel
    }

    static func icon(for issue: Issue) -> Icon {
        if issue.isPullRequest { return issue.isMerged ? .merged : .pullRequest }
        return issue.isClosed ? .issueClosed : .issueOpen
    }

    static func color(for issue: Issue) -> UIColor {
        let c = Theme.ui
        if issue.isMerged { return c.merged }
        if issue.isClosed { return issue.isPullRequest ? c.closed : c.merged }
        if issue.isDraft  { return c.draft }
        return c.open
    }

    /// A label in GitHub's colours, with black or white text by luminance.
    static func chip(for label: Label) -> UILabel {
        let bg = Theme.color(label.colorHex)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        bg.getRed(&r, green: &g, blue: &b, alpha: &a)
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b

        let chip = PaddedLabel()
        chip.text = label.name
        chip.font = Theme.font(.caption1, weight: .semibold)
        chip.backgroundColor = bg
        chip.textColor = luminance > 0.6 ? UIColor(white: 0.1, alpha: 1) : .white
        chip.layer.cornerRadius = 9
        chip.layer.masksToBounds = true
        chip.lineBreakMode = .byTruncatingTail
        chip.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return chip
    }
}
