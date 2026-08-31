import UIKit

/// Repo row: name, description, then a language/star/age footer.
/// Hand-laid-out rather than using UITableViewCell's built-in labels — the three-line
/// arrangement isn't one of the stock styles, and Auto Layout is slow on A5 hardware
/// at scroll speed.
final class RepoCell: UITableViewCell {

    static let reuseID = "RepoCell"
    static let height: CGFloat = 74

    private let nameLabel = UILabel()
    private let descLabel = UILabel()
    private let metaLabel = UILabel()
    private let lockLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        nameLabel.font = UIFont.boldSystemFont(ofSize: 15)
        nameLabel.textColor = UIColor(red: 0.05, green: 0.35, blue: 0.75, alpha: 1)
        contentView.addSubview(nameLabel)

        descLabel.font = UIFont.systemFont(ofSize: 12)
        descLabel.textColor = UIColor.darkGray
        descLabel.numberOfLines = 1
        contentView.addSubview(descLabel)

        metaLabel.font = UIFont.systemFont(ofSize: 11)
        metaLabel.textColor = UIColor.gray
        contentView.addSubview(metaLabel)

        lockLabel.font = UIFont.systemFont(ofSize: 10)
        lockLabel.textColor = UIColor.white
        lockLabel.backgroundColor = UIColor(white: 0.6, alpha: 1)
        lockLabel.textAlignment = .center
        lockLabel.text = " PRIVATE "
        lockLabel.isHidden = true
        contentView.addSubview(lockLabel)

        accessoryType = .disclosureIndicator
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width - 24
        nameLabel.frame = CGRect(x: 12, y: 8,  width: w, height: 18)
        descLabel.frame = CGRect(x: 12, y: 28, width: w, height: 16)
        metaLabel.frame = CGRect(x: 12, y: 48, width: w, height: 14)

        // Badge sits flush right on the name line.
        let badgeW: CGFloat = 58
        lockLabel.frame = CGRect(x: contentView.bounds.width - badgeW - 12, y: 8,
                                 width: badgeW, height: 16)
        if !lockLabel.isHidden {
            nameLabel.frame = CGRect(x: 12, y: 8, width: w - badgeW - 6, height: 18)
        }
    }

    func configure(with repo: Repo, showOwner: Bool) {
        nameLabel.text = showOwner ? repo.fullName : repo.name
        descLabel.text = repo.description ?? " "
        lockLabel.isHidden = !repo.isPrivate

        var parts: [String] = []
        if let lang = repo.language { parts.append(lang) }
        if repo.stars > 0 { parts.append("\(Util.abbreviate(repo.stars)) stars") }
        if repo.isFork { parts.append("fork") }
        if repo.isArchived { parts.append("archived") }
        if let pushed = repo.pushedAt { parts.append(Util.relativeTime(pushed)) }
        metaLabel.text = parts.joined(separator: "  ·  ")
    }
}
