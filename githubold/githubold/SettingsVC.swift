import UIKit

/// Appearance, reading text size, cache management, rate limit and version.
///
/// Theme and text size are checkmark lists rather than a segmented control or a slider:
/// three themes and four sizes read better as named rows, each showing its own effect.
final class SettingsVC: UITableViewController {

    private var cacheEntries = 0
    private var cacheBytes: Int64 = 0
    private var measured = false

    static func make() -> SettingsVC {
        return SettingsVC(style: .grouped)
    }

    private enum Section: Int, CaseIterable { case theme, text, cache, rate, about }
    private static let themeModes: [Theme.Mode] = [.light, .sepia, .night]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        navigationItem.largeTitleDisplayMode = .never
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 50
        measure()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Theme.style(tableView)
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

    override func numberOfSections(in tableView: UITableView) -> Int { return Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .theme: return SettingsVC.themeModes.count
        case .text:  return Theme.scaleChoices.count
        case .cache, .rate: return 2
        case .about: return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .theme: return "Appearance"
        case .text:  return "Reading Text Size"
        case .cache: return "Cache"
        case .rate:  return "Rate Limit"
        case .about: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .theme:
            return "Night darkens the whole app, not only documents. iOS 12 has no system dark mode."
        case .text:
            return "Applies to READMEs, threads and code. Lists follow the iOS text size (Settings › Display & Brightness › Text Size)."
        case .cache:
            return "Responses are stored with their ETag so repeat requests are answered with a 304, which costs no rate-limit quota. Clearing only forces a refetch."
        case .rate:
            return "GitHub allows 5,000 requests per hour for a personal access token."
        case .about:
            return "An independent client, not affiliated with GitHub, Inc. It talks to api.github.com only, plus the images a README or thread embeds."
        }
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = Theme.ui.secondaryLabel
    }

    override func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = Theme.ui.secondaryLabel
    }

    private static func swatch(_ mode: Theme.Mode) -> UIImage {
        let (fill, stroke): (String, String) = {
            switch mode {
            case .light: return ("#FFFFFF", "#D0D7DE")
            case .sepia: return ("#F7F0E1", "#C9B48C")
            case .night: return ("#0D1117", "#30363D")
            }
        }()
        let r = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24))
        return r.image { _ in
            let p = UIBezierPath(roundedRect: CGRect(x: 1, y: 1, width: 22, height: 22), cornerRadius: 6)
            Theme.color(fill).setFill(); p.fill()
            Theme.color(stroke).setStroke(); p.lineWidth = 1; p.stroke()
            let aa = "Aa" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: Theme.color(mode == .night ? "#E6EDF3" : (mode == .sepia ? "#3B3228" : "#1F2328"))]
            let s = aa.size(withAttributes: attrs)
            aa.draw(at: CGPoint(x: 12 - s.width / 2, y: 12 - s.height / 2), withAttributes: attrs)
        }.withRenderingMode(.alwaysOriginal)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = IconCell.dequeue(tableView, style: .value1, id: "SettingCell", grouped: true)
        let c = Theme.ui
        cell.selectionStyle = .none

        switch Section(rawValue: indexPath.section)! {
        case .theme:
            let m = SettingsVC.themeModes[indexPath.row]
            cell.imageView?.image = SettingsVC.swatch(m)
            cell.textLabel?.text = m.name
            cell.accessoryType = Theme.mode == m ? .checkmark : .none
            cell.selectionStyle = .default
        case .text:
            let percent = Theme.scaleChoices[indexPath.row]
            cell.textLabel?.text = Theme.scaleName(percent)
            // The sample is drawn at the size it selects, so the row shows its own effect.
            cell.detailTextLabel?.text = "Aa"
            cell.detailTextLabel?.font = UIFont.systemFont(ofSize: CGFloat(percent) * 16.0 / 100.0)
            cell.accessoryType = Theme.scalePercent == percent ? .checkmark : .none
            cell.selectionStyle = .default
        case .cache:
            if indexPath.row == 0 {
                cell.setIcon(.archive, tint: c.secondaryLabel)
                cell.textLabel?.text = "Cached Responses"
                cell.detailTextLabel?.text = measured
                    ? "\(cacheEntries)  ·  \(Util.byteSize(Int(min(cacheBytes, Int64(Int32.max)))))"
                    : "…"
            } else {
                cell.textLabel?.text = "Clear Cache"
                cell.textLabel?.textColor = cacheEntries > 0 ? c.destructive : c.tertiaryLabel
                cell.textLabel?.textAlignment = .center
                cell.selectionStyle = cacheEntries > 0 ? .default : .none
            }
        case .rate:
            if indexPath.row == 0 {
                cell.setIcon(.gauge, tint: c.secondaryLabel)
                cell.textLabel?.text = "Remaining"
                cell.detailTextLabel?.text = GitHubAPI.rateRemaining.map { "\($0)" } ?? "unknown"
            } else {
                cell.setIcon(.clock, tint: c.secondaryLabel)
                cell.textLabel?.text = "Resets"
                cell.detailTextLabel?.text = GitHubAPI.rateReset.map { reset -> String in
                    reset > Date() ? "in \(max(1, Int(reset.timeIntervalSinceNow / 60))) min" : "now"
                } ?? "unknown"
            }
        case .about:
            cell.setIcon(.info, tint: c.secondaryLabel)
            cell.textLabel?.text = "githubold"
            let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            cell.detailTextLabel?.text = "\(v) for iOS 12"
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        switch Section(rawValue: indexPath.section)! {
        case .theme:
            Theme.mode = SettingsVC.themeModes[indexPath.row]
            Theme.style(tableView)
            tableView.reloadData()
        case .text:
            Theme.scalePercent = Theme.scaleChoices[indexPath.row]
            tableView.reloadData()
        case .cache:
            guard indexPath.row == 1, cacheEntries > 0 else { return }
            Util.confirm("Clear the cache?", message: "Every list is fetched again the next time it opens.",
                         action: "Clear", destructive: true, from: self) { [weak self] in
                ResponseCache.shared.clear()
                // `size` runs on the same serial queue as `clear`, so this reports the
                // state after the removal rather than racing it.
                self?.measure()
            }
        default:
            break
        }
    }
}
