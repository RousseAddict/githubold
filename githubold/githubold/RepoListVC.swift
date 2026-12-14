import UIKit

/// Paged list of repos. Backs My Repos, Starred and the search results via `source`.
class RepoListVC: UITableViewController {

    enum Source {
        case mine
        case starred
        case search(String)

        var title: String {
            switch self {
            case .mine: return "Repositories"
            case .starred: return "Starred"
            case .search: return "Search"
            }
        }
    }

    var source: Source = .mine {
        didSet { repos = []; nextPage = 1; canLoadMore = true }
    }

    private(set) var repos: [Repo] = []
    private var nextPage = 1
    private var canLoadMore = true
    private var isLoading = false
    private let perPage = 30

    /// Bumped whenever the list is restarted — a refresh or a switch of source. A response
    /// carrying an older generation is dropped: the load that replaced it owns the screen.
    private var generation = 0
    private var themed = -1

    let footer = PagingFooter()
    let stateView = ListStateView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = source.title
        tableView.register(RepoCell.self, forCellReuseIdentifier: RepoCell.reuseID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 92
        tableView.keyboardDismissMode = .onDrag
        tableView.tableFooterView = UIView()

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

        footer.onRetry = { [weak self] in self?.retry() }
        stateView.onRetry = { [weak self] in self?.retry() }
        stateView.attach(to: tableView)

        if shouldLoadOnAppear { loadNextPage() }
    }

    /// The search screen has nothing to load until a query is typed.
    var shouldLoadOnAppear: Bool {
        if case .search(let q) = source, q.isEmpty {
            updateEmptyState()
            return false
        }
        return repos.isEmpty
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

    /// The rows stay on screen: the refresh control is already the indicator for this
    /// request. The first page replaces rather than appends, so the swap happens on arrival.
    @objc private func pullToRefresh() {
        if case .search(let q) = source, q.isEmpty { refreshControl?.endRefreshing(); return }
        restart()
    }

    func reload(source newSource: Source) {
        source = newSource          // clears the rows: the content really is being replaced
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
        footer.clear(from: tableView)

        // One request, one indicator. The refresh control outranks the other two because
        // it is already on screen by the time this runs.
        if refreshControl?.isRefreshing != true {
            if repos.isEmpty { stateView.showLoading() } else { footer.showSpinner(in: tableView) }
        }

        let page = nextPage
        let gen = generation

        let handler: (Result<[Repo], GitHubError>) -> Void = { [weak self] result in
            guard let self = self, gen == self.generation else { return }

            self.isLoading = false
            self.refreshControl?.endRefreshing()
            self.footer.clear(from: self.tableView)

            switch result {
            case .success(let newRepos):
                if newRepos.count < self.perPage { self.canLoadMore = false }
                if page == 1 { self.repos = newRepos } else { self.repos += newRepos }
                self.nextPage = page + 1
                self.tableView.reloadData()
                self.updateEmptyState()
            case .failure(let err):
                self.canLoadMore = false
                if self.repos.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else if page == 1 {
                    // A refresh that failed with rows still up: stale, not broken.
                    Toast.show("Couldn't refresh", icon: .xmark, from: self)
                } else {
                    self.footer.showRetry(in: self.tableView)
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
    func updateEmptyState() {
        guard repos.isEmpty else { stateView.hide(); return }
        switch source {
        case .mine:
            stateView.show(message: "No repositories yet.", canRetry: false, icon: .repo)
        case .starred:
            stateView.show(message: "Repositories you star will show up here.", canRetry: false, icon: .star)
        case .search(let q):
            stateView.show(message: q.isEmpty ? "Search GitHub's public repositories."
                                              : "No repositories match \u{201C}\(q)\u{201D}.",
                           canRetry: false, icon: .search)
        }
    }

    // MARK: - Table

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return repos.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RepoCell.reuseID, for: indexPath) as! RepoCell
        var showOwner = true
        if case .mine = source { showOwner = false }
        cell.configure(with: repos[indexPath.row], showOwner: showOwner)
        return cell
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell,
                            forRowAt indexPath: IndexPath) {
        // Infinite scroll: the next page starts as the last rows come into view.
        if indexPath.row >= repos.count - 5 { loadNextPage() }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let vc = RepoDetailVC(repo: repos[indexPath.row])
        navigationController?.pushViewController(vc, animated: true)
    }
}

/// The table footer every paged list shows: a spinner while the next page loads, or a
/// retry row when it failed with rows already on screen.
final class PagingFooter: NSObject {

    var onRetry: (() -> Void)?

    private let spinner = UIActivityIndicatorView(style: .gray)
    private let retry = UIButton(type: .system)

    override init() {
        super.init()
        spinner.hidesWhenStopped = true
        spinner.frame = CGRect(x: 0, y: 0, width: 320, height: 56)
        retry.frame = CGRect(x: 0, y: 0, width: 320, height: 56)
        retry.setTitle("Couldn't load more. Tap to retry.", for: .normal)
        retry.titleLabel?.font = Theme.font(.subheadline)
        retry.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        applyTheme()
    }

    func applyTheme() {
        spinner.style = Theme.ui.isDark ? .white : .gray
        retry.tintColor = Theme.ui.accent
    }

    @objc private func retryTapped() { onRetry?() }

    func showSpinner(in table: UITableView) {
        spinner.frame.size.width = table.bounds.width
        table.tableFooterView = spinner
        spinner.startAnimating()
    }

    func showRetry(in table: UITableView) {
        retry.frame.size.width = table.bounds.width
        table.tableFooterView = retry
    }

    /// An empty view rather than nil: nil brings back the separator lines that a plain
    /// table draws below its last row.
    func clear(from table: UITableView) {
        spinner.stopAnimating()
        if table.tableFooterView === spinner || table.tableFooterView === retry {
            table.tableFooterView = UIView()
        }
    }
}
