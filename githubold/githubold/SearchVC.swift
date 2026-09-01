import UIKit

/// Repo search. Submit-driven rather than search-as-you-type: GitHub's search endpoint
/// has its own much tighter rate limit (30/min authenticated) and would trip a
/// secondary limit almost immediately if fired per keystroke.
final class SearchVC: UIViewController, UISearchBarDelegate {

    private let searchBar = UISearchBar()
    private let list = RepoListVC(style: .plain)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Search"
        view.backgroundColor = UIColor.white

        searchBar.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 44)
        searchBar.autoresizingMask = [.flexibleWidth]
        searchBar.delegate = self
        searchBar.placeholder = "Search repositories"
        searchBar.autocapitalizationType = .none
        searchBar.autocorrectionType = .no
        Theme.applyBarStyle(to: searchBar)
        view.addSubview(searchBar)

        addChild(list)
        // Set before `list.view` is touched. Accessing the view runs the child's
        // viewDidLoad, which starts a load for whatever `source` says at that moment —
        // assigning afterwards means the Search tab fires a My-Repos request on launch.
        list.source = .search("")
        list.view.frame = CGRect(x: 0, y: 44, width: view.bounds.width,
                                 height: view.bounds.height - 44)
        list.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(list.view)
        list.didMove(toParent: self)

        // Drag-to-dismiss. UIScrollView.keyboardDismissMode is iOS 7+, so the list hands
        // the drag back up instead.
        list.onScrollBegan = { [weak self] in self?.searchBar.resignFirstResponder() }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        let q = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        list.reload(source: .search(q))
    }

    /// The cancel button only dismisses the keyboard — it deliberately does not clear the
    /// results, which are the whole reason the user is on this screen.
    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        searchBar.setShowsCancelButton(true, animated: true)
    }

    func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
        searchBar.setShowsCancelButton(false, animated: true)
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }
}
