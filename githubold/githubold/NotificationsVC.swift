import UIKit

/// The notifications inbox.
///
/// Refreshes on every appearance rather than only on first load: this is the one screen
/// whose whole point is being current, and a conditional GET that comes back 304 is free
/// on the rate limit.
final class NotificationsVC: UITableViewController, UIAlertViewDelegate {

    private var items: [NotificationItem] = []
    private var showAll = false
    private var isLoading = false
    private var hasLoaded = false

    private var filter: BarToggle!
    private var stateView: ListStateView!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Notifications"
        tableView.rowHeight = 62

        filter = BarToggle(items: ["Unread", "All"])
        filter.onChange = { [weak self] _ in self?.filterChanged() }
        navigationItem.titleView = filter

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Read all", style: .plain, target: self, action: #selector(markAllTapped))

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

        stateView = ListStateView()
        stateView.onRetry = { [weak self] in self?.load() }
        stateView.attach(to: tableView)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Also catches coming back from a thread that was just marked read.
        load()
    }

    /// Unread/All really is a different list, so it is cleared and gets the loading panel —
    /// without `replacing` it would fall through the `hasLoaded` check below and switching
    /// filter would show a blank white screen with no indication anything was happening.
    private func filterChanged() {
        showAll = filter.selectedIndex == 1
        items = []
        tableView.reloadData()
        load(replacing: true)
    }

    @objc private func pullToRefresh() { load() }

    private func load(replacing: Bool = false) {
        guard !isLoading else { return }
        isLoading = true
        // One request, one indicator. The panel is for the cases where there is nothing to
        // look at — the first load and a filter switch. This screen reloads on every
        // appearance, and swapping the list out for a spinner each time would flash on
        // every back-swipe; a pull already has the refresh control spinning.
        if (replacing || !hasLoaded) && refreshControl?.isRefreshing != true {
            stateView.showLoading()
        }

        // Captured so a response for a filter the user has since switched away from can't
        // repopulate the list — same stale-completion guard as the other list screens.
        let requestedAll = showAll

        GitHubAPI.notifications(all: requestedAll) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            self.hasLoaded = true
            self.refreshControl?.endRefreshing()
            // A response for a filter the user has since switched away from. The switch
            // itself was dropped by the `isLoading` guard, so it has to be started here or
            // the screen sits on an empty list behind a spinner that never stops.
            guard requestedAll == self.showAll else { self.load(replacing: true); return }

            switch result {
            case .success(let list):
                self.items = list
                self.tableView.reloadData()
                if list.isEmpty {
                    self.stateView.show(
                        message: requestedAll ? "No notifications." : "Nothing unread.",
                        canRetry: false)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                // With rows already on screen the stale list is more use than an error,
                // and the next appearance re-fetches anyway.
                if self.items.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                }
            }
        }
    }

    // MARK: - Marking read

    @objc private func markAllTapped() {
        guard !items.isEmpty else { return }
        Util.alert(title: "Mark everything read?", delegate: self, cancel: "Cancel",
                   buttons: ["Mark read"]).show()
    }

    func alertView(_ alertView: UIAlertView, clickedButtonAt buttonIndex: Int) {
        guard buttonIndex != alertView.cancelButtonIndex else { return }
        navigationItem.rightBarButtonItem?.isEnabled = false
        GitHubAPI.markAllRead { [weak self] result in
            guard let self = self else { return }
            self.navigationItem.rightBarButtonItem?.isEnabled = true
            switch result {
            case .success:
                // GitHub answers 202 — the work is queued, so a refetch here could still
                // return the old list. Clear locally and let the next appearance confirm.
                Toast.show("All marked read", from: self)
                if self.showAll {
                    self.load()
                } else {
                    self.items = []
                    self.tableView.reloadData()
                    self.stateView.show(message: "Nothing unread.", canRetry: false)
                }
            case .failure(let err):
                Util.showError(err.localizedDescription)
            }
        }
    }

    /// Fire-and-forget: the row is already gone or greyed locally, and a failure to mark
    /// read is not worth an alert over a notification the user has just dealt with.
    private func markRead(_ item: NotificationItem, at indexPath: IndexPath) {
        guard item.unread else { return }
        GitHubAPI.markThreadRead(item.threadID) { _ in }

        if showAll {
            items[indexPath.row].unread = false
            tableView.reloadRows(at: [indexPath], with: .none)
        } else {
            items.remove(at: indexPath.row)
            tableView.deleteRows(at: [indexPath], with: .automatic)
            if items.isEmpty { stateView.show(message: "Nothing unread.", canRetry: false) }
        }
    }

    // MARK: - Table

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let id = "NotifCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: id)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: id)
        let n = items[indexPath.row]

        cell.textLabel?.numberOfLines = 2
        cell.textLabel?.text = n.title
        // Unread is carried by weight alone — an iOS 6 cell has no room for a badge view
        // that would survive reuse without a custom subclass.
        cell.textLabel?.font = n.unread ? UIFont.boldSystemFont(ofSize: 14)
                                        : UIFont.systemFont(ofSize: 14)

        var parts = [n.repoFullName, n.reasonWord]
        if let d = n.updatedAt { parts.append(Util.relativeTime(d)) }
        cell.detailTextLabel?.text = parts.joined(separator: "  ·  ")
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11)
        cell.detailTextLabel?.textColor = UIColor.gray

        // No chevron on subjects this app has no screen for.
        cell.accessoryType = n.openableNumber != nil ? .disclosureIndicator : .none
        cell.selectionStyle = n.openableNumber != nil ? .blue : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let n = items[indexPath.row]
        guard let number = n.openableNumber else { return }

        // Only the number and kind are known here, so the detail screen opens on a stub and
        // fills itself in — the alternative is fetching the repo and the issue before the
        // push, which is two blocking round trips on a tap.
        let stub = Issue(stubNumber: number, title: n.title, isPullRequest: n.isPullRequest)
        let vc = IssueDetailVC(repoFullName: n.repoFullName, issue: stub)
        markRead(n, at: indexPath)
        navigationController?.pushViewController(vc, animated: true)
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return items[indexPath.row].unread
    }

    /// Swipe-to-mark-read. `.delete` is the only editing style iOS 6 offers; the button
    /// title is overridden so it does not read "Delete".
    override func tableView(_ tableView: UITableView,
                            titleForDeleteConfirmationButtonForRowAt indexPath: IndexPath) -> String? {
        return "Mark read"
    }

    override func tableView(_ tableView: UITableView,
                            commit editingStyle: UITableViewCell.EditingStyle,
                            forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        markRead(items[indexPath.row], at: indexPath)
    }
}
