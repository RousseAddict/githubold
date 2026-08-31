import UIKit

/// Signed-in user's profile, plus rate-limit visibility and sign-out.
final class ProfileVC: UIViewController {

    var onSignedOut: (() -> Void)?

    private let avatarView = UIImageView()
    private let nameLabel = UILabel()
    private let loginLabel = UILabel()
    private let bioLabel = UILabel()
    private let statsLabel = UILabel()
    private let rateLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .gray)
    private var hasLoaded = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Profile"
        view.backgroundColor = UIColor.white

        let w = view.bounds.width - 40
        var y: CGFloat = 76

        avatarView.frame = CGRect(x: 20, y: y, width: 64, height: 64)
        avatarView.layer.cornerRadius = 32
        avatarView.layer.masksToBounds = true
        avatarView.contentMode = .scaleAspectFill
        // A filled placeholder, so the layout does not visibly reflow when the image lands.
        avatarView.backgroundColor = UIColor(white: 0.92, alpha: 1)
        view.addSubview(avatarView)

        // Name and login sit beside the avatar; everything below stays full width.
        let textX: CGFloat = 96
        let textW = view.bounds.width - textX - 20

        nameLabel.frame = CGRect(x: textX, y: y + 10, width: textW, height: 24)
        nameLabel.font = UIFont.boldSystemFont(ofSize: 18)
        view.addSubview(nameLabel)

        loginLabel.frame = CGRect(x: textX, y: y + 36, width: textW, height: 18)
        loginLabel.font = UIFont.systemFont(ofSize: 14)
        loginLabel.textColor = UIColor.gray
        view.addSubview(loginLabel); y += 76

        bioLabel.frame = CGRect(x: 20, y: y, width: w, height: 50)
        bioLabel.font = UIFont.systemFont(ofSize: 13)
        bioLabel.textColor = UIColor.darkGray
        bioLabel.numberOfLines = 3
        view.addSubview(bioLabel); y += 56

        statsLabel.frame = CGRect(x: 20, y: y, width: w, height: 18)
        statsLabel.font = UIFont.systemFont(ofSize: 13)
        view.addSubview(statsLabel); y += 30

        // 44pt: the minimum comfortable tap target, and these are the only two controls
        // on the screen that are not in the nav bar.
        let starred = UIButton(type: .roundedRect)
        starred.frame = CGRect(x: 20, y: y, width: w, height: 44)
        starred.setTitle("Starred repositories", for: .normal)
        starred.addTarget(self, action: #selector(starredTapped), for: .touchUpInside)
        view.addSubview(starred); y += 52

        rateLabel.frame = CGRect(x: 20, y: y, width: w, height: 18)
        rateLabel.font = UIFont.systemFont(ofSize: 11)
        rateLabel.textColor = UIColor.gray
        view.addSubview(rateLabel); y += 30

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Settings", style: .plain, target: self, action: #selector(settingsTapped))

        let signOut = UIButton(type: .roundedRect)
        signOut.frame = CGRect(x: 20, y: y, width: w, height: 44)
        signOut.setTitleColor(UIColor.red, for: .normal)
        signOut.setTitle("Sign out", for: .normal)
        signOut.addTarget(self, action: #selector(signOutTapped), for: .touchUpInside)
        view.addSubview(signOut)

        spinner.center = CGPoint(x: view.bounds.midX, y: 60)
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
    }

    /// Re-fetched on every appearance, not just once: the counts go stale as soon as the
    /// user stars something, and a conditional GET that comes back 304 costs nothing
    /// against the rate limit. The spinner is first-load only so a returning user does not
    /// watch it every time.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateRateLabel()
        load()
    }

    private func load() {
        if !hasLoaded { spinner.startAnimating() }
        GitHubAPI.currentUser { [weak self] result in
            guard let self = self else { return }
            let wasLoaded = self.hasLoaded
            self.spinner.stopAnimating()
            switch result {
            case .success(let u):
                self.hasLoaded = true
                self.nameLabel.text = u.name ?? u.login
                self.loginLabel.text = "@" + u.login
                self.bioLabel.text = u.bio ?? ""
                self.statsLabel.text = "\(u.publicRepos) repos  ·  \(u.followers) followers  ·  \(u.following) following"
                // Only on first load: the URL does not change, and re-fetching would put
                // an avatar-sized transfer behind the curl lock on every appearance.
                if !wasLoaded { self.loadAvatar(u.avatarURL) }
            case .failure(let err):
                // A failed refresh must not blank out a profile that is already on screen.
                if !wasLoaded {
                    self.nameLabel.text = "Could not load profile"
                    self.bioLabel.text = err.localizedDescription
                }
            }
            self.updateRateLabel()
        }
    }

    /// Fetched through `CurlFetcher`, not `NSURLConnection`: avatars.githubusercontent.com
    /// needs TLS 1.2 just as the API does, which iOS 6's Secure Transport cannot negotiate.
    ///
    /// Goes direct rather than through `GitHubAPI` — no token belongs on this host, and an
    /// image has no business in the ETag cache that exists to protect the API rate limit.
    /// `?s=` asks GitHub to resize server-side, so an A5 is not decoding a 460px original
    /// into a 64pt view.
    private func loadAvatar(_ urlString: String?) {
        guard let s = urlString,
              let url = URL(string: s + (s.contains("?") ? "&" : "?") + "s=128")
        else { return }

        CurlFetcher.request(url: url) { [weak self] resp, _ in
            guard let self = self,
                  let resp = resp, resp.statusCode == 200,
                  let image = UIImage(data: resp.data)
            else { return }          // No placeholder art to fall back to; the grey circle stays.
            self.avatarView.image = image
        }
    }

    private func updateRateLabel() {
        guard let rem = GitHubAPI.rateRemaining else { rateLabel.text = ""; return }
        var s = "API quota: \(rem) remaining"
        if let reset = GitHubAPI.rateReset {
            s += ", resets \(Util.relativeTime(reset).replacingOccurrences(of: " ago", with: ""))"
        }
        rateLabel.text = s
    }

    @objc private func settingsTapped() {
        navigationController?.pushViewController(SettingsVC.make(), animated: true)
    }

    @objc private func starredTapped() {
        let vc = RepoListVC(style: .plain)
        vc.source = .starred
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func signOutTapped() {
        // UIAlertController is iOS 8+; UIAlertView is the iOS 6 path.
        let a = UIAlertView(title: "Sign out?",
                            message: "Your token will be removed from this device.",
                            delegate: self, cancelButtonTitle: "Cancel")
        a.addButton(withTitle: "Sign out")
        a.show()
    }
}

extension ProfileVC: UIAlertViewDelegate {
    func alertView(_ alertView: UIAlertView, clickedButtonAt buttonIndex: Int) {
        guard buttonIndex == 1 else { return }   // 0 is Cancel
        Keychain.deleteToken()
        ResponseCache.shared.clear()
        onSignedOut?()
    }
}
