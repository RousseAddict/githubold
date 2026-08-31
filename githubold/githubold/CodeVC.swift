import UIKit

/// Read-only source file viewer: line-number gutter plus syntax highlighting.
///
/// A UITextView with `attributedText` (iOS 6.0) rather than UIWebView + highlight.js —
/// a JavaScript highlighter is unusably slow on an A5 and would need a bundled asset
/// payload. The size caps exist because iOS 6's pre-TextKit text engine is what falls
/// over on large files, well before the tokenizer would.
final class CodeVC: UIViewController {

    /// Display ceiling. GitHub's contents API independently refuses files over 1 MB.
    private static let maxFileBytes = 512 * 1024

    /// The one font in the code viewer, so the text-size setting has a single place to
    /// apply. Rebuilt per render rather than stored — the size is a runtime setting.
    private static var font: UIFont {
        let size = Util.scaled(11)
        return UIFont(name: "Menlo-Regular", size: size)
            ?? UIFont(name: "Courier", size: size)
            ?? UIFont.systemFont(ofSize: size)
    }

    private let repo: Repo
    private let entry: TreeEntry
    private let ref: String

    private let textView = UITextView()
    private let stateView = ListStateView()

    /// Kept so a theme or text-size change can re-highlight without a second round trip.
    private var source: String?
    private var renderedRevision = -1

    init(repo: Repo, entry: TreeEntry, ref: String) {
        self.repo = repo
        self.entry = entry
        self.ref = ref
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = entry.name

        textView.frame = view.bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.isEditable = false
        textView.alwaysBounceVertical = true
        // Link/phone detection would walk the whole document for no benefit in source.
        textView.dataDetectorTypes = []
        view.addSubview(textView)

        stateView.frame = view.bounds
        stateView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stateView.onRetry = { [weak self] in self?.load() }
        stateView.hide()
        view.addSubview(stateView)

        applyTheme()
        load()
    }

    /// Re-highlights when the reading theme or text size changed while this screen sat in
    /// the nav stack. `Theme.revision` is compared rather than observed, so there is no
    /// notification registration to unwind.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard renderedRevision != Theme.revision else { return }
        applyTheme()
        if let source = source { highlight(source) }
    }

    private func applyTheme() {
        let background = Theme.color(Theme.palette.background)
        view.backgroundColor = background
        textView.backgroundColor = background
        stateView.applyReadingTheme()
    }

    private func load() {
        guard entry.size <= CodeVC.maxFileBytes else {
            show("\(Util.byteSize(entry.size)) is too large to display on this device.",
                 canRetry: false)
            return
        }
        stateView.showLoading()
        GitHubAPI.fileRaw(repo.fullName, path: entry.path, ref: ref) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let err): self.show(err.localizedDescription, canRetry: true)
            case .success(let data): self.render(data)
            }
        }
    }

    private func render(_ data: Data) {
        // A NUL byte in the head of the file is the standard "not text" heuristic;
        // failed UTF-8 decoding catches the rest. Neither warrants a real MIME sniff.
        guard !data.prefix(8192).contains(0),
              let source = String(data: data, encoding: .utf8) else {
            show("Binary file — \(Util.byteSize(data.count)) — can't be displayed.",
                 canRetry: false)
            return
        }
        stateView.hide()
        self.source = source
        let result = highlight(source)

        if let total = result {
            let a = UIAlertView(title: entry.name,
                                message: "Showing the first 8000 of \(total) lines.",
                                delegate: nil, cancelButtonTitle: "OK")
            a.show()
        }
    }

    /// Returns the untruncated line count when the file had to be cut short.
    @discardableResult
    private func highlight(_ source: String) -> Int? {
        let result = Syntax.render(source: source, filename: entry.name, font: CodeVC.font)
        textView.attributedText = result.text
        textView.contentOffset = CGPoint.zero
        renderedRevision = Theme.revision
        return result.truncatedAt
    }

    /// "Too large" and "binary" are facts about the file, not failures — retrying either
    /// would fetch the same bytes and reach the same conclusion.
    private func show(_ message: String, canRetry: Bool) {
        stateView.show(message: message, canRetry: canRetry)
    }
}
