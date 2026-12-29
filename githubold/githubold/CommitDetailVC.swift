import UIKit

/// One commit: the whole message, rewrapped for the screen and selectable; who wrote it and
/// who committed it; its SHA, parents and signature; the line totals and the files it
/// touched; and a link to GitHub, which has the diff this app does not show.
///
/// Opened from the history, the commit is already in hand, so everything but the files is
/// on screen at once. Opened from a parent row there is only a SHA, and the first load
/// fills the whole screen.
final class CommitDetailVC: UITableViewController {

    private var fullName = ""
    private var sha = ""
    private var commit: Commit?
    private var detail: CommitDetail?
    /// Why the changed files could not be loaded, shown in their section.
    private var filesError: String?
    private var isLoading = false
    private var themed = -1

    private let stateView = ListStateView()

    private enum Row {
        case message
        case author, committer, coAuthor(String)
        case sha, parent(index: Int, sha: String), signature
        case totals, file(CommitFile), loading, failed(String)
        case web
    }
    private var sections: [[Row]] = []
    private var filesSection = -1

    private static let dates: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    private static let numbers: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    /// Built on the inherited `init(style:)`, like every table screen here (see ProfileVC).
    static func make(fullName: String, sha: String, commit: Commit?) -> CommitDetailVC {
        let vc = CommitDetailVC(style: .grouped)
        vc.fullName = fullName
        vc.sha = sha
        vc.commit = commit
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Commit"
        navigationItem.largeTitleDisplayMode = .never
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 50
        tableView.register(CommitMessageCell.self, forCellReuseIdentifier: CommitMessageCell.reuseID)
        tableView.register(PersonCell.self, forCellReuseIdentifier: PersonCell.reuseID)

        stateView.onRetry = { [weak self] in self?.load() }
        stateView.attach(to: tableView)

        rebuild()
        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard themed != Theme.revision else { return }
        themed = Theme.revision
        Theme.style(tableView)
        stateView.applyTheme()
        tableView.reloadData()
    }

    // MARK: - Loading

    private func load() {
        guard !isLoading else { return }
        isLoading = true
        filesError = nil
        if commit == nil { stateView.showLoading() }
        rebuild()
        tableView.reloadData()

        GitHubAPI.commit(fullName, sha: sha) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            switch result {
            case .success(let d):
                self.detail = d
                self.commit = d.commit
                self.stateView.hide()
            case .failure(let err):
                if self.commit == nil {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else {
                    self.filesError = err.localizedDescription
                }
            }
            self.rebuild()
            self.tableView.reloadData()
            if let y = Demo.scroll {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    self.tableView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                }
            }
        }
    }

    private func rebuild() {
        guard let c = commit else {
            sections = []
            filesSection = -1
            return
        }
        var s: [[Row]] = [[.message]]

        var people: [Row] = [.author]
        if c.committedBySomeoneElse { people.append(.committer) }
        people += c.coAuthors.map { Row.coAuthor($0) }
        s.append(people)

        var info: [Row] = [.sha]
        info += c.parents.enumerated().map { Row.parent(index: $0.offset, sha: $0.element) }
        if c.isSigned { info.append(.signature) }
        s.append(info)

        filesSection = s.count
        if let d = detail {
            s.append([.totals] + d.files.map { Row.file($0) })
        } else if let e = filesError {
            s.append([.failed(e)])
        } else {
            s.append([.loading])
        }

        s.append([.web])
        sections = s
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { return sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections[section].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == filesSection ? "Changes" : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == filesSection, let d = detail else { return nil }
        if d.files.isEmpty { return "No files changed." }
        if d.files.count >= GitHubAPI.commitFilesPerPage {
            return "Only the first \(d.files.count) files are listed. GitHub has the rest, and the diff."
        }
        return nil
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = Theme.ui.secondaryLabel
    }

    override func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = Theme.ui.secondaryLabel
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let c = commit else { return UITableViewCell() }
        let ui = Theme.ui

        switch sections[indexPath.section][indexPath.row] {
        case .message:
            let cell = tableView.dequeueReusableCell(withIdentifier: CommitMessageCell.reuseID,
                                                     for: indexPath) as! CommitMessageCell
            cell.configure(title: c.title, body: Commit.reflow(c.body))
            cell.onLink = { [weak self] url in
                guard let self = self else { return }
                Util.open(url, from: self)
            }
            return cell

        case .author:
            // The git name is shown next to the login only when it says something more.
            let aside = c.authorLogin != nil && !c.authorGitName.isEmpty
                && c.authorGitName.lowercased() != c.authorName.lowercased() ? c.authorGitName : nil
            return person(tableView, indexPath, name: c.authorName, aside: aside,
                          detail: "Authored " + when(c.date), avatarURL: c.authorAvatarURL)

        case .committer:
            // GitHub's own commits (merges and edits on the website) come from "web-flow".
            let login = c.committerLogin == "web-flow" ? nil : c.committerLogin
            return person(tableView, indexPath, name: login ?? c.committerGitName, aside: nil,
                          detail: "Committed " + when(c.committedAt), avatarURL: c.committerAvatarURL)

        case .coAuthor(let name):
            return person(tableView, indexPath, name: name, aside: nil, detail: "Co-author", avatarURL: nil)

        case .sha:
            let cell = IconCell.dequeue(tableView, style: .subtitle, id: "SHACell", grouped: true)
            cell.setIcon(.commit, tint: ui.tertiaryLabel)
            cell.textLabel?.font = Theme.mono(Util.scaled(13), weight: .semibold)
            cell.textLabel?.adjustsFontSizeToFitWidth = true
            cell.textLabel?.minimumScaleFactor = 0.5
            cell.textLabel?.text = c.sha
            cell.detailTextLabel?.text = "Tap to copy"
            return cell

        case .parent(let index, let parent):
            let cell = IconCell.dequeue(tableView, style: .value1, id: "ParentCell", grouped: true)
            cell.setIcon(.commit, tint: ui.tertiaryLabel)
            cell.textLabel?.text = c.parents.count > 1 ? "Parent \(index + 1)" : "Parent"
            cell.detailTextLabel?.attributedText = NSAttributedString(string: String(parent.prefix(7)), attributes: [
                .font: Theme.mono(Util.scaled(14), weight: .semibold), .foregroundColor: ui.accent])
            cell.accessoryType = .disclosureIndicator
            return cell

        case .signature:
            let cell = IconCell.dequeue(tableView, style: .subtitle, id: "SignatureCell", grouped: true)
            cell.setIcon(.lock, tint: c.isVerified ? ui.success : ui.pending)
            cell.textLabel?.text = c.isVerified ? "Verified signature" : "Unverified signature"
            cell.detailTextLabel?.text = c.isVerified ? nil
                : c.verificationReason.replacingOccurrences(of: "_", with: " ").capitalizingFirst
            cell.selectionStyle = .none
            return cell

        case .totals:
            let cell = IconCell.dequeue(tableView, style: .value1, id: "TotalsCell", grouped: true)
            let d = detail
            let s = NSMutableAttributedString()
            s.append(NSAttributedString(string: "+" + number(d?.additions ?? 0), attributes: [
                .font: Theme.font(.body, weight: .semibold), .foregroundColor: ui.open]))
            s.append(NSAttributedString(string: "   −" + number(d?.deletions ?? 0), attributes: [
                .font: Theme.font(.body, weight: .semibold), .foregroundColor: ui.closed]))
            cell.textLabel?.attributedText = s
            let n = d?.files.count ?? 0
            let capped = n >= GitHubAPI.commitFilesPerPage
            cell.detailTextLabel?.text = "\(n)\(capped ? "+" : "") file\(n == 1 ? "" : "s")"
            cell.selectionStyle = .none
            return cell

        case .file(let f):
            return fileCell(tableView, f)

        case .loading:
            let cell = IconCell.dequeue(tableView, style: .default, id: "LoadingCell", grouped: true)
            cell.textLabel?.text = "Loading changes…"
            cell.textLabel?.textColor = ui.secondaryLabel
            let spinner = UIActivityIndicatorView(style: ui.isDark ? .white : .gray)
            spinner.startAnimating()
            cell.accessoryView = spinner
            cell.selectionStyle = .none
            return cell

        case .failed(let message):
            let cell = IconCell.dequeue(tableView, style: .subtitle, id: "FailedCell", grouped: true)
            cell.setIcon(.info, tint: ui.pending)
            cell.textLabel?.text = "Couldn't load the changes. Tap to retry."
            cell.textLabel?.numberOfLines = 0
            cell.detailTextLabel?.text = message
            cell.detailTextLabel?.numberOfLines = 0
            return cell

        case .web:
            let cell = IconCell.dequeue(tableView, style: .value1, id: "WebCell", grouped: true)
            cell.setIcon(.link, tint: ui.accent)
            cell.textLabel?.text = "View on GitHub"
            cell.textLabel?.textColor = ui.accent
            let n = c.commentCount
            cell.detailTextLabel?.text = n > 0 ? "\(n) comment\(n == 1 ? "" : "s")" : nil
            return cell
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let c = commit else { return }
        switch sections[indexPath.section][indexPath.row] {
        case .sha:
            UIPasteboard.general.string = c.sha
            Toast.show("SHA copied", icon: .check, from: self)
        case .parent(_, let parent):
            navigationController?.pushViewController(
                CommitDetailVC.make(fullName: fullName, sha: parent, commit: nil), animated: true)
        case .failed:
            load()
        case .web:
            let link = c.htmlURL ?? "https://github.com/\(fullName)/commit/\(c.sha)"
            if let url = URL(string: link) { Util.open(url, from: self) }
        default:
            break
        }
    }

    // MARK: - Cells

    private func person(_ tableView: UITableView, _ indexPath: IndexPath, name: String, aside: String?,
                        detail: String, avatarURL: String?) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: PersonCell.reuseID, for: indexPath) as! PersonCell
        cell.configure(name: name, aside: aside, detail: detail, avatarURL: avatarURL)
        return cell
    }

    /// The file name on top, where it is never cut; below it the line counts, the change
    /// when it is not a plain edit, and the folder (or the old path of a rename).
    private func fileCell(_ tableView: UITableView, _ f: CommitFile) -> UITableViewCell {
        let ui = Theme.ui
        let cell = IconCell.dequeue(tableView, style: .subtitle, id: "FileCell", grouped: true)
        let tint: UIColor
        switch f.status {
        case "added":              tint = ui.open
        case "removed":            tint = ui.closed
        case "renamed", "copied":  tint = ui.merged
        default:                   tint = ui.pending
        }
        cell.setIcon(.file, tint: tint)

        let path = f.filename as NSString
        let dir = path.deletingLastPathComponent
        cell.textLabel?.font = Theme.font(.subheadline, weight: .medium)
        cell.textLabel?.lineBreakMode = .byTruncatingMiddle
        cell.textLabel?.text = path.lastPathComponent

        let small = Theme.font(.footnote)
        let detail = NSMutableAttributedString()
        func add(_ s: String, _ color: UIColor) {
            if detail.length > 0 && !s.hasPrefix(" ") {
                detail.append(NSAttributedString(string: "  ·  ", attributes: [.font: small, .foregroundColor: ui.secondaryLabel]))
            }
            detail.append(NSAttributedString(string: s, attributes: [.font: small, .foregroundColor: color]))
        }
        if f.additions > 0 { add("+" + number(f.additions), ui.open) }
        if f.deletions > 0 { add((f.additions > 0 ? " " : "") + "−" + number(f.deletions), ui.closed) }
        if let old = f.previousFilename, f.status == "renamed" || f.status == "copied" {
            let sameDir = (old as NSString).deletingLastPathComponent == dir
            add("\(f.status) from " + (sameDir ? (old as NSString).lastPathComponent : old), ui.secondaryLabel)
        } else {
            if f.status != "modified" { add(f.status, ui.secondaryLabel) }
            if !dir.isEmpty { add(dir, ui.secondaryLabel) }
        }
        cell.detailTextLabel?.attributedText = detail
        cell.detailTextLabel?.lineBreakMode = .byTruncatingMiddle
        cell.selectionStyle = .none
        return cell
    }

    private func when(_ date: Date?) -> String {
        guard let date = date else { return "" }
        return Util.relativeTime(date) + " · " + CommitDetailVC.dates.string(from: date)
    }

    private func number(_ n: Int) -> String {
        return CommitDetailVC.numbers.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

private extension String {
    var capitalizingFirst: String { return prefix(1).uppercased() + dropFirst() }
}

// MARK: - Message cell

/// The message: the subject in bold and the body below it, in one selectable text view so
/// any part can be copied, with web links tappable. List items get a hanging indent so a
/// wrapped item lines up under its own text rather than under the dash.
final class CommitMessageCell: UITableViewCell, UITextViewDelegate {

    static let reuseID = "CommitMessageCell"

    var onLink: ((URL) -> Void)?

    private let textView = UITextView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.dataDetectorTypes = [.link]
        textView.delegate = self
        textView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(textView)

        let m = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: m.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: m.trailingAnchor),
            textView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            textView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(title: String, body: String) {
        let c = Theme.ui
        Theme.style(self, grouped: true)
        textView.linkTextAttributes = [.foregroundColor: c.accent]

        let titleStyle = NSMutableParagraphStyle()
        titleStyle.paragraphSpacing = body.isEmpty ? 0 : 10
        let s = NSMutableAttributedString(string: title, attributes: [
            .font: Theme.font(.title3, weight: .semibold), .foregroundColor: c.label,
            .paragraphStyle: titleStyle])

        let font = Theme.font(.callout)
        for line in body.isEmpty ? [] : body.components(separatedBy: "\n") {
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 2
            let indent = String(line.prefix(while: { $0 == " " }))
            if let marker = Commit.listMarker(String(line.dropFirst(indent.count))) {
                style.headIndent = ((indent + marker) as NSString).size(withAttributes: [.font: font]).width
            }
            s.append(NSAttributedString(string: "\n" + line, attributes: [
                .font: font, .foregroundColor: c.label, .paragraphStyle: style]))
        }
        textView.attributedText = s
    }

    func textView(_ textView: UITextView, shouldInteractWith URL: URL, in characterRange: NSRange,
                  interaction: UITextItemInteraction) -> Bool {
        guard interaction == .invokeDefaultAction else { return true }
        onLink?(URL)
        return false
    }
}

// MARK: - Person cell

/// Someone in a commit: avatar, name (with the git name beside the login when they
/// differ), and what they did when.
final class PersonCell: UITableViewCell {

    static let reuseID = "PersonCell"

    private let avatar = UIImageView()
    private let nameLabel = UILabel()
    private let detailLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        avatar.layer.cornerRadius = 16
        avatar.layer.masksToBounds = true
        avatar.contentMode = .scaleAspectFill
        avatar.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.numberOfLines = 0
        detailLabel.numberOfLines = 0

        let column = UIStackView(arrangedSubviews: [nameLabel, detailLabel])
        column.axis = .vertical
        column.spacing = 2
        column.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatar)
        contentView.addSubview(column)
        let m = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: m.leadingAnchor),
            avatar.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatar.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 8),
            avatar.widthAnchor.constraint(equalToConstant: 32),
            avatar.heightAnchor.constraint(equalToConstant: 32),
            column.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: m.trailingAnchor),
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])
        separatorInset = UIEdgeInsets(top: 0, left: 60, bottom: 0, right: 0)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(name: String, aside: String?, detail: String, avatarURL: String?) {
        let c = Theme.ui
        Theme.style(self, grouped: true)
        let s = NSMutableAttributedString(string: name, attributes: [
            .font: Theme.font(.body, weight: .semibold), .foregroundColor: c.label])
        if let aside = aside {
            s.append(NSAttributedString(string: "  " + aside, attributes: [
                .font: Theme.font(.subheadline), .foregroundColor: c.secondaryLabel]))
        }
        nameLabel.attributedText = s
        detailLabel.font = Theme.font(.footnote)
        detailLabel.textColor = c.secondaryLabel
        detailLabel.text = detail
        Avatar.load(avatarURL, into: avatar, login: name, points: 32)
    }
}
