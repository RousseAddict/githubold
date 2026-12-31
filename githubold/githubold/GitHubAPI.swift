import Foundation

enum GitHubError: Error, LocalizedError {
    case notAuthenticated
    case badCredentials
    case rateLimited(resetAt: Date?)
    case forbidden(String)
    case notFound
    case http(Int, String)
    case badJSON
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return "Not signed in."
        case .badCredentials:   return "Token rejected. It may be expired or revoked."
        case .rateLimited(let reset):
            if let r = reset {
                let mins = max(1, Int(r.timeIntervalSinceNow / 60))
                return "Rate limit reached. Try again in about \(mins) min."
            }
            return "Rate limit reached."
        case .forbidden(let m): return m.isEmpty ? "Forbidden." : m
        case .notFound:         return "Not found."
        case .http(let c, let m): return m.isEmpty ? "HTTP \(c)" : m
        case .badJSON:          return "Unexpected response from GitHub."
        case .transport(let e): return e.localizedDescription
        }
    }
}

enum GitHubAPI {

    static let base = "https://api.github.com"

    /// Pinning the API version keeps GitHub from silently changing response shapes.
    private static let apiVersion = "2022-11-28"

    /// Most recent rate-limit reading, for display in Settings.
    private(set) static var rateRemaining: Int?
    private(set) static var rateReset: Date?

    // MARK: - Core request

    /// `accept` selects the media type: the default JSON, or
    /// "application/vnd.github.html" to have GitHub server-render markdown for us.
    /// `useCache` enables conditional GETs (ETag) — free on the rate limit when unchanged.
    static func request(path: String,
                        method: HTTPClient.Method = .get,
                        accept: String = "application/vnd.github+json",
                        body: Data? = nil,
                        useCache: Bool = true,
                        completion: @escaping (Result<(Data, Int), GitHubError>) -> Void) {
        requestWithHeaders(path: path, method: method, accept: accept, body: body, useCache: useCache) {
            completion($0.map { ($0.data, $0.status) })
        }
    }

    /// `request`, plus the response headers (names lowercased) for the few callers that
    /// read one, such as `Link`. On a 304 they are the 304's headers, not the cached ones.
    static func requestWithHeaders(path: String,
                                   method: HTTPClient.Method = .get,
                                   accept: String = "application/vnd.github+json",
                                   body: Data? = nil,
                                   useCache: Bool = true,
                                   completion: @escaping (Result<(data: Data, status: Int, headers: [String: String]), GitHubError>) -> Void) {

        CrashLogger.breadcrumb("api: \(method.rawValue) \(path)")
        let urlString = path.hasPrefix("http") ? path : base + path
        guard let url = URL(string: urlString) else {
            completion(.failure(.http(0, "Bad URL"))); return
        }
        guard let token = Demo.isOn ? "demo" : Keychain.loadToken() else {
            completion(.failure(.notAuthenticated)); return
        }

        var headers = [
            "Authorization":        "Bearer \(token)",
            "Accept":               accept,
            "X-GitHub-Api-Version": apiVersion,
        ]

        // A body-less PUT still needs "Content-Length: 0"; HTTPClient sends an empty body
        // for that, since URLSession owns the Content-Length header.
        if body != nil { headers["Content-Type"] = "application/json" }

        // Conditional GET. Only meaningful for reads.
        let cached = (useCache && method == .get) ? ResponseCache.shared.load(urlString) : nil
        if let cached = cached { headers["If-None-Match"] = cached.etag }

        HTTPClient.request(url: url, method: method, headers: headers, body: body) { resp, err in
            if let err = err { completion(.failure(.transport(err))); return }
            guard let resp = resp else { completion(.failure(.badJSON)); return }

            if let r = resp.rateLimitRemaining { rateRemaining = r }
            if let r = resp.rateLimitReset     { rateReset = r }

            switch resp.statusCode {
            case 200, 201, 202, 204:
                if method == .get, let etag = resp.etag, !resp.data.isEmpty {
                    ResponseCache.shared.store(url: urlString, etag: etag, body: resp.data)
                }
                completion(.success((resp.data, resp.statusCode, resp.headers)))

            case 304:
                // Not modified — serve the cached body. Costs no rate-limit quota.
                if let cached = cached {
                    completion(.success((cached.body, 200, resp.headers)))
                } else {
                    completion(.failure(.http(304, "Not modified but nothing cached")))
                }

            case 401:
                completion(.failure(.badCredentials))

            case 403, 429:
                // 403 is overloaded: primary rate limit, secondary limit, or genuine denial.
                if resp.rateLimitRemaining == 0 {
                    completion(.failure(.rateLimited(resetAt: resp.rateLimitReset)))
                } else if resp.retryAfter != nil {
                    completion(.failure(.rateLimited(resetAt: resp.retryAfter.map { Date().addingTimeInterval($0) })))
                } else {
                    completion(.failure(.forbidden(message(from: resp.data))))
                }

            case 404:
                completion(.failure(.notFound))

            default:
                completion(.failure(.http(resp.statusCode, message(from: resp.data))))
            }
        }
    }

    /// GitHub error bodies carry a human-readable "message".
    private static func message(from data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = obj as? [String: Any],
              let msg = dict["message"] as? String
        else { return "" }
        return msg
    }

    // MARK: - JSON helpers

    private static func requestJSONArray(_ path: String,
                                         accept: String = "application/vnd.github+json",
                                         completion: @escaping (Result<[[String: Any]], GitHubError>) -> Void) {
        request(path: path, accept: accept) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let (data, _)):
                guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
                      let arr = obj as? [[String: Any]]
                else { completion(.failure(.badJSON)); return }
                completion(.success(arr))
            }
        }
    }

    private static func requestJSONObject(_ path: String,
                                          accept: String = "application/vnd.github+json",
                                          completion: @escaping (Result<[String: Any], GitHubError>) -> Void) {
        request(path: path, accept: accept) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let (data, _)):
                guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
                      let dict = obj as? [String: Any]
                else { completion(.failure(.badJSON)); return }
                completion(.success(dict))
            }
        }
    }

    // MARK: - Endpoints

    static func currentUser(completion: @escaping (Result<User, GitHubError>) -> Void) {
        requestJSONObject("/user") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let d):
                guard let u = User(json: d) else { completion(.failure(.badJSON)); return }
                completion(.success(u))
            }
        }
    }

    static func user(_ login: String, completion: @escaping (Result<User, GitHubError>) -> Void) {
        requestJSONObject("/users/\(Util.escapePathSegment(login))") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let d):
                guard let u = User(json: d) else { completion(.failure(.badJSON)); return }
                completion(.success(u))
            }
        }
    }

    /// The signed-in user's repos, newest activity first. Includes private repos.
    static func myRepos(page: Int = 1, perPage: Int = 30,
                        completion: @escaping (Result<[Repo], GitHubError>) -> Void) {
        requestJSONArray("/user/repos?sort=pushed&per_page=\(perPage)&page=\(page)") { result in
            completion(result.map { $0.compactMap(Repo.init(json:)) })
        }
    }

    static func starredRepos(page: Int = 1, perPage: Int = 30,
                             completion: @escaping (Result<[Repo], GitHubError>) -> Void) {
        requestJSONArray("/user/starred?per_page=\(perPage)&page=\(page)") { result in
            completion(result.map { $0.compactMap(Repo.init(json:)) })
        }
    }

    static func searchRepos(_ query: String, page: Int = 1, perPage: Int = 30,
                            completion: @escaping (Result<[Repo], GitHubError>) -> Void) {
        let q = Util.escapePathSegment(query)
        guard !q.isEmpty else { completion(.success([])); return }
        requestJSONObject("/search/repositories?q=\(q)&per_page=\(perPage)&page=\(page)") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let d):
                guard let items = d["items"] as? [[String: Any]] else {
                    completion(.failure(.badJSON)); return
                }
                completion(.success(items.compactMap(Repo.init(json:))))
            }
        }
    }

    static func repo(_ fullName: String, completion: @escaping (Result<Repo, GitHubError>) -> Void) {
        requestJSONObject("/repos/\(fullName)") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let d):
                guard let r = Repo(json: d) else { completion(.failure(.badJSON)); return }
                completion(.success(r))
            }
        }
    }

    /// README as server-rendered HTML. Using the .html media type means GitHub does the
    /// markdown rendering, so the app needs no markdown parser and no extra API call.
    static func readmeHTML(_ fullName: String,
                           completion: @escaping (Result<String, GitHubError>) -> Void) {
        request(path: "/repos/\(fullName)/readme", accept: "application/vnd.github.html") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let (data, _)):
                completion(.success(String(data: data, encoding: .utf8) ?? ""))
            }
        }
    }

    /// Directory listing. `path` empty = repo root.
    static func contents(_ fullName: String, path: String = "", ref: String? = nil,
                         completion: @escaping (Result<[TreeEntry], GitHubError>) -> Void) {
        var p = "/repos/\(fullName)/contents/\(Util.escapePath(path))"
        if let ref = ref { p += "?ref=\(Util.escapePathSegment(ref))" }
        requestJSONArray(p) { result in
            completion(result.map { entries in
                entries.compactMap(TreeEntry.init(json:))
                    // Directories first, then alphabetical — matches github.com.
                    .sorted { a, b in
                        if a.isDir != b.isDir { return a.isDir }
                        return a.name.lowercased() < b.name.lowercased()
                    }
            })
        }
    }

    /// Raw file bytes.
    ///
    /// The `.raw` media type makes GitHub return the file itself instead of a JSON
    /// envelope carrying base64 content, which is about a third smaller on the wire.
    static func fileRaw(_ fullName: String, path: String, ref: String? = nil,
                        completion: @escaping (Result<Data, GitHubError>) -> Void) {
        var p = "/repos/\(fullName)/contents/\(Util.escapePath(path))"
        if let ref = ref { p += "?ref=\(Util.escapePathSegment(ref))" }
        request(path: p, accept: "application/vnd.github.raw") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let (data, _)): completion(.success(data))
            }
        }
    }

    // MARK: - Refs & history

    enum RefKind: String { case branches, tags }

    /// Branches or tags. One page of 100 and no paging on purpose: the picker is a flat
    /// list, and a repo with more than 100 branches is not one anybody browses by scrolling.
    static func refs(_ fullName: String, kind: RefKind,
                     completion: @escaping (Result<[GitRef], GitHubError>) -> Void) {
        requestJSONArray("/repos/\(fullName)/\(kind.rawValue)?per_page=100") { result in
            completion(result.map { $0.compactMap(GitRef.init(json:)) })
        }
    }

    /// Commit history for a ref. Unlike /issues, a short page here really does mean the
    /// end of the list — nothing is filtered client-side.
    static func commits(_ fullName: String, ref: String? = nil,
                        page: Int = 1, perPage: Int = 30,
                        completion: @escaping (Result<[Commit], GitHubError>) -> Void) {
        var p = "/repos/\(fullName)/commits?per_page=\(perPage)&page=\(page)"
        if let ref = ref { p += "&sha=\(Util.escapePathSegment(ref))" }
        requestJSONArray(p) { result in
            completion(result.map { $0.compactMap(Commit.init(json:)) })
        }
    }

    /// How many commits `ref` has, for the repo screen. GitHub has no such field, so it
    /// comes from `itemCount`. An empty repo answers 409, which comes back as a failure.
    static func commitCount(_ fullName: String, ref: String,
                            completion: @escaping (Result<Int, GitHubError>) -> Void) {
        itemCount("/repos/\(fullName)/commits?sha=\(Util.escapePathSegment(ref))", completion: completion)
    }

    /// Open pull requests, drafts included. The repo's `open_issues_count` counts them too
    /// (to GitHub a pull request is an issue), so the repo screen subtracts this number to
    /// show real issues.
    static func openPullCount(_ fullName: String,
                              completion: @escaping (Result<Int, GitHubError>) -> Void) {
        itemCount("/repos/\(fullName)/pulls?state=open", completion: completion)
    }

    /// How many items a list endpoint has: ask for one item per page, and the page number
    /// of the `rel="last"` link is the total. About 3 KB and one request of quota. Never
    /// cached: the count lives in a header, and a 304 would bring back the body without it.
    private static func itemCount(_ path: String,
                                  completion: @escaping (Result<Int, GitHubError>) -> Void) {
        requestWithHeaders(path: path + "&per_page=1", useCache: false) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let r):
                if let last = lastPage(fromLink: r.headers["link"]) {
                    completion(.success(last))
                } else {
                    // No Link header: everything fit on this one-item page.
                    let arr = (try? JSONSerialization.jsonObject(with: r.data, options: [])) as? [Any]
                    guard let items = arr else { completion(.failure(.badJSON)); return }
                    completion(.success(items.count))
                }
            }
        }
    }

    /// The `page` of the `rel="last"` entry in a `Link` header:
    /// `<https://api.github.com/...&page=2>; rel="next", <https://api.github.com/...&page=1234>; rel="last"`.
    static func lastPage(fromLink link: String?) -> Int? {
        guard let link = link else { return nil }
        for part in link.components(separatedBy: ",") where part.contains("rel=\"last\"") {
            guard let open = part.firstIndex(of: "<"), let close = part.firstIndex(of: ">"), open < close,
                  let comps = URLComponents(string: String(part[part.index(after: open)..<close])),
                  let page = comps.queryItems?.first(where: { $0.name == "page" })?.value
            else { return nil }
            return Int(page)
        }
        return nil
    }

    /// How many changed files the commit screen asks for. Every file comes with its patch,
    /// which this app never shows and GitHub has no way to leave out: 50 files of a big
    /// commit already weigh about half a megabyte. GitHub pages the files on this
    /// endpoint; the totals in `stats` still cover the whole commit.
    static let commitFilesPerPage = 50

    /// One commit with its line totals and its first `commitFilesPerPage` changed files.
    /// A commit never changes, so with the ETag cache a second visit costs no quota.
    static func commit(_ fullName: String, sha: String,
                       completion: @escaping (Result<CommitDetail, GitHubError>) -> Void) {
        let p = "/repos/\(fullName)/commits/\(Util.escapePathSegment(sha))?per_page=\(commitFilesPerPage)"
        requestJSONObject(p) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let d):
                guard let c = CommitDetail(json: d) else { completion(.failure(.badJSON)); return }
                completion(.success(c))
            }
        }
    }

    // MARK: - Actions

    /// Recent workflow runs, newest first.
    ///
    /// Reading these needs `actions:read`, which a classic PAT's `repo` scope already
    /// covers — so no extra scope to ask the user for. Repos with Actions switched off
    /// answer 404 rather than an empty list, and repos that simply never ran anything
    /// answer 200 with `total_count: 0`; both mean "nothing to show" to a caller.
    static func workflowRuns(_ fullName: String, page: Int = 1, perPage: Int = 30,
                             completion: @escaping (Result<[WorkflowRun], GitHubError>) -> Void) {
        let p = "/repos/\(fullName)/actions/runs?per_page=\(perPage)&page=\(page)"
        requestJSONObject(p) { result in
            switch result {
            case .failure(.notFound): completion(.success([]))
            case .failure(let e):     completion(.failure(e))
            case .success(let d):
                // Unlike the list endpoints this one wraps its array in an envelope.
                guard let arr = d["workflow_runs"] as? [[String: Any]] else {
                    completion(.failure(.badJSON)); return
                }
                completion(.success(arr.compactMap(WorkflowRun.init(json:))))
            }
        }
    }

    /// The repo's workflow definitions. One page of 100 and no paging — a repo with more
    /// than 100 workflows is not one anybody picks from a list.
    static func workflows(_ fullName: String,
                          completion: @escaping (Result<[Workflow], GitHubError>) -> Void) {
        requestJSONObject("/repos/\(fullName)/actions/workflows?per_page=100") { result in
            switch result {
            case .failure(.notFound): completion(.success([]))
            case .failure(let e):     completion(.failure(e))
            case .success(let d):
                guard let arr = d["workflows"] as? [[String: Any]] else {
                    completion(.failure(.badJSON)); return
                }
                completion(.success(arr.compactMap(Workflow.init(json:))))
            }
        }
    }

    /// Manually starts a workflow against `ref`. GitHub answers 204 and queues the run, so
    /// it will not be in the runs list on the very next GET.
    ///
    /// Needs `actions:write`, which a classic PAT's `repo` scope covers. A workflow with no
    /// `on: workflow_dispatch` trigger answers 422, which `request` already forwards as
    /// `.http(422, message)` carrying GitHub's own wording — clearer than anything invented
    /// here, and the only way to find out short of parsing the YAML.
    static func dispatchWorkflow(_ fullName: String, workflowID: Int64, ref: String,
                                 completion: @escaping (Result<Void, GitHubError>) -> Void) {
        guard let data = jsonBody(["ref": ref]) else {
            completion(.failure(.badJSON)); return
        }
        request(path: "/repos/\(fullName)/actions/workflows/\(workflowID)/dispatches",
                method: .post, body: data, useCache: false) { result in
            completion(result.map { _ in () })
        }
    }

    // MARK: - Issues & pull requests

    enum IssueKind { case issues, pulls }
    enum IssueState: String { case open, closed }

    /// The .full media type adds body_html to each object, so GitHub renders the markdown
    /// and the app needs no markdown parser. Only worth the extra bytes on detail views.
    private static let fullJSON = "application/vnd.github.full+json"

    static func issues(_ fullName: String, kind: IssueKind, state: IssueState,
                       page: Int = 1, perPage: Int = 30,
                       completion: @escaping (Result<[Issue], GitHubError>) -> Void) {
        let endpoint = kind == .pulls ? "pulls" : "issues"
        let p = "/repos/\(fullName)/\(endpoint)?state=\(state.rawValue)"
            + "&sort=updated&direction=desc&per_page=\(perPage)&page=\(page)"
        requestJSONArray(p) { result in
            completion(result.map { arr in
                arr.compactMap(Issue.init(json:))
                    // /issues returns pull requests mixed in with no way to exclude them
                    // server-side, so the Issues tab has to drop them here.
                    .filter { kind == .pulls || !$0.isPullRequest }
            })
        }
    }

    /// PRs go through /pulls so that `merged` and `draft` come back — /issues/N omits both.
    static func issue(_ fullName: String, number: Int, kind: IssueKind,
                      completion: @escaping (Result<Issue, GitHubError>) -> Void) {
        let endpoint = kind == .pulls ? "pulls" : "issues"
        requestJSONObject("/repos/\(fullName)/\(endpoint)/\(number)", accept: fullJSON) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let d):
                guard let i = Issue(json: d) else { completion(.failure(.badJSON)); return }
                completion(.success(i))
            }
        }
    }

    /// The conversation thread. Always the /issues path — for a PR this is the discussion,
    /// as opposed to /pulls/N/comments which is inline review comments on the diff.
    static func issueComments(_ fullName: String, number: Int, page: Int = 1, perPage: Int = 100,
                              completion: @escaping (Result<[Comment], GitHubError>) -> Void) {
        let p = "/repos/\(fullName)/issues/\(number)/comments?per_page=\(perPage)&page=\(page)"
        requestJSONArray(p, accept: fullJSON) { result in
            completion(result.map { $0.map(Comment.init(json:)) })
        }
    }

    // MARK: - Notifications

    /// The inbox. `all: false` is unread only, which is what the endpoint defaults to.
    ///
    /// One page of 50 and no paging: GitHub only keeps notifications for threads you are
    /// still subscribed to, so this list is short by construction — and anyone with more
    /// than 50 unread is going to use "Mark all read", not scroll.
    ///
    /// Left on the ETag cache deliberately. GitHub asks clients to poll this endpoint
    /// conditionally, and a 304 costs no rate-limit quota; marking a thread read changes
    /// the ETag, so the next fetch still returns fresh data.
    static func notifications(all: Bool,
                              completion: @escaping (Result<[NotificationItem], GitHubError>) -> Void) {
        requestJSONArray("/notifications?all=\(all ? "true" : "false")&per_page=50") { result in
            completion(result.map { $0.compactMap(NotificationItem.init(json:)) })
        }
    }

    static func markThreadRead(_ threadID: String,
                               completion: @escaping (Result<Void, GitHubError>) -> Void) {
        request(path: "/notifications/threads/\(threadID)", method: .patch, useCache: false) { result in
            completion(result.map { _ in () })
        }
    }

    /// Marks everything read. GitHub answers 202 (queued) — the change is not necessarily
    /// visible on the very next GET, so the caller clears the list locally.
    static func markAllRead(completion: @escaping (Result<Void, GitHubError>) -> Void) {
        request(path: "/notifications", method: .put, useCache: false) { result in
            completion(result.map { _ in () })
        }
    }

    // MARK: - Write actions

    /// Whether the signed-in user has starred the repo. GitHub answers 204 when starred
    /// and 404 when not, with no body either way — so `notFound` here is a valid answer,
    /// not an error. Never cached: a stale ETag would show the wrong button.
    static func isStarred(_ fullName: String,
                          completion: @escaping (Result<Bool, GitHubError>) -> Void) {
        request(path: "/user/starred/\(fullName)", useCache: false) { result in
            switch result {
            case .success:            completion(.success(true))
            case .failure(.notFound): completion(.success(false))
            case .failure(let e):     completion(.failure(e))
            }
        }
    }

    static func setStarred(_ fullName: String, starred: Bool,
                           completion: @escaping (Result<Void, GitHubError>) -> Void) {
        request(path: "/user/starred/\(fullName)",
                method: starred ? .put : .delete, useCache: false) { result in
            completion(result.map { _ in () })
        }
    }

    /// Posts to /issues/N/comments for pull requests too — that is the conversation
    /// thread; /pulls/N/comments would attach an inline review comment to the diff.
    /// The .full media type on the response means the new comment comes back with
    /// body_html already rendered, so the thread can be redrawn without a refetch.
    static func addComment(_ fullName: String, number: Int, body: String,
                           completion: @escaping (Result<Comment, GitHubError>) -> Void) {
        guard let data = jsonBody(["body": body]) else {
            completion(.failure(.badJSON)); return
        }
        request(path: "/repos/\(fullName)/issues/\(number)/comments",
                method: .post, accept: fullJSON, body: data, useCache: false) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let (data, _)):
                guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
                      let dict = obj as? [String: Any]
                else { completion(.failure(.badJSON)); return }
                completion(.success(Comment(json: dict)))
            }
        }
    }

    /// Close or reopen. Always the /issues path — PATCH /pulls/N would also work for a PR
    /// but /issues/N is the one endpoint that handles both kinds identically.
    static func setIssueState(_ fullName: String, number: Int, state: IssueState,
                              completion: @escaping (Result<Issue, GitHubError>) -> Void) {
        guard let data = jsonBody(["state": state.rawValue]) else {
            completion(.failure(.badJSON)); return
        }
        request(path: "/repos/\(fullName)/issues/\(number)",
                method: .patch, accept: fullJSON, body: data, useCache: false) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let (data, _)):
                guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
                      let dict = obj as? [String: Any],
                      let i = Issue(json: dict)
                else { completion(.failure(.badJSON)); return }
                completion(.success(i))
            }
        }
    }

    enum MergeMethod: String { case merge, squash, rebase }

    /// Merges a pull request.
    ///
    /// The interesting failures all arrive as plain HTTP codes carrying GitHub's own
    /// explanation, which `request` already forwards as `.http(code, message)`:
    /// 405 when the PR is not mergeable, 409 when the head moved since `mergeable` was
    /// computed. Neither is worth a bespoke error case — the server's wording is better
    /// than anything invented here.
    static func mergePullRequest(_ fullName: String, number: Int, method: MergeMethod,
                                 completion: @escaping (Result<Void, GitHubError>) -> Void) {
        guard let data = jsonBody(["merge_method": method.rawValue]) else {
            completion(.failure(.badJSON)); return
        }
        request(path: "/repos/\(fullName)/pulls/\(number)/merge",
                method: .put, body: data, useCache: false) { result in
            completion(result.map { _ in () })
        }
    }

    private static func jsonBody(_ dict: [String: Any]) -> Data? {
        return try? JSONSerialization.data(withJSONObject: dict, options: [])
    }
}
