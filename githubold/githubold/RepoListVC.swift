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
    private let emptyLabel = UILabel()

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

        emptyLabel.frame = tableView.bounds
        emptyLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        emptyLabel.textAlignment = .center
        emptyLabel.textColor = UIColor.gray
        emptyLabel.font = UIFont.systemFont(ofSize: 14)
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        tableView.backgroundView = emptyLabel

        if repos.isEmpty { loadNextPage() }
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
        emptyLabel.isHidden = true
        if !repos.isEmpty {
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
                self.updateEmptyState(error: nil)
            case .failure(let err):
                self.canLoadMore = false
                self.updateEmptyState(error: err)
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

    private func updateEmptyState(error: GitHubError?) {
        guard repos.isEmpty else { emptyLabel.isHidden = true; return }
        emptyLabel.isHidden = false
        if let error = error {
            emptyLabel.text = error.localizedDescription
        } else {
            switch source {
            case .mine:    emptyLabel.text = "No repositories."
            case .starred: emptyLabel.text = "Nothing starred yet."
            case .search(let q): emptyLabel.text = q.isEmpty ? "Type to search." : "No results for \(q)."
            }
        }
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
