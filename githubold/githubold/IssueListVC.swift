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

    /// Bumped whenever the list is restarted — a refresh or a switch of filter. A response
    /// carrying an older generation is dropped: the load that replaced it owns the screen.
    private var generation = 0
    private var themed = -1

    private let filter = UISegmentedControl(items: ["Open", "Closed"])
    private let footer = PagingFooter()
    private let stateView = ListStateView()

    static func make(repo: Repo, kind: GitHubAPI.IssueKind) -> IssueListVC {
        let vc = IssueListVC(style: .plain)
        vc.repo = repo
        vc.kind = kind
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = kind == .pulls ? "Pull Requests" : "Issues"
        navigationItem.largeTitleDisplayMode = .never
        tableView.register(IssueCell.self, forCellReuseIdentifier: IssueCell.reuseID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 84
        tableView.tableFooterView = UIView()

        filter.selectedSegmentIndex = 0
        filter.addTarget(self, action: #selector(filterChanged), for: .valueChanged)
        filter.frame.size.width = 200
        navigationItem.titleView = filter

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

        footer.onRetry = { [weak self] in self?.retry() }
        stateView.onRetry = { [weak self] in self?.retry() }
        stateView.attach(to: tableView)

        loadNextPage()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard themed != Theme.revision else { return }
        themed = Theme.revision
        Theme.style(tableView)
        stateView.applyTheme()
        footer.applyTheme()
        refreshControl?.tintColor = Theme.ui.secondaryLabel
        tableView.reloadData()
    }

    @objc private func retry() {
        canLoadMore = true
        footer.clear(from: tableView)
        loadNextPage()
    }

    /// Open/Closed really is a different list, so it is cleared and gets the loading panel.
    @objc private func filterChanged() {
        state = filter.selectedSegmentIndex == 0 ? .open : .closed
        issues = []
        tableView.reloadData()
        restart()
    }

    @objc private func pullToRefresh() { restart() }

    private func restart() {
        generation += 1             // abandons anything already in flight
        isLoading = false
        nextPage = 1
        canLoadMore = true
        loadNextPage()
    }

    private func loadNextPage() {
        guard !isLoading, canLoadMore else { return }
        isLoading = true
        footer.clear(from: tableView)

        if refreshControl?.isRefreshing != true {
            if issues.isEmpty { stateView.showLoading() } else { footer.showSpinner(in: tableView) }
        }

        let requestedPage = nextPage
        let gen = generation

        GitHubAPI.issues(repo.fullName, kind: kind, state: state,
                         page: requestedPage, perPage: perPage) { [weak self] result in
            guard let self = self, gen == self.generation else { return }
            self.isLoading = false
            self.footer.clear(from: self.tableView)
            self.refreshControl?.endRefreshing()

            switch result {
            case .success(let batch):
                // The issues endpoint mixes PRs in and they get filtered out client-side,
                // so a short page does NOT mean the end — only an empty one does.
                if batch.isEmpty { self.canLoadMore = false }
                self.nextPage = requestedPage + 1
                if requestedPage == 1 { self.issues = batch } else { self.issues += batch }
                self.tableView.reloadData()
                if self.issues.isEmpty {
                    let noun = self.kind == .pulls ? "pull requests" : "issues"
                    self.stateView.show(message: "No \(self.state == .open ? "open" : "closed") \(noun).",
                                        canRetry: false,
                                        icon: self.kind == .pulls ? .pullRequest : .issueOpen)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                self.canLoadMore = false
                if self.issues.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else if requestedPage == 1 {
                    Toast.show("Couldn't refresh", icon: .xmark, from: self)
                } else {
                    self.footer.showRetry(in: self.tableView)
                }
            }
        }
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
