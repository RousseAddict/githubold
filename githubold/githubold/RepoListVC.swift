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

        stateView.frame = tableView.bounds
        stateView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stateView.onRetry = { [weak self] in self?.retry() }
        stateView.hide()
        tableView.backgroundView = stateView

        if repos.isEmpty { loadNextPage() }
    }

    /// Clears the stop-flag the failure set, then asks again.
    @objc private func retry() {
        canLoadMore = true
        tableView.tableFooterView = nil
        loadNextPage()
    }

    @objc private func pullToRefresh() {
        repos = []
        nextPage = 1
        canLoadMore = true
        tableView.reloadData()
        loadNextPage()
    }

    func reload(source newSource: Source) {
        source = newSource
        title = newSource.title
        tableView.reloadData()
        loadNextPage()
    }

    private func loadNextPage() {
        guard !isLoading, canLoadMore else { return }
        isLoading = true
        tableView.tableFooterView = nil
        // The first page is the slow one, and it used to show nothing at all — a blank
        // white screen that reads exactly like a broken app.
        if repos.isEmpty {
            stateView.showLoading()
        } else {
            tableView.tableFooterView = footerSpinner
            footerSpinner.startAnimating()
        }

        let page = nextPage
        let requested = source


        let handler: (Result<[Repo], GitHubError>) -> Void = { [weak self] result in
            guard let self = self else { return }

            // Cleared before the staleness check, not after. `loadNextPage` refuses to
            // start while `isLoading` is set, so a switch of source made while this was in
            // flight was silently dropped — and returning early without clearing the flag
            // left the screen unable to load anything ever again.
            self.isLoading = false
            self.refreshControl?.endRefreshing()
            self.footerSpinner.stopAnimating()
            self.tableView.tableFooterView = nil

            // A slow response for a source the user has since switched away from must not
            // repopulate the list; the load it displaced is started here instead.
            guard self.sameSource(requested, self.source) else {
                self.loadNextPage()
                return
            }

            switch result {
            case .success(let newRepos):
                if newRepos.count < self.perPage { self.canLoadMore = false }
                self.repos.append(contentsOf: newRepos)
                self.nextPage = page + 1
                self.tableView.reloadData()
                self.updateEmptyState()
            case .failure(let err):
                self.canLoadMore = false
                if self.repos.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else {
                    self.tableView.tableFooterView = self.footerRetry
                }
            }
        }

        switch requested {
        case .mine:            GitHubAPI.myRepos(page: page, perPage: perPage, completion: handler)
        case .starred:         GitHubAPI.starredRepos(page: page, perPage: perPage, completion: handler)
        case .search(let q):   GitHubAPI.searchRepos(q, page: page, perPage: perPage, completion: handler)
        }
    }

    private func sameSource(_ a: Source, _ b: Source) -> Bool {
        switch (a, b) {
        case (.mine, .mine), (.starred, .starred): return true
        case (.search(let x), .search(let y)):     return x == y
        default: return false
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
