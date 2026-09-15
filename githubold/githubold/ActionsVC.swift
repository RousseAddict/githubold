import UIKit

/// Paged GitHub Actions run history for a repo.
///
/// Rows are not selectable, for the same reason `CommitListVC`'s are not: the only thing
/// behind a run is its log, and a job log is megabytes of plain text — exactly what the
/// pre-TextKit engine chokes on (see the caps in `CodeVC`). Opening one in Safari is no
/// help either; mobile Safari on iOS 6 cannot complete a TLS 1.2 handshake with github.com.
final class ActionsVC: UITableViewController, UIActionSheetDelegate {

    private var fullName = ""
    /// The branch a manual run is dispatched against — the repo's default.
    private var ref = ""

    /// Populated on the first tap of Run, then reused. Fetching it in `viewDidLoad` would
    /// put a second request in front of the run list behind CurlFetcher's app-wide lock,
    /// for a button most visits never press.
    private var workflows: [Workflow] = []

    private var runs: [WorkflowRun] = []
    private var nextPage = 1
    private var canLoadMore = true
    private var isLoading = false
    private let perPage = 30

    /// Bumped when the list is restarted by a refresh. A response carrying an older
    /// generation is dropped: the load that replaced it owns the screen.
    private var generation = 0

    private var footerSpinner: UIActivityIndicatorView!
    private var footerRetry: UIButton!
    private var stateView: ListStateView!

    /// Factory on the inherited `init(style:)` — see the note on `TreeVC.make`.
    static func make(fullName: String, ref: String) -> ActionsVC {
        let vc = ActionsVC(style: .plain)
        vc.fullName = fullName
        vc.ref = ref
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Actions"
        tableView.rowHeight = 62

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Run", style: .plain, target: self, action: #selector(runTapped))

        footerSpinner = UIActivityIndicatorView(style: .gray)
        footerSpinner.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 44)
        footerSpinner.hidesWhenStopped = true

        footerRetry = UIButton(type: .roundedRect)
        footerRetry.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 54)
        footerRetry.setTitle("Couldn't load more. Tap to retry.", for: .normal)
        footerRetry.titleLabel?.font = UIFont.systemFont(ofSize: 13)
        footerRetry.addTarget(self, action: #selector(retry), for: .touchUpInside)

        stateView = ListStateView()
        stateView.onRetry = { [weak self] in self?.retry() }
        stateView.attach(to: tableView)

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

        loadNextPage()
    }

    @objc private func retry() {
        canLoadMore = true
        tableView.tableFooterView = nil
        loadNextPage()
    }

    /// The rows stay up: the refresh control is already the indicator for this request, and
    /// clearing them here is what used to put the "Loading…" panel behind it as well.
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
        tableView.tableFooterView = nil

        // One request, one indicator. The refresh control outranks the other two because
        // it is already on screen by the time this runs.
        if refreshControl?.isRefreshing != true {
            if runs.isEmpty {
                stateView.showLoading()
            } else {
                tableView.tableFooterView = footerSpinner
                footerSpinner.startAnimating()
            }
        }

        let requestedPage = nextPage
        let gen = generation
        GitHubAPI.workflowRuns(fullName, page: requestedPage, perPage: perPage) { [weak self] result in
            guard let self = self else { return }
            guard gen == self.generation else { return }
            self.isLoading = false
            self.footerSpinner.stopAnimating()
            self.tableView.tableFooterView = nil
            self.refreshControl?.endRefreshing()

            switch result {
            case .success(let batch):
                // Nothing is dropped client-side, so a short page is the end of the history.
                if batch.count < self.perPage { self.canLoadMore = false }
                self.nextPage = requestedPage + 1
                // Page 1 replaces. A refresh leaves the old rows up while it runs, so
                // appending would show the history twice.
                if requestedPage == 1 { self.runs = batch } else { self.runs += batch }
                self.tableView.reloadData()
                if self.runs.isEmpty {
                    // Covers both "Actions is switched off here" and "nothing has run yet";
                    // the API answers 404 for the first and an empty list for the second,
                    // and the distinction is not one the reader can act on.
                    self.stateView.show(message: "No workflow runs.", canRetry: false)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                self.canLoadMore = false
                if self.runs.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else if requestedPage == 1 {
                    // A refresh that failed with rows still up. The list is stale, not
                    // broken, and the paging footer would be describing the wrong request.
                    Toast.show("Couldn't refresh", from: self)
                } else {
                    self.tableView.tableFooterView = self.footerRetry
                }
            }
        }
    }

    // MARK: - Manual run

    /// Picking a named workflow from the sheet *is* the confirmation — a second "are you
    /// sure" over an explicit choice reads as nagging. There is no destructive button:
    /// starting a run is additive, and the sheet is cancellable.
    @objc private func runTapped() {
        guard workflows.isEmpty else { showWorkflowSheet(); return }

        navigationItem.rightBarButtonItem?.isEnabled = false
        GitHubAPI.workflows(fullName) { [weak self] result in
            guard let self = self else { return }
            self.navigationItem.rightBarButtonItem?.isEnabled = true
            switch result {
            case .failure(let err):
                Util.showError(err.localizedDescription)
            case .success(let all):
                // Disabled workflows cannot be dispatched, so offering them would only
                // produce a rejection after the user had already chosen.
                self.workflows = all.filter { $0.isActive }
                if self.workflows.isEmpty {
                    Util.showError("No workflows to run in this repository.")
                } else {
                    self.showWorkflowSheet()
                }
            }
        }
    }

    private func showWorkflowSheet() {
        let sheet = UIActionSheet()
        sheet.title = "Run on \(ref)"
        sheet.delegate = self
        for w in workflows { sheet.addButton(withTitle: w.name) }
        sheet.cancelButtonIndex = sheet.addButton(withTitle: "Cancel")

        // Presented from the tab bar, not into a view.
        //
        // `show(in:)` lays the sheet out against that view's bounds, which run underneath
        // the tab bar — so Cancel, the last button, ends up behind it and the tab bar eats
        // the taps. That is the "unclickable Cancel". `show(from: tabBar)` is the documented
        // call when a tab bar is present and insets the sheet above it.
        if let tabBar = tabBarController?.tabBar {
            sheet.show(from: tabBar)
        } else {
            sheet.show(in: navigationController?.view ?? view)
        }
    }

    func actionSheet(_ actionSheet: UIActionSheet, clickedButtonAt buttonIndex: Int) {
        guard buttonIndex != actionSheet.cancelButtonIndex,
              buttonIndex >= 0, buttonIndex < workflows.count else { return }
        let w = workflows[buttonIndex]

        navigationItem.rightBarButtonItem?.isEnabled = false
        GitHubAPI.dispatchWorkflow(fullName, workflowID: w.id, ref: ref) { [weak self] result in
            guard let self = self else { return }
            self.navigationItem.rightBarButtonItem?.isEnabled = true
            switch result {
            case .success:
                // GitHub queues the dispatch and answers 204, so the new run is usually not
                // in the list yet. Refreshing anyway is still right — it is the only way it
                // will ever appear, and pull-to-refresh covers the second look.
                Toast.show("Run requested on \(self.ref)", from: self)
                self.pullToRefresh()
            case .failure(let err):
                // 422 here means the workflow has no `on: workflow_dispatch` trigger.
                // GitHub says so in its own words, which is better than guessing.
                Util.showError(err.localizedDescription)
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return runs.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let id = "RunCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: id)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: id)
        let r = runs[indexPath.row]

        cell.textLabel?.numberOfLines = 2
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14)
        // The symbol leads the title rather than sitting in an image view: it has to stay
        // readable in every reading theme, and a tinted glyph would not.
        cell.textLabel?.text = "\(r.symbol)  \(r.name)"

        var parts = [r.outcome]
        if !r.branch.isEmpty { parts.append(r.branch) }
        parts.append("#\(r.runNumber)")
        if let d = r.createdAt { parts.append(Util.relativeTime(d)) }
        cell.detailTextLabel?.text = parts.joined(separator: "  ·  ")
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11)
        cell.detailTextLabel?.textColor = UIColor.gray

        cell.accessoryType = .none
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell,
                            forRowAt indexPath: IndexPath) {
        if indexPath.row >= runs.count - 5 { loadNextPage() }
    }
}
