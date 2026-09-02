import UIKit

/// Repo landing screen: a navigation bar of destinations, and the rendered README.
///
/// The description and the star/fork/issue counts are drawn *inside* the README document
/// rather than in a fixed header. They used to occupy 130pt of a 460pt screen and never
/// moved, which left the README reading through a slot; as part of the document they
/// scroll away like any other prose.
final class RepoDetailVC: UIViewController, UIWebViewDelegate, UIAlertViewDelegate {

    private let repo: Repo
    private let header = UIView()
    /// Weak: `header` owns it. Held only so the title can be changed once the latest run
    /// is known.
    private weak var actionsButton: UIButton?
    private var navButtons: [UIButton] = []
    private var navRules: [UIView] = []
    private let webView = UIWebView()
    private let stateView = ListStateView()

    /// Where README images are saved so the web view can load them over `file://`.
    /// Per-instance, because the same repo can be open twice in the nav stack.
    private let imageDir = (NSTemporaryDirectory() as NSString)
        .appendingPathComponent("readme-" + ProcessInfo.processInfo.globallyUniqueString)

    /// Scroll position to put back after the re-render that adds the images.
    private var restoreOffset: CGPoint?

    /// Last fragment handed to `render`, so a theme or text-size change can be redrawn
    /// without refetching the README.
    private var renderedFragment: String?
    private var renderedRevision = -1

    init(repo: Repo) {
        self.repo = repo
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    deinit {
        try? FileManager.default.removeItem(atPath: imageDir)
    }

    private var isStarred: Bool?

    override func viewDidLoad() {
        super.viewDidLoad()
        CrashLogger.breadcrumb("RepoDetailVC: viewDidLoad \(repo.fullName)")
        title = repo.name
        view.backgroundColor = UIColor.white

        buildHeader()

        webView.frame = CGRect(x: 0, y: header.frame.maxY,
                               width: view.bounds.width,
                               height: view.bounds.height - header.frame.maxY)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.delegate = self
        webView.dataDetectorTypes = []
        webView.scalesPageToFit = false
        view.addSubview(webView)

        // An opaque overlay on the web view — there is no table here to hang it off, and
        // it has to cover whatever the web view last drew.
        stateView.frame = webView.frame
        stateView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stateView.onRetry = { [weak self] in self?.loadReadme() }
        stateView.hide()
        view.addSubview(stateView)

        applyTheme()
        // README first: all three queue behind CurlFetcher's app-wide lock, and this is the
        // one the screen is actually showing.
        loadReadme()
        loadStarState()
        loadLatestRun()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // `push` nils the delegate on the way out; without this, a link tapped after
        // coming back would navigate inside the README pane instead of opening Safari.
        webView.delegate = self
        guard renderedRevision != Theme.revision else { return }
        applyTheme()
        if let fragment = renderedFragment { render(fragment) }
    }

    private func applyTheme() {
        let background = Theme.color(Theme.palette.background)
        view.backgroundColor = background
        // Non-opaque so the themed colour shows during the load instead of a white flash
        // before the body's own background paints.
        webView.isOpaque = false
        webView.backgroundColor = background
        stateView.applyReadingTheme()
    }

    // MARK: - Star

    private func loadStarState() {
        GitHubAPI.isStarred(repo.fullName) { [weak self] result in
            guard let self = self, case .success(let starred) = result else { return }
            self.isStarred = starred
            self.updateStarButton()
        }
    }

    /// No button at all until the state is known — a button that might be showing the
    /// wrong action is worse than none, and this is one extra request on a screen that is
    /// already making two.
    private func updateStarButton() {
        guard let starred = isStarred else {
            navigationItem.rightBarButtonItem = nil
            return
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: starred ? "Unstar" : "Star", style: .plain,
            target: self, action: #selector(starTapped))
    }

    @objc private func starTapped() {
        guard let starred = isStarred else { return }
        if starred {
            // Only the removal is confirmed. Starring is additive and trivially undone;
            // unstarring silently on a mis-tap loses something the user chose to keep.
            let a = UIAlertView(title: "Unstar \(repo.name)?", message: "", delegate: self,
                                cancelButtonTitle: "Cancel", otherButtonTitles: "Unstar")
            a.show()
        } else {
            setStar(true)
        }
    }

    private func setStar(_ starred: Bool) {
        navigationItem.rightBarButtonItem?.isEnabled = false
        GitHubAPI.setStarred(repo.fullName, starred: starred) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success:
                self.isStarred = starred
                self.updateStarButton()
                Toast.show(starred ? "Starred" : "Unstarred", from: self)
            case .failure(let err):
                self.navigationItem.rightBarButtonItem?.isEnabled = true
                Util.showError(err.localizedDescription)
            }
        }
    }

    /// Five destinations as plain buttons in one thin strip.
    ///
    /// This was a `UISegmentedControl`, which cannot work here on iOS 6: that control
    /// draws at a fixed per-style height and ignores its frame — ~44pt for the default
    /// style, ~30pt for the compact one, with no way lower — and the compact style also
    /// fills itself with the app-wide `tintColor`, which turned the strip solid blue.
    /// Buttons have neither constraint: the height is whatever the frame says and the
    /// background is the header's own grey, identically on 6 and 7.
    ///
    /// "Pull requests" is shortened to "Pulls" — the full title does not fit in a fifth of
    /// a 320pt screen.
    private func buildHeader() {
        let titles = ["Files", "Issues", "Pulls", "Commits", "Actions"]
        let barHeight: CGFloat = 26

        header.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: barHeight)
        header.autoresizingMask = [.flexibleWidth]
        header.backgroundColor = UIColor(white: 0.97, alpha: 1)
        view.addSubview(header)

        for (i, t) in titles.enumerated() {
            let b = UIButton(type: .custom)
            b.titleLabel?.font = UIFont.systemFont(ofSize: 9)
            b.setTitle(t, for: .normal)
            b.setTitleColor(Theme.color("#24292F"), for: .normal)
            b.setTitleColor(UIColor.gray, for: .highlighted)
            b.tag = i
            b.addTarget(self, action: #selector(navTapped(_:)), for: .touchUpInside)
            header.addSubview(b)
            navButtons.append(b)
            if i == titles.count - 1 { actionsButton = b }

            // Hairline between buttons, so five titles on one grey strip still read as
            // five separate targets.
            if i > 0 {
                let rule = UIView()
                rule.backgroundColor = UIColor(white: 0.82, alpha: 1)
                header.addSubview(rule)
                navRules.append(rule)
            }
        }
    }

    /// Equal fifths of whatever the header is currently wide. Laid out here rather than in
    /// `buildHeader` because the app allows landscape: a flexible-width mask would stretch
    /// each button by the same factor, which is right, but the widths have to be divided
    /// from the new bounds to stay exact.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !navButtons.isEmpty else { return }

        let width = header.bounds.width / CGFloat(navButtons.count)
        let height: CGFloat = 22
        let y = (header.bounds.height - height) / 2

        for (i, b) in navButtons.enumerated() {
            b.frame = CGRect(x: CGFloat(i) * width, y: y, width: width, height: height)
        }
        for (i, rule) in navRules.enumerated() {
            rule.frame = CGRect(x: CGFloat(i + 1) * width, y: y, width: 1, height: height)
        }
    }

    @objc private func navTapped(_ sender: UIButton) {
        switch sender.tag {
        case 0:
            CrashLogger.breadcrumb("tap: browse")
            push { TreeVC.make(repo: self.repo, path: "", ref: self.repo.defaultBranch) }
        case 1:
            CrashLogger.breadcrumb("tap: issues")
            push { IssueListVC.make(repo: self.repo, kind: .issues) }
        case 2:
            CrashLogger.breadcrumb("tap: pulls")
            push { IssueListVC.make(repo: self.repo, kind: .pulls) }
        case 3:
            CrashLogger.breadcrumb("tap: commits")
            push { CommitListVC.make(fullName: self.repo.fullName, ref: self.repo.defaultBranch) }
        default:
            CrashLogger.breadcrumb("tap: actions")
            push { ActionsVC.make(fullName: self.repo.fullName, ref: self.repo.defaultBranch) }
        }
    }

    // MARK: - Latest workflow run

    /// Puts the latest run's outcome on the Actions button, so the state of CI is visible
    /// without opening the list — which is the part of it worth seeing at a glance.
    ///
    /// The title stays plain "Actions" unless a run is found: a repo with Actions switched
    /// off, a token without the scope, or a failed request all leave the button exactly as
    /// it was rather than showing a symbol that means nothing.
    private func loadLatestRun() {
        GitHubAPI.workflowRuns(repo.fullName, perPage: 1) { [weak self] result in
            guard let self = self,
                  case .success(let runs) = result,
                  let latest = runs.first,
                  let button = self.actionsButton else { return }
            button.setTitle("\(latest.symbol) Actions", for: .normal)
        }
    }

    /// Every push out of this screen goes through here.
    ///
    /// The README load is stopped first so a half-rendered web view is not still fetching
    /// while the next screen is built. `Util.htmlDocument` strips every remote-resource
    /// tag as well, since nothing remote can complete a TLS 1.2 handshake on iOS 6.
    private func push(_ make: () -> UIViewController) {
        webView.stopLoading()
        webView.delegate = nil
        CrashLogger.breadcrumb("push: web stopped")
        let vc = make()
        guard let nav = navigationController else {
            CrashLogger.breadcrumb("push: NO NAV CONTROLLER")
            return
        }
        nav.pushViewController(vc, animated: true)
    }

    func alertView(_ alertView: UIAlertView, clickedButtonAt buttonIndex: Int) {
        if buttonIndex != alertView.cancelButtonIndex { setStar(false) }
    }

    private func loadReadme() {
        stateView.showLoading()
        GitHubAPI.readmeHTML(repo.fullName) { [weak self] result in
            guard let self = self else { return }
            self.stateView.hide()
            switch result {
            case .success(let html):
                self.render(html)
                self.cacheImages(in: html)
            case .failure(let err):
                // A missing README is not a failure to recover from — the description and
                // counts are still worth showing, so it renders as a document with a note
                // where the README would be. Anything else gets the retry surface.
                if case .notFound = err {
                    self.render("<p class=\"e\">No README in this repository.</p>")
                } else {
                    self.stateView.show(message: err.localizedDescription, canRetry: true)
                }
            }
        }
    }

    /// The base URL is the local image directory, so a relative `src` that survived
    /// stripping resolves to a `file://` path instead of reaching for the network. A remote
    /// base URL here would hand UIWebView a subresource fetch, which is the deadlock.
    ///
    /// The repo summary is prepended here rather than by the caller, so the `NSRange`s
    /// `cacheImages` computed over the raw fragment stay valid for the re-render.
    private func render(_ fragment: String) {
        renderedFragment = fragment
        renderedRevision = Theme.revision
        webView.loadHTMLString(
            Util.htmlDocument(summaryHTML + fragment, extraCSS: RepoDetailVC.summaryCSS),
            baseURL: URL(fileURLWithPath: imageDir, isDirectory: true))
    }

    private static var summaryCSS: String {
        let p = Theme.palette
        return """
        .rs { margin: 0 0 16px 0; padding-bottom: 12px;
              border-bottom: 1px solid \(p.border); }
        .rs .d { margin: 0 0 6px 0; }
        .rs .m { font-size: 0.8em; color: \(p.secondary); }
        """
    }

    private var summaryHTML: String {
        var parts: [String] = []
        if let l = repo.language { parts.append(l) }
        parts.append("\(Util.abbreviate(repo.stars)) stars")
        parts.append("\(Util.abbreviate(repo.forks)) forks")
        parts.append("\(repo.openIssues) issues")
        parts.append(repo.defaultBranch)
        return "<div class=\"rs\"><div class=\"d\">"
            + Util.escapeHTML(repo.description ?? repo.fullName)
            + "</div><div class=\"m\">"
            + Util.escapeHTML(parts.joined(separator: "  ·  "))
            + "</div></div>"
    }

    // MARK: - README images

    // Every one of these is a blocking transfer behind CurlFetcher's app-wide lock, so the
    // count is what costs wall clock, not the bytes.
    private static let maxImages = 10
    private static let maxImageBytes = 2_000_000
    private static let imageBudget: TimeInterval = 25

    /// Fetches README images to disk and re-renders pointing at the local copies.
    ///
    /// UIWebView cannot fetch them itself: it uses NSURLConnection for subresources, iOS 6
    /// cannot complete a TLS 1.2 handshake with GitHub, and the resulting request never
    /// finishes *and never times out* — the WebThread then holds the web lock and the app
    /// deadlocks. Loading from `file://` opens no connection.
    ///
    /// These were previously inlined as `data:` URIs. Local files replaced that because a
    /// base64 payload is a third larger than the image and lives in the DOM as one giant
    /// string, which is what made scrolling crawl on an A5.
    private func cacheImages(in fragment: String) {
        guard let re = Util.imgSrcPattern else { return }
        let ns = fragment as NSString
        let all = re.matches(in: fragment, options: [],
                             range: NSRange(location: 0, length: ns.length))

        // Images committed to the repo come back as repo-relative paths ("assets/a.png"),
        // not absolute URLs — only images GitHub proxies through camo are absolute. The
        // relative ones resolve against the raw host, which serves the bytes directly.
        let base = URL(string: "https://raw.githubusercontent.com/"
                       + Util.escapePath(repo.fullName) + "/"
                       + Util.escapePath(repo.defaultBranch) + "/")

        var targets: [(range: NSRange, url: URL)] = []
        for m in all where m.numberOfRanges > 1 {
            let r = m.range(at: 1)
            guard let u = URL(string: ns.substring(with: r), relativeTo: base)?.absoluteURL,
                  let scheme = u.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else { continue }
            targets.append((r, u))
            if targets.count >= RepoDetailVC.maxImages { break }
        }
        guard !targets.isEmpty else { return }

        try? FileManager.default.createDirectory(atPath: imageDir,
                                                 withIntermediateDirectories: true)

        // Fetched one at a time — CurlFetcher serialises every transfer app-wide anyway,
        // so firing them together would only queue them behind each other.
        fetchImage(fragment: fragment, targets: targets, index: 0, replacements: [],
                   deadline: Date().addingTimeInterval(RepoDetailVC.imageBudget))
    }

    private func fetchImage(fragment: String,
                            targets: [(range: NSRange, url: URL)],
                            index: Int,
                            replacements: [(NSRange, String)],
                            deadline: Date) {
        guard index < targets.count, Date() < deadline else {
            applyCachedImages(to: fragment, replacements: replacements)
            return
        }
        let target = targets[index]

        CurlFetcher.request(url: target.url, timeout: 6) { [weak self] resp, _ in
            guard let self = self else { return }
            var next = replacements

            if let resp = resp, resp.statusCode == 200,
               !resp.data.isEmpty, resp.data.count <= RepoDetailVC.maxImageBytes,
               let ext = RepoDetailVC.fileExtension(resp) {
                let name = "readme-img-\(index).\(ext)"
                let path = (self.imageDir as NSString).appendingPathComponent(name)
                if (resp.data as NSData).write(toFile: path, atomically: true) {
                    next.append((target.range, name))
                }
            }

            self.fetchImage(fragment: fragment, targets: targets, index: index + 1,
                            replacements: next, deadline: deadline)
        }
    }

    /// The extension the local copy is saved under, or nil if the web view could not draw
    /// it. UIWebView picks the decoder off the file extension, so an unknown type has no
    /// name to be saved under in the first place.
    ///
    /// A non-image content type means the URL redirected to a login or error page. SVG is
    /// absent deliberately: iOS 6's WebKit will not rasterise one inside an `<img>`, and
    /// shields.io badges — which camo serves as `image/svg+xml` — came through as broken
    /// glyphs. Returning nil here lets the tag be stripped instead.
    private static func fileExtension(_ resp: CurlResponse) -> String? {
        let mime = (resp.headers["content-type"]?.components(separatedBy: ";").first ?? "")
            .trimmingCharacters(in: .whitespaces).lowercased()
        switch mime {
        case "image/png":  return "png"
        case "image/jpeg": return "jpg"
        case "image/gif":  return "gif"
        default:           return nil
        }
    }

    private func applyCachedImages(to fragment: String, replacements: [(NSRange, String)]) {
        guard !replacements.isEmpty else { return }
        // `push` nils the delegate on the way out of this screen; re-rendering into a web
        // view the user has already navigated away from is pure waste.
        guard webView.delegate != nil else { return }

        let out = (fragment as NSString).mutableCopy() as! NSMutableString
        // Back to front, so replacing one range cannot shift the ones still to come.
        for (r, name) in replacements.sorted(by: { $0.0.location > $1.0.location }) {
            out.replaceCharacters(in: r, with: name)
        }

        // Fetching every image takes seconds behind the curl lock, by which time the user
        // is usually reading. Bailing out on that basis meant they simply never saw an
        // image; the scroll position is restored after the reload instead.
        restoreOffset = webView.scrollView.contentOffset
        render(out as String)
    }

    func webViewDidFinishLoad(_ webView: UIWebView) {
        guard let offset = restoreOffset else { return }
        restoreOffset = nil
        guard offset.y > 0 else { return }
        // Clamped: the reload adds image height, but a short README can still end up
        // scrolled past its own end.
        let maxY = max(0, webView.scrollView.contentSize.height - webView.bounds.height)
        webView.scrollView.setContentOffset(CGPoint(x: 0, y: min(offset.y, maxY)),
                                            animated: false)
    }

    // Open tapped links in Safari instead of navigating away inside the README pane.
    func webView(_ webView: UIWebView, shouldStartLoadWith request: URLRequest,
                 navigationType: UIWebView.NavigationType) -> Bool {
        if navigationType == .linkClicked, let url = request.url {
            UIApplication.shared.openURL(url)
            return false
        }
        return true
    }
}
