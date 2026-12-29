import UIKit

/// One issue / pull request: a native header (state, title, branches, merge), then the
/// body and the whole comment thread as one GitHub-rendered document, and a toolbar for
/// commenting and closing.
///
/// The thread is one HTML document in one web view rather than a table of per-comment
/// web views: GitHub already hands back rendered HTML for each body (`.full+json`).
final class IssueDetailVC: UIViewController {

    private let repoFullName: String
    private var issue: Issue

    private let doc = DocumentView()
    private let header = IssueHeaderView()
    private var comments: [Comment] = []
    private var commentsFailed = false
    private var hasRendered = false
    /// -1 until the thread has been rendered once; compared against `Theme.revision` to
    /// redraw after a reading-theme change made while this screen was in the nav stack.
    private var renderedRevision = -1
    /// Set while a tap on Merge is waiting on a refetch of `mergeable`, so the sheet is
    /// raised once the answer arrives instead of the tap silently doing nothing.
    private var mergeAfterRefresh = false
    private var busy = false

    init(repoFullName: String, issue: Issue) {
        self.repoFullName = repoFullName
        self.issue = issue
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // The number is in the header, next to the state.
        title = issue.isPullRequest ? "Pull Request" : "Issue"
        navigationItem.largeTitleDisplayMode = .never

        doc.frame = view.bounds
        doc.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        doc.onLink = { [weak self] url in
            guard let self = self else { return }
            Util.open(url, from: self)
        }
        doc.onContentProcessTerminated = { [weak self] in self?.render() }
        doc.stateView.onRetry = { [weak self] in self?.load() }
        view.addSubview(doc)

        header.onMerge = { [weak self] in self?.mergeTapped() }
        header.configure(issue: issue, repoFullName: repoFullName)
        doc.setHeader(header)

        updateToolbar()
        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            Theme.styleToolbar(nav.toolbar)
            nav.setToolbarHidden(false, animated: animated)
        }
        guard renderedRevision != Theme.revision else { return }
        view.backgroundColor = Theme.color(Theme.palette.background)
        doc.applyTheme()
        header.configure(issue: issue, repoFullName: repoFullName)
        doc.headerDidChange()
        if hasRendered { render() } else { renderedRevision = Theme.revision }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
    }

    // MARK: - Toolbar

    /// A merged PR gets no state button: GitHub answers 405 to reopening one, and closing
    /// it again is meaningless. Commenting stays available.
    private func updateToolbar() {
        let c = Theme.ui
        var items: [UIBarButtonItem] = []
        if !issue.isMerged {
            let noun = issue.isPullRequest ? "Pull Request" : "Issue"
            let state = UIBarButtonItem(title: issue.isClosed ? "Reopen \(noun)" : "Close \(noun)",
                                        style: .plain, target: self, action: #selector(stateTapped))
            state.tintColor = issue.isClosed ? c.open : c.destructive
            items.append(state)
        }
        items.append(UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil))
        let compose = UIBarButtonItem(barButtonSystemItem: .compose, target: self, action: #selector(commentTapped))
        items.append(compose)
        items.forEach { $0.isEnabled = !busy }
        setToolbarItems(items, animated: false)
    }

    private func setBusy(_ b: Bool) {
        busy = b
        updateToolbar()
        header.setMergeBusy(b)
    }

    // MARK: - Comment

    @objc private func commentTapped() {
        let compose = ComposeVC.make(title: "Comment on #\(issue.number)", prompt: "Leave a comment")
        compose.onSend = { [weak self] text in self?.postComment(text) }
        let nav = UINavigationController(rootViewController: compose)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true, completion: nil)
    }

    private func postComment(_ text: String) {
        setBusy(true)
        GitHubAPI.addComment(repoFullName, number: issue.number, body: text) { [weak self] result in
            guard let self = self else { return }
            self.setBusy(false)
            switch result {
            case .success(let comment):
                // The POST response is the created comment in full (with body_html), so
                // the thread is appended to locally rather than refetched.
                self.comments.append(comment)
                self.render(scrollToEnd: true)
                Toast.show("Comment posted", icon: .comment, from: self)
            case .failure(let err):
                Util.showError(err.localizedDescription)
            }
        }
    }

    // MARK: - Close / reopen

    /// Both directions are confirmed: either is a visible event on a shared thread that
    /// everyone watching it is notified about.
    @objc private func stateTapped() {
        let closing = !issue.isClosed
        let noun = issue.isPullRequest ? "pull request" : "issue"
        Util.confirm(closing ? "Close this \(noun)?" : "Reopen this \(noun)?",
                     action: closing ? "Close" : "Reopen", destructive: closing, from: self) { [weak self] in
            self?.setState(closing ? .closed : .open)
        }
    }

    private func setState(_ state: GitHubAPI.IssueState) {
        setBusy(true)
        GitHubAPI.setIssueState(repoFullName, number: issue.number, state: state) { [weak self] result in
            guard let self = self else { return }
            self.setBusy(false)
            switch result {
            case .success(let updated):
                // PATCH /issues/N returns the issue shape, which lacks a PR's branches and
                // mergeability: keep those from what is already on screen.
                self.issue = self.issue.isPullRequest ? self.merge(updated) : updated
                self.applyIssue()
                Toast.show(updated.isClosed ? "Closed" : "Reopened", from: self)
            case .failure(let err):
                Util.showError(err.localizedDescription)
            }
        }
    }

    private func merge(_ fresh: Issue) -> Issue {
        return fresh.withPullRequestFields(from: issue)
    }

    // MARK: - Merge

    private func mergeTapped() {
        // `mergeable` is computed in the background and comes back null until the check
        // finishes — which is not "no". One refetch is enough in practice; if it is still
        // null after that, say so rather than sending a merge that would 405.
        guard let mergeable = issue.mergeable else {
            if mergeAfterRefresh {
                mergeAfterRefresh = false
                Util.showError("GitHub is still checking whether this can be merged. Try again in a moment.",
                               title: "Not Ready")
                return
            }
            mergeAfterRefresh = true
            header.setMergeBusy(true)
            refreshIssue()
            return
        }
        mergeAfterRefresh = false

        guard mergeable else {
            Util.showError("This pull request has conflicts and can't be merged from here.",
                           title: "Can't Merge")
            return
        }

        let sheet = UIAlertController(title: "Merge #\(issue.number)", message: issue.title,
                                      preferredStyle: .actionSheet)
        let methods: [(String, GitHubAPI.MergeMethod)] = [
            ("Create a Merge Commit", .merge), ("Squash and Merge", .squash), ("Rebase and Merge", .rebase)]
        for (title, method) in methods {
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.merge(method)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        sheet.popoverPresentationController?.sourceView = header.mergeAnchor
        sheet.popoverPresentationController?.sourceRect = header.mergeAnchor.bounds
        present(sheet, animated: true, completion: nil)
    }

    private func refreshIssue() {
        GitHubAPI.issue(repoFullName, number: issue.number, kind: .pulls) { [weak self] result in
            guard let self = self else { return }
            self.header.setMergeBusy(false)
            switch result {
            case .success(let full):
                self.issue = full
                self.applyIssue()
                if self.mergeAfterRefresh { self.mergeTapped() }
            case .failure(let err):
                self.mergeAfterRefresh = false
                Util.showError(err.localizedDescription)
            }
        }
    }

    private func merge(_ method: GitHubAPI.MergeMethod) {
        setBusy(true)
        GitHubAPI.mergePullRequest(repoFullName, number: issue.number, method: method) { [weak self] result in
            guard let self = self else { return }
            self.setBusy(false)
            switch result {
            case .success:
                // The merge response carries only the resulting sha, so the PR is refetched
                // to pick up merged/closed and redraw the header from real state.
                Toast.show("Merged", icon: .merged, from: self)
                self.refreshIssue()
            case .failure(let err):
                // 405 (not mergeable) and 409 (head moved) carry GitHub's own explanation.
                Util.showError(err.localizedDescription)
            }
        }
    }

    // MARK: - Loading

    private func applyIssue() {
        header.configure(issue: issue, repoFullName: repoFullName)
        doc.headerDidChange()
        updateToolbar()
    }

    /// The issue first, then its comments: the comment count decides whether the second
    /// request is needed at all.
    private func load() {
        doc.stateView.showLoading()
        GitHubAPI.issue(repoFullName, number: issue.number,
                        kind: issue.isPullRequest ? .pulls : .issues) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let full):
                self.issue = full
                self.applyIssue()
                self.loadComments()
            case .failure(let err):
                self.doc.stateView.show(message: err.localizedDescription, canRetry: true)
            }
        }
    }

    private func loadComments() {
        guard issue.commentCount > 0 else { doc.stateView.hide(); render(); return }
        GitHubAPI.issueComments(repoFullName, number: issue.number) { [weak self] result in
            guard let self = self else { return }
            self.doc.stateView.hide()
            // A failure here is not fatal — show the body and say the thread is missing.
            switch result {
            case .success(let list): self.comments = list; self.commentsFailed = false
            case .failure: self.commentsFailed = true
            }
            self.render()
        }
    }

    private func avatarTag(_ url: String?, _ login: String) -> String {
        guard let u = url, !u.isEmpty else {
            return "<span class=\"av ph\">\(Util.escapeHTML(String(login.prefix(1)).uppercased()))</span>"
        }
        let src = u.hasPrefix("http") ? u + (u.contains("?") ? "&" : "?") + "s=48" : u
        return "<img class=\"av\" src=\"\(Util.escapeHTML(src))\">"
    }

    private func card(login: String, avatar: String?, date: Date?, verb: String, body: String) -> String {
        var html = "<div class=\"c\"><div class=\"h\">\(avatarTag(avatar, login))"
        html += "<b>\(Util.escapeHTML(login.isEmpty ? "ghost" : login))</b> \(verb)"
        if let d = date { html += " <span>\(Util.escapeHTML(Util.relativeTime(d)))</span>" }
        html += "</div><div class=\"c-body\">\(body)</div></div>"
        return html
    }

    private func render(scrollToEnd: Bool = false) {
        var html = ""
        if !issue.labels.isEmpty {
            html += "<div class=\"labels\">"
            for l in issue.labels {
                let bg = "#" + l.colorHex
                let fg = IssueHeaderView.isLight(l.colorHex) ? "#1F2328" : "#FFFFFF"
                html += "<span class=\"lbl\" style=\"background:\(bg);color:\(fg)\">\(Util.escapeHTML(l.name))</span>"
            }
            html += "</div>"
        }

        let body = issue.bodyHTML.isEmpty ? "<p class=\"e\">No description provided.</p>" : issue.bodyHTML
        html += card(login: issue.authorLogin, avatar: issue.authorAvatarURL, date: issue.createdAt,
                     verb: "opened", body: body)
        for c in comments {
            html += card(login: c.authorLogin, avatar: c.authorAvatarURL, date: c.createdAt,
                         verb: "commented", body: c.bodyHTML)
        }
        if commentsFailed {
            html += "<p class=\"e\">Couldn't load the \(issue.commentCount) comments. Pull back to this screen to retry.</p>"
        }

        let p = Theme.palette
        let css = """
        .labels { margin:0 0 14px; }
        .lbl { display:inline-block; padding:2px 10px; margin:0 4px 6px 0; border-radius:12px;
               font-size:12px; font-weight:600; line-height:18px; }
        .c { border:1px solid \(p.border); border-radius:10px; margin:0 0 16px; overflow:hidden; }
        .c .h { background:\(p.codeBackground); border-bottom:1px solid \(p.border);
                padding:8px 12px; font-size:14px; color:\(p.secondary); line-height:24px; }
        .c .h b { color:\(p.text); font-weight:600; }
        .av { width:24px; height:24px; border-radius:12px; vertical-align:middle; margin-right:8px;
              display:inline-block; }
        .av.ph { background:\(p.border); color:\(p.text); text-align:center; font-size:12px;
                 line-height:24px; font-weight:600; }
        .c-body { padding:12px 14px 2px; }
        .c-body img { max-width:100%; }
        """
        renderedRevision = Theme.revision
        hasRendered = true
        let base = URL(string: "https://github.com/\(repoFullName)/issues/\(issue.number)")
        doc.load(html: Util.htmlDocument(html, extraCSS: css), baseURL: base,
                 keepOffset: !scrollToEnd,
                 completion: scrollToEnd ? { [weak self] in self?.doc.scrollToBottom() } : nil)
    }
}

// MARK: - Header

/// State pill, title, author line, the PR's branches and the merge button.
final class IssueHeaderView: UIView {

    var onMerge: (() -> Void)?

    private let statePill = UIButton(type: .custom)
    private let numberLabel = UILabel()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let branchLabel = UILabel()
    private let mergeButton = UIButton(type: .custom)
    private let mergeSpinner = UIActivityIndicatorView(style: .white)
    private let rule = UIView()

    /// Where the merge sheet points on an iPad.
    var mergeAnchor: UIView { return mergeButton }

    override init(frame: CGRect) {
        super.init(frame: frame)

        statePill.isUserInteractionEnabled = false
        statePill.titleLabel?.font = Theme.font(.subheadline, weight: .semibold)
        statePill.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 14)
        statePill.titleEdgeInsets = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: -4)
        statePill.layer.cornerRadius = 15
        statePill.tintColor = .white
        statePill.setTitleColor(.white, for: .normal)

        numberLabel.font = Theme.font(.title3)

        let topRow = UIStackView(arrangedSubviews: [statePill, numberLabel, UIView()])
        topRow.spacing = 10
        topRow.alignment = .center

        titleLabel.font = Theme.font(.title2, weight: .semibold)
        titleLabel.numberOfLines = 0
        titleLabel.adjustsFontForContentSizeCategory = true

        metaLabel.font = Theme.font(.subheadline)
        metaLabel.numberOfLines = 0

        branchLabel.numberOfLines = 0

        mergeButton.setTitle("Merge Pull Request", for: .normal)
        mergeButton.setImage(Icon.merged.image(18), for: .normal)
        mergeButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: -6, bottom: 0, right: 6)
        mergeButton.addTarget(self, action: #selector(mergeTapped), for: .touchUpInside)
        mergeButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
        mergeSpinner.hidesWhenStopped = true
        mergeSpinner.translatesAutoresizingMaskIntoConstraints = false
        mergeButton.addSubview(mergeSpinner)
        NSLayoutConstraint.activate([
            mergeSpinner.trailingAnchor.constraint(equalTo: mergeButton.trailingAnchor, constant: -16),
            mergeSpinner.centerYAnchor.constraint(equalTo: mergeButton.centerYAnchor),
        ])

        let stack = UIStackView(arrangedSubviews: [topRow, titleLabel, metaLabel, branchLabel, mergeButton])
        stack.axis = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(14, after: branchLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        rule.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rule)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            rule.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 16),
            rule.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            rule.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            rule.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(issue: Issue, repoFullName: String) {
        let c = Theme.ui
        backgroundColor = Theme.color(Theme.palette.background)
        rule.backgroundColor = c.separator

        let word: String
        if issue.isMerged { word = "Merged" }
        else if issue.isClosed { word = "Closed" }
        else if issue.isDraft { word = "Draft" }
        else { word = "Open" }
        statePill.setTitle(word, for: .normal)
        statePill.setImage(IssueCell.icon(for: issue).image(16), for: .normal)
        statePill.backgroundColor = IssueCell.color(for: issue)

        numberLabel.text = "#\(issue.number)"
        numberLabel.textColor = c.secondaryLabel
        titleLabel.text = issue.title
        titleLabel.textColor = c.label

        let meta = NSMutableAttributedString()
        let font = Theme.font(.subheadline)
        let bold = Theme.font(.subheadline, weight: .semibold)
        if !issue.authorLogin.isEmpty {
            meta.append(NSAttributedString(string: issue.authorLogin, attributes: [.font: bold, .foregroundColor: c.label]))
            let verb = issue.isPullRequest ? " opened this pull request" : " opened this issue"
            meta.append(NSAttributedString(string: verb, attributes: [.font: font, .foregroundColor: c.secondaryLabel]))
            if let d = issue.createdAt {
                meta.append(NSAttributedString(string: " " + Util.relativeTime(d), attributes: [.font: font, .foregroundColor: c.secondaryLabel]))
            }
            if issue.commentCount > 0 {
                let n = issue.commentCount
                meta.append(NSAttributedString(string: "  ·  \(n) comment\(n == 1 ? "" : "s")",
                                               attributes: [.font: font, .foregroundColor: c.secondaryLabel]))
            }
        } else {
            meta.append(NSAttributedString(string: repoFullName, attributes: [.font: font, .foregroundColor: c.secondaryLabel]))
        }
        metaLabel.attributedText = meta

        // base and head only arrive from /pulls/N, so this stays hidden for the one round
        // trip a notification stub spends before the real object lands.
        if issue.isPullRequest, let base = issue.baseRef, let head = issue.headRef {
            branchLabel.isHidden = false
            branchLabel.attributedText = IssueHeaderView.branches(head: head, base: base)
        } else {
            branchLabel.isHidden = true
        }

        let canMerge = issue.isPullRequest && !issue.isMerged && !issue.isClosed && issue.baseRef != nil
        mergeButton.isHidden = !canMerge
        Theme.style(mergeButton, filled: true, color: issue.mergeable == false ? c.draft : c.open)
        mergeButton.tintColor = .white
        mergeButton.setTitle(issue.mergeable == false ? "Conflicts — Can't Merge Here" : "Merge Pull Request",
                             for: .normal)
    }

    /// `head` → `base` as two monospaced chips.
    private static func branches(head: String, base: String) -> NSAttributedString {
        let c = Theme.ui
        let mono = Theme.mono(13, weight: .semibold)
        let chipBG = Theme.mode == .night ? Theme.color("#1F6FEB").withAlphaComponent(0.25)
                                          : Theme.color("#DDF4FF")
        let chipFG = Theme.mode == .night ? Theme.color("#79C0FF") : Theme.color("#0969DA")
        let out = NSMutableAttributedString()
        func chip(_ s: String) {
            out.append(NSAttributedString(string: "\u{2009}\(s)\u{2009}", attributes: [
                .font: mono, .foregroundColor: chipFG, .backgroundColor: chipBG]))
        }
        chip(head)
        out.append(NSAttributedString(string: "  \u{2192}  ", attributes: [
            .font: Theme.font(.subheadline), .foregroundColor: c.secondaryLabel]))
        chip(base)
        return out
    }

    func setMergeBusy(_ busy: Bool) {
        mergeButton.isEnabled = !busy
        busy ? mergeSpinner.startAnimating() : mergeSpinner.stopAnimating()
    }

    @objc private func mergeTapped() { onMerge?() }

    /// Whether text on this label colour should be dark.
    static func isLight(_ hex: String) -> Bool {
        let col = Theme.color(hex)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        col.getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.6
    }
}

extension Issue {
    /// This issue with the PR-only fields (branches, mergeability, draft) taken from
    /// `other` — for the PATCH /issues/N response, which never carries them.
    func withPullRequestFields(from other: Issue) -> Issue {
        return Issue(copying: self, mergeable: other.mergeable, baseRef: other.baseRef,
                     headRef: other.headRef, isDraft: other.isDraft, isPullRequest: true)
    }
}
