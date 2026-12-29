import UIKit

/// Paged commit history for a ref. A row opens the commit (`CommitDetailVC`): its whole
/// message, who made it, and which files it touched. There is still no diff viewer; the
/// commit screen links to GitHub for that.
final class CommitListVC: UITableViewController {

    private var fullName = ""
    private var ref = ""

    private var commits: [Commit] = []
    private var nextPage = 1
    private var canLoadMore = true
    private var isLoading = false
    private let perPage = 30

    /// Bumped when the list is restarted by a refresh. A response carrying an older
    /// generation is dropped: the load that replaced it owns the screen.
    private var generation = 0
    private var themed = -1

    private let footer = PagingFooter()
    private let stateView = ListStateView()

    static func make(fullName: String, ref: String) -> CommitListVC {
        let vc = CommitListVC(style: .plain)
        vc.fullName = fullName
        vc.ref = ref
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Commits"
        navigationItem.largeTitleDisplayMode = .never
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.tableFooterView = UIView()

        footer.onRetry = { [weak self] in self?.retry() }
        stateView.onRetry = { [weak self] in self?.retry() }
        stateView.attach(to: tableView)

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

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

    @objc private func pullToRefresh() {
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
            if commits.isEmpty { stateView.showLoading() } else { footer.showSpinner(in: tableView) }
        }

        let requestedPage = nextPage
        let gen = generation
        GitHubAPI.commits(fullName, ref: ref, page: requestedPage, perPage: perPage) { [weak self] result in
            guard let self = self, gen == self.generation else { return }
            self.isLoading = false
            self.footer.clear(from: self.tableView)
            self.refreshControl?.endRefreshing()

            switch result {
            case .success(let batch):
                // Nothing is filtered client-side here, so a short page really is the end.
                if batch.count < self.perPage { self.canLoadMore = false }
                self.nextPage = requestedPage + 1
                if requestedPage == 1 { self.commits = batch } else { self.commits += batch }
                self.tableView.reloadData()
                if self.commits.isEmpty {
                    self.stateView.show(message: "No commits on \(self.ref).", canRetry: false, icon: .commit)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                self.canLoadMore = false
                if self.commits.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else if requestedPage == 1 {
                    Toast.show("Couldn't refresh", icon: .xmark, from: self)
                } else {
                    self.footer.showRetry(in: self.tableView)
                }
            }
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return commits.isEmpty ? nil : "On \(ref)"
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let h = view as? UITableViewHeaderFooterView else { return }
        h.textLabel?.textColor = Theme.ui.secondaryLabel
        h.backgroundView = UIView()
        h.backgroundView?.backgroundColor = Theme.ui.isDark ? Theme.ui.cell : Theme.color("#F6F8FA")
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return commits.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = IconCell.dequeue(tableView, style: .subtitle, id: "CommitCell")
        let c = commits[indexPath.row]
        let ui = Theme.ui

        cell.setIcon(.commit, tint: ui.tertiaryLabel)
        cell.textLabel?.numberOfLines = 2
        cell.textLabel?.font = Theme.font(.body, weight: .medium)
        cell.textLabel?.text = c.title

        let detail = NSMutableAttributedString(string: c.shortSHA, attributes: [
            .font: Theme.mono(12, weight: .semibold), .foregroundColor: ui.accent])
        var parts: [String] = []
        if !c.authorName.isEmpty { parts.append(c.authorName) }
        if let d = c.date { parts.append(Util.relativeTime(d)) }
        if !parts.isEmpty {
            detail.append(NSAttributedString(string: "  ·  " + parts.joined(separator: "  ·  "), attributes: [
                .font: Theme.font(.footnote), .foregroundColor: ui.secondaryLabel]))
        }
        cell.detailTextLabel?.attributedText = detail
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < commits.count else { return }
        let c = commits[indexPath.row]
        navigationController?.pushViewController(
            CommitDetailVC.make(fullName: fullName, sha: c.sha, commit: c), animated: true)
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell,
                            forRowAt indexPath: IndexPath) {
        if indexPath.row >= commits.count - 5 { loadNextPage() }
    }
}
