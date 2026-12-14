import UIKit
import WebKit

/// A themed WKWebView with a native header that scrolls with the document.
///
/// The README and the issue thread are GitHub-rendered HTML, but the repo summary and the
/// issue header are native views (buttons, avatars, a merge button). The header is parked
/// in the web view's own scroll view, above the content, inside a top content inset: one
/// scroll, the header scrolls away with the prose, and WebKit keeps tiling the document
/// itself instead of being stretched to its full height inside another scroll view.
///
/// JavaScript is off. Nothing GitHub renders needs it, and the documents are written by
/// strangers.
final class DocumentView: UIView, WKNavigationDelegate {

    let webView: WKWebView
    let stateView = ListStateView()

    /// A tapped link. In-page anchors are followed inside the document instead.
    var onLink: ((URL) -> Void)?

    private(set) var header: UIView?
    private var headerHeight: CGFloat = 0
    private var lastWidth: CGFloat = 0
    private var loadedOnce = false

    override init(frame: CGRect) {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptEnabled = false
        config.dataDetectorTypes = []
        config.allowsInlineMediaPlayback = false
        webView = WKWebView(frame: .zero, configuration: config)
        super.init(frame: frame)

        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.allowsLinkPreview = false
        webView.scrollView.alwaysBounceVertical = true
        webView.scrollView.keyboardDismissMode = .onDrag
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.frame = bounds
        addSubview(webView)

        stateView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stateView.frame = bounds
        stateView.hide()
        addSubview(stateView)
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - Header

    func setHeader(_ view: UIView) {
        header?.removeFromSuperview()
        header = view
        view.translatesAutoresizingMaskIntoConstraints = true
        webView.scrollView.addSubview(view)
        lastWidth = 0
        setNeedsLayout()
    }

    /// Call after the header's content changed size (a late title, a merge button).
    func headerDidChange() {
        lastWidth = 0
        layoutHeader()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != lastWidth { layoutHeader() }
    }

    private func layoutHeader() {
        guard let h = header, bounds.width > 0 else { return }
        lastWidth = bounds.width
        let w = bounds.width
        let fitted = h.systemLayoutSizeFitting(
            CGSize(width: w, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        let height = ceil(fitted.height)
        h.frame = CGRect(x: 0, y: -height, width: w, height: height)

        let sv = webView.scrollView
        guard height != headerHeight else { return }
        let atTop = sv.contentOffset.y <= -sv.adjustedContentInset.top + 1
        headerHeight = height
        sv.contentInset.top = height
        if atTop || !loadedOnce {
            sv.contentOffset = CGPoint(x: 0, y: -sv.adjustedContentInset.top)
        }
    }

    // MARK: - Content

    /// `keepOffset` puts the reader back where they were after a re-render (a theme change,
    /// a new comment); `completion` runs once the document has laid out.
    func load(html: String, baseURL: URL?, keepOffset: Bool = false, completion: (() -> Void)? = nil) {
        let offset = webView.scrollView.contentOffset
        pendingOffset = (keepOffset && loadedOnce) ? offset : nil
        pendingCompletion = completion
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    private var pendingOffset: CGPoint?
    private var pendingCompletion: (() -> Void)?

    func applyTheme() {
        let bg = Theme.color(Theme.palette.background)
        backgroundColor = bg
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.scrollView.indicatorStyle = Theme.ui.isDark ? .white : .default
        header?.backgroundColor = bg
        stateView.applyReadingTheme()
    }

    func scrollToBottom() {
        let sv = webView.scrollView
        let y = max(-sv.adjustedContentInset.top,
                    sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)
        sv.setContentOffset(CGPoint(x: 0, y: y), animated: true)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard navigationAction.navigationType == .linkActivated,
              let url = navigationAction.request.url else {
            decisionHandler(.allow); return
        }
        // "#installation" from a README's table of contents: stay in the document.
        if url.fragment != nil, let current = webView.url,
           url.absoluteString.components(separatedBy: "#").first
                == current.absoluteString.components(separatedBy: "#").first {
            decisionHandler(.allow); return
        }
        decisionHandler(.cancel)
        onLink?(url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadedOnce = true
        if let y = Demo.scroll {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                webView.scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            }
        }
        if let o = pendingOffset {
            pendingOffset = nil
            let sv = webView.scrollView
            let maxY = max(-sv.adjustedContentInset.top,
                           sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)
            sv.setContentOffset(CGPoint(x: 0, y: min(o.y, maxY)), animated: false)
        }
        if let done = pendingCompletion {
            pendingCompletion = nil
            // contentSize settles a moment after didFinish on long documents.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: done)
        }
    }

    /// WebKit's content process can be killed under memory pressure on a 1 GB phone; the
    /// owner reloads the document when that happens.
    var onContentProcessTerminated: (() -> Void)?

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onContentProcessTerminated?()
    }
}
