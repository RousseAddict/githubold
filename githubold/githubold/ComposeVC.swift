import UIKit

/// Modal editor for a comment body.
///
/// Not a `UIAlertView` with `alertViewStyle = .plainTextInput`: that gives a single-line
/// field, and a comment is prose. This is the only screen in the app that takes free text
/// of any length, so it owns the keyboard handling rather than pushing it into a helper.
final class ComposeVC: UIViewController {

    var onSend: ((String) -> Void)?

    private var textView: UITextView!
    private var placeholder: UILabel!
    private var sendItem: UIBarButtonItem!
    private var prompt = ""

    /// Built by a factory over the inherited initializers — see the note on `TreeVC.make`.
    /// UIViewController is not affected by that bug, but keeping one shape across the app
    /// means nobody has to remember which base classes are safe.
    static func make(title: String, prompt: String) -> ComposeVC {
        let vc = ComposeVC(nibName: nil, bundle: nil)
        vc.title = title
        vc.prompt = prompt
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.white

        navigationItem.leftBarButtonItem =
            UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
        sendItem = UIBarButtonItem(title: "Send", style: .done, target: self, action: #selector(sendTapped))
        sendItem.isEnabled = false
        navigationItem.rightBarButtonItem = sendItem

        textView = UITextView(frame: view.bounds)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.font = UIFont.systemFont(ofSize: 15)
        textView.delegate = self
        view.addSubview(textView)

        // UITextView has no placeholder before iOS 13, so it is a label parked on top.
        placeholder = UILabel(frame: CGRect(x: 9, y: 8, width: view.bounds.width - 18, height: 20))
        placeholder.autoresizingMask = [.flexibleWidth]
        placeholder.font = textView.font
        placeholder.textColor = UIColor(white: 0.7, alpha: 1)
        placeholder.text = prompt
        textView.addSubview(placeholder)

        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardChanged(_:)),
            name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardChanged(_:)),
            name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        textView.becomeFirstResponder()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// There is no `keyboardLayoutGuide` and no safe area here, so the keyboard frame is
    /// converted into this view's coordinates and the text view is shortened by hand.
    @objc private func keyboardChanged(_ note: Notification) {
        guard let value = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue
        else { return }
        let kb = view.convert(value.cgRectValue, from: nil)
        let overlap = max(0, view.bounds.maxY - kb.origin.y)
        var f = view.bounds
        f.size.height -= overlap
        textView.frame = f
    }

    @objc private func cancelTapped() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func sendTapped() {
        let text = textView.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // The presenter owns the request and the error reporting; this screen just closes.
        // Keeping it open until the POST succeeds would strand the user behind a modal on
        // a connection that takes seconds on an A5.
        dismiss(animated: true, completion: nil)
        onSend?(text)
    }
}

extension ComposeVC: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
        sendItem.isEnabled = !textView.text
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty
    }
}
