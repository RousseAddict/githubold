import UIKit

enum Util {

    /// ISO8601DateFormatter is iOS 10+, so GitHub timestamps are parsed with a plain
    /// DateFormatter. The POSIX locale is essential: on a device set to a non-Gregorian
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
    ///
    /// Hand-rolled over UTF-8 bytes because
    /// -[NSString stringByAddingPercentEncodingWithAllowedCharacters:] is **iOS 7.0+**.
    /// The Xcode deployment target is 7.0 so the compiler never flags it, but this
    /// binary is vtool-patched down to 6.0 and would take an unrecognized-selector
    /// exception on an actual iOS 6 device.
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

    /// Minimal escaping for markdown we have to show as-is. "&" must go first or it
    /// would re-escape the ampersands the later replacements introduce.
    static func escapeHTML(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "&", with: "&amp;")
        out = out.replacingOccurrences(of: "<", with: "&lt;")
        out = out.replacingOccurrences(of: ">", with: "&gt;")
        return out
    }

    /// Builds a UIAlertView without going through the Swift UIKit overlay.
    ///
    /// `UIAlertView(title:message:delegate:cancelButtonTitle:otherButtonTitles:)` is not a
    /// plain selector dispatch — it is a Swift *overlay* initializer, real code compiled
    /// into `libswiftUIKit.dylib`. That code allocates the alert through
    /// `objc_allocWithZone`, a libobjc entrypoint that does not exist before iOS 8, so dyld
    /// cannot bind the lazy stub and halts the process with SIGTRAP the first time the
    /// initializer runs. Confirmed on iOS 6.1.3 — closing an issue crashed at exactly the
    /// `blx` to that stub. Building the alert by hand keeps everything on `objc_msgSend`,
    /// which is safe on every version.
    ///
    /// Cancel is always button index 0; `buttons` follow in order from index 1.
    static func alert(title: String, message: String = "",
                      delegate: UIAlertViewDelegate?, cancel: String,
                      buttons: [String] = []) -> UIAlertView {
        let a = UIAlertView()
        a.title = title
        a.message = message
        a.delegate = delegate
        a.cancelButtonIndex = a.addButton(withTitle: cancel)
        for b in buttons { a.addButton(withTitle: b) }
        return a
    }

    /// UIAlertController is iOS 8+, so every alert in this app is a UIAlertView. Write
    /// actions all fail the same way — a message and nothing to decide — so they share one.
    static func showError(_ message: String) {
        alert(title: "Couldn't complete", message: message, delegate: nil, cancel: "OK").show()
    }

    /// Tags that make UIWebView open a network connection of its own.
    ///
    /// UIWebView fetches subresources with NSURLConnection, and iOS 6's Secure Transport
    /// cannot complete a TLS 1.2 handshake with GitHub — so every <img> in a README
    /// (badges from camo.githubusercontent.com, shields.io) starts a request that never
    /// finishes and never times out. The WebThread then stays busy holding the web lock,
    /// and the next piece of UIKit work on the main thread deadlocks against it: the app
    /// freezes with no crash and no exception. None of this can ever load on iOS 6, so it
    /// is removed before the HTML reaches the web view.
    private static let remoteTags = try? NSRegularExpression(
        pattern: "<\\s*(iframe|video|audio|source|embed|object|link)\\b[^>]*>",
        options: [.caseInsensitive])

    /// Images go too — *unless* the src is a `readme-img-N.ext` name, which is how
    /// `RepoDetailVC` gets them on screen: it fetches each one itself through CurlFetcher,
    /// saves it beside the document, and rewrites the tag to point at the local copy.
    ///
    /// Phrased as "strip everything I did not localise" rather than "strip absolute URLs",
    /// so an image whose fetch failed is removed rather than left to draw a broken box.
    ///
    /// `\s` before `src` — not `\b` — so this cannot latch onto the `data-canonical-src`
    /// that GitHub puts on every camo-proxied image.
    private static let remoteImages = try? NSRegularExpression(
        pattern: "<\\s*img\\b(?![^>]*?\\ssrc\\s*=\\s*[\"']readme-img-\\d+\\.\\w+[\"'])[^>]*>",
        options: [.caseInsensitive])

    private static let scriptBlocks = try? NSRegularExpression(
        pattern: "<\\s*script\\b[^>]*>.*?<\\s*/\\s*script\\s*>",
        options: [.caseInsensitive, .dotMatchesLineSeparators])

    /// Matches an `<img>` and captures its src, for the pre-fetch pass.
    ///
    /// Lazy, and anchored on `\s` rather than `\b`, so it takes the real `src` and not the
    /// `data-canonical-src` that follows it on camo-proxied images — greedy `\b` matched
    /// the last attribute, which meant rewriting the wrong one.
    static let imgSrcPattern = try? NSRegularExpression(
        pattern: "<\\s*img\\b[^>]*?\\ssrc\\s*=\\s*[\"']([^\"']+)[\"']",
        options: [.caseInsensitive])

    private static func stripRemoteResources(_ html: String) -> String {
        var out = html as NSString
        for re in [scriptBlocks, remoteTags, remoteImages] {
            guard let re = re else { continue }
            out = re.stringByReplacingMatches(in: out as String, options: [],
                                              range: NSRange(location: 0, length: out.length),
                                              withTemplate: "") as NSString
        }
        return out as String
    }

    /// Wraps a GitHub-rendered HTML fragment for UIWebView. GitHub returns a bare fragment
    /// with no styling, and UIWebView on iOS 6 lays out at desktop width without a viewport
    /// meta tag, so every screen that shows GitHub HTML needs this same shell.
    ///
    /// Stripping happens here rather than at each call site so no screen can forget it.
    /// Every size is scaled by `Theme.scale`; Dynamic Type is iOS 7+, and
    /// `-webkit-text-size-adjust:none` deliberately stops WebKit doing its own scaling.
    private static func px(_ base: CGFloat) -> String {
        return "\(Int((base * Theme.scale).rounded()))px"
    }

    static func htmlDocument(_ rawFragment: String, extraCSS: String = "") -> String {
        let fragment = stripRemoteResources(rawFragment)
        let p = Theme.palette
        return """
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
          body { font-family:-apple-system, Helvetica, sans-serif; font-size:\(px(14));
                 color:\(p.text); background:\(p.background);
                 margin:12px; word-wrap:break-word; -webkit-text-size-adjust:none; }
          h1,h2,h3 { line-height:1.25; border-bottom:1px solid \(p.border); padding-bottom:.2em; }
          h1{font-size:\(px(20))} h2{font-size:\(px(17))} h3{font-size:\(px(15))}
          a { color:\(p.link); }
          pre { background:\(p.codeBackground); padding:8px; overflow-x:auto;
                font-size:\(px(11)); border-radius:3px; white-space:pre-wrap; }
          code { font-family:Courier,monospace; font-size:\(px(11));
                 background:\(p.codeBackground); }
          pre code { background:none; }
          img { max-width:100%; height:auto; }
          table { border-collapse:collapse; width:100%; font-size:\(px(12)); }
          td,th { border:1px solid \(p.border); padding:4px; }
          blockquote { margin:0; padding-left:10px; border-left:3px solid \(p.border);
                       color:\(p.secondary); }
          /* Shared by every screen that has to say "there is nothing here". */
          .e { color:\(p.secondary); font-style:italic; }
          \(extraCSS)
        </style></head><body>\(fragment)</body></html>
        """
    }

    /// The size a document-relative point size lands on at the current text setting.
    /// `CodeVC` is the only non-web consumer.
    static func scaled(_ base: CGFloat) -> CGFloat {
        return (base * Theme.scale).rounded()
    }
}
