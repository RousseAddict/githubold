import UIKit

/// Reading preferences, cache management, and rate-limit visibility.
///
/// The theme and text-size rows are checkmark lists rather than a segmented control or a
/// slider: `UISwitch` cannot express three states, and a slider has no labels at these
/// sizes. Both write straight through to `Theme`, which bumps a revision the reading
/// screens compare on their next appearance.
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

    private static let themeModes: [Theme.Mode] = [.light, .sepia, .night]

    override func numberOfSections(in tableView: UITableView) -> Int { return 4 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return SettingsVC.themeModes.count
        case 1: return Theme.scaleChoices.count
        default: return 2
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "Reading theme"
        case 1: return "Text size"
        case 2: return "Cache"
        default: return "Rate limit"
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "Applies to the README, issue threads, and the code viewer. Lists and "
                + "bars keep the GitHub colours."
        case 1:
            return "Dynamic Type needs iOS 7, so this is a plain multiplier over the reading "
                + "font sizes."
        case 2:
            return "Responses are stored with their ETag so repeat requests can be answered "
                + "with a 304, which costs no rate-limit quota. Clearing only forces a "
                + "refetch — nothing is lost."
        default:
            return "GitHub allows 5000 requests per hour for a personal access token."
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let id = "SettingCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: id)
            ?? UITableViewCell(style: .value1, reuseIdentifier: id)

        cell.textLabel?.font = UIFont.systemFont(ofSize: 15)
        cell.textLabel?.textColor = UIColor.black
        cell.textLabel?.textAlignment = .left
        cell.detailTextLabel?.text = nil
        // Reset too: the text-size rows below vary this per row, and a reused cell would
        // otherwise carry the last sample size into an unrelated section.
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 15)
        cell.selectionStyle = .none
        cell.accessoryType = .none

        if indexPath.section == 0 {
            let m = SettingsVC.themeModes[indexPath.row]
            cell.textLabel?.text = m.name
            cell.accessoryType = Theme.mode == m ? .checkmark : .none
            cell.selectionStyle = .blue
        } else if indexPath.section == 1 {
            let percent = Theme.scaleChoices[indexPath.row]
            cell.textLabel?.text = Theme.scaleName(percent)
            // The sample is drawn at the size it selects, so the row shows its own effect
            // without having to leave Settings.
            cell.detailTextLabel?.text = "Aa"
            cell.detailTextLabel?.font = UIFont.systemFont(ofSize: CGFloat(percent) * 15.0 / 100.0)
            cell.accessoryType = Theme.scalePercent == percent ? .checkmark : .none
            cell.selectionStyle = .blue
        } else if indexPath.section == 2 {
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

        switch indexPath.section {
        case 0:
            Theme.mode = SettingsVC.themeModes[indexPath.row]
            // Whole section, not just the two rows: the checkmark moves off whichever row
            // held it, and reloading by index is no cheaper for three rows.
            tableView.reloadData()
        case 1:
            Theme.scalePercent = Theme.scaleChoices[indexPath.row]
            tableView.reloadData()
        case 2:
            guard indexPath.row == 1, cacheEntries > 0 else { return }
            UIAlertView(title: "Clear cache?", message: "", delegate: self,
                        cancelButtonTitle: "Cancel", otherButtonTitles: "Clear").show()
        default:
            break
        }
    }

    func alertView(_ alertView: UIAlertView, clickedButtonAt buttonIndex: Int) {
        guard buttonIndex != alertView.cancelButtonIndex else { return }
        ResponseCache.shared.clear()
        // `size` runs on the same serial queue as `clear`, so this reports the state
        // after the removal rather than racing it.
        measure()
    }
}
