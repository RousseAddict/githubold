import UIKit

/// Paged commit history for a ref.
///
/// Rows are not selectable: opening one would mean a diff viewer, and a large diff is
/// exactly the kind of text the pre-TextKit engine chokes on (see the caps in `CodeVC`).
final class CommitListVC: UITableViewController {

    private var fullName = ""
    private var ref = ""

    private var commits: [Commit] = []
    private var nextPage = 1
    private var canLoadMore = true
    private var isLoading = false
    private let perPage = 30

    private var footerSpinner: UIActivityIndicatorView!
    private var footerRetry: UIButton!
    private var stateView: ListStateView!

    /// Factory on the inherited `init(style:)` — see the note on `TreeVC.make`.
    static func make(fullName: String, ref: String) -> CommitListVC {
        let vc = CommitListVC(style: .plain)
        vc.fullName = fullName
        vc.ref = ref
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Commits"
        tableView.rowHeight = 62

        footerSpinner = UIActivityIndicatorView(style: .gray)
        footerSpinner.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 44)
        footerSpinner.hidesWhenStopped = true

        // The way back from a paging failure when rows are already on screen.
        footerRetry = UIButton(type: .roundedRect)
        footerRetry.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 54)
        footerRetry.setTitle("Couldn't load more. Tap to retry.", for: .normal)
        footerRetry.titleLabel?.font = UIFont.systemFont(ofSize: 13)
        footerRetry.addTarget(self, action: #selector(retry), for: .touchUpInside)

        stateView = ListStateView()
        stateView.frame = tableView.bounds
        stateView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stateView.onRetry = { [weak self] in self?.retry() }
        stateView.hide()
        tableView.backgroundView = stateView

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

        loadNextPage()
    }

    /// Clears the stop-flag the failure set, then asks again.
    @objc private func retry() {
        canLoadMore = true
        tableView.tableFooterView = nil
        loadNextPage()
    }

    @objc private func pullToRefresh() {
        commits = []
        nextPage = 1
        canLoadMore = true
        tableView.reloadData()
        loadNextPage()
    }

    private func loadNextPage() {
        guard !isLoading, canLoadMore else { return }
        isLoading = true
        tableView.tableFooterView = nil
        if commits.isEmpty {
            stateView.showLoading()
        } else {
            tableView.tableFooterView = footerSpinner
            footerSpinner.startAnimating()
        }

        let requestedPage = nextPage
        GitHubAPI.commits(fullName, ref: ref, page: requestedPage, perPage: perPage) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            self.footerSpinner.stopAnimating()
            self.tableView.tableFooterView = nil
            self.refreshControl?.endRefreshing()

            switch result {
            case .success(let batch):
                // Nothing is filtered client-side here, so unlike the issues list a short
                // page really is the end of the history.
                if batch.count < self.perPage { self.canLoadMore = false }
                self.nextPage = requestedPage + 1
                self.commits += batch
                self.tableView.reloadData()
                if self.commits.isEmpty {
                    self.stateView.show(message: "No commits.", canRetry: false)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                self.canLoadMore = false
                if self.commits.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else {
                    self.tableView.tableFooterView = self.footerRetry
                }
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return commits.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let id = "CommitCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: id)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: id)
        let c = commits[indexPath.row]

        cell.textLabel?.numberOfLines = 2
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14)
        cell.textLabel?.text = c.title

        var parts = [c.shortSHA]
        if !c.authorName.isEmpty { parts.append(c.authorName) }
        if let d = c.date { parts.append(Util.relativeTime(d)) }
        cell.detailTextLabel?.text = parts.joined(separator: "  ·  ")
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11)
        cell.detailTextLabel?.textColor = UIColor.gray

        cell.accessoryType = .none
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell,
                            forRowAt indexPath: IndexPath) {
        if indexPath.row >= commits.count - 5 { loadNextPage() }
    }
}
