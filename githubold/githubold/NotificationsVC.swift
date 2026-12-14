import UIKit

/// The notifications inbox.
///
/// Refreshes on every appearance rather than only on first load: this is the one screen
/// whose whole point is being current, and a conditional GET that comes back 304 is free
/// on the rate limit.
final class NotificationsVC: UITableViewController {

    private var items: [NotificationItem] = []
    private var showAll = false
    private var isLoading = false
    private var hasLoaded = false
    private var themed = -1

    private let filter = UISegmentedControl(items: ["Unread", "All"])
    private let stateView = ListStateView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Inbox"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 72
        tableView.tableFooterView = UIView()

        filter.selectedSegmentIndex = 0
        filter.addTarget(self, action: #selector(filterChanged), for: .valueChanged)
        // Under the large title, inset like the rows below it.
        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 46))
        filter.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(filter)
        NSLayoutConstraint.activate([
            filter.leadingAnchor.constraint(equalTo: header.layoutMarginsGuide.leadingAnchor),
            filter.trailingAnchor.constraint(equalTo: header.layoutMarginsGuide.trailingAnchor),
            filter.topAnchor.constraint(equalTo: header.topAnchor, constant: 4),
            filter.heightAnchor.constraint(equalToConstant: 30),
        ])
        header.preservesSuperviewLayoutMargins = true
        tableView.tableHeaderView = header

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Read All", style: .plain, target: self, action: #selector(markAllTapped))

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        refreshControl = refresh

        stateView.onRetry = { [weak self] in self?.load() }
        stateView.attach(to: tableView)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if themed != Theme.revision {
            themed = Theme.revision
            Theme.style(tableView)
            stateView.applyTheme()
            refreshControl?.tintColor = Theme.ui.secondaryLabel
            tableView.reloadData()
        }
        // Also catches coming back from a thread that was just marked read.
        load()
    }

    /// Unread/All really is a different list, so it is cleared and gets the loading panel.
    @objc private func filterChanged() {
        showAll = filter.selectedSegmentIndex == 1
        items = []
        tableView.reloadData()
        load(replacing: true)
    }

    @objc private func pullToRefresh() { load() }

    private func load(replacing: Bool = false) {
        guard !isLoading else { return }
        isLoading = true
        // The panel is for the cases where there is nothing to look at — the first load and
        // a filter switch. This screen reloads on every appearance, and swapping the list
        // for a spinner each time would flash on every back-swipe.
        if (replacing || !hasLoaded) && refreshControl?.isRefreshing != true {
            stateView.showLoading()
        }

        let requestedAll = showAll

        GitHubAPI.notifications(all: requestedAll) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            self.hasLoaded = true
            self.refreshControl?.endRefreshing()
            // A response for a filter the user has since switched away from. The switch
            // itself was dropped by the `isLoading` guard, so it has to be started here.
            guard requestedAll == self.showAll else { self.load(replacing: true); return }

            switch result {
            case .success(let list):
                self.items = list
                self.tableView.reloadData()
                self.updateBadge()
                if list.isEmpty {
                    self.stateView.show(message: requestedAll ? "No notifications." : "You're all caught up.",
                                        canRetry: false, icon: requestedAll ? .bell : .check)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                // With rows already on screen the stale list is more use than an error.
                if self.items.isEmpty {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                }
            }
        }
    }

    /// The tab shows how many are unread, as Mail does.
    private func updateBadge() {
        let unread = items.filter { $0.unread }.count
        guard !showAll || unread > 0 else { return }
        navigationController?.tabBarItem.badgeValue = unread > 0 ? (unread > 49 ? "50+" : "\(unread)") : nil
        navigationController?.tabBarItem.badgeColor = Theme.ui.accent
    }

    // MARK: - Marking read

    @objc private func markAllTapped() {
        guard !items.isEmpty else { return }
        Util.confirm("Mark everything as read?", action: "Mark as Read", from: self) { [weak self] in
            self?.markAll()
        }
    }

    private func markAll() {
        navigationItem.rightBarButtonItem?.isEnabled = false
        GitHubAPI.markAllRead { [weak self] result in
            guard let self = self else { return }
            self.navigationItem.rightBarButtonItem?.isEnabled = true
            switch result {
            case .success:
                // GitHub answers 202 — the work is queued, so a refetch here could still
                // return the old list. Clear locally and let the next appearance confirm.
                Toast.show("All marked as read", from: self)
                self.navigationController?.tabBarItem.badgeValue = nil
                if self.showAll {
                    for i in self.items.indices { self.items[i].unread = false }
                    self.tableView.reloadData()
                } else {
                    self.items = []
                    self.tableView.reloadData()
                    self.stateView.show(message: "You're all caught up.", canRetry: false, icon: .check)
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
            if items.isEmpty { stateView.show(message: "You're all caught up.", canRetry: false, icon: .check) }
        }
        updateBadge()
    }

    // MARK: - Table

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    private static func icon(for n: NotificationItem) -> Icon {
        switch n.subjectType {
        case "Issue":       return .issueOpen
        case "PullRequest": return .pullRequest
        case "Commit":      return .commit
        case "Release":     return .tag
        case "Discussion":  return .comment
        case "CheckSuite":  return .actions
        default:            return .bell
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = IconCell.dequeue(tableView, style: .subtitle, id: "NotifCell")
        let n = items[indexPath.row]
        let c = Theme.ui

        cell.setIcon(NotificationsVC.icon(for: n), tint: n.unread ? c.accent : c.tertiaryLabel)
        cell.textLabel?.numberOfLines = 3
        cell.textLabel?.text = n.title
        cell.textLabel?.font = Theme.font(.body, weight: n.unread ? .semibold : .regular)
        cell.textLabel?.textColor = n.unread ? c.label : c.secondaryLabel

        let detail = NSMutableAttributedString(string: n.repoFullName, attributes: [
            .font: Theme.font(.footnote, weight: .medium), .foregroundColor: c.secondaryLabel])
        var parts = [n.reasonWord]
        if let d = n.updatedAt { parts.append(Util.relativeTime(d)) }
        detail.append(NSAttributedString(string: "  ·  " + parts.joined(separator: "  ·  "), attributes: [
            .font: Theme.font(.footnote), .foregroundColor: c.tertiaryLabel]))
        cell.detailTextLabel?.attributedText = detail
        cell.detailTextLabel?.numberOfLines = 2

        // No chevron on subjects this app has no screen for.
        cell.accessoryType = n.openableNumber != nil ? .disclosureIndicator : .none
        cell.selectionStyle = n.openableNumber != nil ? .default : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let n = items[indexPath.row]
        guard let number = n.openableNumber else { return }

        // Only the number and kind are known here, so the detail screen opens on a stub and
        // fills itself in.
        let stub = Issue(stubNumber: number, title: n.title, isPullRequest: n.isPullRequest)
        let vc = IssueDetailVC(repoFullName: n.repoFullName, issue: stub)
        markRead(n, at: indexPath)
        navigationController?.pushViewController(vc, animated: true)
    }

    override func tableView(_ tableView: UITableView,
                            trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let n = items[indexPath.row]
        guard n.unread else { return nil }
        let read = UIContextualAction(style: .normal, title: "Read") { [weak self] _, _, done in
            guard let self = self else { done(false); return }
            self.markRead(self.items[indexPath.row], at: indexPath)
            done(true)
        }
        read.backgroundColor = Theme.ui.accent
        read.image = Icon.check.image(22)
        let config = UISwipeActionsConfiguration(actions: [read])
        config.performsFirstActionWithFullSwipe = true
        return config
    }
}
