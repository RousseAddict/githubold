import UIKit

/// Issue / PR row: a state-coloured spine, the title over two lines, then a meta footer.
/// Hand-laid-out for the same reason as RepoCell — Auto Layout is slow on A5 at scroll speed.
final class IssueCell: UITableViewCell {

    static let reuseID = "IssueCell"
    static let height: CGFloat = 72

    private let stateBar = UIView()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        contentView.addSubview(stateBar)

        titleLabel.font = UIFont.systemFont(ofSize: 14)
        titleLabel.textColor = UIColor(white: 0.12, alpha: 1)
        titleLabel.numberOfLines = 2
        contentView.addSubview(titleLabel)

        metaLabel.font = UIFont.systemFont(ofSize: 11)
        metaLabel.textColor = UIColor.gray
        contentView.addSubview(metaLabel)

        accessoryType = .disclosureIndicator
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        stateBar.frame = CGRect(x: 0, y: 0, width: 4, height: contentView.bounds.height)
        let w = contentView.bounds.width - 28
        titleLabel.frame = CGRect(x: 16, y: 7,  width: w, height: 34)
        metaLabel.frame  = CGRect(x: 16, y: 45, width: w, height: 14)
    }

    func configure(with issue: Issue) {
        titleLabel.text = issue.title
        stateBar.backgroundColor = IssueCell.color(for: issue)

        var parts = ["#\(issue.number)", issue.stateWord.lowercased()]
        if let d = issue.updatedAt { parts.append(Util.relativeTime(d)) }
        if !issue.authorLogin.isEmpty { parts.append("by \(issue.authorLogin)") }
        if issue.commentCount > 0 { parts.append("\(issue.commentCount) comments") }
        // Label names ride in the meta line: rendering them as coloured chips would need
        // per-row sizing, and the row height is fixed to keep scrolling cheap.
        if !issue.labels.isEmpty {
            parts.append(issue.labels.prefix(2).map { $0.name }.joined(separator: ", "))
        }
        metaLabel.text = parts.joined(separator: "  ·  ")
    }

    static func color(for issue: Issue) -> UIColor {
        if issue.isMerged { return UIColor(red: 0.53, green: 0.35, blue: 0.82, alpha: 1) }
        if issue.isClosed { return UIColor(red: 0.81, green: 0.23, blue: 0.24, alpha: 1) }
        if issue.isDraft  { return UIColor(white: 0.55, alpha: 1) }
        return UIColor(red: 0.11, green: 0.63, blue: 0.30, alpha: 1)
    }
}
