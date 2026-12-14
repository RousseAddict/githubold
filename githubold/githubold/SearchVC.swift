import UIKit

/// Repo search, with the system search bar under the large title.
///
/// Submit-driven rather than search-as-you-type: GitHub's search endpoint has its own much
/// tighter rate limit (30/min authenticated) and would trip a secondary limit almost
/// immediately if fired per keystroke.
final class SearchVC: RepoListVC, UISearchBarDelegate {

    private let search = UISearchController(searchResultsController: nil)

    override func viewDidLoad() {
        source = .search("")
        super.viewDidLoad()
        title = "Search"

        search.obscuresBackgroundDuringPresentation = false
        search.hidesNavigationBarDuringPresentation = false
        search.searchBar.placeholder = "Search repositories"
        search.searchBar.autocapitalizationType = .none
        search.searchBar.autocorrectionType = .no
        search.searchBar.delegate = self
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let c = Theme.ui
        search.searchBar.keyboardAppearance = c.isDark ? .dark : .default
        search.searchBar.tintColor = c.accent
        // The field's own text colour does not follow the bar style on iOS 12.
        if let field = search.searchBar.value(forKey: "searchField") as? UITextField {
            field.textColor = c.label
        }
    }

    /// Runs a search as if it had been typed (demo screenshots).
    func runSearch(_ q: String) {
        loadViewIfNeeded()
        search.searchBar.text = q
        reload(source: .search(q))
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let q = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searchBar.resignFirstResponder()
        reload(source: .search(q))
    }

    /// Cancel only dismisses the keyboard — it deliberately keeps the results, which are
    /// the whole reason the user is on this screen.
    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }
}
