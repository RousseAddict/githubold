import UIKit

/// Demo mode: canned API answers, no network, no token.
///
/// For screenshots of every screen on the simulator (`tools/githubold-ios12/preview.sh`
/// in ios12-revival) without signing in to a real account. Off unless the app is launched
/// with `-GODemo YES`; then:
///   -GOScreen repo|issue|pr|issues|pulls|tree|code|commits|commit|merge|actions|refs|
///             search|inbox|profile|settings|starred|login|compose
///   -GOTheme light|sepia|night      -GOScale 85|100|115|130      -GOScroll <points>
enum Demo {

    static let isOn = UserDefaults.standard.bool(forKey: "GODemo")
    static var screen: String? { return UserDefaults.standard.string(forKey: "GOScreen") }
    /// -GOScroll 600: documents scroll this far once loaded, to shoot what is below the fold.
    static var scroll: CGFloat? {
        let v = UserDefaults.standard.double(forKey: "GOScroll")
        return isOn && v > 0 ? CGFloat(v) : nil
    }

    static func applyLaunchArguments() {
        guard isOn else { return }
        switch UserDefaults.standard.string(forKey: "GOTheme") ?? "" {
        case "night": Theme.mode = .night
        case "sepia": Theme.mode = .sepia
        case "light": Theme.mode = .light
        default: break
        }
        let s = UserDefaults.standard.integer(forKey: "GOScale")
        if Theme.scaleChoices.contains(s) { Theme.scalePercent = s }
    }

    // MARK: - Opening a screen

    static func openScreen(in window: UIWindow) {
        guard let screen = screen, let tabs = window.rootViewController as? UITabBarController,
              let navs = tabs.viewControllers as? [UINavigationController] else { return }
        let repo = Repo(json: repoJSON("githubold"))!
        let repos = navs[0]

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            switch screen {
            case "search":
                tabs.selectedIndex = 1
                (navs[1].viewControllers.first as? SearchVC)?.runSearch("legacy ios")
            case "inbox":
                tabs.selectedIndex = 2
            case "profile":
                tabs.selectedIndex = 3
            case "settings":
                tabs.selectedIndex = 3
                navs[3].pushViewController(SettingsVC.make(), animated: false)
            case "starred":
                tabs.selectedIndex = 3
                let vc = RepoListVC(style: .plain)
                vc.source = .starred
                vc.navigationItem.largeTitleDisplayMode = .never
                navs[3].pushViewController(vc, animated: false)
            case "repo":
                repos.pushViewController(RepoDetailVC(repo: repo), animated: false)
            case "issues":
                repos.pushViewController(RepoDetailVC(repo: repo), animated: false)
                repos.pushViewController(IssueListVC.make(repo: repo, kind: .issues), animated: false)
            case "pulls":
                repos.pushViewController(RepoDetailVC(repo: repo), animated: false)
                repos.pushViewController(IssueListVC.make(repo: repo, kind: .pulls), animated: false)
            case "issue", "compose":
                let stub = Issue(stubNumber: 42, title: "", isPullRequest: false)
                let vc = IssueDetailVC(repoFullName: repo.fullName, issue: stub)
                repos.pushViewController(vc, animated: false)
                if screen == "compose" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        let compose = ComposeVC.make(title: "Comment on #42", prompt: "Leave a comment")
                        vc.present(UINavigationController(rootViewController: compose), animated: false, completion: nil)
                    }
                }
            case "pr":
                let stub = Issue(stubNumber: 57, title: "", isPullRequest: true)
                repos.pushViewController(IssueDetailVC(repoFullName: repo.fullName, issue: stub), animated: false)
            case "tree":
                repos.pushViewController(TreeVC.make(repo: repo, path: "", ref: "main"), animated: false)
            case "subtree":
                repos.pushViewController(TreeVC.make(repo: repo, path: "githubold/githubold", ref: "main"), animated: false)
            case "code":
                let entry = TreeEntry(json: ["name": "GitHubAPI.swift", "path": "githubold/githubold/GitHubAPI.swift",
                                             "type": "file", "size": 25297])!
                repos.pushViewController(CodeVC(repo: repo, entry: entry, ref: "main"), animated: false)
            case "commits":
                repos.pushViewController(CommitListVC.make(fullName: repo.fullName, ref: "main"), animated: false)
            case "commit":
                let c = Commit(json: commits[0])!
                repos.pushViewController(CommitListVC.make(fullName: repo.fullName, ref: "main"), animated: false)
                repos.pushViewController(CommitDetailVC.make(fullName: repo.fullName, sha: c.sha, commit: c), animated: false)
            case "merge":
                // Opened by SHA alone, as from a parent row: the merge commit GitHub made.
                repos.pushViewController(CommitDetailVC.make(fullName: repo.fullName, sha: sha("c6"), commit: nil), animated: false)
            case "actions":
                repos.pushViewController(ActionsVC.make(fullName: repo.fullName, ref: "main"), animated: false)
            case "refs":
                repos.pushViewController(RefPickerVC.make(fullName: repo.fullName, currentRef: "main") { _ in }, animated: false)
            default:
                break
            }
        }
    }

    // MARK: - Responses

    static func response(for url: URL, method: HTTPClient.Method, headers: [String: String], body: Data?) -> HTTPResponse {
        if url.scheme == "data" {
            let s = url.absoluteString
            let b64 = s.components(separatedBy: "base64,").last?.components(separatedBy: "?").first ?? ""
            return HTTPResponse(data: Data(base64Encoded: b64) ?? Data(), statusCode: 200,
                                headers: ["content-type": "image/png"])
        }
        let path = url.path
        let query = url.query ?? ""
        let accept = headers["Accept"] ?? ""

        func json(_ obj: Any, _ status: Int = 200) -> HTTPResponse {
            let data = (try? JSONSerialization.data(withJSONObject: obj, options: [])) ?? Data()
            return HTTPResponse(data: data, statusCode: status, headers: [
                "content-type": "application/json", "x-ratelimit-remaining": "4987",
                "x-ratelimit-reset": "\(Int(Date().timeIntervalSince1970) + 2400)"])
        }
        func text(_ s: String, _ type: String = "text/plain") -> HTTPResponse {
            return HTTPResponse(data: s.data(using: .utf8) ?? Data(), statusCode: 200, headers: ["content-type": type])
        }

        if method != .get {
            if path.hasSuffix("/comments") {
                let text = (try? JSONSerialization.jsonObject(with: body ?? Data(), options: []) as? [String: Any])?["body"] as? String ?? ""
                return json(comment("alexr", Util.escapeHTML(text).replacingOccurrences(of: "\n", with: "<br>"), 5), 201)
            }
            if path.contains("/issues/"), let n = Int((path as NSString).lastPathComponent) {
                let state = (try? JSONSerialization.jsonObject(with: body ?? Data(), options: []) as? [String: Any])?["state"] as? String ?? "closed"
                var i = issueJSON(n)
                i["state"] = state
                return json(i)
            }
            return HTTPResponse(data: Data(), statusCode: 204, headers: [:])
        }

        if path == "/user" { return json(user) }
        if path == "/user/repos" { return json(myRepos.map(repoJSON)) }
        if path == "/user/starred" { return json(starred) }
        if path.hasPrefix("/user/starred/") { return HTTPResponse(data: Data(), statusCode: 404, headers: [:]) }
        if path == "/search/repositories" { return json(["total_count": 6, "items": starred + myRepos.prefix(3).map(repoJSON)]) }
        if path == "/notifications" { return json(notifications(all: query.contains("all=true"))) }

        let parts = path.components(separatedBy: "/").filter { !$0.isEmpty }
        guard parts.count >= 3, parts[0] == "repos" else { return json(["message": "Not Found"], 404) }
        let name = parts[2]
        let rest = Array(parts.dropFirst(3))

        switch rest.first ?? "" {
        case "":
            return json(repoJSON(name))
        case "readme":
            return text(readme, "text/html")
        case "contents":
            let sub = rest.dropFirst().joined(separator: "/")
            if accept.contains("raw") { return text(sampleSource) }
            return json(contents(sub))
        case "branches":
            return json(["main", "ios12", "feature/dark-mode", "release/1.0", "fix/keychain-entitlements"].map {
                ["name": $0, "commit": ["sha": sha($0)]] })
        case "tags":
            return json(["v2.0.0", "v1.0.0", "v0.9.0"].map { ["name": $0, "commit": ["sha": sha($0)]] })
        case "commits":
            if rest.count >= 2 { return json(commitDetail(rest[1])) }
            if query.components(separatedBy: "&").contains("per_page=1") {
                // The repo screen's commit count: a one-item page whose last link says 1,284.
                let r = json([commits[0]])
                var h = r.headers
                let u = "https://api.github.com/repositories/1/commits?per_page=1&sha=main"
                h["link"] = "<\(u)&page=2>; rel=\"next\", <\(u)&page=1284>; rel=\"last\""
                return HTTPResponse(data: r.data, statusCode: 200, headers: h)
            }
            return json(commits)
        case "actions":
            if rest.count > 1 && rest[1] == "workflows" { return json(["total_count": 3, "workflows": workflows]) }
            let all = runs
            return json(["total_count": all.count, "workflow_runs": query.contains("per_page=1") ? [all[0]] : all])
        case "issues", "pulls":
            let pulls = rest.first == "pulls"
            if rest.count >= 2, let n = Int(rest[1]) {
                if rest.count >= 3 && rest[2] == "comments" { return json(comments) }
                return json(issueJSON(n))
            }
            let closed = query.contains("state=closed")
            let list = issueList(pulls: pulls, closed: closed)
            if pulls && query.components(separatedBy: "&").contains("per_page=1") {
                // The repo screen's pull request count.
                let r = json(Array(list.prefix(1)))
                var h = r.headers
                let u = "https://api.github.com/repositories/1/pulls?state=open&per_page=1"
                h["link"] = "<\(u)&page=2>; rel=\"next\", <\(u)&page=\(list.count)>; rel=\"last\""
                return HTTPResponse(data: r.data, statusCode: 200, headers: h)
            }
            return json(list)
        default:
            return json(["message": "Not Found"], 404)
        }
    }

    // MARK: - Fixtures

    private static func ago(_ seconds: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return f.string(from: Date().addingTimeInterval(-seconds))
    }

    private static func sha(_ seed: String) -> String {
        var h: UInt64 = 1469598103934665603
        for b in seed.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(format: "%016llx%016llx%08llx", h, h &* 31, h & 0xffffffff)
    }

    private static var avatars: [String: String] = [:]

    /// A data: URI of the placeholder avatar, so nothing reaches the network.
    private static func avatar(_ login: String) -> String {
        if let a = avatars[login] { return a }
        let png = Avatar.placeholder(for: login, size: 48).pngData() ?? Data()
        let uri = "data:image/png;base64," + png.base64EncodedString()
        avatars[login] = uri
        return uri
    }

    private static func owner(_ login: String) -> [String: Any] {
        return ["login": login, "avatar_url": avatar(login)]
    }

    private static let user: [String: Any] = [
        "login": "alexr", "name": "Alex Rivera", "avatar_url": avatar("alexr"),
        "bio": "Keeping old iPhones useful. Swift, Go and too many shell scripts.",
        "company": "@legacy-ios", "location": "Montréal", "public_repos": 34,
        "followers": 212, "following": 48,
    ]

    private static let myRepos = ["githubold", "wa-bridge", "ios12-revival", "legacy-tweaks",
                                  "dotfiles", "swift-syntax-lite", "pdf-shrink", "home-automation"]

    private static func repoJSON(_ name: String) -> [String: Any] {
        let table: [String: (String?, String?, Int, Int, Int, Bool, Bool, Bool, Double)] = [
            // description, language, stars, forks, issues, private, fork, archived, pushed
            "githubold": ("A GitHub client for iOS 6, 7 and 12, written in Swift against the GitHub REST API.",
                          "Swift", 1284, 61, 12, false, false, false, 2 * 3600),
            "wa-bridge": ("Linked-device bridge that lets legacy WhatsApp clients talk to today's servers.",
                          "Go", 342, 27, 5, false, false, false, 26 * 3600),
            "ios12-revival": ("Notes for reviving an iPhone 5s as a travel phone.",
                              "Shell", 0, 0, 0, true, false, false, 3 * 86400),
            "legacy-tweaks": ("Small tweaks for iOS 6–12 jailbreaks.", "Logos", 57, 4, 0, false, false, true, 400 * 86400),
            "dotfiles": (nil, "Shell", 12, 1, 0, false, false, false, 9 * 86400),
            "swift-syntax-lite": ("Tiny tokenizer for syntax highlighting on old devices.", "Swift", 3, 0, 1, false, true, false, 40 * 86400),
            "pdf-shrink": ("Shrink scanned PDFs without losing legibility.", "Python", 23, 2, 2, false, false, false, 70 * 86400),
            "home-automation": ("Docker stack for the house: bridges, DNS, reverse proxy.", "TypeScript", 0, 0, 3, true, false, false, 5 * 3600),
        ]
        let t: (String?, String?, Int, Int, Int, Bool, Bool, Bool, Double) = table[name] ?? ("A repository.", "Swift", 10, 1, 0, false, false, false, 86400)
        var d: [String: Any] = [
            "name": name, "full_name": "alexr/\(name)", "owner": owner("alexr"),
            "stargazers_count": t.2, "forks_count": t.3, "open_issues_count": t.4,
            "private": t.5, "fork": t.6, "archived": t.7, "default_branch": "main",
            "pushed_at": ago(t.8),
        ]
        if let desc = t.0 { d["description"] = desc }
        if let lang = t.1 { d["language"] = lang }
        return d
    }

    private static let starred: [[String: Any]] = [
        ["name": "swift", "full_name": "apple/swift", "owner": owner("apple"),
         "description": "The Swift Programming Language", "language": "C++", "stargazers_count": 67400,
         "forks_count": 10400, "open_issues_count": 7000, "default_branch": "main", "pushed_at": ago(1800)],
        ["name": "curl", "full_name": "curl/curl", "owner": owner("curl"),
         "description": "A command line tool and library for transferring data with URL syntax",
         "language": "C", "stargazers_count": 36800, "forks_count": 6500, "open_issues_count": 40,
         "default_branch": "master", "pushed_at": ago(5400)],
        ["name": "go", "full_name": "golang/go", "owner": owner("golang"),
         "description": "The Go programming language", "language": "Go", "stargazers_count": 125000,
         "forks_count": 17600, "open_issues_count": 9000, "default_branch": "master", "pushed_at": ago(3600)],
        ["name": "sqlite", "full_name": "sqlite/sqlite", "owner": owner("sqlite"),
         "description": "Official Git mirror of the SQLite source tree", "language": "C",
         "stargazers_count": 7900, "forks_count": 1100, "open_issues_count": 0,
         "default_branch": "master", "pushed_at": ago(7 * 3600)],
    ]

    private static let readme = """
    <h1>githubold</h1>
    <p><a href="https://github.com/alexr/githubold/actions"><img src="\(badge("build", "passing", "#2EA44F"))" alt="build"></a>
    <a href="#"><img src="\(badge("iOS", "6 · 7 · 12", "#0969DA"))" alt="iOS"></a>
    <a href="#"><img src="\(badge("license", "GPL-3.0", "#8250DF"))" alt="license"></a></p>
    <p>A GitHub client for <strong>iOS 6, 7 and 12</strong>, written in Swift against the GitHub REST API.
    Sign in with a personal access token, kept in the keychain. No analytics, no phone-home.</p>
    <h2>Features</h2>
    <ul>
    <li><strong>Repos</strong>: yours, starred, and search. Rendered README, file tree and a code viewer with syntax highlighting.</li>
    <li><strong>Issues &amp; PRs</strong>: lists, full threads, comment, close, reopen, merge.</li>
    <li><strong>Actions</strong>: run history and manual <code>workflow_dispatch</code>.</li>
    <li><strong>Notifications</strong>: unread or all, mark one or everything read.</li>
    </ul>
    <h2>Build</h2>
    <pre><code>tools/githubold-ios12/build.sh
    # → ~/Desktop/githubold-ios12.ipa</code></pre>
    <blockquote><p>Ad-hoc signed: install it with AppSync on a jailbroken device.</p></blockquote>
    <h2>Status</h2>
    <table><thead><tr><th>Target</th><th>Transport</th><th>State</th></tr></thead>
    <tbody><tr><td>iOS 6–7</td><td>libcurl + OpenSSL</td><td>stable</td></tr>
    <tr><td>iOS 12</td><td>URLSession</td><td>new</td></tr></tbody></table>
    <ul class="contains-task-list">
    <li class="task-list-item"><input type="checkbox" checked disabled> Night theme for the whole app</li>
    <li class="task-list-item"><input type="checkbox" disabled> Diff viewer</li>
    </ul>
    """

    private static func badge(_ label: String, _ value: String, _ color: String) -> String {
        let lw = label.count * 7 + 12, vw = value.count * 7 + 12
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="\(lw + vw)" height="20"><rect rx="3" width="\(lw + vw)" height="20" fill="#555"/><rect rx="3" x="\(lw)" width="\(vw)" height="20" fill="\(color)"/><rect x="\(lw)" width="4" height="20" fill="\(color)"/><g fill="#fff" font-family="Verdana,sans-serif" font-size="11"><text x="6" y="14">\(label)</text><text x="\(lw + 6)" y="14">\(value)</text></g></svg>
        """
        return "data:image/svg+xml;base64," + (svg.data(using: .utf8)?.base64EncodedString() ?? "")
    }

    private static func contents(_ path: String) -> [[String: Any]] {
        func e(_ name: String, _ type: String, _ size: Int) -> [String: Any] {
            return ["name": name, "path": path.isEmpty ? name : path + "/" + name, "type": type, "size": size]
        }
        if path.isEmpty {
            return [e(".github", "dir", 0), e("assets", "dir", 0), e("githubold", "dir", 0),
                    e(".gitignore", "file", 93), e("LICENSE", "file", 35149), e("README.md", "file", 3955),
                    e("build.sh", "file", 9753)]
        }
        if path == "githubold" {
            return [e("githubold", "dir", 0), e("githubold.xcodeproj", "dir", 0), e("githuboldTests", "dir", 0)]
        }
        return [e("Assets.xcassets", "dir", 0), e("ActionsVC.swift", "file", 10960), e("AppDelegate.swift", "file", 3982),
                e("CodeVC.swift", "file", 5109), e("DocumentView.swift", "file", 6020),
                e("GitHubAPI.swift", "file", 25297), e("HTTPClient.swift", "file", 4410),
                e("IssueDetailVC.swift", "file", 16219), e("Models.swift", "file", 16357),
                e("RepoDetailVC.swift", "file", 21144), e("Theme.swift", "file", 10341)]
    }

    private static let sampleSource = """
    import Foundation

    enum GitHubError: Error, LocalizedError {
        case notAuthenticated
        case rateLimited(resetAt: Date?)
        case http(Int, String)

        var errorDescription: String? {
            switch self {
            case .notAuthenticated: return "Not signed in."
            case .rateLimited: return "Rate limit reached."
            case .http(let c, let m): return m.isEmpty ? "HTTP \\(c)" : m
            }
        }
    }

    /// Pinning the API version keeps GitHub from silently changing response shapes.
    private let apiVersion = "2022-11-28"

    // Conditional GET: a 304 costs no rate-limit quota.
    func request(path: String, useCache: Bool = true) {
        let cached = useCache ? ResponseCache.shared.load(path) : nil
        var headers = ["Accept": "application/vnd.github+json"]
        if let etag = cached?.etag { headers["If-None-Match"] = etag }
        let retries = 3
        print("GET \\(path), \\(retries) retries, 0x1F cache")
    }
    """

    private static let commits: [[String: Any]] = {
        let msgs = [
            ("Night theme: darken lists and bars, not only documents", "alexr", 2.0),
            ("Replace libcurl with URLSession on iOS 12", "alexr", 5.0),
            ("Render the README header natively above the web view", "alexr", 20.0),
            ("Fix the star count after unstarring", "mona", 28.0),
            ("Issue threads: avatars and label chips", "alexr", 50.0),
            ("Actions: show the latest run on the repo screen", "alexr", 75.0),
            ("Merge pull request #51 from mona/swipe-to-read", "alexr", 120.0),
            ("Notifications: swipe to mark as read", "mona", 122.0),
            ("Search: system search bar under the large title", "alexr", 200.0),
            ("Bump the API version header to 2022-11-28", "octocat", 400.0),
            ("one request, one loading indicator", "alexr", 2000.0),
            ("fix sigtrap on every confirmation alert", "alexr", 2100.0),
        ]
        let names = ["alexr": "Alex Rivera", "mona": "Mona Lisa Octocat", "octocat": "The Octocat"]
        return msgs.enumerated().map { i, m -> [String: Any] in
            let author: [String: Any] = ["name": names[m.1] ?? m.1, "date": ago(m.2 * 3600)]
            // The merge was done on the website, so GitHub ("web-flow") committed it.
            let merge = m.0.hasPrefix("Merge pull request")
            let committer: [String: Any] = merge ? ["name": "GitHub", "date": ago(m.2 * 3600)] : author
            var parents = [["sha": sha("c\(i + 1)")]]
            if merge { parents.append(["sha": sha("mona/swipe-to-read")]) }
            return [
                "sha": sha("c\(i)"), "author": owner(m.1), "committer": owner(merge ? "web-flow" : m.1),
                "html_url": "https://github.com/alexr/githubold/commit/" + sha("c\(i)"),
                "parents": parents,
                "commit": ["message": m.0 + "\n\n" + (i == 0 ? firstCommitBody : "Longer description."),
                           "author": author, "committer": committer, "comment_count": i == 0 ? 2 : 0,
                           "verification": ["verified": i == 0, "reason": i == 0 ? "valid" : "unsigned"]],
            ]
        }
    }()

    /// Hard-wrapped at 72 columns like a real git message, with a list, a link and a
    /// trailer, so the commit screen's rewrapping shows in the previews.
    private static let firstCommitBody = """
    Night used to stop at the documents: the README and issue threads went
    dark while the lists, the bars and the empty states stayed white around
    them. Every screen now takes its colours from Theme.ui.

    - Lists, grouped tables and cells follow the theme, separators included.
    - The navigation, tab and tool bars get a solid colour in Night and
      Sepia; Light keeps the stock translucent bar.
    - Toasts, the paging footer and the loading panel restyle on a theme
      change, without a relaunch.

    Screenshots: https://github.com/alexr/githubold/pull/57

    Co-authored-by: Mona Lisa Octocat <mona@example.com>
    """

    private static let commitFiles: [[String: Any]] = [
        ["filename": "githubold/githubold/Theme.swift", "status": "modified", "additions": 148, "deletions": 37],
        ["filename": "githubold/githubold/NightBar.swift", "status": "added", "additions": 64, "deletions": 0],
        ["filename": "githubold/githubold/RepoCell.swift", "status": "modified", "additions": 22, "deletions": 9],
        ["filename": "githubold/githubold/ListStateView.swift", "status": "modified", "additions": 31, "deletions": 4],
        ["filename": "githubold/githubold/OldTheme.swift", "status": "removed", "additions": 0, "deletions": 52],
        ["filename": "docs/screenshots/night.png", "status": "renamed",
         "previous_filename": "docs/night-preview.png", "additions": 0, "deletions": 0],
        ["filename": "README.md", "status": "modified", "additions": 6, "deletions": 2],
    ]

    /// GET /commits/{sha}: the history entry plus its totals and files.
    private static func commitDetail(_ wanted: String) -> [String: Any] {
        let i = commits.firstIndex { ($0["sha"] as? String) == wanted } ?? 0
        var d = commits[i]
        let files = Array(commitFiles.prefix(i == 0 ? commitFiles.count : 2 + i % 3))
        let add = files.reduce(0) { $0 + ($1["additions"] as? Int ?? 0) }
        let del = files.reduce(0) { $0 + ($1["deletions"] as? Int ?? 0) }
        d["stats"] = ["additions": add, "deletions": del, "total": add + del]
        d["files"] = files
        return d
    }

    private static let runs: [[String: Any]] = [
        ["status": "in_progress", "display_title": "Night theme: darken lists and bars", "head_branch": "main",
         "event": "push", "run_number": 214, "created_at": ago(240)],
        ["status": "completed", "conclusion": "success", "display_title": "Replace libcurl with URLSession on iOS 12",
         "head_branch": "main", "event": "push", "run_number": 213, "created_at": ago(5 * 3600)],
        ["status": "completed", "conclusion": "failure", "display_title": "Render the README header natively",
         "head_branch": "ios12", "event": "pull_request", "run_number": 212, "created_at": ago(20 * 3600)],
        ["status": "queued", "display_title": "Nightly build", "head_branch": "main",
         "event": "schedule", "run_number": 88, "created_at": ago(60)],
        ["status": "completed", "conclusion": "cancelled", "display_title": "Release v2.0.0",
         "head_branch": "v2.0.0", "event": "workflow_dispatch", "run_number": 12, "created_at": ago(3 * 86400)],
        ["status": "completed", "conclusion": "success", "display_title": "Issue threads: avatars and label chips",
         "head_branch": "main", "event": "push", "run_number": 211, "created_at": ago(50 * 3600)],
    ]

    private static let workflows: [[String: Any]] = [
        ["id": 4021, "name": "CI", "state": "active"],
        ["id": 4022, "name": "Release", "state": "active"],
        ["id": 4023, "name": "Nightly", "state": "disabled_manually"],
    ]

    private static let labels: [String: String] = [
        "bug": "d73a4a", "ui": "c5def5", "iOS 12": "0e8a16", "enhancement": "a2eeef",
        "good first issue": "7057ff", "network": "fbca04",
    ]

    private static func label(_ n: String) -> [String: Any] { return ["name": n, "color": labels[n] ?? "cccccc"] }

    private static let issueTable: [Int: (String, String, Bool, String, [String], Int, Double, Bool, Bool)] = [
        // title, author, isPR, state, labels, comments, updated, merged, draft
        42: ("README images don't load for private repositories", "mona", false, "open", ["bug", "network"], 3, 3600, false, false),
        44: ("Large titles collapse under the search bar on the Search tab", "octocat", false, "open", ["ui", "iOS 12"], 1, 7200, false, false),
        46: ("Add a diff viewer for pull requests", "alexr", false, "open", ["enhancement"], 6, 86400, false, false),
        48: ("Keychain error -34018 after re-signing", "hubot", false, "open", ["bug"], 0, 2 * 86400, false, false),
        49: ("Show the rate limit in the Profile footer", "alexr", false, "open", ["good first issue"], 2, 4 * 86400, false, false),
        57: ("Night theme for the whole app", "alexr", true, "open", ["ui", "iOS 12"], 2, 1800, false, false),
        58: ("Replace libcurl with URLSession on iOS 12", "alexr", true, "open", ["network"], 0, 5 * 3600, false, true),
        59: ("Swipe to mark notifications read", "mona", true, "open", ["enhancement"], 1, 3 * 86400, false, false),
        31: ("Crash when opening an empty repository", "octocat", false, "closed", ["bug"], 4, 9 * 86400, false, false),
        33: ("Token field hides the paste button on 3.5\" screens", "mona", false, "closed", ["ui"], 2, 12 * 86400, false, false),
        51: ("Cache avatars in memory", "mona", true, "closed", [], 1, 6 * 86400, true, false),
        52: ("Experiment: WKWebView on iOS 8", "hubot", true, "closed", [], 3, 20 * 86400, false, false),
    ]

    private static func issueJSON(_ n: Int) -> [String: Any] {
        let t = issueTable[n] ?? ("Issue \(n)", "alexr", false, "open", [], 0, 3600.0, false, false)
        var d: [String: Any] = [
            "number": n, "title": t.0, "state": t.3, "user": owner(t.1), "comments": t.5,
            "created_at": ago(t.6 + 3 * 86400), "updated_at": ago(t.6), "labels": t.4.map(label),
            "draft": t.8, "locked": false,
            "body_html": n == 57 ? prBody : issueBody,
        ]
        if t.2 {
            d["head"] = ["ref": n == 57 ? "feature/dark-mode" : "fix/\(n)"]
            d["base"] = ["ref": "main"]
            d["merged"] = t.7
            d["mergeable"] = true
            d["pull_request"] = ["merged_at": t.7 ? ago(t.6) as Any : NSNull()]
        }
        return d
    }

    private static func issueList(pulls: Bool, closed: Bool) -> [[String: Any]] {
        let keys = issueTable.keys.sorted { (issueTable[$0]!.6) < (issueTable[$1]!.6) }
        return keys.filter { k in
            let t = issueTable[k]!
            return (t.3 == "closed") == closed && (!pulls || t.2)
        }.map(issueJSON)
    }

    private static let issueBody = """
    <p>On a private repository the README renders, but every image inside it shows as a broken box.</p>
    <p>Steps:</p>
    <ol><li>Open a private repo whose README embeds <code>assets/screenshot.png</code></li>
    <li>Scroll to the image</li></ol>
    <p>The relative path is rewritten to <code>raw.githubusercontent.com</code>, which wants the token for private repos:</p>
    <pre><code>GET https://raw.githubusercontent.com/alexr/private/main/assets/screenshot.png
    → 404</code></pre>
    """

    private static let prBody = """
    <p>Night used to darken only the README, threads and code. This turns the bars, lists and
    cards dark too, since iOS 12 has no system dark mode.</p>
    <ul class="contains-task-list">
    <li class="task-list-item"><input type="checkbox" checked disabled> Lists and bars</li>
    <li class="task-list-item"><input type="checkbox" checked disabled> Settings swatches</li>
    <li class="task-list-item"><input type="checkbox" disabled> Launch screen</li>
    </ul>
    """

    private static func comment(_ login: String, _ html: String, _ minutesAgo: Double) -> [String: Any] {
        return ["user": owner(login), "created_at": ago(minutesAgo * 60), "body_html": html]
    }

    private static let comments: [[String: Any]] = [
        comment("alexr", "<p>Confirmed on the 5s. The image request goes out without the token, so GitHub answers 404 rather than 401.</p>", 300),
        comment("octocat", "<p>Could the app fetch those images itself with the token and hand them to the web view as files? The iOS 6 build already does that for every image.</p>", 120),
        comment("mona", "<p>That works 👍 Only for images under the repo, though: camo-proxied ones must not get the token.</p><pre><code>if url.host == \"raw.githubusercontent.com\" { /* add token */ }</code></pre>", 45),
    ]

    private static func notifications(all: Bool) -> [[String: Any]] {
        func n(_ id: String, _ title: String, _ type: String, _ number: Int?, _ repo: String, _ reason: String,
               _ unread: Bool, _ secs: Double) -> [String: Any] {
            var subject: [String: Any] = ["title": title, "type": type]
            if let number = number {
                subject["url"] = "https://api.github.com/repos/\(repo)/\(type == "PullRequest" ? "pulls" : "issues")/\(number)"
            }
            return ["id": id, "subject": subject, "repository": ["full_name": repo], "reason": reason,
                    "unread": unread, "updated_at": ago(secs)]
        }
        let list = [
            n("1", "Night theme for the whole app", "PullRequest", 57, "alexr/githubold", "review_requested", true, 900),
            n("2", "README images don't load for private repositories", "Issue", 42, "alexr/githubold", "comment", true, 2700),
            n("3", "v1.4.0", "Release", nil, "alexr/wa-bridge", "subscribed", true, 4 * 3600),
            n("4", "Bridge drops the socket after 24 h", "Issue", 88, "alexr/wa-bridge", "mention", false, 26 * 3600),
            n("5", "CI failed on ios12", "CheckSuite", nil, "alexr/githubold", "ci_activity", false, 30 * 3600),
            n("6", "Swipe to mark notifications read", "PullRequest", 59, "alexr/githubold", "author", false, 3 * 86400),
        ]
        return all ? list : list.filter { ($0["unread"] as? Bool) == true }
    }
}
