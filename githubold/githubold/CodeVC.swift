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

    private static let font: UIFont =
        UIFont(name: "Menlo-Regular", size: 11)
        ?? UIFont(name: "Courier", size: 11)
        ?? UIFont.systemFont(ofSize: 11)

    private let repo: Repo
    private let entry: TreeEntry
    private let ref: String

    private let textView = UITextView()
    private let spinner = UIActivityIndicatorView(style: .gray)
    private let statusLabel = UILabel()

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
        view.backgroundColor = UIColor.white

        textView.frame = view.bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.isEditable = false
        textView.backgroundColor = UIColor.white
        textView.alwaysBounceVertical = true
        // Link/phone detection would walk the whole document for no benefit in source.
        textView.dataDetectorTypes = []
        view.addSubview(textView)

        spinner.center = CGPoint(x: view.bounds.midX, y: 60)
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        statusLabel.frame = CGRect(x: 20, y: 90, width: view.bounds.width - 40, height: 80)
        statusLabel.autoresizingMask = [.flexibleWidth]
        statusLabel.textAlignment = .center
        statusLabel.textColor = UIColor.gray
        statusLabel.font = UIFont.systemFont(ofSize: 14)
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true
        view.addSubview(statusLabel)

        load()
    }

    private func load() {
        guard entry.size <= CodeVC.maxFileBytes else {
            show("\(Util.byteSize(entry.size)) is too large to display on this device.")
            return
        }
        spinner.startAnimating()
        GitHubAPI.fileRaw(repo.fullName, path: entry.path, ref: ref) { [weak self] result in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            switch result {
            case .failure(let err): self.show(err.localizedDescription)
            case .success(let data): self.render(data)
            }
        }
    }

    private func render(_ data: Data) {
        // A NUL byte in the head of the file is the standard "not text" heuristic;
        // failed UTF-8 decoding catches the rest. Neither warrants a real MIME sniff.
        guard !data.prefix(8192).contains(0),
              let source = String(data: data, encoding: .utf8) else {
            show("Binary file — \(Util.byteSize(data.count)) — can't be displayed.")
            return
        }

        let result = Syntax.render(source: source, filename: entry.name, font: CodeVC.font)
        textView.attributedText = result.text
        textView.contentOffset = CGPoint.zero

        if let total = result.truncatedAt {
            let a = UIAlertView(title: entry.name,
                                message: "Showing the first 8000 of \(total) lines.",
                                delegate: nil, cancelButtonTitle: "OK")
            a.show()
        }
    }

    private func show(_ message: String) {
        statusLabel.isHidden = false
        statusLabel.text = message
        textView.isHidden = true
    }
}
