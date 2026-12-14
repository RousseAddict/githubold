import UIKit

/// The signed-in user: an identity card, the counts, Starred and Settings, sign-out, and
/// the API quota in the footer.
final class ProfileVC: UITableViewController {

    var onSignedOut: (() -> Void)?

    private let card = ProfileCard()
    private var user: User?
    private var hasLoaded = false
    private var themed = -1

    private enum Row { case starred, settings, signOut }
    private let sections: [[Row]] = [[.starred, .settings], [.signOut]]

    /// Built on the inherited `init(style:)`, like every table screen here: a custom
    /// designated initializer on a UITableViewController subclass is what crashed the iOS 6
    /// build, and there is nothing to gain from one.
    static func make() -> ProfileVC { return ProfileVC(style: .grouped) }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Profile"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 50
        tableView.tableHeaderView = card
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sizeHeader()
    }

    /// A table header does not size itself; it is measured against the table's width.
    private func sizeHeader() {
        let w = tableView.bounds.width
        guard w > 0 else { return }
        let h = card.systemLayoutSizeFitting(CGSize(width: w, height: UIView.layoutFittingCompressedSize.height),
                                             withHorizontalFittingPriority: .required,
                                             verticalFittingPriority: .fittingSizeLevel).height
        if card.frame.height != h || card.frame.width != w {
            card.frame = CGRect(x: 0, y: 0, width: w, height: h)
            tableView.tableHeaderView = card
        }
    }

    /// Re-fetched on every appearance: the counts go stale as soon as the user stars
    /// something, and a conditional GET that comes back 304 costs nothing.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if themed != Theme.revision {
            themed = Theme.revision
            Theme.style(tableView)
            card.applyTheme()
        }
        tableView.reloadData()
        load()
    }

    private func load() {
        if !hasLoaded { card.setLoading(true) }
        GitHubAPI.currentUser { [weak self] result in
            guard let self = self else { return }
            let wasLoaded = self.hasLoaded
            self.card.setLoading(false)
            switch result {
            case .success(let u):
                self.hasLoaded = true
                self.user = u
                self.card.configure(u, reloadAvatar: !wasLoaded)
            case .failure(let err):
                // A failed refresh must not blank out a profile that is already on screen.
                if !wasLoaded { self.card.showError(err.localizedDescription) }
            }
            self.sizeHeader()
            self.tableView.reloadData()       // the quota footer
        }
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { return sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections[section].count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == sections.count - 1, let rem = GitHubAPI.rateRemaining else { return nil }
        var s = "API quota: \(rem) requests left this hour"
        if let reset = GitHubAPI.rateReset, reset > Date() {
            s += ", resets in \(max(1, Int(reset.timeIntervalSinceNow / 60))) min"
        }
        return s + "."
    }

    override func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = Theme.ui.secondaryLabel
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = IconCell.dequeue(tableView, style: .default, id: "ProfileCell", grouped: true)
        let c = Theme.ui
        switch sections[indexPath.section][indexPath.row] {
        case .starred:
            cell.setIcon(.star, tint: c.pending)
            cell.textLabel?.text = "Starred Repositories"
            cell.accessoryType = .disclosureIndicator
        case .settings:
            cell.setIcon(.sliders, tint: c.secondaryLabel)
            cell.textLabel?.text = "Settings"
            cell.accessoryType = .disclosureIndicator
        case .signOut:
            cell.textLabel?.text = "Sign Out"
            cell.textLabel?.textColor = c.destructive
            cell.textLabel?.textAlignment = .center
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch sections[indexPath.section][indexPath.row] {
        case .starred:
            let vc = RepoListVC(style: .plain)
            vc.source = .starred
            vc.navigationItem.largeTitleDisplayMode = .never
            navigationController?.pushViewController(vc, animated: true)
        case .settings:
            navigationController?.pushViewController(SettingsVC.make(), animated: true)
        case .signOut:
            let sheet = UIAlertController(title: "Sign out of githubold?",
                                          message: "Your token will be removed from this iPhone.",
                                          preferredStyle: .actionSheet)
            sheet.addAction(UIAlertAction(title: "Sign Out", style: .destructive) { [weak self] _ in
                Keychain.deleteToken()
                ResponseCache.shared.clear()
                self?.onSignedOut?()
            })
            sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
            if let cell = tableView.cellForRow(at: indexPath) {
                sheet.popoverPresentationController?.sourceView = cell
                sheet.popoverPresentationController?.sourceRect = cell.bounds
            }
            present(sheet, animated: true, completion: nil)
        }
    }
}

/// Avatar, name, handle, bio, company and location, then the three counts.
final class ProfileCard: UIView {

    private let avatar = UIImageView()
    private let nameLabel = UILabel()
    private let loginLabel = UILabel()
    private let bioLabel = UILabel()
    private let infoLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .gray)
    private var values: [UILabel] = []
    private var captions: [UILabel] = []
    private var login = ""

    override init(frame: CGRect) {
        super.init(frame: frame)

        avatar.layer.cornerRadius = 44
        avatar.layer.masksToBounds = true
        avatar.contentMode = .scaleAspectFill
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.widthAnchor.constraint(equalToConstant: 88).isActive = true
        avatar.heightAnchor.constraint(equalToConstant: 88).isActive = true

        nameLabel.font = Theme.font(.title2, weight: .bold)
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 0
        loginLabel.font = Theme.font(.body)
        loginLabel.textAlignment = .center
        bioLabel.font = Theme.font(.subheadline)
        bioLabel.textAlignment = .center
        bioLabel.numberOfLines = 0
        infoLabel.font = Theme.font(.footnote)
        infoLabel.textAlignment = .center
        infoLabel.numberOfLines = 0
        spinner.hidesWhenStopped = true

        let stats = UIStackView()
        stats.distribution = .fillEqually
        for caption in ["Repositories", "Followers", "Following"] {
            let v = UILabel()
            v.font = Theme.font(.title3, weight: .semibold)
            v.textAlignment = .center
            v.text = "–"
            let c = UILabel()
            c.font = Theme.font(.caption1)
            c.textAlignment = .center
            c.text = caption
            let col = UIStackView(arrangedSubviews: [v, c])
            col.axis = .vertical
            col.spacing = 2
            stats.addArrangedSubview(col)
            values.append(v)
            captions.append(c)
        }

        let stack = UIStackView(arrangedSubviews: [avatar, nameLabel, loginLabel, bioLabel, infoLabel, spinner, stats])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.setCustomSpacing(14, after: avatar)
        stack.setCustomSpacing(10, after: loginLabel)
        stack.setCustomSpacing(8, after: bioLabel)
        stack.setCustomSpacing(20, after: infoLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        stats.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            stats.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        bioLabel.isHidden = true
        infoLabel.isHidden = true
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func applyTheme() {
        let c = Theme.ui
        backgroundColor = .clear
        avatar.backgroundColor = c.fill
        nameLabel.textColor = c.label
        loginLabel.textColor = c.secondaryLabel
        bioLabel.textColor = c.label
        infoLabel.textColor = c.secondaryLabel
        spinner.style = c.isDark ? .white : .gray
        values.forEach { $0.textColor = c.label }
        captions.forEach { $0.textColor = c.secondaryLabel }
        if avatar.image == nil, !login.isEmpty {
            avatar.image = Avatar.placeholder(for: login, size: 88)
        }
    }

    func setLoading(_ loading: Bool) {
        loading ? spinner.startAnimating() : spinner.stopAnimating()
    }

    func configure(_ u: User, reloadAvatar: Bool) {
        login = u.login
        nameLabel.text = u.name ?? u.login
        loginLabel.text = "@" + u.login
        bioLabel.text = u.bio
        bioLabel.isHidden = (u.bio ?? "").isEmpty
        let info = [u.company, u.location].compactMap { $0 }.filter { !$0.isEmpty }
        infoLabel.text = info.joined(separator: "  ·  ")
        infoLabel.isHidden = info.isEmpty
        values[0].text = Util.abbreviate(u.publicRepos)
        values[1].text = Util.abbreviate(u.followers)
        values[2].text = Util.abbreviate(u.following)
        if reloadAvatar { Avatar.load(u.avatarURL, into: avatar, login: u.login, points: 88) }
    }

    func showError(_ message: String) {
        nameLabel.text = "Couldn't load your profile"
        bioLabel.text = message
        bioLabel.isHidden = false
    }
}
