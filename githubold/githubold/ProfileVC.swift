import UIKit

/// Signed-in user's profile, plus rate-limit visibility and sign-out.
final class ProfileVC: UIViewController {

    var onSignedOut: (() -> Void)?

    private let scroll = UIScrollView()
    private let avatarView = UIImageView()
    private let nameLabel = UILabel()
    private let loginLabel = UILabel()
    private let bioLabel = UILabel()
    private let rateLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .gray)
    private var hasLoaded = false

    /// The three counts, as number-over-caption columns. They were one run-on line
    /// ("12 repos · 3 followers · 4 following") in which the numbers — the only part worth
    /// looking at — carried no more weight than the words around them.
    private let statBox = UIView()
    private var statValues: [UILabel] = []

    private let starredButton = UIButton(type: .custom)
    private let signOutButton = UIButton(type: .custom)
    private let rule = UIView()

    /// A centred identity card — avatar, name, handle, bio — over the counts and the two
    /// actions, rather than the old avatar-on-the-left row with everything left-aligned
    /// underneath it at three competing indents.
    ///
    /// Positioned in `viewDidLayoutSubviews`, not here: the app allows landscape, and
    /// frames measured once against the portrait width leave the content pinned to the
    /// left after a rotation. The scroll view is what makes the lower half reachable at
    /// 320pt of height.
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Profile"
        view.backgroundColor = UIColor.white

        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)

        avatarView.layer.cornerRadius = 36
        avatarView.layer.masksToBounds = true
        avatarView.contentMode = .scaleAspectFill
        // A filled placeholder, so the layout does not visibly reflow when the image lands.
        avatarView.backgroundColor = UIColor(white: 0.92, alpha: 1)
        scroll.addSubview(avatarView)

        nameLabel.font = UIFont.boldSystemFont(ofSize: 20)
        nameLabel.textAlignment = .center
        nameLabel.textColor = Theme.color("#24292F")
        scroll.addSubview(nameLabel)

        loginLabel.font = UIFont.systemFont(ofSize: 14)
        loginLabel.textAlignment = .center
        loginLabel.textColor = UIColor.gray
        scroll.addSubview(loginLabel)

        bioLabel.font = UIFont.systemFont(ofSize: 13)
        bioLabel.textAlignment = .center
        bioLabel.textColor = UIColor.darkGray
        bioLabel.numberOfLines = 3
        scroll.addSubview(bioLabel)

        buildStats()
        scroll.addSubview(statBox)

        rule.backgroundColor = UIColor(white: 0.88, alpha: 1)
        scroll.addSubview(rule)

        // 44pt: the minimum comfortable tap target, and these are the only two controls
        // on the screen that are not in the nav bar.
        starredButton.setTitle("Starred repositories", for: .normal)
        Theme.style(starredButton, filled: true)
        starredButton.addTarget(self, action: #selector(starredTapped), for: .touchUpInside)
        scroll.addSubview(starredButton)

        // Outlined in red rather than filled: destructive, but it is not the action this
        // screen is for, and a solid red bar would be the loudest thing on it.
        signOutButton.setTitle("Sign out", for: .normal)
        Theme.style(signOutButton, filled: false, color: UIColor.red)
        signOutButton.addTarget(self, action: #selector(signOutTapped), for: .touchUpInside)
        scroll.addSubview(signOutButton)

        rateLabel.font = UIFont.systemFont(ofSize: 11)
        rateLabel.textAlignment = .center
        rateLabel.textColor = UIColor.lightGray
        scroll.addSubview(rateLabel)

        spinner.hidesWhenStopped = true
        scroll.addSubview(spinner)

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Settings", style: .plain, target: self, action: #selector(settingsTapped))
    }

    private func buildStats() {
        for caption in ["Repos", "Followers", "Following"] {
            let value = UILabel()
            value.font = UIFont.boldSystemFont(ofSize: 17)
            value.textAlignment = .center
            value.textColor = Theme.color("#24292F")
            value.text = "–"
            statBox.addSubview(value)
            statValues.append(value)

            let label = UILabel()
            label.font = UIFont.systemFont(ofSize: 11)
            label.textAlignment = .center
            label.textColor = UIColor.gray
            label.text = caption
            statBox.addSubview(label)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        let w = min(scroll.bounds.width - 48, 300)
        let x = (scroll.bounds.width - w) / 2
        var y: CGFloat = 24

        avatarView.frame = CGRect(x: (scroll.bounds.width - 72) / 2, y: y, width: 72, height: 72)
        y += 72 + 12

        nameLabel.frame = CGRect(x: x, y: y, width: w, height: 24); y += 24 + 2
        loginLabel.frame = CGRect(x: x, y: y, width: w, height: 18); y += 18 + 8
        // Collapsed rather than left blank: most accounts have no bio, and the gap read as
        // something that had failed to load.
        let bioHeight: CGFloat = (bioLabel.text ?? "").isEmpty ? 0 : 48
        bioLabel.frame = CGRect(x: x, y: y, width: w, height: bioHeight)
        y += bioHeight + (bioHeight > 0 ? 8 : 0)

        spinner.frame = CGRect(x: (scroll.bounds.width - 20) / 2, y: y, width: 20, height: 20)
        y += 24

        statBox.frame = CGRect(x: x, y: y, width: w, height: 40)
        let column = w / 3
        for (i, value) in statValues.enumerated() {
            value.frame = CGRect(x: CGFloat(i) * column, y: 0, width: column, height: 22)
            // The captions were added right after their value, so they interleave.
            statBox.subviews[i * 2 + 1].frame =
                CGRect(x: CGFloat(i) * column, y: 22, width: column, height: 14)
        }
        y += 40 + 20

        rule.frame = CGRect(x: x, y: y, width: w, height: 1); y += 1 + 20

        starredButton.frame = CGRect(x: x, y: y, width: w, height: 44); y += 44 + 10
        signOutButton.frame = CGRect(x: x, y: y, width: w, height: 44); y += 44 + 16
        rateLabel.frame = CGRect(x: x, y: y, width: w, height: 16); y += 16

        scroll.contentSize = CGSize(width: scroll.bounds.width, height: y + 20)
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
                self.statValues[0].text = "\(u.publicRepos)"
                self.statValues[1].text = "\(u.followers)"
                self.statValues[2].text = "\(u.following)"
                // The bio's height is part of the layout, so a late arrival has to reflow.
                self.view.setNeedsLayout()
                // Only on first load: the URL does not change, and re-fetching would put
                // an avatar-sized transfer behind the curl lock on every appearance.
                if !wasLoaded { self.loadAvatar(u.avatarURL) }
            case .failure(let err):
                // A failed refresh must not blank out a profile that is already on screen.
                if !wasLoaded {
                    self.nameLabel.text = "Could not load profile"
                    self.bioLabel.text = err.localizedDescription
                    self.view.setNeedsLayout()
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
