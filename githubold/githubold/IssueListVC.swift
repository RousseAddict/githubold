import UIKit

/// Paged list of a repo's issues or pull requests, filtered by open/closed.
final class IssueListVC: UITableViewController {

    private var repo: Repo!
    private var kind: GitHubAPI.IssueKind = .issues

    private var issues: [Issue] = []
    private var state: GitHubAPI.IssueState = .open
    private var nextPage = 1
    private var canLoadMore = true
    private var isLoading = false
    private let perPage = 30

    // Built in viewDidLoad rather than as stored-property defaults: those run before
    // super.init, which puts UIKit allocation in the caller's stack frame where it is
    // much harder to see what is going on.
    private var filter: UISegmentedControl!
    private var footerSpinner: UIActivityIndicatorView!
    private var emptyLabel: UILabel!

    /// Built by a factory on the *inherited* `init(style:)` — see the note on
    /// `TreeVC.make` for why a custom designated initializer crashes here on iOS 6.
    static func make(repo: Repo, kind: GitHubAPI.IssueKind) -> IssueListVC {
        let vc = IssueListVC(style: .plain)
        vc.repo = repo
        vc.kind = kind
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        CrashLogger.breadcrumb("IssueListVC: viewDidLoad")
        title = kind == .pulls ? "Pull Requests" : "Issues"
        tableView.register(IssueCell.self, forCellReuseIdentifier: IssueCell.reuseID)
        tableView.rowHeight = IssueCell.height

        filter = UISegmentedControl(items: ["Open", "Closed"])
        footerSpinner = UIActivityIndicatorView(style: .gray)
        emptyLabel = UILabel()

        filter.selectedSegmentIndex = 0
        filter.addTarget(self, action: #selector(filterChanged), for: .valueChanged)
        navigationItem.titleView = filter

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

        footerSpinner.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 44)
        footerSpinner.hidesWhenStopped = true

        emptyLabel.frame = tableView.bounds
        emptyLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        emptyLabel.textAlignment = .center
        emptyLabel.textColor = UIColor.gray
        emptyLabel.font = UIFont.systemFont(ofSize: 14)
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        tableView.backgroundView = emptyLabel

        loadNextPage()
    }

    @objc private func filterChanged() {
        state = filter.selectedSegmentIndex == 0 ? .open : .closed
        reset()
        loadNextPage()
    }

    @objc private func pullToRefresh() {
        reset()
        loadNextPage()
    }

    private func reset() {
        issues = []
        nextPage = 1
        canLoadMore = true
        tableView.reloadData()
    }

    private func loadNextPage() {
        guard !isLoading, canLoadMore else { return }
        isLoading = true
        if !issues.isEmpty { tableView.tableFooterView = footerSpinner; footerSpinner.startAnimating() }

        // Captured so a response for a filter the user has since switched away from
        // can't repopulate the list — same stale-completion guard as RepoListVC.
        let requestedState = state
        let requestedPage = nextPage

        CrashLogger.breadcrumb("IssueListVC: load page \(requestedPage)")
        GitHubAPI.issues(repo.fullName, kind: kind, state: state,
                         page: nextPage, perPage: perPage) { [weak self] result in
            guard let self = self else { return }
            CrashLogger.breadcrumb("IssueListVC: response")
            guard requestedState == self.state else { return }
            self.isLoading = false
            self.footerSpinner.stopAnimating()
            self.tableView.tableFooterView = nil
            self.refreshControl?.endRefreshing()

            switch result {
            case .success(let batch):
                // The issues endpoint mixes PRs in and they get filtered out client-side,
                // so a short page does NOT mean the end — only an empty one does.
                if batch.isEmpty { self.canLoadMore = false }
                self.nextPage = requestedPage + 1
                self.issues += batch
                self.tableView.reloadData()
                self.showEmpty(self.issues.isEmpty
                    ? "No \(requestedState == .open ? "open" : "closed") \(self.kind == .pulls ? "pull requests" : "issues")."
                    : nil)
            case .failure(let err):
                self.canLoadMore = false
                self.showEmpty(self.issues.isEmpty ? err.localizedDescription : nil)
            }
        }
    }

    private func showEmpty(_ text: String?) {
        emptyLabel.text = text
        emptyLabel.isHidden = text == nil
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return issues.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: IssueCell.reuseID,
                                                 for: indexPath) as! IssueCell
        cell.configure(with: issues[indexPath.row])
        return cell
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell,
                            forRowAt indexPath: IndexPath) {
        if indexPath.row >= issues.count - 5 { loadNextPage() }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let vc = IssueDetailVC(repoFullName: repo.fullName, issue: issues[indexPath.row])
        navigationController?.pushViewController(vc, animated: true)
    }
}
