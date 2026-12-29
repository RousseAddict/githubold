import UIKit

/// Modal editor for a comment body: GitHub-flavoured markdown, sent as typed.
final class ComposeVC: UIViewController {

    var onSend: ((String) -> Void)?

    private let textView = UITextView()
    private let placeholder = UILabel()
    private var sendItem: UIBarButtonItem!
    private var prompt = ""

    static func make(title: String, prompt: String) -> ComposeVC {
        let vc = ComposeVC(nibName: nil, bundle: nil)
        vc.title = title
        vc.prompt = prompt
        return vc
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let c = Theme.ui
        view.backgroundColor = c.background
        if let bar = navigationController?.navigationBar {
            bar.barStyle = c.isDark ? .black : .default
            bar.barTintColor = c.bar
            bar.titleTextAttributes = [.foregroundColor: c.label]
        }

        navigationItem.leftBarButtonItem =
            UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
        sendItem = UIBarButtonItem(title: "Send", style: .done, target: self, action: #selector(sendTapped))
        sendItem.isEnabled = false
        navigationItem.rightBarButtonItem = sendItem

        textView.frame = view.bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.font = Theme.font(.body)
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = c.label
        textView.backgroundColor = c.background
        textView.keyboardAppearance = c.isDark ? .dark : .default
        textView.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        textView.alwaysBounceVertical = true
        textView.delegate = self
        view.addSubview(textView)

        // UITextView has no placeholder before iOS 13, so it is a label parked on top.
        placeholder.font = textView.font
        placeholder.textColor = c.tertiaryLabel
        placeholder.text = prompt
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        textView.addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.topAnchor.constraint(equalTo: textView.topAnchor, constant: 14),
            placeholder.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 17),
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardChanged(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardChanged(_:)),
            name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        textView.becomeFirstResponder()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// The text view keeps its frame; the keyboard becomes a bottom inset, so the caret
    /// scrolls into view on its own.
    @objc private func keyboardChanged(_ note: Notification) {
        guard let value = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else { return }
        let kb = view.convert(value.cgRectValue, from: nil)
        let overlap = note.name == UIResponder.keyboardWillHideNotification
            ? 0 : max(0, view.bounds.maxY - kb.origin.y - view.safeAreaInsets.bottom)
        textView.contentInset.bottom = overlap
        textView.scrollIndicatorInsets.bottom = overlap
    }

    @objc private func cancelTapped() {
        let text = textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { dismiss(animated: true, completion: nil); return }
        // A typed comment is not thrown away on a stray tap.
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Discard Comment", style: .destructive) { [weak self] _ in
            self?.dismiss(animated: true, completion: nil)
        })
        sheet.addAction(UIAlertAction(title: "Keep Editing", style: .cancel, handler: nil))
        sheet.popoverPresentationController?.barButtonItem = navigationItem.leftBarButtonItem
        present(sheet, animated: true, completion: nil)
    }

    @objc private func sendTapped() {
        let text = textView.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // The presenter owns the request and the error reporting; this screen just closes.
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
