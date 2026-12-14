import UIKit

/// Recursive file browser over the repo contents API. Each directory push creates
/// another TreeVC, so the nav stack mirrors the path.
final class TreeVC: UITableViewController {

    private var repo: Repo!
    private var path = ""
    private var ref = ""

    private var entries: [TreeEntry] = []
    private let stateView = ListStateView()
    private var themed = -1

    static func make(repo: Repo, path: String, ref: String) -> TreeVC {
        let vc = TreeVC(style: .plain)
        vc.repo = repo
        vc.path = path
        vc.ref = ref
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        CrashLogger.breadcrumb("TreeVC: viewDidLoad")
        title = path.isEmpty ? repo.name : (path as NSString).lastPathComponent
        navigationItem.largeTitleDisplayMode = .never
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 48
        tableView.tableFooterView = UIView()

        stateView.onRetry = { [weak self] in self?.load() }
        stateView.attach(to: tableView)

        // Only at the repo root. Each nested TreeVC captured the ref it was pushed with,
        // so switching at depth would leave every screen below it on the old ref.
        if path.isEmpty { updateRefButton() }

        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard themed != Theme.revision else { return }
        themed = Theme.revision
        Theme.style(tableView)
        stateView.applyTheme()
        if path.isEmpty { updateRefButton() }
        tableView.reloadData()
    }

    /// The branch switcher: glyph and name in one bar button.
    private func updateRefButton() {
        let b = UIButton(type: .system)
        b.setImage(Icon.branch.image(16), for: .normal)
        b.setTitle(" " + ref, for: .normal)
        b.titleLabel?.font = Theme.font(.body)
        b.titleLabel?.lineBreakMode = .byTruncatingMiddle
        b.addTarget(self, action: #selector(refTapped), for: .touchUpInside)
        b.sizeToFit()
        b.frame.size.width = min(b.frame.width, 150)
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: b)
    }

    @objc private func refTapped() {
        let picker = RefPickerVC.make(fullName: repo.fullName, currentRef: ref) { [weak self] name in
            guard let self = self, name != self.ref else { return }
            self.ref = name
            self.updateRefButton()
            self.entries = []
            self.tableView.reloadData()
            self.load()
        }
        navigationController?.pushViewController(picker, animated: true)
    }

    private func load() {
        if entries.isEmpty { stateView.showLoading() }
        GitHubAPI.contents(repo.fullName, path: path, ref: ref) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let entries):
                self.entries = entries
                self.tableView.reloadData()
                if entries.isEmpty {
                    self.stateView.show(message: "This directory is empty.", canRetry: false, icon: .folder)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                self.stateView.show(message: err.localizedDescription, canRetry: true)
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return entries.count
    }

    /// Deeper in the tree, the full path heads the list so the reader knows where they are
    /// without counting back-swipes.
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return path.isEmpty ? nil : path
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let h = view as? UITableViewHeaderFooterView else { return }
        h.textLabel?.font = Theme.mono(12)
        h.textLabel?.textColor = Theme.ui.secondaryLabel
        h.textLabel?.lineBreakMode = .byTruncatingHead
        h.backgroundView = UIView()
        h.backgroundView?.backgroundColor = Theme.ui.isDark ? Theme.ui.cell : Theme.color("#F6F8FA")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = IconCell.dequeue(tableView, style: .value1, id: "TreeCell")
        let e = entries[indexPath.row]
        let c = Theme.ui

        cell.setIcon(e.isDir ? .folder : .file, tint: e.isDir ? Theme.color(Theme.mode == .night ? "#7D8590" : "#54AEFF") : c.secondaryLabel)
        cell.textLabel?.text = e.name
        cell.textLabel?.lineBreakMode = .byTruncatingMiddle
        cell.detailTextLabel?.text = e.isDir ? nil : Util.byteSize(e.size)
        cell.detailTextLabel?.font = Theme.font(.footnote)
        cell.detailTextLabel?.textColor = c.tertiaryLabel
        cell.accessoryType = e.isDir ? .disclosureIndicator : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let e = entries[indexPath.row]
        if e.isDir {
            navigationController?.pushViewController(
                TreeVC.make(repo: repo, path: e.path, ref: ref), animated: true)
        } else {
            navigationController?.pushViewController(
                CodeVC(repo: repo, entry: e, ref: ref), animated: true)
        }
    }
}
