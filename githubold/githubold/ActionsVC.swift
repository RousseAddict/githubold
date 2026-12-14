import UIKit

/// Paged GitHub Actions run history for a repo, and manual `workflow_dispatch`.
///
/// Rows are not selectable: the only thing behind a run is its log, megabytes of plain
/// text this app deliberately does not fetch.
final class ActionsVC: UITableViewController {

    private var fullName = ""
    /// The branch a manual run is dispatched against — the repo's default.
    private var ref = ""

    /// Populated on the first tap of Run, then reused: a request most visits never need.
    private var workflows: [Workflow] = []

    private var runs: [WorkflowRun] = []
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

    static func make(fullName: String, ref: String) -> ActionsVC {
        let vc = ActionsVC(style: .plain)
        vc.fullName = fullName
        vc.ref = ref
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Actions"
        navigationItem.largeTitleDisplayMode = .never
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.tableFooterView = UIView()
        tableView.allowsSelection = false

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: Icon.play.image(22), style: .plain, target: self, action: #selector(runTapped))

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
            if runs.isEmpty { stateView.showLoading() } else { footer.showSpinner(in: tableView) }
        }

        let requestedPage = nextPage
        let gen = generation
        GitHubAPI.workflowRuns(fullName, page: requestedPage, perPage: perPage) { [weak self] result in
            guard let self = self, gen == self.generation else { return }
            self.isLoading = false
            self.footer.clear(from: self.tableView)
            self.refreshControl?.endRefreshing()

            switch result {
            case .success(let batch):
                if batch.count < self.perPage { self.canLoadMore = false }
                self.nextPage = requestedPage + 1
                if requestedPage == 1 { self.runs = batch } else { self.runs += batch }
                self.tableView.reloadData()
                if self.runs.isEmpty {
                    // Covers both "Actions is switched off here" and "nothing has run yet";
                    // the reader cannot act on the difference.
                    self.stateView.show(message: "No workflow runs.", canRetry: false, icon: .actions)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                self.canLoadMore = false
                if self.runs.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                } else if requestedPage == 1 {
                    Toast.show("Couldn't refresh", icon: .xmark, from: self)
                } else {
                    self.footer.showRetry(in: self.tableView)
                }
            }
        }
    }

    // MARK: - Manual run

    /// Picking a named workflow from the sheet *is* the confirmation. There is no
    /// destructive button: starting a run is additive, and the sheet is cancellable.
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
                // Disabled workflows cannot be dispatched.
                self.workflows = all.filter { $0.isActive }
                if self.workflows.isEmpty {
                    Util.showError("No workflows to run in this repository.", title: "Nothing to Run")
                } else {
                    self.showWorkflowSheet()
                }
            }
        }
    }

    private func showWorkflowSheet() {
        let sheet = UIAlertController(title: "Run Workflow",
                                      message: "Starts a manual run on \(ref). Only workflows with a workflow_dispatch trigger accept it.",
                                      preferredStyle: .actionSheet)
        for w in workflows {
            sheet.addAction(UIAlertAction(title: w.name, style: .default) { [weak self] _ in
                self?.dispatch(w)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(sheet, animated: true, completion: nil)
    }

    private func dispatch(_ w: Workflow) {
        navigationItem.rightBarButtonItem?.isEnabled = false
        GitHubAPI.dispatchWorkflow(fullName, workflowID: w.id, ref: ref) { [weak self] result in
            guard let self = self else { return }
            self.navigationItem.rightBarButtonItem?.isEnabled = true
            switch result {
            case .success:
                // GitHub queues the dispatch and answers 204, so the new run is usually not
                // in the list yet; refreshing is still the only way it will ever appear.
                Toast.show("Run requested on \(self.ref)", icon: .play, from: self)
                self.pullToRefresh()
            case .failure(let err):
                // 422 means the workflow has no `on: workflow_dispatch` trigger, in GitHub's words.
                Util.showError(err.localizedDescription)
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return runs.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = IconCell.dequeue(tableView, style: .subtitle, id: "RunCell")
        let r = runs[indexPath.row]
        let c = Theme.ui

        cell.setIcon(RunStyle.icon(r), tint: RunStyle.color(r))
        cell.textLabel?.numberOfLines = 2
        cell.textLabel?.font = Theme.font(.body, weight: .medium)
        cell.textLabel?.text = r.name

        let detail = NSMutableAttributedString(string: r.outcome, attributes: [
            .font: Theme.font(.footnote, weight: .semibold), .foregroundColor: RunStyle.color(r)])
        var parts: [String] = []
        if !r.branch.isEmpty { parts.append(r.branch) }
        parts.append("#\(r.runNumber)")
        if !r.event.isEmpty { parts.append(r.event.replacingOccurrences(of: "_", with: " ")) }
        if let d = r.createdAt { parts.append(Util.relativeTime(d)) }
        detail.append(NSAttributedString(string: "  ·  " + parts.joined(separator: "  ·  "), attributes: [
            .font: Theme.font(.footnote), .foregroundColor: c.secondaryLabel]))
        cell.detailTextLabel?.attributedText = detail
        cell.detailTextLabel?.numberOfLines = 2
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell,
                            forRowAt indexPath: IndexPath) {
        if indexPath.row >= runs.count - 5 { loadNextPage() }
    }
}
