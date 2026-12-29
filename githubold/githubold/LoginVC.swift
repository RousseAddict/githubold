import UIKit

/// Personal Access Token entry. Typing a 40+ character token on a 4" keyboard is
/// miserable, so paste is the primary path and the field is prefilled from the pasteboard
/// when it already looks like a GitHub token.
final class LoginVC: UIViewController, UITextFieldDelegate {

    var onSignedIn: (() -> Void)?

    private let scroll = UIScrollView()
    private let logo = UIImageView(image: UIImage(named: "logo-github")?.withRenderingMode(.alwaysTemplate))
    private let wordmark = UILabel()
    private let intro = UILabel()
    private let field = UITextField()
    private let signInButton = UIButton(type: .custom)
    private let pasteButton = UIButton(type: .system)
    private let status = UILabel()
    private let scopes = UILabel()
    private let spinner = UIActivityIndicatorView(style: .white)

    override func viewDidLoad() {
        super.viewDidLoad()
        let c = Theme.ui
        title = "Sign In"
        navigationItem.largeTitleDisplayMode = .never
        navigationController?.setNavigationBarHidden(true, animated: false)
        view.backgroundColor = c.background

        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)

        logo.contentMode = .scaleAspectFit
        logo.tintColor = c.label
        logo.translatesAutoresizingMaskIntoConstraints = false
        logo.widthAnchor.constraint(equalToConstant: 64).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 64).isActive = true

        wordmark.text = "githubold"
        wordmark.font = Theme.font(.largeTitle, weight: .bold)
        wordmark.textColor = c.label
        wordmark.textAlignment = .center

        intro.text = "A GitHub client for your iPhone.\nSign in with a personal access token."
        intro.font = Theme.font(.body)
        intro.textColor = c.secondaryLabel
        intro.textAlignment = .center
        intro.numberOfLines = 0

        field.placeholder = "ghp_…"
        field.font = Theme.mono(16)
        field.textColor = c.label
        field.textAlignment = .center
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .go
        field.keyboardAppearance = c.isDark ? .dark : .default
        // Secure entry so the token isn't left on screen, but it stays pasteable.
        field.isSecureTextEntry = true
        field.delegate = self
        field.backgroundColor = c.isDark ? c.cell : Theme.color("#F6F8FA")
        field.layer.cornerRadius = 10
        field.layer.borderWidth = 1
        field.layer.borderColor = c.separator.cgColor
        field.attributedPlaceholder = NSAttributedString(string: "ghp_…", attributes: [
            .foregroundColor: c.tertiaryLabel, .font: Theme.mono(16)])
        field.heightAnchor.constraint(equalToConstant: 50).isActive = true

        signInButton.setTitle("Sign In", for: .normal)
        Theme.style(signInButton, filled: true, color: c.isDark ? Theme.color("#238636") : Theme.color("#1F883D"))
        signInButton.addTarget(self, action: #selector(signInTapped), for: .touchUpInside)
        signInButton.heightAnchor.constraint(equalToConstant: 50).isActive = true
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        signInButton.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.trailingAnchor.constraint(equalTo: signInButton.trailingAnchor, constant: -16),
            spinner.centerYAnchor.constraint(equalTo: signInButton.centerYAnchor),
        ])

        pasteButton.setTitle("Paste from Clipboard", for: .normal)
        pasteButton.titleLabel?.font = Theme.font(.body)
        pasteButton.tintColor = c.accent
        pasteButton.addTarget(self, action: #selector(pasteTapped), for: .touchUpInside)

        status.numberOfLines = 0
        status.textAlignment = .center
        status.font = Theme.font(.footnote)

        scopes.numberOfLines = 0
        scopes.textAlignment = .center
        scopes.font = Theme.font(.footnote)
        scopes.textColor = c.tertiaryLabel
        scopes.text = "Create a classic token on github.com › Settings › Developer settings, with the scopes repo, read:user and notifications. It is kept in the iOS keychain."

        // The logo keeps its own size inside a column whose other rows fill the width.
        let logoHolder = UIStackView(arrangedSubviews: [logo])
        logoHolder.axis = .vertical
        logoHolder.alignment = .center

        let stack = UIStackView(arrangedSubviews: [logoHolder, wordmark, intro, field, signInButton, pasteButton, status, scopes])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 12
        stack.setCustomSpacing(16, after: logoHolder)
        stack.setCustomSpacing(6, after: wordmark)
        stack.setCustomSpacing(28, after: intro)
        stack.setCustomSpacing(4, after: signInButton)
        stack.setCustomSpacing(20, after: status)
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        // One column, capped at 340pt and centred, vertically centred when it fits.
        let centerY = stack.centerYAnchor.constraint(equalTo: scroll.safeAreaLayoutGuide.centerYAnchor, constant: -10)
        centerY.priority = .defaultLow
        let width = stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -48)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            width,
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 340),
            stack.topAnchor.constraint(greaterThanOrEqualTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            scroll.contentLayoutGuide.heightAnchor.constraint(greaterThanOrEqualTo: stack.heightAnchor, constant: 48),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            centerY,
        ])

        // Multi-line labels in a scroll view: they must win over the centring constraints,
        // or the intro is cut to two lines.
        for l in [wordmark, intro, status, scopes] {
            l.setContentCompressionResistancePriority(.required, for: .vertical)
        }

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        scroll.addGestureRecognizer(tap)

        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardChanged(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardHidden),
            name: UIResponder.keyboardWillHideNotification, object: nil)

        prefillFromPasteboardIfTokenLike()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Wrap against the column's real width. The scroll view lays the column out after
        // this controller's pass, so it is laid out first, then measured, then again.
        scroll.layoutIfNeeded()
        let w = field.bounds.width
        guard w > 0 else { return }
        var changed = false
        for l in [intro, status, scopes] where l.preferredMaxLayoutWidth != w {
            l.preferredMaxLayoutWidth = w
            l.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { scroll.setNeedsLayout(); scroll.layoutIfNeeded() }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return Theme.ui.isDark ? .lightContent : .default
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func keyboardChanged(_ note: Notification) {
        guard let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        else { return }
        let overlap = scroll.bounds.height - view.convert(frame, from: nil).origin.y
        scroll.contentInset.bottom = max(0, overlap - view.safeAreaInsets.bottom)
        scroll.scrollIndicatorInsets = scroll.contentInset
        scroll.scrollRectToVisible(signInButton.convert(signInButton.bounds, to: scroll).insetBy(dx: 0, dy: -12),
                                   animated: true)
    }

    @objc private func keyboardHidden() {
        scroll.contentInset.bottom = 0
        scroll.scrollIndicatorInsets = scroll.contentInset
    }

    @objc private func dismissKeyboard() { view.endEditing(true) }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        signInTapped()
        return false
    }

    /// Only prefill when the clipboard plausibly holds a token — otherwise the field
    /// silently fills with whatever unrelated text the user last copied.
    private func prefillFromPasteboardIfTokenLike() {
        guard let s = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              looksLikeToken(s) else { return }
        field.text = s
        showStatus("Token found on the clipboard.", error: false)
    }

    private func looksLikeToken(_ s: String) -> Bool {
        if s.contains(" ") || s.contains("\n") { return false }
        // Modern prefixed tokens, plus the legacy 40-char hex form.
        for p in ["ghp_", "github_pat_", "gho_", "ghu_", "ghs_"] where s.hasPrefix(p) {
            return s.count >= 20
        }
        return s.count == 40 && s.range(of: "^[0-9a-fA-F]{40}$", options: .regularExpression) != nil
    }

    @objc private func pasteTapped() {
        guard let s = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty else {
            showStatus("The clipboard is empty.", error: true); return
        }
        field.text = s
        showStatus("Pasted \(s.count) characters.", error: false)
    }

    @objc private func signInTapped() {
        let token = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { showStatus("Paste or type a token first.", error: true); return }

        view.endEditing(true)
        setBusy(true)
        showStatus("Checking the token…", error: false)

        // Store first so GitHubAPI can read it, then validate against /user. If the
        // token is bad it is cleared again, or a rejected token would stay persisted.
        let saved = Keychain.saveToken(token)
        guard saved == errSecSuccess else {
            setBusy(false)
            showStatus("Couldn't save the token.\n" + Keychain.describe(saved), error: true)
            return
        }
        // A save can report success yet read back empty if the access group is wrong.
        guard Keychain.loadToken() == token else {
            setBusy(false)
            showStatus("The token did not persist to the keychain.", error: true)
            return
        }

        GitHubAPI.currentUser { [weak self] result in
            guard let self = self else { return }
            self.setBusy(false)
            switch result {
            case .success:
                self.showStatus("", error: false)
                UIPasteboard.general.string = ""   // don't leave the token on the clipboard
                self.onSignedIn?()
            case .failure(let err):
                Keychain.deleteToken()
                self.showStatus(err.localizedDescription, error: true)
            }
        }
    }

    private func setBusy(_ busy: Bool) {
        busy ? spinner.startAnimating() : spinner.stopAnimating()
        signInButton.isEnabled = !busy
        pasteButton.isEnabled = !busy
        field.isEnabled = !busy
        signInButton.alpha = busy ? 0.6 : 1
    }

    private func showStatus(_ s: String, error: Bool) {
        status.textColor = error ? Theme.ui.destructive : Theme.ui.secondaryLabel
        status.text = s
        status.isHidden = s.isEmpty
    }
}
