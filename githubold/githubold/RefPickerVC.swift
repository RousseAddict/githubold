import UIKit

/// Branch / tag picker. Hands the chosen ref name back and pops itself.
final class RefPickerVC: UITableViewController {

    private var fullName = ""
    private var currentRef = ""
    private var onPick: ((String) -> Void)?

    private var refs: [GitRef] = []
    private var kind = GitHubAPI.RefKind.branches
    private let picker = UISegmentedControl(items: ["Branches", "Tags"])
    private let stateView = ListStateView()
    private var themed = -1

    static func make(fullName: String, currentRef: String,
                     onPick: @escaping (String) -> Void) -> RefPickerVC {
        let vc = RefPickerVC(style: .plain)
        vc.fullName = fullName
        vc.currentRef = currentRef
        vc.onPick = onPick
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 56
        tableView.tableFooterView = UIView()

        picker.selectedSegmentIndex = 0
        picker.addTarget(self, action: #selector(kindChanged), for: .valueChanged)
        picker.frame.size.width = 200
        navigationItem.titleView = picker

        stateView.onRetry = { [weak self] in self?.load() }
        stateView.attach(to: tableView)

        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard themed != Theme.revision else { return }
        themed = Theme.revision
        Theme.style(tableView)
        stateView.applyTheme()
        tableView.reloadData()
    }

    @objc private func kindChanged() {
        kind = picker.selectedSegmentIndex == 1 ? .tags : .branches
        refs = []
        tableView.reloadData()
        load()
    }

    private func load() {
        stateView.showLoading()

        // Captured so a slow response for a list the user has since switched away from
        // cannot repopulate the table.
        let requested = kind

        GitHubAPI.refs(fullName, kind: requested) { [weak self] result in
            guard let self = self, requested == self.kind else { return }

            switch result {
            case .success(let list):
                self.refs = list
                self.tableView.reloadData()
                if list.isEmpty {
                    self.stateView.show(message: requested == .tags ? "No tags." : "No branches.",
                                        canRetry: false, icon: requested == .tags ? .tag : .branch)
                } else {
                    self.stateView.hide()
                }
            case .failure(let err):
                self.stateView.show(message: err.localizedDescription, canRetry: true)
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return refs.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = IconCell.dequeue(tableView, style: .subtitle, id: "RefCell")
        let r = refs[indexPath.row]
        let c = Theme.ui
        let current = r.name == currentRef

        cell.setIcon(kind == .tags ? .tag : .branch, tint: current ? c.accent : c.secondaryLabel)
        cell.textLabel?.text = r.name
        cell.textLabel?.font = Theme.font(.body, weight: current ? .semibold : .regular)
        cell.textLabel?.lineBreakMode = .byTruncatingMiddle
        cell.detailTextLabel?.text = String(r.sha.prefix(7))
        cell.detailTextLabel?.font = Theme.mono(12)
        cell.detailTextLabel?.textColor = c.tertiaryLabel
        cell.accessoryType = current ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onPick?(refs[indexPath.row].name)
        navigationController?.popViewController(animated: true)
    }
}
