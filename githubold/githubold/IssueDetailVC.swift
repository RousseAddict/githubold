import UIKit

/// One issue / pull request: header, body, and the whole comment thread.
///
/// The conversation is rendered as a single HTML document in one UIWebView rather than a
/// table of per-comment web views. GitHub already hands back rendered HTML for each body
/// (`.full+json` media type), and a UIWebView per row would mean N JavaScriptCore contexts
/// — on an A5 that is what makes a 40-comment thread unusable.
final class IssueDetailVC: UIViewController, UIWebViewDelegate, UIAlertViewDelegate {

    private let repoFullName: String
    private var issue: Issue

    private let header = UIView()
    private let titleLabel = UILabel()
    private let stateLabel = UILabel()
    private let metaLabel = UILabel()
    private let branchLabel = UILabel()
    private let mergeButton = UIButton(type: .roundedRect)
    private let webView = UIWebView()
    private let stateView = ListStateView()

    private var comments: [Comment] = []
    /// -1 until the thread has been rendered once; compared against `Theme.revision` to
    /// redraw after a reading-theme change made while this screen was in the nav stack.
    private var renderedRevision = -1
    /// Set while a tap on Merge is waiting on a refetch of `mergeable`, so the alert is
    /// raised once the answer arrives instead of the tap silently doing nothing.
    private var mergeAfterRefresh = false

    init(repoFullName: String, issue: Issue) {
        self.repoFullName = repoFullName
        self.issue = issue
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "#\(issue.number)"
        view.backgroundColor = UIColor.white

        buildHeader()

        webView.frame = CGRect(x: 0, y: header.frame.maxY,
                               width: view.bounds.width,
                               height: view.bounds.height - header.frame.maxY)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.delegate = self
        webView.dataDetectorTypes = []
        webView.scalesPageToFit = false
        view.addSubview(webView)

        // An opaque overlay on the web view rather than a table backgroundView — there is
        // no table here, and it has to cover whatever the web view last drew.
        stateView.frame = webView.frame
        stateView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stateView.onRetry = { [weak self] in self?.load() }
        stateView.hide()
        view.addSubview(stateView)

        applyTheme()
        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard renderedRevision != Theme.revision else { return }
        applyTheme()
        // Only if the thread has already been drawn once — otherwise `load` is still in
        // flight and will render on its own.
        if renderedRevision != -1 { render() }
    }

    private func applyTheme() {
        let background = Theme.color(Theme.palette.background)
        view.backgroundColor = background
        webView.isOpaque = false
        webView.backgroundColor = background
        stateView.applyReadingTheme()
    }

    /// The header is 20pt taller for a pull request, to carry the base ← head line. The
    /// height is fixed at build time from `isPullRequest`, which is known even on the stub
    /// pushed from a notification — so the web view below never has to be re-laid out.
    private func buildHeader() {
        let height: CGFloat = issue.isPullRequest ? 104 : 84
        header.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: height)
        header.autoresizingMask = [.flexibleWidth]
        header.backgroundColor = UIColor(white: 0.97, alpha: 1)
        view.addSubview(header)

        stateLabel.frame = CGRect(x: 12, y: 8, width: 76, height: 18)
        stateLabel.font = UIFont.boldSystemFont(ofSize: 10)
        stateLabel.textColor = UIColor.white
        stateLabel.textAlignment = .center
        header.addSubview(stateLabel)

        titleLabel.frame = CGRect(x: 12, y: 30, width: header.bounds.width - 24, height: 34)
        titleLabel.autoresizingMask = [.flexibleWidth]
        titleLabel.font = UIFont.boldSystemFont(ofSize: 14)
        titleLabel.textColor = UIColor(white: 0.12, alpha: 1)
        titleLabel.numberOfLines = 2
        header.addSubview(titleLabel)

        metaLabel.frame = CGRect(x: 12, y: 66, width: header.bounds.width - 24, height: 14)
        metaLabel.autoresizingMask = [.flexibleWidth]
        metaLabel.font = UIFont.systemFont(ofSize: 11)
        metaLabel.textColor = UIColor.gray
        header.addSubview(metaLabel)

        if issue.isPullRequest {
            branchLabel.frame = CGRect(x: 12, y: 84, width: header.bounds.width - 24, height: 14)
            branchLabel.autoresizingMask = [.flexibleWidth]
            branchLabel.font = UIFont.systemFont(ofSize: 11)
            branchLabel.textColor = UIColor.darkGray
            header.addSubview(branchLabel)

            // Sits beside the state badge, which only occupies the left 76pt of that row.
            mergeButton.frame = CGRect(x: header.bounds.width - 100, y: 2, width: 88, height: 28)
            mergeButton.autoresizingMask = [.flexibleLeftMargin]
            mergeButton.setTitle("Merge", for: .normal)
            mergeButton.addTarget(self, action: #selector(mergeTapped), for: .touchUpInside)
            mergeButton.isHidden = true
            header.addSubview(mergeButton)
        }

        applyIssue()
    }

    private func applyIssue() {
        titleLabel.text = issue.title
        stateLabel.text = issue.stateWord
        stateLabel.backgroundColor = IssueCell.color(for: issue)

        var parts: [String] = []
        if !issue.authorLogin.isEmpty { parts.append(issue.authorLogin) }
        if let d = issue.createdAt { parts.append("opened \(Util.relativeTime(d))") }
        if !issue.labels.isEmpty { parts.append(issue.labels.map { $0.name }.joined(separator: ", ")) }
        metaLabel.text = parts.joined(separator: "  ·  ")

        if issue.isPullRequest {
            // base and head only arrive from /pulls/N, so this stays blank for the one
            // round trip a notification stub spends before the real object lands.
            if let base = issue.baseRef, let head = issue.headRef {
                branchLabel.text = "\(head)  →  \(base)"
            }
            mergeButton.isHidden = issue.isMerged || issue.isClosed
        }
        updateActionButtons()
    }

    // MARK: - Write actions

    /// A merged PR gets no state button: GitHub answers 405 to reopening one, and closing
    /// it again is meaningless. Commenting stays available.
    private func updateActionButtons() {
        var items = [UIBarButtonItem(title: "Comment", style: .plain,
                                     target: self, action: #selector(commentTapped))]
        if !issue.isMerged {
            items.append(UIBarButtonItem(title: issue.isClosed ? "Reopen" : "Close",
                                         style: .plain, target: self,
                                         action: #selector(stateTapped)))
        }
        // Right-most item first, so "Comment" lands on the outside edge.
        navigationItem.rightBarButtonItems = items
    }

    private func setActionsEnabled(_ enabled: Bool) {
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = enabled }
    }

    @objc private func commentTapped() {
        let compose = ComposeVC.make(title: "Comment on #\(issue.number)",
                                     prompt: "Leave a comment")
        compose.onSend = { [weak self] text in self?.postComment(text) }
        // Wrapped in a nav controller so the modal has a bar for Cancel / Send.
        present(UINavigationController(rootViewController: compose), animated: true, completion: nil)
    }

    private func postComment(_ text: String) {
        setActionsEnabled(false)
        GitHubAPI.addComment(repoFullName, number: issue.number, body: text) { [weak self] result in
            guard let self = self else { return }
            self.setActionsEnabled(true)
            switch result {
            case .success(let comment):
                // The POST response is the created comment in full, so the thread is
                // appended to locally rather than refetched.
                self.comments.append(comment)
                self.render()
                Toast.show("Comment posted", from: self)
            case .failure(let err):
                Util.showError(err.localizedDescription)
            }
        }
    }

    /// Both directions are confirmed. Unlike a star, either one is a visible event on a
    /// shared thread that everyone watching the issue is notified about.
    @objc private func stateTapped() {
        let closing = !issue.isClosed
        let noun = issue.isPullRequest ? "pull request" : "issue"
        let a = UIAlertView(title: closing ? "Close this \(noun)?" : "Reopen this \(noun)?",
                            message: "", delegate: self, cancelButtonTitle: "Cancel",
                            otherButtonTitles: closing ? "Close" : "Reopen")
        a.tag = Alert.state
        a.show()
    }

    // MARK: - Merge

    private enum Alert { static let state = 1; static let merge = 2 }

    @objc private func mergeTapped() {
        // `mergeable` is computed in the background and comes back null until the check
        // finishes — which is not "no". One refetch is enough in practice; if it is still
        // null after that, say so rather than sending a merge that would 405.
        guard let mergeable = issue.mergeable else {
            if mergeAfterRefresh {
                Util.showError("GitHub is still checking whether this can be merged. Try again in a moment.")
                mergeAfterRefresh = false
                return
            }
            mergeAfterRefresh = true
            mergeButton.isEnabled = false
            refreshIssue()
            return
        }
        mergeAfterRefresh = false

        guard mergeable else {
            Util.showError("This pull request has conflicts and cannot be merged from here.")
            return
        }

        let a = UIAlertView(title: "Merge #\(issue.number)?", message: "", delegate: self,
                            cancelButtonTitle: "Cancel", otherButtonTitles: "Merge commit")
        a.addButton(withTitle: "Squash")
        a.addButton(withTitle: "Rebase")
        a.tag = Alert.merge
        a.show()
    }

    private func refreshIssue() {
        GitHubAPI.issue(repoFullName, number: issue.number, kind: .pulls) { [weak self] result in
            guard let self = self else { return }
            self.mergeButton.isEnabled = true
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
        setActionsEnabled(false)
        mergeButton.isEnabled = false
        GitHubAPI.mergePullRequest(repoFullName, number: issue.number, method: method) { [weak self] result in
            guard let self = self else { return }
            self.setActionsEnabled(true)
            self.mergeButton.isEnabled = true
            switch result {
            case .success:
                // The merge response carries only the resulting sha, so the PR is refetched
                // to pick up merged/closed and redraw the header from real state.
                Toast.show("Merged", from: self)
                self.refreshIssue()
            case .failure(let err):
                // 405 (not mergeable) and 409 (head moved) arrive as .http carrying
                // GitHub's own explanation, which is better than anything invented here.
                Util.showError(err.localizedDescription)
            }
        }
    }

    func alertView(_ alertView: UIAlertView, clickedButtonAt buttonIndex: Int) {
        guard buttonIndex != alertView.cancelButtonIndex else { return }

        if alertView.tag == Alert.merge {
            let methods: [GitHubAPI.MergeMethod] = [.merge, .squash, .rebase]
            let i = buttonIndex - 1                 // 0 is Cancel
            guard i >= 0 && i < methods.count else { return }
            merge(methods[i])
            return
        }

        setActionsEnabled(false)
        GitHubAPI.setIssueState(repoFullName, number: issue.number,
                                state: issue.isClosed ? .open : .closed) { [weak self] result in
            guard let self = self else { return }
            self.setActionsEnabled(true)
            switch result {
            case .success(let updated):
                self.issue = updated
                self.applyIssue()
                Toast.show(updated.isClosed ? "Closed" : "Reopened", from: self)
            case .failure(let err):
                Util.showError(err.localizedDescription)
            }
        }
    }

    /// Two sequential requests, not parallel: `CurlFetcher` serialises every transfer
    /// behind one lock anyway (this static OpenSSL has no threading callbacks), so firing
    /// both at once would only queue them while making the failure paths harder to follow.
    private func load() {
        stateView.showLoading()
        GitHubAPI.issue(repoFullName, number: issue.number, kind: issue.isPullRequest ? .pulls : .issues) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let full):
                self.issue = full
                self.applyIssue()
                self.loadComments()
            case .failure(let err):
                self.stateView.show(message: err.localizedDescription, canRetry: true)
            }
        }
    }

    private func loadComments() {
        guard issue.commentCount > 0 else { stateView.hide(); render(); return }
        GitHubAPI.issueComments(repoFullName, number: issue.number) { [weak self] result in
            guard let self = self else { return }
            self.stateView.hide()
            // A failure here is not fatal — show the body and say the thread is missing.
            if case .success(let list) = result { self.comments = list }
            self.render()
        }
    }

    private func render() {
        var html = "<div class=\"c\"><div class=\"h\">\(Util.escapeHTML(issue.authorLogin))"
        if let d = issue.createdAt { html += " · \(Util.escapeHTML(Util.relativeTime(d)))" }
        html += "</div>"
        html += issue.bodyHTML.isEmpty ? "<p class=\"e\">No description.</p>" : issue.bodyHTML
        html += "</div>"

        for c in comments {
            html += "<div class=\"c\"><div class=\"h\">\(Util.escapeHTML(c.authorLogin))"
            if let d = c.createdAt { html += " · \(Util.escapeHTML(Util.relativeTime(d)))" }
            html += "</div>\(c.bodyHTML)</div>"
        }

        if comments.isEmpty && issue.commentCount > 0 {
            html += "<p class=\"e\">Couldn't load the \(issue.commentCount) comments.</p>"
        }

        let p = Theme.palette
        let css = """
        .c { border:1px solid \(p.border); border-radius:4px; margin-bottom:12px; }
        .c .h { background:\(p.codeBackground); border-bottom:1px solid \(p.border);
                padding:5px 8px; font-size:0.8em; color:\(p.secondary); }
        .c > *:not(.h) { margin-left:8px; margin-right:8px; }
        """
        renderedRevision = Theme.revision
        webView.loadHTMLString(Util.htmlDocument(html, extraCSS: css),
                               baseURL: URL(string: "https://github.com/"))
    }

    func webView(_ webView: UIWebView, shouldStartLoadWith request: URLRequest,
                 navigationType: UIWebView.NavigationType) -> Bool {
        if navigationType == .linkClicked, let url = request.url {
            UIApplication.shared.openURL(url)
            return false
        }
        return true
    }
}
