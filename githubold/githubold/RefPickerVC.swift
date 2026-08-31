import UIKit

/// Branch / tag picker. Hands the chosen ref name back and pops itself.
final class RefPickerVC: UITableViewController {

    private var fullName = ""
    private var currentRef = ""
    private var onPick: ((String) -> Void)?

    private var refs: [GitRef] = []
    private var kind = GitHubAPI.RefKind.branches
    private var picker: UISegmentedControl!
    private var spinner: UIActivityIndicatorView!
    private var emptyLabel: UILabel!

    /// Factory on the inherited `init(style:)` — see the note in `TreeVC`: a custom
    /// designated initializer on a UITableViewController subclass over-releases on iOS 6.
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
        title = "Switch"
        tableView.rowHeight = 44

        picker = UISegmentedControl(items: ["Branches", "Tags"])
        picker.selectedSegmentIndex = 0
        picker.addTarget(self, action: #selector(kindChanged), for: .valueChanged)
        navigationItem.titleView = picker

        spinner = UIActivityIndicatorView(style: .gray)
        spinner.center = CGPoint(x: view.bounds.midX, y: 60)
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        emptyLabel = UILabel()
        emptyLabel.frame = tableView.bounds
        emptyLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        emptyLabel.textAlignment = .center
        emptyLabel.textColor = UIColor.gray
        emptyLabel.font = UIFont.systemFont(ofSize: 14)
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        tableView.backgroundView = emptyLabel

        load()
    }

    @objc private func kindChanged() {
        kind = picker.selectedSegmentIndex == 1 ? .tags : .branches
        refs = []
        tableView.reloadData()
        load()
    }

    private func load() {
        spinner.startAnimating()
        emptyLabel.isHidden = true

        // Captured so a slow response for a list the user has since switched away from
        // cannot repopulate the table.
        let requested = kind

        GitHubAPI.refs(fullName, kind: requested) { [weak self] result in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            guard requested == self.kind else { return }

            switch result {
            case .success(let list):
                self.refs = list
                self.tableView.reloadData()
                self.showEmpty(list.isEmpty
                    ? (requested == .tags ? "No tags." : "No branches.")
                    : nil)
            case .failure(let err):
                self.showEmpty(err.localizedDescription)
            }
        }
    }

    private func showEmpty(_ text: String?) {
        emptyLabel.text = text
        emptyLabel.isHidden = text == nil
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return refs.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let id = "RefCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: id)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: id)
        let r = refs[indexPath.row]

        cell.textLabel?.text = r.name
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14)
        cell.detailTextLabel?.text = String(r.sha.prefix(7))
        cell.detailTextLabel?.font = UIFont(name: "Courier", size: 11)
        cell.detailTextLabel?.textColor = UIColor.gray
        cell.accessoryType = r.name == currentRef ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onPick?(refs[indexPath.row].name)
        navigationController?.popViewController(animated: true)
    }
}
