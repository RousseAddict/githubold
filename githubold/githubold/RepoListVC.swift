import UIKit

/// Paged list of repos. Backs three tabs (mine / starred / search results) via `source`.
final class RepoListVC: UITableViewController {

    enum Source {
        case mine
        case starred
        case search(String)

        var title: String {
            switch self {
            case .mine: return "My Repos"
            case .starred: return "Starred"
            case .search: return "Search"
            }
        }
    }

    var source: Source = .mine {
        didSet { repos = []; nextPage = 1; canLoadMore = true }
    }

    /// Fires when the list starts being dragged, so a host screen can dismiss a keyboard.
    /// `UIScrollView.keyboardDismissMode` would do this for free but is iOS 7+, and this
    /// binary is patched down to 6.0.
    var onScrollBegan: (() -> Void)?

    private var repos: [Repo] = []
    private var nextPage = 1
    private var canLoadMore = true
    private var isLoading = false
    private let perPage = 30

    /// Bumped whenever the list is restarted — a refresh or a switch of source. A response
    /// carrying an older generation is simply dropped: the load that replaced it owns the
    /// screen. This is one mechanism for what used to be a per-screen staleness check.
    private var generation = 0

    private let footerSpinner = UIActivityIndicatorView(style: .gray)
    private let footerRetry = UIButton(type: .roundedRect)
    private let stateView = ListStateView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = source.title
        tableView.register(RepoCell.self, forCellReuseIdentifier: RepoCell.reuseID)
        tableView.rowHeight = RepoCell.height

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

        footerSpinner.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 44)
        footerSpinner.hidesWhenStopped = true

        // Paging failures used to stop the list dead: `canLoadMore` went false and nothing
        // ever asked again. This is the way back for the case where rows are on screen.
        footerRetry.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 54)
        footerRetry.setTitle("Couldn't load more. Tap to retry.", for: .normal)
        footerRetry.titleLabel?.font = UIFont.systemFont(ofSize: 13)
        footerRetry.addTarget(self, action: #selector(retry), for: .touchUpInside)

        stateView.onRetry = { [weak self] in self?.retry() }
        stateView.attach(to: tableView)

        if repos.isEmpty { loadNextPage() }
    }

    /// Clears the stop-flag the failure set, then asks again.
    @objc private func retry() {
        canLoadMore = true
        tableView.tableFooterView = nil
        loadNextPage()
    }

    /// The rows deliberately stay on screen. Emptying the list here is what used to bring
    /// the full-screen "Loading…" panel up underneath a spinning refresh control — two
    /// indicators for one request — and it blanked the list for the whole round trip.
    /// The first page replaces rather than appends, so the swap happens on arrival.
    @objc private func pullToRefresh() {
        restart()
    }

    func reload(source newSource: Source) {
        source = newSource          // clears the rows: the content really is being replaced
        title = newSource.title
        tableView.reloadData()
        restart()
    }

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
        tableView.tableFooterView = nil

        // One request, one indicator. The refresh control outranks the other two because
        // it is already on screen by the time this runs.
        if refreshControl?.isRefreshing != true {
            if repos.isEmpty {
                // The first page is the slow one, and it used to show nothing at all — a
                // blank white screen that reads exactly like a broken app.
                stateView.showLoading()
            } else {
                tableView.tableFooterView = footerSpinner
                footerSpinner.startAnimating()
            }
        }

        let page = nextPage
        let gen = generation

        let handler: (Result<[Repo], GitHubError>) -> Void = { [weak self] result in
            guard let self = self else { return }

            // A response from before a refresh or a switch of source: the load that
            // replaced it is already running and owns every one of these controls.
            guard gen == self.generation else { return }

            self.isLoading = false
            self.refreshControl?.endRefreshing()
            self.footerSpinner.stopAnimating()
            self.tableView.tableFooterView = nil

            switch result {
            case .success(let newRepos):
                if newRepos.count < self.perPage { self.canLoadMore = false }
                // Page 1 replaces. A refresh leaves the old rows up while it runs, so
                // appending would show the list twice.
                if page == 1 { self.repos = newRepos } else { self.repos += newRepos }
                self.nextPage = page + 1
                self.tableView.reloadData()
                self.updateEmptyState()
            case .failure(let err):
                self.canLoadMore = false
                if self.repos.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else if page == 1 {
                    // A refresh that failed with rows still up. The list is stale, not
                    // broken, and the paging footer would be describing the wrong request.
                    Toast.show("Couldn't refresh", from: self)
                } else {
                    self.tableView.tableFooterView = self.footerRetry
                }
            }
        }

        switch source {
        case .mine:            GitHubAPI.myRepos(page: page, perPage: perPage, completion: handler)
        case .starred:         GitHubAPI.starredRepos(page: page, perPage: perPage, completion: handler)
        case .search(let q):   GitHubAPI.searchRepos(q, page: page, perPage: perPage, completion: handler)
        }
    }

    /// Only the "the server said there is nothing" cases — failures are handled where they
    /// arrive, because those are the ones that get a retry button.
    private func updateEmptyState() {
        guard repos.isEmpty else { stateView.hide(); return }
        let text: String
        switch source {
        case .mine:    text = "No repositories."
        case .starred: text = "Nothing starred yet."
        case .search(let q): text = q.isEmpty ? "Type to search." : "No results for \(q)."
        }
        stateView.show(message: text, canRetry: false)
    }

    // MARK: - Table

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        onScrollBegan?()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return repos.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RepoCell.reuseID, for: indexPath) as! RepoCell
        let repo = repos[indexPath.row]
        var showOwner = true
        if case .mine = source { showOwner = false }
        cell.configure(with: repo, showOwner: showOwner)

        // Infinite scroll: kick off the next page as the last rows come into view.
        if indexPath.row >= repos.count - 5 { loadNextPage() }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let vc = RepoDetailVC(repo: repos[indexPath.row])
        navigationController?.pushViewController(vc, animated: true)
    }
}
