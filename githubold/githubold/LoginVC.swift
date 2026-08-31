import UIKit

/// PAT entry. Typing a 40+ character token on a 3.5"/4" keyboard is miserable, so
/// paste is the primary path and the field is prefilled from the pasteboard when it
/// already looks like a GitHub token.
final class LoginVC: UIViewController, UITextFieldDelegate {

    var onSignedIn: (() -> Void)?

    private let field = UITextField()
    private let pasteButton = UIButton(type: .roundedRect)
    private let signInButton = UIButton(type: .roundedRect)
    private let status = UILabel()
    private let spinner = UIActivityIndicatorView(style: .gray)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Sign in"
        view.backgroundColor = UIColor.white

        let w = view.bounds.width - 40
        var y: CGFloat = 70

        let intro = UILabel(frame: CGRect(x: 20, y: y, width: w, height: 80))
        intro.numberOfLines = 0
        intro.font = UIFont.systemFont(ofSize: 13)
        intro.textColor = UIColor.darkGray
        intro.text = "Paste a GitHub Personal Access Token.\n\nNeeds scopes: repo, read:user, notifications."
        view.addSubview(intro)
        y += 90

        field.frame = CGRect(x: 20, y: y, width: w, height: 34)
        field.borderStyle = .roundedRect
        field.placeholder = "ghp_..."
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.clearButtonMode = .whileEditing
        // Secure entry so the token isn't left on screen, but it stays pasteable.
        field.isSecureTextEntry = true
        field.delegate = self
        view.addSubview(field)
        y += 44

        // 44pt tap targets: this is the first screen the app ever shows, and a missed tap
        // here reads as the app not working at all.
        pasteButton.frame = CGRect(x: 20, y: y, width: w, height: 44)
        pasteButton.setTitle("Paste from clipboard", for: .normal)
        pasteButton.addTarget(self, action: #selector(pasteTapped), for: .touchUpInside)
        view.addSubview(pasteButton)
        y += 52

        signInButton.frame = CGRect(x: 20, y: y, width: w, height: 44)
        signInButton.setTitle("Sign in", for: .normal)
        signInButton.addTarget(self, action: #selector(signInTapped), for: .touchUpInside)
        view.addSubview(signInButton)
        y += 52

        spinner.frame = CGRect(x: 20, y: y, width: 20, height: 20)
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        status.frame = CGRect(x: 20, y: y, width: w, height: 60)
        status.numberOfLines = 0
        status.font = UIFont.systemFont(ofSize: 13)
        status.textColor = UIColor.red
        view.addSubview(status)

        // Tap anywhere outside the field to dismiss the keyboard. cancelsTouchesInView
        // must stay false or this recognizer swallows the button taps underneath it.
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        prefillFromPasteboardIfTokenLike()
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    /// Only prefill when the clipboard plausibly holds a token — otherwise the field
    /// silently fills with whatever unrelated text the user last copied.
    private func prefillFromPasteboardIfTokenLike() {
        guard let s = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              looksLikeToken(s) else { return }
        field.text = s
        status.textColor = UIColor.darkGray
        status.text = "Token found on clipboard."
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
            showStatus("Clipboard is empty.", error: true); return
        }
        field.text = s
        showStatus("Pasted \(s.count) characters.", error: false)
    }

    @objc private func signInTapped() {
        let token = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { showStatus("Enter a token first.", error: true); return }

        view.endEditing(true)
        setBusy(true)
        showStatus("Verifying...", error: false)

        // Store first so GitHubAPI can read it, then validate against /user. If the
        // token is bad we must clear it again, or a rejected token stays persisted.
        let status = Keychain.saveToken(token)
        guard status == errSecSuccess else {
            setBusy(false)
            showStatus("Could not save token.\n" + Keychain.describe(status), error: true)
            return
        }
        // Paranoia: a save can report success yet read back empty if the access group
        // is wrong. Catch that here rather than surfacing it as a confusing auth error.
        guard Keychain.loadToken() == token else {
            setBusy(false)
            showStatus("Token did not persist to the keychain.", error: true)
            return
        }

        GitHubAPI.currentUser { [weak self] result in
            guard let self = self else { return }
            self.setBusy(false)
            switch result {
            case .success(let user):
                self.showStatus("", error: false)
                UIPasteboard.general.string = ""   // don't leave the token on the clipboard
                self.onSignedIn?()
                _ = user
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
    }

    private func showStatus(_ s: String, error: Bool) {
        status.textColor = error ? UIColor.red : UIColor.darkGray
        status.text = s
    }
}
