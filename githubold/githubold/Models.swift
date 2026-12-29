import Foundation

// Models are hand-parsed from NSJSONSerialization dictionaries rather than Codable, as
// in the iOS 6 build this branch comes from (and its sibling projects).

// NOTE ON IDs: the iOS 6 build had an armv7 slice, where `Int` is 32-bit, and Swift's
// NSNumber-to-Int cast is value-preserving — `json["id"] as? Int` returns nil for any
// value past 2_147_483_647. GitHub's issue-comment IDs crossed that in 2023, so guarding
// an init on an `id` silently discards every recent object on a 32-bit device. None of
// these models needs an id, so none of them parses one. If one ever does, read it as
// `(json["id"] as? NSNumber)?.int64Value`, never `as? Int`.

struct Repo {
    let name: String
    let fullName: String
    let ownerLogin: String
    let ownerAvatarURL: String?
    let description: String?
    let language: String?
    let stars: Int
    let forks: Int
    let openIssues: Int
    let isPrivate: Bool
    let isFork: Bool
    let isArchived: Bool
    let defaultBranch: String
    let pushedAt: Date?

    init?(json: [String: Any]) {
        guard let name = json["name"] as? String,
              let fullName = json["full_name"] as? String
        else { return nil }
        self.name = name
        self.fullName = fullName
        let owner = json["owner"] as? [String: Any]
        self.ownerLogin = (owner?["login"] as? String) ?? ""
        self.ownerAvatarURL = owner?["avatar_url"] as? String
        // GitHub sends JSON null for absent strings, which bridges to NSNull, not nil.
        self.description = json["description"] as? String
        self.language = json["language"] as? String
        self.stars = (json["stargazers_count"] as? Int) ?? 0
        self.forks = (json["forks_count"] as? Int) ?? 0
        self.openIssues = (json["open_issues_count"] as? Int) ?? 0
        self.isPrivate = (json["private"] as? Bool) ?? false
        self.isFork = (json["fork"] as? Bool) ?? false
        self.isArchived = (json["archived"] as? Bool) ?? false
        self.defaultBranch = (json["default_branch"] as? String) ?? "main"
        self.pushedAt = Util.date(from: json["pushed_at"] as? String)
    }
}

struct User {
    let login: String
    let name: String?
    let avatarURL: String?
    let bio: String?
    let company: String?
    let location: String?
    let publicRepos: Int
    let followers: Int
    let following: Int

    init?(json: [String: Any]) {
        guard let login = json["login"] as? String else { return nil }
        self.login = login
        self.name = json["name"] as? String
        self.avatarURL = json["avatar_url"] as? String
        self.bio = json["bio"] as? String
        self.company = json["company"] as? String
        self.location = json["location"] as? String
        self.publicRepos = (json["public_repos"] as? Int) ?? 0
        self.followers = (json["followers"] as? Int) ?? 0
        self.following = (json["following"] as? Int) ?? 0
    }
}

/// One entry from the repo contents API. `type` is "file", "dir", "symlink" or "submodule".
struct TreeEntry {
    let name: String
    let path: String
    let type: String
    let size: Int
    let downloadURL: String?

    var isDir: Bool { return type == "dir" }

    init?(json: [String: Any]) {
        guard let name = json["name"] as? String,
              let path = json["path"] as? String,
              let type = json["type"] as? String
        else { return nil }
        self.name = name
        self.path = path
        self.type = type
        self.size = (json["size"] as? Int) ?? 0
        self.downloadURL = json["download_url"] as? String
    }
}

/// A branch or a tag. One model for both: /branches and /tags return the same
/// `{name, commit: {sha}}` shape, and the picker treats them identically.
struct GitRef {
    let name: String
    let sha: String

    init?(json: [String: Any]) {
        guard let name = json["name"] as? String else { return nil }
        self.name = name
        self.sha = ((json["commit"] as? [String: Any])?["sha"] as? String) ?? ""
    }
}

/// One entry of the commit history.
///
/// The history endpoint already carries the whole message, both identities, the signature
/// check and the parents, so the commit screen has all of that on screen before its own
/// request (for the changed files) comes back.
struct Commit {
    let sha: String
    /// The whole message: subject, blank line, body, trailers.
    let message: String
    /// The subject line, the only part a row shows.
    let title: String
    /// Everything after the subject, as written. Empty for a one-line message.
    let body: String

    /// The GitHub login when the commit's email belongs to an account, else the git name.
    let authorName: String
    /// The name in the commit itself, whatever account it maps to.
    let authorGitName: String
    let authorLogin: String?
    let authorAvatarURL: String?
    /// When it was authored, which survives rebases and amends.
    let date: Date?

    let committerGitName: String
    let committerLogin: String?
    let committerAvatarURL: String?
    let committedAt: Date?

    let parents: [String]
    let isVerified: Bool
    /// GitHub's word for the signature check: "valid", "unsigned", "unknown_key", ...
    let verificationReason: String
    let htmlURL: String?
    let commentCount: Int

    var shortSHA: String { return String(sha.prefix(7)) }
    var isSigned: Bool { return !verificationReason.isEmpty && verificationReason != "unsigned" }

    /// Someone other than the author made the commit: a rebase or cherry-pick by another
    /// person, or GitHub itself for a merge or an edit done on the website.
    var committedBySomeoneElse: Bool {
        if let a = authorLogin, let c = committerLogin { return a != c }
        return authorGitName != committerGitName
    }

    /// Names from the "Co-authored-by: Name <email>" trailers GitHub uses for pairing and
    /// for squashed pull requests, in order, without the author.
    var coAuthors: [String] {
        var names: [String] = []
        for line in message.components(separatedBy: "\n") {
            let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard l.lowercased().hasPrefix("co-authored-by:") else { continue }
            let value = l.dropFirst("co-authored-by:".count)
            let name = (value.components(separatedBy: "<").first ?? "")
                .trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, name != authorGitName, !names.contains(name) { names.append(name) }
        }
        return names
    }

    init?(json: [String: Any]) {
        guard let sha = json["sha"] as? String,
              let commit = json["commit"] as? [String: Any]
        else { return nil }
        self.sha = sha

        let message = (commit["message"] as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n")
        self.message = message
        var lines = message.components(separatedBy: "\n")
        self.title = lines.isEmpty ? "" : lines.removeFirst()
        self.body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)

        // The top-level "author" / "committer" are GitHub accounts and are null when the
        // commit's email matches no user, so the git-level names inside "commit" are the
        // reliable ones.
        let gitAuthor = commit["author"] as? [String: Any]
        let account = json["author"] as? [String: Any]
        self.authorGitName = (gitAuthor?["name"] as? String) ?? ""
        self.authorLogin = account?["login"] as? String
        self.authorAvatarURL = account?["avatar_url"] as? String
        self.authorName = authorLogin ?? authorGitName
        self.date = Util.date(from: gitAuthor?["date"] as? String)

        let gitCommitter = commit["committer"] as? [String: Any]
        let committerAccount = json["committer"] as? [String: Any]
        self.committerGitName = (gitCommitter?["name"] as? String) ?? ""
        self.committerLogin = committerAccount?["login"] as? String
        self.committerAvatarURL = committerAccount?["avatar_url"] as? String
        self.committedAt = Util.date(from: gitCommitter?["date"] as? String)

        self.parents = ((json["parents"] as? [[String: Any]]) ?? []).compactMap { $0["sha"] as? String }
        let verification = commit["verification"] as? [String: Any]
        self.isVerified = (verification?["verified"] as? Bool) ?? false
        self.verificationReason = (verification?["reason"] as? String) ?? ""
        self.htmlURL = json["html_url"] as? String
        self.commentCount = (commit["comment_count"] as? NSNumber)?.intValue ?? 0
    }

    /// The body rewrapped for a phone.
    ///
    /// Git messages are hard-wrapped around 72 columns, which on a 320-point screen leaves
    /// every other line a stub. A line is joined back onto the one before it only when that
    /// break was the wrap: the line before ran long (50+ characters), and this one does not
    /// start a list item, is not a trailer ("Signed-off-by: …") and is not code (fenced, or
    /// indented outside a list item). A list item's indented continuation lines join the
    /// item. Anything else keeps its line break, so a misjudged break only costs a stub.
    static func reflow(_ text: String) -> String {
        var out: [String] = []
        var inFence = false
        var inList = false          // the last output line is a list item
        var joinable = false        // the next line may continue the last output line

        for raw in text.components(separatedBy: "\n") {
            var line = raw
            while let last = line.last, last == " " || last == "\t" || last == "\r" { line.removeLast() }
            let stripped = line.trimmingCharacters(in: .whitespaces)

            if stripped.hasPrefix("```") { inFence = !inFence }
            if stripped.isEmpty || inFence || stripped.hasPrefix("```") {
                out.append(line)
                inList = false
                joinable = false
                continue
            }

            let indent = line.prefix(while: { $0 == " " || $0 == "\t" })
                .reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let startsItem = listMarker(stripped) != nil
            let isCode = indent >= 4 && !inList && !startsItem
            let continues = joinable && !startsItem && !isTrailer(stripped) && !isCode
                && (indent == 0 || inList)

            if continues, let last = out.popLast() {
                out.append(last + " " + stripped)
            } else {
                out.append(line)
                if startsItem { inList = true } else if indent == 0 { inList = false }
            }
            joinable = !isCode && line.count >= 50
        }
        return out.joined(separator: "\n")
    }

    /// The marker and its space when `s` (without its indentation) starts a list item:
    /// "- ", "* ", "+ ", "• ", "1. ", "12) ".
    static func listMarker(_ s: String) -> String? {
        let chars = Array(s)
        guard let first = chars.first else { return nil }
        if "-*+•".contains(first) { return chars.count > 1 && chars[1] == " " ? String(chars[0...1]) : nil }
        var i = 0
        while i < chars.count, i < 3, chars[i].isASCII, chars[i].isNumber { i += 1 }
        guard i > 0, i + 1 < chars.count, chars[i] == "." || chars[i] == ")", chars[i + 1] == " " else { return nil }
        return String(chars[0...(i + 1)])
    }

    /// "Signed-off-by: …", "Co-authored-by: …", "Fixes: …": one word, a colon, a value.
    private static func isTrailer(_ s: String) -> Bool {
        guard let colon = s.firstIndex(of: ":"), colon != s.startIndex else { return false }
        let key = s[s.startIndex..<colon]
        guard key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
              key.first?.isLetter == true else { return false }
        let after = s.index(after: colon)
        return after < s.endIndex && s[after] == " "
    }
}

/// One file in a commit's diff.
struct CommitFile {
    let filename: String
    /// Set for a rename (or copy): the path it had before.
    let previousFilename: String?
    /// "added", "removed", "modified", "renamed", "copied", "changed" or "unchanged".
    let status: String
    let additions: Int
    let deletions: Int

    init?(json: [String: Any]) {
        guard let filename = json["filename"] as? String else { return nil }
        self.filename = filename
        self.previousFilename = json["previous_filename"] as? String
        self.status = (json["status"] as? String) ?? "modified"
        self.additions = (json["additions"] as? NSNumber)?.intValue ?? 0
        self.deletions = (json["deletions"] as? NSNumber)?.intValue ?? 0
    }
}

/// One commit as GET /commits/{sha} returns it: the history entry's fields, the line
/// totals, and the first page of changed files.
struct CommitDetail {
    let commit: Commit
    /// Totals over the whole commit, not just the files listed.
    let additions: Int
    let deletions: Int
    let files: [CommitFile]

    init?(json: [String: Any]) {
        guard let commit = Commit(json: json) else { return nil }
        self.commit = commit
        let stats = json["stats"] as? [String: Any]
        self.additions = (stats?["additions"] as? NSNumber)?.intValue ?? 0
        self.deletions = (stats?["deletions"] as? NSNumber)?.intValue ?? 0
        self.files = ((json["files"] as? [[String: Any]]) ?? []).compactMap(CommitFile.init(json:))
    }
}

/// One GitHub Actions workflow run.
///
/// `status` is where the run is (queued / in_progress / completed / waiting …) and
/// `conclusion` is how it ended — null until it has. `outcome` collapses the pair into the
/// one word a row actually wants to show.
///
/// Run ids here are past 3.3e10, well beyond a 32-bit `Int`; see the note at the top of
/// this file. Nothing needs them, so nothing parses them.
struct WorkflowRun {
    let name: String
    let status: String
    let conclusion: String?
    let branch: String
    let event: String
    let runNumber: Int
    let createdAt: Date?

    var isFinished: Bool { return status == "completed" }

    /// The one word a row shows for where the run is or how it ended.
    var outcome: String {
        guard isFinished else { return status == "queued" ? "queued" : "running" }
        return conclusion ?? "done"
    }

    init?(json: [String: Any]) {
        guard let status = json["status"] as? String else { return nil }
        self.status = status
        self.conclusion = json["conclusion"] as? String

        // `display_title` is the commit subject that triggered the run and is the more
        // useful label; `name` is the workflow's own name and is the fallback.
        self.name = (json["display_title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (json["name"] as? String) ?? "Workflow run"

        self.branch = (json["head_branch"] as? String) ?? ""
        self.event = (json["event"] as? String) ?? ""
        // Run numbers are per-workflow counters and stay small, but they arrive as
        // NSNumber like everything else — read as Int64 and clamp rather than risk the
        // 32-bit cast returning nil on a long-lived repo.
        let n = (json["run_number"] as? NSNumber)?.int64Value ?? 0
        self.runNumber = Int(min(n, Int64(Int32.max)))
        self.createdAt = Util.date(from: json["created_at"] as? String)
    }
}

/// One workflow definition, as listed by /actions/workflows.
///
/// The id is the exception to the no-ids rule at the top of this file — dispatching needs
/// it in the URL. It is therefore `Int64`, read via `NSNumber.int64Value`, and interpolated
/// as-is; today's values are around 2e8 but nothing guarantees they stay under 32 bits.
///
/// The listing does **not** say whether a workflow has an `on: workflow_dispatch` trigger —
/// that lives in the YAML. Finding out means asking: a dispatch against a workflow without
/// one comes back 422 with GitHub explaining exactly that.
struct Workflow {
    let id: Int64
    let name: String
    let state: String

    var isActive: Bool { return state == "active" }

    init?(json: [String: Any]) {
        guard let id = (json["id"] as? NSNumber)?.int64Value,
              let name = json["name"] as? String
        else { return nil }
        self.id = id
        self.name = name
        self.state = (json["state"] as? String) ?? ""
    }
}

/// One issue label. GitHub sends the colour as a bare 6-digit hex string with no "#".
struct Label {
    let name: String
    let colorHex: String

    init?(json: [String: Any]) {
        guard let name = json["name"] as? String else { return nil }
        self.name = name
        self.colorHex = (json["color"] as? String) ?? "cccccc"
    }
}

/// Issues and pull requests share one model, because on GitHub a PR *is* an issue that
/// happens to carry a "pull_request" object. /repos/x/issues returns both mixed together.
struct Issue {
    let number: Int
    let title: String
    let state: String            // "open" or "closed"
    let bodyHTML: String
    let authorLogin: String
    let authorAvatarURL: String?
    let commentCount: Int
    let createdAt: Date?
    let updatedAt: Date?
    let labels: [Label]
    let isPullRequest: Bool
    let isMerged: Bool
    let isDraft: Bool
    let isLocked: Bool

    // Only present on /pulls/N. `mergeable` is deliberately three-valued: GitHub computes
    // it in the background and answers null until the check finishes, which is not the
    // same as "cannot be merged".
    let mergeable: Bool?
    let baseRef: String?
    let headRef: String?

    var isClosed: Bool { return state == "closed" }

    /// "MERGED" is not a state GitHub reports — a merged PR is closed with merged_at set.
    var stateWord: String {
        if isMerged { return "MERGED" }
        if isClosed { return "CLOSED" }
        if isDraft  { return "DRAFT" }
        return "OPEN"
    }

    /// Placeholder for a screen opened from a notification, which knows only the number,
    /// the kind and the title. `IssueDetailVC` refetches the real object immediately and
    /// overwrites this; it exists so the header is not blank for that one round trip.
    init(stubNumber: Int, title: String, isPullRequest: Bool) {
        self.number = stubNumber
        self.title = title
        self.isPullRequest = isPullRequest
        self.state = "open"
        self.bodyHTML = ""
        self.authorLogin = ""
        self.authorAvatarURL = nil
        self.commentCount = 0
        self.createdAt = nil
        self.updatedAt = nil
        self.labels = []
        self.isMerged = false
        self.isDraft = false
        self.isLocked = false
        self.mergeable = nil
        self.baseRef = nil
        self.headRef = nil
    }

    /// A copy with the pull-request fields replaced (see `withPullRequestFields`).
    init(copying o: Issue, mergeable: Bool?, baseRef: String?, headRef: String?,
         isDraft: Bool, isPullRequest: Bool) {
        self.number = o.number
        self.title = o.title
        self.state = o.state
        self.bodyHTML = o.bodyHTML
        self.authorLogin = o.authorLogin
        self.authorAvatarURL = o.authorAvatarURL
        self.commentCount = o.commentCount
        self.createdAt = o.createdAt
        self.updatedAt = o.updatedAt
        self.labels = o.labels
        self.isPullRequest = isPullRequest
        self.isMerged = o.isMerged
        self.isDraft = isDraft
        self.isLocked = o.isLocked
        self.mergeable = mergeable
        self.baseRef = baseRef
        self.headRef = headRef
    }

    init?(json: [String: Any]) {
        guard let number = json["number"] as? Int,
              let title = json["title"] as? String
        else { return nil }
        self.number = number
        self.title = title
        self.state = (json["state"] as? String) ?? "open"
        self.authorLogin = ((json["user"] as? [String: Any])?["login"] as? String) ?? ""
        self.authorAvatarURL = (json["user"] as? [String: Any])?["avatar_url"] as? String
        self.commentCount = (json["comments"] as? Int) ?? 0
        self.createdAt = Util.date(from: json["created_at"] as? String)
        self.updatedAt = Util.date(from: json["updated_at"] as? String)
        self.labels = ((json["labels"] as? [[String: Any]]) ?? []).compactMap(Label.init(json:))
        self.isDraft = (json["draft"] as? Bool) ?? false
        self.isLocked = (json["locked"] as? Bool) ?? false

        // merged_at sits at the top level on /pulls, and nested under "pull_request" when
        // the same PR arrives via the issues list. Both shapes have to be understood.
        let pr = json["pull_request"] as? [String: Any]
        self.isPullRequest = pr != nil || json["head"] != nil
        self.isMerged = (json["merged"] as? Bool)
            ?? ((json["merged_at"] as? String) != nil)
            || ((pr?["merged_at"] as? String) != nil)

        self.mergeable = json["mergeable"] as? Bool
        self.baseRef = (json["base"] as? [String: Any])?["ref"] as? String
        self.headRef = (json["head"] as? [String: Any])?["ref"] as? String

        // body_html only arrives when the request asked for the .full media type. Falling
        // back to escaped raw markdown keeps the detail view from ever going blank.
        if let html = json["body_html"] as? String {
            self.bodyHTML = html
        } else if let body = json["body"] as? String, !body.isEmpty {
            self.bodyHTML = "<pre>" + Util.escapeHTML(body) + "</pre>"
        } else {
            self.bodyHTML = ""
        }
    }
}

/// One row of the notifications inbox.
///
/// The subject carries an *API* URL and no number, so the issue/PR number has to be pulled
/// off the end of it. Commit / Release / Discussion subjects have no screen in this app,
/// hence `openableNumber` returning nil for them.
struct NotificationItem {
    /// A string on this endpoint, unlike every other GitHub id.
    let threadID: String
    let repoFullName: String
    let title: String
    let subjectType: String      // "Issue", "PullRequest", "Commit", "Release", ...
    let subjectURL: String?
    let reason: String
    /// Mutable so a row can be greyed out the moment it is marked read, without refetching.
    var unread: Bool
    let updatedAt: Date?

    var isPullRequest: Bool { return subjectType == "PullRequest" }

    var openableNumber: Int? {
        guard subjectType == "Issue" || subjectType == "PullRequest",
              let url = subjectURL
        else { return nil }
        return Int((url as NSString).lastPathComponent)
    }

    /// GitHub's raw reasons are snake_case machine values; these are what github.com shows.
    var reasonWord: String {
        switch reason {
        case "assign":            return "assigned"
        case "author":            return "your thread"
        case "comment":           return "commented"
        case "ci_activity":       return "CI"
        case "invitation":        return "invitation"
        case "manual":            return "subscribed manually"
        case "mention":           return "mentioned"
        case "review_requested":  return "review requested"
        case "security_alert":    return "security alert"
        case "state_change":      return "state changed"
        case "subscribed":        return "watching"
        case "team_mention":      return "team mentioned"
        default:                  return reason.replacingOccurrences(of: "_", with: " ")
        }
    }

    init?(json: [String: Any]) {
        guard let threadID = json["id"] as? String,
              let subject = json["subject"] as? [String: Any],
              let title = subject["title"] as? String
        else { return nil }
        self.threadID = threadID
        self.title = title
        self.subjectType = (subject["type"] as? String) ?? ""
        self.subjectURL = subject["url"] as? String
        self.repoFullName = ((json["repository"] as? [String: Any])?["full_name"] as? String) ?? ""
        self.reason = (json["reason"] as? String) ?? ""
        self.unread = (json["unread"] as? Bool) ?? true
        self.updatedAt = Util.date(from: json["updated_at"] as? String)
    }
}

struct Comment {
    let authorLogin: String
    let authorAvatarURL: String?
    let bodyHTML: String
    let createdAt: Date?

    /// Non-failable: there is no field whose absence justifies dropping a comment from a
    /// thread. A deleted account even makes `user` null, so that can't be required either.
    init(json: [String: Any]) {
        self.authorLogin = ((json["user"] as? [String: Any])?["login"] as? String) ?? ""
        self.authorAvatarURL = (json["user"] as? [String: Any])?["avatar_url"] as? String
        self.createdAt = Util.date(from: json["created_at"] as? String)
        if let html = json["body_html"] as? String {
            self.bodyHTML = html
        } else if let body = json["body"] as? String {
            self.bodyHTML = "<pre>" + Util.escapeHTML(body) + "</pre>"
        } else {
            self.bodyHTML = ""
        }
    }
}
