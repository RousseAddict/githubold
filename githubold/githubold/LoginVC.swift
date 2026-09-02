import UIKit

/// PAT entry. Typing a 40+ character token on a 3.5"/4" keyboard is miserable, so
/// paste is the primary path and the field is prefilled from the pasteboard when it
/// already looks like a GitHub token.
final class LoginVC: UIViewController, UITextFieldDelegate {

    var onSignedIn: (() -> Void)?

    private let scroll = UIScrollView()
    private let logo = UIImageView(image: UIImage(named: "logo-github"))
    private let wordmark = UILabel()
    private let intro = UILabel()
    private let field = UITextField()
    private let pasteButton = UIButton(type: .custom)
    private let signInButton = UIButton(type: .custom)
    private let status = UILabel()
    private let scopes = UILabel()
    private let spinner = UIActivityIndicatorView(style: .gray)

    /// The mark, wordmark and one line of prose, then the field and the two buttons, with
    /// the scope list as fine print at the end. The scopes used to lead, where they read
    /// as an instruction to carry out before signing in — they matter exactly once, on
    /// another device, while the token is being created.
    ///
    /// Everything lives in a scroll view and is positioned in `viewDidLayoutSubviews`
    /// rather than here, because the app allows landscape: frames measured once against
    /// the portrait width leave the whole column hugging the left edge after a rotation,
    /// and 320pt of height minus the keyboard cannot show this screen at all without
    /// scrolling.
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Sign in"
        view.backgroundColor = UIColor.white

        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.backgroundColor = UIColor.white
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)

        logo.contentMode = .scaleAspectFit
        scroll.addSubview(logo)

        wordmark.text = "githubold"
        wordmark.textAlignment = .center
        wordmark.font = UIFont.boldSystemFont(ofSize: 22)
        wordmark.textColor = Theme.color("#24292F")
        scroll.addSubview(wordmark)

        intro.textAlignment = .center
        intro.font = UIFont.systemFont(ofSize: 13)
        intro.textColor = UIColor.gray
        intro.text = "Sign in with a Personal Access Token"
        scroll.addSubview(intro)

        field.borderStyle = .roundedRect
        field.placeholder = "ghp_..."
        field.font = UIFont.systemFont(ofSize: 15)
        field.textAlignment = .center
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.clearButtonMode = .whileEditing
        // Secure entry so the token isn't left on screen, but it stays pasteable.
        field.isSecureTextEntry = true
        field.delegate = self
        scroll.addSubview(field)

        // 44pt tap targets: this is the first screen the app ever shows, and a missed tap
        // here reads as the app not working at all.
        signInButton.setTitle("Sign in", for: .normal)
        Theme.style(signInButton, filled: true)
        signInButton.addTarget(self, action: #selector(signInTapped), for: .touchUpInside)
        scroll.addSubview(signInButton)

        pasteButton.setTitle("Paste from clipboard", for: .normal)
        Theme.style(pasteButton, filled: false)
        pasteButton.addTarget(self, action: #selector(pasteTapped), for: .touchUpInside)
        scroll.addSubview(pasteButton)

        spinner.hidesWhenStopped = true
        scroll.addSubview(spinner)

        status.numberOfLines = 0
        status.textAlignment = .center
        status.font = UIFont.systemFont(ofSize: 13)
        status.textColor = UIColor.red
        scroll.addSubview(status)

        scopes.numberOfLines = 2
        scopes.textAlignment = .center
        scopes.font = UIFont.systemFont(ofSize: 11)
        scopes.textColor = UIColor.lightGray
        scopes.text = "The token needs the scopes\nrepo · read:user · notifications"
        scroll.addSubview(scopes)

        // Tap anywhere outside the field to dismiss the keyboard. cancelsTouchesInView
        // must stay false or this recognizer swallows the button taps underneath it.
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        scroll.addGestureRecognizer(tap)

        // Both notifications are iOS 5.0+; only their Swift spelling is modern.
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardChanged(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardHidden),
            name: UIResponder.keyboardWillHideNotification, object: nil)

        prefillFromPasteboardIfTokenLike()
    }

    /// Pre-iOS 9 does not zero out observers automatically.
    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// One column, capped at 300pt and centred, so landscape widens the margins instead of
    /// stretching a 44pt button across 480pt. Vertically centred when it fits and
    /// top-aligned when it does not, which is what makes the same code work on a 3.5"
    /// portrait screen and in landscape with the keyboard up.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        let w = min(scroll.bounds.width - 48, 300)
        let x = (scroll.bounds.width - w) / 2
        var h: CGFloat = 0

        // Measured first, positioned second: the vertical origin depends on the total.
        let blocks: [(UIView, CGFloat, CGFloat)] = [   // view, height, gap below
            (logo, 60, 12), (wordmark, 26, 6), (intro, 18, 24),
            (field, 34, 12), (signInButton, 44, 10), (pasteButton, 44, 16),
            (spinner, 20, 6), (status, 40, 20), (scopes, 34, 0),
        ]
        for (_, height, gap) in blocks { h += height + gap }

        let visible = scroll.bounds.height - scroll.contentInset.top - scroll.contentInset.bottom
        var y = max(20, (visible - h) / 2)

        for (v, height, gap) in blocks {
            // The logo and the spinner are sized, not stretched — everything else is a
            // full-width label, field or button.
            let isFixed = (v === logo || v === spinner)
            let vw = isFixed ? height : w
            v.frame = CGRect(x: isFixed ? (scroll.bounds.width - vw) / 2 : x,
                             y: y, width: vw, height: height)
            y += height + gap
        }

        scroll.contentSize = CGSize(width: scroll.bounds.width, height: y + 20)
    }

    /// Inset by the keyboard rather than scrolled to the field: the whole column is short
    /// enough to reach by hand once the content is scrollable, and there is only one field
    /// to aim at.
    @objc private func keyboardChanged(_ note: Notification) {
        guard let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        else { return }
        let overlap = scroll.bounds.height - view.convert(frame, from: nil).origin.y
        scroll.contentInset.bottom = max(0, overlap)
        scroll.scrollIndicatorInsets = scroll.contentInset
        view.setNeedsLayout()
    }

    @objc private func keyboardHidden() {
        scroll.contentInset.bottom = 0
        scroll.scrollIndicatorInsets = scroll.contentInset
        view.setNeedsLayout()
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
        // Custom buttons draw their own background, so `isEnabled` alone is invisible —
        // only the title colour of a system style responds to it.
        signInButton.alpha = busy ? 0.4 : 1
        pasteButton.alpha = busy ? 0.4 : 1
    }

    private func showStatus(_ s: String, error: Bool) {
        status.textColor = error ? UIColor.red : UIColor.darkGray
        status.text = s
    }
}
