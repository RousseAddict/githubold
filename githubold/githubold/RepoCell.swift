import UIKit

/// Repo row: owner avatar, name with a private/archived badge, up to two lines of
/// description, then language · stars · forks · age. Self-sizing, Dynamic Type.
final class RepoCell: UITableViewCell {

    static let reuseID = "RepoCell"

    private let avatar = UIImageView()
    private let nameLabel = UILabel()
    private let badge = PaddedLabel()
    private let descLabel = UILabel()
    private let metaLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        avatar.layer.cornerRadius = 6
        avatar.layer.masksToBounds = true
        avatar.contentMode = .scaleAspectFill
        avatar.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.font = Theme.font(.headline)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.numberOfLines = 2
        nameLabel.lineBreakMode = .byTruncatingMiddle

        badge.font = Theme.font(.caption2, weight: .semibold)
        badge.layer.borderWidth = 1
        badge.layer.cornerRadius = 9
        badge.layer.masksToBounds = true
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)

        descLabel.font = Theme.font(.subheadline)
        descLabel.adjustsFontForContentSizeCategory = true
        descLabel.numberOfLines = 2

        metaLabel.font = Theme.font(.footnote)
        metaLabel.adjustsFontForContentSizeCategory = true
        metaLabel.numberOfLines = 1

        let titleRow = UIStackView(arrangedSubviews: [nameLabel, badge])
        titleRow.spacing = 8
        titleRow.alignment = .firstBaseline

        let column = UIStackView(arrangedSubviews: [titleRow, descLabel, metaLabel])
        column.axis = .vertical
        column.spacing = 4
        column.setCustomSpacing(6, after: descLabel)
        column.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatar)
        contentView.addSubview(column)
        let m = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: m.leadingAnchor),
            avatar.topAnchor.constraint(equalTo: column.topAnchor, constant: 1),
            avatar.widthAnchor.constraint(equalToConstant: 32),
            avatar.heightAnchor.constraint(equalToConstant: 32),
            column.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: m.trailingAnchor),
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
        ])
        accessoryType = .disclosureIndicator
        separatorInset = UIEdgeInsets(top: 0, left: 60, bottom: 0, right: 0)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(with repo: Repo, showOwner: Bool) {
        let c = Theme.ui
        Theme.style(self)

        nameLabel.textColor = c.accent
        if showOwner {
            let s = NSMutableAttributedString(string: repo.ownerLogin + " / ",
                                              attributes: [.foregroundColor: c.accent])
            s.append(NSAttributedString(string: repo.name,
                                        attributes: [.foregroundColor: c.accent,
                                                     .font: Theme.font(.headline, weight: .bold)]))
            nameLabel.attributedText = s
        } else {
            nameLabel.attributedText = nil
            nameLabel.text = repo.name
        }

        if repo.isArchived || repo.isPrivate {
            badge.isHidden = false
            badge.text = repo.isArchived ? "Archived" : "Private"
            badge.textColor = repo.isArchived ? c.pending : c.secondaryLabel
            badge.layer.borderColor = (repo.isArchived ? c.pending : c.separator).cgColor
        } else {
            badge.isHidden = true
        }

        descLabel.text = repo.description
        descLabel.textColor = c.label
        descLabel.isHidden = (repo.description ?? "").isEmpty

        metaLabel.attributedText = RepoCell.meta(for: repo)
        if showOwner {
            avatar.contentMode = .scaleAspectFill
            avatar.backgroundColor = .clear
            Avatar.load(repo.ownerAvatarURL, into: avatar, login: repo.ownerLogin, points: 32)
        } else {
            // Your own repos: the same avatar on every row says nothing, a repo glyph does.
            avatar.accessibilityIdentifier = nil
            avatar.image = (repo.isFork ? Icon.fork : Icon.repo).image(20)
            avatar.contentMode = .center
            avatar.tintColor = c.secondaryLabel
            avatar.backgroundColor = c.fill
        }
    }

    /// "● Swift   ★ 1.2k   ⑂ 34   Updated 3d ago" — icons as attachments, tinted by hand
    /// because a text attachment ignores the label's tint.
    static func meta(for repo: Repo) -> NSAttributedString {
        let c = Theme.ui
        let font = Theme.font(.footnote)
        let out = NSMutableAttributedString()
        let gap = NSAttributedString(string: "    ", attributes: [.font: font])

        func icon(_ i: Icon, _ color: UIColor) {
            let a = NSTextAttachment()
            a.image = i.colored(color, size: 13)
            a.bounds = CGRect(x: 0, y: -2, width: 13, height: 13)
            out.append(NSAttributedString(attachment: a))
            out.append(NSAttributedString(string: " ", attributes: [.font: font]))
        }
        func text(_ s: String) {
            out.append(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: c.secondaryLabel]))
        }

        if let lang = repo.language {
            out.append(NSAttributedString(string: "\u{25CF} ", attributes: [
                .font: font, .foregroundColor: Theme.languageColor(lang)]))
            text(lang)
        }
        if repo.stars > 0 {
            if out.length > 0 { out.append(gap) }
            icon(.star, c.secondaryLabel); text(Util.abbreviate(repo.stars))
        }
        if repo.isFork {
            if out.length > 0 { out.append(gap) }
            icon(.fork, c.secondaryLabel); text("fork")
        }
        if let pushed = repo.pushedAt {
            if out.length > 0 { out.append(gap) }
            text(Util.relativeTime(pushed))
        }
        return out
    }
}

/// A label with padding, for badges and chips.
final class PaddedLabel: UILabel {
    var insets = UIEdgeInsets(top: 2, left: 7, bottom: 2, right: 7)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right,
                      height: s.height + insets.top + insets.bottom)
    }
}

/// The stock subtitle / value1 cells with a tinted glyph on the left, self-sizing and on
/// Dynamic Type. Used by every list that is not a repo or an issue.
final class IconCell: UITableViewCell {

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        textLabel?.font = Theme.font(.body)
        textLabel?.adjustsFontForContentSizeCategory = true
        detailTextLabel?.font = Theme.font(style == .subtitle ? .footnote : .body)
        detailTextLabel?.adjustsFontForContentSizeCategory = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    static func dequeue(_ table: UITableView, style: UITableViewCell.CellStyle,
                        id: String, grouped: Bool = false) -> IconCell {
        let cell = (table.dequeueReusableCell(withIdentifier: id) as? IconCell)
            ?? IconCell(style: style, reuseIdentifier: id)
        Theme.style(cell, grouped: grouped)
        cell.accessoryType = .none
        cell.accessoryView = nil
        cell.selectionStyle = .default
        cell.imageView?.image = nil
        cell.textLabel?.attributedText = nil
        cell.textLabel?.font = Theme.font(.body)
        cell.textLabel?.numberOfLines = 1
        cell.textLabel?.textAlignment = .natural
        cell.detailTextLabel?.attributedText = nil
        cell.detailTextLabel?.numberOfLines = 1
        return cell
    }

    func setIcon(_ icon: Icon?, tint: UIColor) {
        imageView?.image = icon?.image(22)
        imageView?.tintColor = tint
    }
}
