import UIKit
import SafariServices

enum Util {

    /// GitHub timestamps. The POSIX locale is essential: on a device set to a non-Gregorian
    /// calendar (Japanese, Buddhist) the default locale silently misparses these.
    private static let iso8601: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return f
    }()

    static func date(from s: String?) -> Date? {
        guard let s = s else { return nil }
        return iso8601.date(from: s)
    }

    static func relativeTime(_ date: Date?) -> String {
        guard let date = date else { return "" }
        let secs = Int(Date().timeIntervalSince(date))
        if secs < 60       { return "just now" }
        if secs < 3600     { return "\(secs / 60)m ago" }
        if secs < 86400    { return "\(secs / 3600)h ago" }
        if secs < 2592000  { return "\(secs / 86400)d ago" }
        if secs < 31536000 { return "\(secs / 2592000)mo ago" }
        return "\(secs / 31536000)y ago"
    }

    /// 1200 -> "1.2k". Star counts get long in narrow list rows.
    static func abbreviate(_ n: Int) -> String {
        if n < 1000 { return "\(n)" }
        if n < 1000000 {
            let v = Double(n) / 1000.0
            return v < 10 ? String(format: "%.1fk", v) : String(format: "%.0fk", v)
        }
        return String(format: "%.1fM", Double(n) / 1000000.0)
    }

    /// Percent-encodes one path segment. Branch names legitimately contain "/" and "#".
    private static let unreservedBytes =
        Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".utf8)

    static func escapePathSegment(_ s: String) -> String {
        var out = ""
        for b in s.utf8 {
            if unreservedBytes.contains(b) {
                out.append(Character(UnicodeScalar(b)))
            } else {
                out += String(format: "%%%02X", Int(b))
            }
        }
        return out
    }

    /// Escapes a full repo path, preserving the "/" separators.
    static func escapePath(_ s: String) -> String {
        return s.components(separatedBy: "/").map(escapePathSegment).joined(separator: "/")
    }

    static func byteSize(_ n: Int) -> String {
        if n < 1024 { return "\(n) B" }
        if n < 1024 * 1024 { return String(format: "%.1f KB", Double(n) / 1024.0) }
        return String(format: "%.1f MB", Double(n) / 1048576.0)
    }

    /// Minimal escaping for text we have to show as-is. "&" must go first or it would
    /// re-escape the ampersands the later replacements introduce.
    static func escapeHTML(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "&", with: "&amp;")
        out = out.replacingOccurrences(of: "<", with: "&lt;")
        out = out.replacingOccurrences(of: ">", with: "&gt;")
        out = out.replacingOccurrences(of: "\"", with: "&quot;")
        return out
    }

    // MARK: - Alerts

    /// The controller currently on top, for alerts raised from code that has no
    /// presenter of its own (a failed write reported from a completion handler).
    static func topViewController() -> UIViewController? {
        var vc = UIApplication.shared.keyWindow?.rootViewController
        while let p = vc?.presentedViewController, !p.isBeingDismissed { vc = p }
        return vc
    }

    /// Write actions all fail the same way — a message and nothing to decide — so they
    /// share one alert.
    static func showError(_ message: String, title: String = "Couldn't Complete") {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .cancel, handler: nil))
        topViewController()?.present(a, animated: true, completion: nil)
    }

    /// A yes/no confirmation. `destructive` paints the action red.
    static func confirm(_ title: String, message: String? = nil, action: String,
                        destructive: Bool = false, from vc: UIViewController,
                        handler: @escaping () -> Void) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        a.addAction(UIAlertAction(title: action, style: destructive ? .destructive : .default,
                                  handler: { _ in handler() }))
        vc.present(a, animated: true, completion: nil)
    }

    /// Links from a README or a thread. Web links open in an in-app Safari sheet so the
    /// reader comes straight back to where they were; anything else goes to the system.
    static func open(_ url: URL, from vc: UIViewController) {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https" {
            let safari = SFSafariViewController(url: url)
            safari.preferredControlTintColor = Theme.ui.accent
            if Theme.ui.isDark { safari.preferredBarTintColor = Theme.ui.bar }
            vc.present(safari, animated: true, completion: nil)
        } else {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    // MARK: - HTML documents

    /// Tags that would pull in active content. GitHub's rendered markdown carries none of
    /// these, and the web views run with JavaScript off, but a README is still a document
    /// written by a stranger, so they are removed before the HTML reaches a web view.
    private static let activeTags = try? NSRegularExpression(
        pattern: "<\\s*(iframe|embed|object|link|meta|base|form)\\b[^>]*>",
        options: [.caseInsensitive])

    private static let scriptBlocks = try? NSRegularExpression(
        pattern: "<\\s*(script|style)\\b[^>]*>.*?<\\s*/\\s*\\1\\s*>",
        options: [.caseInsensitive, .dotMatchesLineSeparators])

    /// Matches an `<img>` and captures its src. Lazy, and anchored on `\s` rather than
    /// `\b`, so it takes the real `src` and not the `data-canonical-src` that GitHub puts
    /// on every camo-proxied image.
    static let imgSrcPattern = try? NSRegularExpression(
        pattern: "<\\s*img\\b[^>]*?\\ssrc\\s*=\\s*[\"']([^\"']+)[\"']",
        options: [.caseInsensitive])

    private static func stripActiveContent(_ html: String) -> String {
        var out = html as NSString
        for re in [scriptBlocks, activeTags] {
            guard let re = re else { continue }
            out = re.stringByReplacingMatches(in: out as String, options: [],
                                              range: NSRange(location: 0, length: out.length),
                                              withTemplate: "") as NSString
        }
        return out as String
    }

    /// Images committed to a repo come back from GitHub's renderer as repo-relative paths
    /// ("assets/a.png"); only images it proxies through camo are absolute. The relative
    /// ones are rewritten against the raw host so they load, while the document's own base
    /// URL stays on github.com for links.
    static func absolutizeImages(_ html: String, base: URL?) -> String {
        guard let re = imgSrcPattern, let base = base else { return html }
        let ns = html as NSString
        let out = NSMutableString(string: html)
        let matches = re.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() where m.numberOfRanges > 1 {
            let r = m.range(at: 1)
            let src = ns.substring(with: r)
            if src.hasPrefix("http") || src.hasPrefix("data:") || src.hasPrefix("//") { continue }
            guard let abs = URL(string: src, relativeTo: base)?.absoluteString else { continue }
            out.replaceCharacters(in: r, with: abs)
        }
        return out as String
    }

    private static func px(_ base: CGFloat) -> String {
        return "\(Int((base * Theme.scale).rounded()))px"
    }

    /// Wraps a GitHub-rendered HTML fragment. GitHub returns a bare fragment with no
    /// styling, so every screen that shows GitHub HTML needs this same shell, styled after
    /// github.com's markdown and sized by the reading-text setting.
    static func htmlDocument(_ rawFragment: String, extraCSS: String = "") -> String {
        let fragment = stripActiveContent(rawFragment)
        let p = Theme.palette
        let dark = Theme.mode == .night
        return """
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
        <style>
          html { -webkit-text-size-adjust: none; }
          body { font: \(px(16))/1.5 -apple-system, "Helvetica Neue", sans-serif;
                 color:\(p.text); background:\(p.background);
                 margin:0; padding:4px 16px 32px; word-wrap:break-word;
                 -webkit-tap-highlight-color: rgba(0,0,0,0); }
          h1,h2,h3,h4,h5,h6 { line-height:1.25; font-weight:600; margin:24px 0 12px; }
          h1 { font-size:\(px(24)); padding-bottom:.3em; border-bottom:1px solid \(p.border); }
          h2 { font-size:\(px(20)); padding-bottom:.3em; border-bottom:1px solid \(p.border); }
          h3 { font-size:\(px(17)); } h4,h5,h6 { font-size:\(px(15)); }
          body > :first-child, .c-body > :first-child { margin-top:0; }
          p, ul, ol, table, pre, blockquote, details { margin:0 0 14px; }
          ul, ol { padding-left:1.6em; } li + li { margin-top:4px; }
          li.task-list-item { list-style:none; } li.task-list-item input { margin:0 6px 0 -1.4em; }
          a { color:\(p.link); text-decoration:none; }
          hr { border:0; height:2px; background:\(p.border); margin:20px 0; }
          code, pre, tt { font-family: Menlo, monospace; font-size:\(px(13)); }
          code { background:\(p.codeBackground); padding:.15em .35em; border-radius:5px; }
          pre { background:\(p.codeBackground); padding:12px; border-radius:8px;
                overflow-x:auto; line-height:1.45; -webkit-overflow-scrolling:touch; }
          pre code { background:none; padding:0; border-radius:0; }
          img { max-width:100%; height:auto; border-style:none; }
          a img { vertical-align: middle; }
          table { border-collapse:collapse; display:block; overflow-x:auto; font-size:\(px(14));
                  -webkit-overflow-scrolling:touch; }
          td, th { border:1px solid \(p.border); padding:6px 10px; }
          tr:nth-child(2n) { background:\(p.codeBackground); }
          blockquote { padding:0 1em; color:\(p.secondary); border-left:4px solid \(p.border); }
          kbd { font:\(px(12)) Menlo, monospace; padding:2px 5px; border:1px solid \(p.border);
                border-radius:5px; background:\(p.codeBackground); }
          summary { font-weight:600; }
          .markdown-alert { padding:8px 14px; border-left:4px solid \(p.link); margin-bottom:14px; }
          .markdown-alert-title { font-weight:600; }
          .anchor, .octicon { display:none; }
          \(dark ? "img[src*='badge'], img[src*='shields.io'] { opacity:.9; }" : "")
          /* Shared by every screen that has to say "there is nothing here". */
          .e { color:\(p.secondary); font-style:italic; }
          \(extraCSS)
        </style></head><body>\(fragment)</body></html>
        """
    }

    /// The size a document-relative point size lands on at the current text setting.
    static func scaled(_ base: CGFloat) -> CGFloat {
        return (base * Theme.scale).rounded()
    }
}
