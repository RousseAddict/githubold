import UIKit

/// Cache management and rate-limit visibility.
final class SettingsVC: UITableViewController, UIAlertViewDelegate {

    private var cacheEntries = 0
    private var cacheBytes: Int64 = 0
    private var measured = false

    /// Factory on the inherited `init(style:)` — see the note on `TreeVC.make`.
    static func make() -> SettingsVC {
        return SettingsVC(style: .grouped)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        measure()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // The rate-limit rows go stale the moment any other screen makes a request.
        tableView.reloadData()
    }

    private func measure() {
        ResponseCache.shared.size { [weak self] entries, bytes in
            guard let self = self else { return }
            self.cacheEntries = entries
            self.cacheBytes = bytes
            self.measured = true
            self.tableView.reloadData()
        }
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { return 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? 2 : 2
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? "Cache" : "Rate limit"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "Responses are stored with their ETag so repeat requests can be answered "
                + "with a 304, which costs no rate-limit quota. Clearing only forces a "
                + "refetch — nothing is lost."
        }
        return "GitHub allows 5000 requests per hour for a personal access token."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let id = "SettingCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: id)
            ?? UITableViewCell(style: .value1, reuseIdentifier: id)

        cell.textLabel?.font = UIFont.systemFont(ofSize: 15)
        cell.textLabel?.textColor = UIColor.black
        cell.textLabel?.textAlignment = .left
        cell.detailTextLabel?.text = nil
        cell.selectionStyle = .none

        if indexPath.section == 0 {
            if indexPath.row == 0 {
                cell.textLabel?.text = "Cached responses"
                // Clamped because Int is 32-bit on the armv7 slice; a cache this large is
                // impossible under Caches/ eviction, but the conversion must not trap.
                let bytes = Int(min(cacheBytes, Int64(Int32.max)))
                cell.detailTextLabel?.text = measured
                    ? "\(cacheEntries)  ·  \(Util.byteSize(bytes))"
                    : "…"
            } else {
                cell.textLabel?.text = "Clear cache"
                cell.textLabel?.textColor = UIColor.red
                cell.textLabel?.textAlignment = .center
                cell.selectionStyle = .blue
            }
        } else {
            if indexPath.row == 0 {
                cell.textLabel?.text = "Remaining"
                cell.detailTextLabel?.text = GitHubAPI.rateRemaining.map { "\($0)" } ?? "unknown"
            } else {
                cell.textLabel?.text = "Resets"
                cell.detailTextLabel?.text = GitHubAPI.rateReset.map {
                    Util.relativeTime($0).replacingOccurrences(of: " ago", with: "")
                } ?? "unknown"
            }
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0, indexPath.row == 1, cacheEntries > 0 else { return }
        UIAlertView(title: "Clear cache?", message: "", delegate: self,
                    cancelButtonTitle: "Cancel", otherButtonTitles: "Clear").show()
    }

    func alertView(_ alertView: UIAlertView, clickedButtonAt buttonIndex: Int) {
        guard buttonIndex != alertView.cancelButtonIndex else { return }
        ResponseCache.shared.clear()
        // `size` runs on the same serial queue as `clear`, so this reports the state
        // after the removal rather than racing it.
        measure()
    }
}
