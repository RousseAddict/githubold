import UIKit

/// Repo landing screen: a native header (owner, description, counts, star button and the
/// five destinations) over the rendered README, all in one scroll.
final class RepoDetailVC: UIViewController {

    private let repo: Repo
    private let doc = DocumentView()
    private let header = RepoHeaderView()

    private var isStarred: Bool?
    /// Whether the repo was starred when the screen opened: `repo.stars` already counts it.
    private var starredAtLoad = false
    private var renderedFragment: String?
    private var renderedRevision = -1

    init(repo: Repo) {
        self.repo = repo
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        CrashLogger.breadcrumb("RepoDetailVC: viewDidLoad \(repo.fullName)")
        title = repo.name
        navigationItem.largeTitleDisplayMode = .never

        doc.frame = view.bounds
        doc.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        doc.onLink = { [weak self] url in
            guard let self = self else { return }
            Util.open(url, from: self)
        }
        doc.onContentProcessTerminated = { [weak self] in
            guard let self = self, let f = self.renderedFragment else { return }
            self.render(f)
        }
        doc.stateView.onRetry = { [weak self] in self?.loadReadme() }
        view.addSubview(doc)

        header.configure(repo: repo)
        header.onStar = { [weak self] in self?.starTapped() }
        header.onDestination = { [weak self] d in self?.open(d) }
        doc.setHeader(header)

        // All of them run in parallel now: URLSession has no app-wide lock.
        loadReadme()
        loadStarState()
        loadLatestRun()
        loadCommitCount()
        loadPullCount()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard renderedRevision != Theme.revision else { return }
        view.backgroundColor = Theme.color(Theme.palette.background)
        header.applyTheme()
        doc.applyTheme()
        doc.headerDidChange()
        if let fragment = renderedFragment { render(fragment) } else { renderedRevision = Theme.revision }
    }

    // MARK: - Destinations

    private func open(_ d: RepoHeaderView.Destination) {
        let vc: UIViewController
        switch d {
        case .code:    vc = TreeVC.make(repo: repo, path: "", ref: repo.defaultBranch)
        case .issues:  vc = IssueListVC.make(repo: repo, kind: .issues)
        case .pulls:   vc = IssueListVC.make(repo: repo, kind: .pulls)
        case .commits: vc = CommitListVC.make(fullName: repo.fullName, ref: repo.defaultBranch)
        case .actions: vc = ActionsVC.make(fullName: repo.fullName, ref: repo.defaultBranch)
        }
        CrashLogger.breadcrumb("RepoDetailVC: open \(d)")
        navigationController?.pushViewController(vc, animated: true)
    }

    // MARK: - Star

    private func loadStarState() {
        GitHubAPI.isStarred(repo.fullName) { [weak self] result in
            guard let self = self, case .success(let starred) = result else { return }
            self.isStarred = starred
            self.starredAtLoad = starred
            self.header.setStarred(starred, count: self.repo.stars)
        }
    }

    private func starTapped() {
        guard let starred = isStarred else { return }
        if starred {
            // Only the removal is confirmed. Starring is additive and trivially undone;
            // unstarring on a mis-tap loses something the user chose to keep.
            Util.confirm("Unstar \(repo.name)?", action: "Unstar", from: self) { [weak self] in
                self?.setStar(false)
            }
        } else {
            setStar(true)
        }
    }

    private func setStar(_ starred: Bool) {
        header.setStarBusy(true)
        GitHubAPI.setStarred(repo.fullName, starred: starred) { [weak self] result in
            guard let self = self else { return }
            self.header.setStarBusy(false)
            switch result {
            case .success:
                self.isStarred = starred
                // The repo object predates the change, so the count is adjusted by hand.
                let others = self.repo.stars - (self.starredAtLoad ? 1 : 0)
                self.header.setStarred(starred, count: max(0, others + (starred ? 1 : 0)))
                Toast.show(starred ? "Starred" : "Unstarred", icon: starred ? .starFill : .star, from: self)
            case .failure(let err):
                Util.showError(err.localizedDescription)
            }
        }
    }

    // MARK: - Latest workflow run

    /// Puts the latest run's outcome on the Actions row. A repo with Actions switched off,
    /// a token without the scope, or a failed request leave the row as it was.
    private func loadLatestRun() {
        GitHubAPI.workflowRuns(repo.fullName, perPage: 1) { [weak self] result in
            guard let self = self, case .success(let runs) = result, let latest = runs.first else { return }
            self.header.setLatestRun(latest)
            self.doc.headerDidChange()
        }
    }

    // MARK: - Commit count

    /// Puts the default branch's commit total on the Commits row. An empty repo or a
    /// failed request leave the row without one.
    private func loadCommitCount() {
        GitHubAPI.commitCount(repo.fullName, ref: repo.defaultBranch) { [weak self] result in
            guard let self = self, case .success(let n) = result, n > 0 else { return }
            self.header.setCommitCount(n)
            self.doc.headerDidChange()
        }
    }

    // MARK: - Issue and pull request counts

    /// GitHub's `open_issues_count` adds the open pull requests to the open issues, so the
    /// Issues row waits for the pull request count and shows the difference. At zero there
    /// is neither, and nothing to ask. A failed request leaves both rows without a number.
    private func loadPullCount() {
        guard repo.openIssues > 0 else { header.setOpenPulls(0); return }
        GitHubAPI.openPullCount(repo.fullName) { [weak self] result in
            guard let self = self, case .success(let n) = result else { return }
            self.header.setOpenPulls(n)
            self.doc.headerDidChange()
        }
    }

    // MARK: - README

    private func loadReadme() {
        doc.stateView.hide()
        header.setReadmeLoading(true)
        GitHubAPI.readmeHTML(repo.fullName) { [weak self] result in
            guard let self = self else { return }
            self.header.setReadmeLoading(false)
            switch result {
            case .success(let html):
                self.render(html)
            case .failure(.notFound):
                // A missing README is not a failure: the header is still worth reading.
                self.render("<p class=\"e\">No README in this repository.</p>")
            case .failure(let err):
                self.render("<p class=\"e\">Couldn't load the README. \(Util.escapeHTML(err.localizedDescription))</p>")
                self.header.showReadmeRetry { [weak self] in self?.loadReadme() }
            }
        }
    }

    /// Links resolve against the file view on github.com, images against the raw host.
    private func render(_ fragment: String) {
        renderedFragment = fragment
        renderedRevision = Theme.revision
        let branch = Util.escapePath(repo.defaultBranch)
        let name = Util.escapePath(repo.fullName)
        let rawBase = URL(string: "https://raw.githubusercontent.com/\(name)/\(branch)/")
        let pageBase = URL(string: "https://github.com/\(name)/blob/\(branch)/")
        let html = Util.htmlDocument(Util.absolutizeImages(fragment, base: rawBase))
        doc.load(html: html, baseURL: pageBase, keepOffset: true)
    }
}

// MARK: - Header

/// Owner, name, badges, description, counts, the star button, the destination card and
/// the README caption. Sized by Auto Layout; `DocumentView` measures it for the inset.
final class RepoHeaderView: UIView {

    enum Destination: CaseIterable { case code, issues, pulls, commits, actions }

    var onStar: (() -> Void)?
    var onDestination: ((Destination) -> Void)?

    private let avatar = UIImageView()
    private let ownerLabel = UILabel()
    private let nameLabel = UILabel()
    private let badges = UIStackView()
    private let descLabel = UILabel()
    private let statsLabel = UILabel()
    private let starButton = UIButton(type: .custom)
    private let starSpinner = UIActivityIndicatorView(style: .gray)
    private let card = UIView()
    private var rows: [Destination: MenuRow] = [:]
    private let readmeCaption = UILabel()
    private let readmeIcon = UIImageView(image: Icon.book.image(16))
    private let readmeSpinner = UIActivityIndicatorView(style: .gray)
    private let readmeRetry = UIButton(type: .system)
    private var retryAction: (() -> Void)?
    private var repo: Repo?
    private var starred: Bool?
    private var starCount = 0
    private var latestRun: WorkflowRun?
    private var commitCount: Int?
    private var openPulls: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)

        avatar.layer.cornerRadius = 4
        avatar.layer.masksToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.widthAnchor.constraint(equalToConstant: 20).isActive = true
        avatar.heightAnchor.constraint(equalToConstant: 20).isActive = true

        ownerLabel.font = Theme.font(.subheadline)
        let ownerRow = UIStackView(arrangedSubviews: [avatar, ownerLabel])
        ownerRow.spacing = 8
        ownerRow.alignment = .center

        nameLabel.font = Theme.font(.title1, weight: .bold)
        nameLabel.numberOfLines = 0
        nameLabel.adjustsFontForContentSizeCategory = true

        badges.spacing = 6
        let badgeRow = UIStackView(arrangedSubviews: [badges, UIView()])

        descLabel.font = Theme.font(.body)
        descLabel.numberOfLines = 0
        descLabel.adjustsFontForContentSizeCategory = true

        statsLabel.numberOfLines = 0

        starButton.titleLabel?.font = Theme.font(.subheadline, weight: .semibold)
        starButton.layer.cornerRadius = 8
        starButton.layer.borderWidth = 1
        starButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 14)
        starButton.titleEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: -6)
        starButton.addTarget(self, action: #selector(starTapped), for: .touchUpInside)
        starButton.isHidden = true
        starSpinner.hidesWhenStopped = true
        let starRow = UIStackView(arrangedSubviews: [starButton, starSpinner, UIView()])
        starRow.spacing = 10
        starRow.alignment = .center

        card.layer.cornerRadius = 12
        card.layer.borderWidth = 1
        card.layer.masksToBounds = true
        let cardStack = UIStackView()
        cardStack.axis = .vertical
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cardStack)
        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: card.topAnchor),
            cardStack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            cardStack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            cardStack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        for (i, d) in Destination.allCases.enumerated() {
            let row = MenuRow()
            row.showsSeparator = i < Destination.allCases.count - 1
            row.addTarget(self, action: #selector(rowTapped(_:)), for: .touchUpInside)
            row.tag = i
            rows[d] = row
            cardStack.addArrangedSubview(row)
        }

        readmeCaption.text = "README"
        readmeCaption.font = Theme.font(.footnote, weight: .semibold)
        readmeSpinner.hidesWhenStopped = true
        readmeRetry.setTitle("Retry", for: .normal)
        readmeRetry.titleLabel?.font = Theme.font(.footnote, weight: .semibold)
        readmeRetry.isHidden = true
        readmeRetry.addTarget(self, action: #selector(readmeRetryTapped), for: .touchUpInside)
        let readmeRow = UIStackView(arrangedSubviews: [readmeIcon, readmeCaption, readmeSpinner, UIView(), readmeRetry])
        readmeRow.spacing = 6
        readmeRow.alignment = .center

        let stack = UIStackView(arrangedSubviews: [ownerRow, nameLabel, badgeRow, descLabel, statsLabel,
                                                   starRow, card, readmeRow])
        stack.axis = .vertical
        stack.spacing = 8
        stack.setCustomSpacing(4, after: ownerRow)
        stack.setCustomSpacing(12, after: descLabel)
        stack.setCustomSpacing(14, after: statsLabel)
        stack.setCustomSpacing(18, after: starRow)
        stack.setCustomSpacing(24, after: card)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(repo: Repo) {
        self.repo = repo
        starCount = repo.stars
        ownerLabel.text = repo.ownerLogin
        nameLabel.text = repo.name
        Avatar.load(repo.ownerAvatarURL, into: avatar, login: repo.ownerLogin, points: 20)
        descLabel.text = repo.description
        descLabel.isHidden = (repo.description ?? "").isEmpty
        applyTheme()
    }

    func applyTheme() {
        guard let repo = repo else { return }
        let c = Theme.ui
        let bg = Theme.color(Theme.palette.background)
        backgroundColor = bg
        ownerLabel.textColor = c.secondaryLabel
        nameLabel.textColor = c.label
        descLabel.textColor = c.label

        badges.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if repo.isPrivate { badges.addArrangedSubview(badge("Private", c.secondaryLabel, c.separator)) }
        if repo.isArchived { badges.addArrangedSubview(badge("Archived", c.pending, c.pending)) }
        if repo.isFork { badges.addArrangedSubview(badge("Fork", c.secondaryLabel, c.separator)) }
        badges.superview?.isHidden = badges.arrangedSubviews.isEmpty

        statsLabel.attributedText = stats(repo)

        card.backgroundColor = Theme.mode == .light ? Theme.color("#F6F8FA") : c.cell
        card.layer.borderColor = c.separator.cgColor
        configureRows()

        readmeCaption.textColor = c.secondaryLabel
        readmeIcon.tintColor = c.secondaryLabel
        readmeSpinner.style = c.isDark ? .white : .gray
        starSpinner.style = c.isDark ? .white : .gray
        readmeRetry.tintColor = c.accent
        if let s = starred { setStarred(s, count: starCount) }
    }

    private func badge(_ text: String, _ color: UIColor, _ border: UIColor) -> UILabel {
        let l = PaddedLabel()
        l.text = text
        l.font = Theme.font(.caption1, weight: .semibold)
        l.textColor = color
        l.layer.borderColor = border.cgColor
        l.layer.borderWidth = 1
        l.layer.cornerRadius = 10
        l.layer.masksToBounds = true
        return l
    }

    private func stats(_ repo: Repo) -> NSAttributedString {
        let c = Theme.ui
        let font = Theme.font(.subheadline)
        let bold = Theme.font(.subheadline, weight: .semibold)
        let out = NSMutableAttributedString()
        func item(_ icon: Icon?, _ value: String, _ word: String) {
            if out.length > 0 { out.append(NSAttributedString(string: "     ", attributes: [.font: font])) }
            if let icon = icon {
                let a = NSTextAttachment()
                a.image = icon.colored(c.secondaryLabel, size: 15)
                a.bounds = CGRect(x: 0, y: -2.5, width: 15, height: 15)
                out.append(NSAttributedString(attachment: a))
                out.append(NSAttributedString(string: " ", attributes: [.font: font]))
            }
            out.append(NSAttributedString(string: value, attributes: [.font: bold, .foregroundColor: c.label]))
            out.append(NSAttributedString(string: " " + word, attributes: [.font: font, .foregroundColor: c.secondaryLabel]))
        }
        item(.star, Util.abbreviate(starCount), starCount == 1 ? "star" : "stars")
        item(.fork, Util.abbreviate(repo.forks), repo.forks == 1 ? "fork" : "forks")
        if let lang = repo.language {
            out.append(NSAttributedString(string: "     \u{25CF} ", attributes: [
                .font: font, .foregroundColor: Theme.languageColor(lang)]))
            out.append(NSAttributedString(string: lang, attributes: [.font: font, .foregroundColor: c.secondaryLabel]))
        }
        return out
    }

    private func configureRows() {
        guard let repo = repo else { return }
        let c = Theme.ui
        rows[.code]?.configure(icon: .file, tint: c.secondaryLabel, title: "Code", detail: repo.defaultBranch)
        // Both stay blank until the pull request count is in: see RepoDetailVC.loadPullCount.
        let issues = openPulls.map { max(0, repo.openIssues - $0) }
        rows[.issues]?.configure(icon: .issueOpen, tint: c.open, title: "Issues",
                                 detail: issues.flatMap { $0 > 0 ? Util.abbreviate($0) : nil })
        rows[.pulls]?.configure(icon: .pullRequest, tint: c.accent, title: "Pull Requests",
                                detail: openPulls.flatMap { $0 > 0 ? Util.abbreviate($0) : nil })
        rows[.commits]?.configure(icon: .commit, tint: c.secondaryLabel, title: "Commits",
                                  detail: commitCount.map { Util.abbreviate($0) })
        if let run = latestRun {
            let (word, color) = RunStyle.summary(run)
            rows[.actions]?.configure(icon: RunStyle.icon(run), tint: color, title: "Actions",
                                      detail: word, detailColor: color)
        } else {
            rows[.actions]?.configure(icon: .actions, tint: c.secondaryLabel, title: "Actions", detail: nil)
        }
    }

    func setLatestRun(_ run: WorkflowRun) {
        latestRun = run
        configureRows()
    }

    func setOpenPulls(_ n: Int) {
        openPulls = n
        configureRows()
    }

    func setCommitCount(_ n: Int) {
        commitCount = n
        configureRows()
    }

    func setStarred(_ starred: Bool, count: Int) {
        self.starred = starred
        starCount = count
        let c = Theme.ui
        starButton.isHidden = false
        starButton.setTitle(starred ? "Starred" : "Star", for: .normal)
        starButton.setImage((starred ? Icon.starFill : Icon.star).image(16), for: .normal)
        starButton.tintColor = starred ? c.pending : c.label
        starButton.setTitleColor(c.label, for: .normal)
        starButton.setTitleColor(c.secondaryLabel, for: .highlighted)
        starButton.backgroundColor = Theme.mode == .light ? Theme.color("#F6F8FA") : c.cell
        starButton.layer.borderColor = c.separator.cgColor
        if let repo = repo { statsLabel.attributedText = stats(repo) }
    }

    func setStarBusy(_ busy: Bool) {
        starButton.isEnabled = !busy
        starButton.alpha = busy ? 0.5 : 1
        busy ? starSpinner.startAnimating() : starSpinner.stopAnimating()
    }

    func setReadmeLoading(_ loading: Bool) {
        loading ? readmeSpinner.startAnimating() : readmeSpinner.stopAnimating()
        if loading { readmeRetry.isHidden = true }
    }

    func showReadmeRetry(_ action: @escaping () -> Void) {
        retryAction = action
        readmeRetry.isHidden = false
    }

    @objc private func readmeRetryTapped() { retryAction?() }
    @objc private func starTapped() { onStar?() }

    @objc private func rowTapped(_ sender: MenuRow) {
        onDestination?(Destination.allCases[sender.tag])
    }
}

/// One tappable row in a card: glyph, title, optional detail, chevron, inset hairline.
final class MenuRow: UIControl {

    var showsSeparator = true { didSet { separator.isHidden = !showsSeparator } }

    private let icon = UIImageView()
    private let title = UILabel()
    private let detail = UILabel()
    private let chevron = UIImageView(image: Icon.chevronRight.image(12))
    private let separator = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        icon.contentMode = .center
        title.font = Theme.font(.body)
        title.adjustsFontForContentSizeCategory = true
        detail.font = Theme.font(.body)
        detail.adjustsFontForContentSizeCategory = true
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detail.textAlignment = .right
        chevron.contentMode = .center

        [icon, title, detail, chevron, separator].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 46),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 22),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            title.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 11),
            title.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -11),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            detail.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
            detail.centerYAnchor.constraint(equalTo: centerYAnchor),
            detail.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -8),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 12),
            separator.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(icon i: Icon, tint: UIColor, title t: String, detail d: String?,
                   detailColor: UIColor? = nil) {
        let c = Theme.ui
        icon.image = i.image(20)
        icon.tintColor = tint
        title.text = t
        title.textColor = c.label
        detail.text = d
        detail.textColor = detailColor ?? c.secondaryLabel
        chevron.tintColor = c.tertiaryLabel
        separator.backgroundColor = c.separator
    }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? Theme.ui.selection : .clear }
    }
}

/// How a workflow run reads: glyph, word and colour, shared by the repo header and the
/// Actions list.
enum RunStyle {
    static func icon(_ run: WorkflowRun) -> Icon {
        guard run.isFinished else { return run.status == "queued" ? .clock : .dot }
        switch run.conclusion ?? "" {
        case "success":            return .check
        case "skipped", "neutral": return .slash
        case "cancelled":          return .slash
        default:                   return .xmark
        }
    }

    static func color(_ run: WorkflowRun) -> UIColor {
        let c = Theme.ui
        guard run.isFinished else { return c.pending }
        switch run.conclusion ?? "" {
        case "success":                         return c.success
        case "skipped", "neutral", "cancelled": return c.secondaryLabel
        default:                                return c.failure
        }
    }

    /// "passing" / "failing" / "running", as a CI badge says it.
    static func summary(_ run: WorkflowRun) -> (String, UIColor) {
        guard run.isFinished else { return (run.status == "queued" ? "queued" : "running", color(run)) }
        switch run.conclusion ?? "" {
        case "success": return ("passing", color(run))
        case "skipped", "neutral", "cancelled": return (run.conclusion ?? "", color(run))
        default: return ("failing", color(run))
        }
    }
}
