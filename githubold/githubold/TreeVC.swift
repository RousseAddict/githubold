import UIKit

/// Recursive file browser over the repo contents API. Each directory push creates
/// another TreeVC, so the nav stack mirrors the path.
final class TreeVC: UITableViewController {

    private var repo: Repo!
    private var path = ""
    private var ref = ""

    private var entries: [TreeEntry] = []
    private var spinner: UIActivityIndicatorView!
    private var emptyLabel: UILabel!

    /// Built by a factory on the *inherited* `init(style:)`, deliberately not by a custom
    /// designated initializer.
    ///
    /// Declaring `init(repo:path:ref:)` that ends in `super.init(style: .plain)` crashes on
    /// iOS 6: `-[UITableViewController initWithStyle:]` re-dispatches to
    /// `[self initWithNibName:bundle:]`, that lands in Swift's `@objc` initializer thunk on
    /// the subclass, and the object is over-released — SIGTRAP inside `free()`, reported
    /// via the backtrace in the crash log. `RepoListVC` has always had this shape and has
    /// never crashed; `TreeVC` and `IssueListVC` were the only two classes that did not.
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
        tableView.rowHeight = 44

        spinner = UIActivityIndicatorView(style: .gray)
        emptyLabel = UILabel()

        emptyLabel.frame = tableView.bounds
        emptyLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        emptyLabel.textAlignment = .center
        emptyLabel.textColor = UIColor.gray
        emptyLabel.font = UIFont.systemFont(ofSize: 14)
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        tableView.backgroundView = emptyLabel

        spinner.center = CGPoint(x: view.bounds.midX, y: 60)
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        // Only at the repo root. Each nested TreeVC captured the ref it was pushed with,
        // so switching at depth would leave every screen below it on the old ref.
        if path.isEmpty { updateRefButton() }

        load()
    }

    private func updateRefButton() {
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: ref, style: .plain, target: self, action: #selector(refTapped))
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
        CrashLogger.breadcrumb("TreeVC: load")
        spinner.startAnimating()
        GitHubAPI.contents(repo.fullName, path: path, ref: ref) { [weak self] result in
            guard let self = self else { return }
            CrashLogger.breadcrumb("TreeVC: response")
            self.spinner.stopAnimating()
            switch result {
            case .success(let entries):
                self.entries = entries
                self.tableView.reloadData()
                self.emptyLabel.isHidden = !entries.isEmpty
                if entries.isEmpty { self.emptyLabel.text = "Empty directory." }
            case .failure(let err):
                self.emptyLabel.isHidden = false
                self.emptyLabel.text = err.localizedDescription
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return entries.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let id = "TreeCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: id)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: id)
        let e = entries[indexPath.row]

        cell.textLabel?.text = (e.isDir ? "[ ] " : "") + e.name
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14)
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11)
        cell.detailTextLabel?.textColor = UIColor.gray
        cell.detailTextLabel?.text = e.isDir ? "directory" : Util.byteSize(e.size)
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
