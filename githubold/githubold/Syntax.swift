import UIKit

/// Extension-driven syntax highlighting for the code viewer.
///
/// Hand-rolled instead of a web view + highlight.js: a JavaScript highlighter needs a
/// bundled asset payload and is slow on old hardware (it was written for an A5). This is a single
/// O(n) pass over UTF-16 code units, so every span it produces is already an NSRange
/// and needs no index conversion.
enum Syntax {

    /// Token colours for the current reading theme, so the code pane matches the rendered
    /// README pane in all three modes.
    ///
    /// Cached against `Theme.revision` rather than read per span: the scanner touches these
    /// once per token and the gutter loop once per line, and re-parsing a hex string 8000
    /// times is exactly the kind of thing an A5 notices.
    private struct Colors {
        let plain, comment, string, keyword, number, gutter: UIColor
    }

    private static var cachedColors: Colors?
    private static var cachedRevision = -1

    private static var colors: Colors {
        if let c = cachedColors, cachedRevision == Theme.revision { return c }
        let p = Theme.palette
        let c = Colors(plain: Theme.color(p.plain), comment: Theme.color(p.comment),
                       string: Theme.color(p.string), keyword: Theme.color(p.keyword),
                       number: Theme.color(p.number), gutter: Theme.color(p.gutter))
        cachedColors = c
        cachedRevision = Theme.revision
        return c
    }

    /// Lines past this are dropped: it is the text engine, not the tokenizer, that stalls
    /// on very long documents (badly so on iOS 6, still noticeably on a 1 GB iPhone 5s).
    private static let maxLines = 8000
    /// Past this length the file renders in plain monospace with a gutter but no colour.
    private static let maxHighlightLength = 150_000

    // MARK: - Language table

    struct Language {
        let lineComments: [[UInt16]]
        let blockOpen: [UInt16]?
        let blockClose: [UInt16]?
        let stringDelims: Set<UInt16>
        /// Triple-quoted strings span lines (Swift multi-line literals, Python docstrings).
        let tripleQuotes: Bool
        /// Colours `#foo` / `@foo` directives: C preprocessor, Swift and ObjC attributes.
        let directives: Bool
        let keywords: Set<String>

        init(line: [String], block: (String, String)? = nil, strings: String = "\"'",
             tripleQuotes: Bool = false, directives: Bool = false, keywords: String) {
            self.lineComments = line.map { Array($0.utf16) }
            self.blockOpen = block.map { Array($0.0.utf16) }
            self.blockClose = block.map { Array($0.1.utf16) }
            self.stringDelims = Set(strings.utf16)
            self.tripleQuotes = tripleQuotes
            self.directives = directives
            self.keywords = Set(keywords.components(separatedBy: " "))
        }
    }

    private static let swiftLang = Language(
        line: ["//"], block: ("/*", "*/"), strings: "\"", tripleQuotes: true, directives: true,
        keywords: "associatedtype class deinit enum extension fileprivate func import init inout internal let open operator private protocol public rethrows static struct subscript typealias var break case continue default defer do else fallthrough for guard if in repeat return switch where while as Any catch false is nil rethrows self Self super throw throws true try lazy weak unowned final override required convenience mutating nonmutating indirect some async await actor")

    // One union set across the C family. A Java keyword lighting up in a .cpp file is
    // invisible in practice, and a set per language would triple this table for nothing.
    private static let cFamily = Language(
        line: ["//"], block: ("/*", "*/"), directives: true,
        keywords: "auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while bool true false nullptr class namespace template typename this new delete public private protected virtual override final friend operator using explicit constexpr noexcept throw try catch mutable static_cast dynamic_cast const_cast reinterpret_cast nil YES NO id instancetype self super import interface implementation property synthesize end package abstract implements extends interface synchronized transient native strictfp assert instanceof finally throws var val fun object companion when is in out suspend data sealed lateinit init func go defer chan select range map make chan interface struct type nil string error byte rune int8 int16 int32 int64 uint float32 float64 let mut impl trait pub crate use mod match loop where dyn unsafe ref move Some None Ok Err")

    private static let jsLang = Language(
        line: ["//"], block: ("/*", "*/"), strings: "\"'`",
        keywords: "var let const function return if else for while do break continue switch case default new delete typeof instanceof in of this class extends super import export from as async await yield try catch finally throw void null undefined true false static get set constructor interface type enum implements declare namespace readonly public private protected abstract keyof infer satisfies")

    private static let pythonLang = Language(
        line: ["#"], strings: "\"'", tripleQuotes: true, directives: true,
        keywords: "and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield True False None self match case")

    private static let rubyLang = Language(
        line: ["#"],
        keywords: "alias and begin break case class def defined do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield require require_relative attr_accessor attr_reader attr_writer lambda proc")

    private static let shellLang = Language(
        line: ["#"], strings: "\"'`",
        keywords: "if then else elif fi case esac for while until do done in function return local export readonly declare source alias set unset shift trap exit echo printf test")

    private static let sqlLang = Language(
        line: ["--"], block: ("/*", "*/"),
        keywords: "SELECT FROM WHERE INSERT INTO VALUES UPDATE SET DELETE CREATE TABLE ALTER DROP INDEX VIEW JOIN LEFT RIGHT INNER OUTER FULL ON GROUP BY ORDER HAVING LIMIT OFFSET UNION ALL DISTINCT AS AND OR NOT NULL IS IN EXISTS BETWEEN LIKE CASE WHEN THEN ELSE END PRIMARY KEY FOREIGN REFERENCES CONSTRAINT DEFAULT UNIQUE CASCADE BEGIN COMMIT ROLLBACK TRANSACTION WITH RETURNING select from where insert into values update set delete create table alter drop join on group by order having limit as and or not null is in like case when then else end")

    private static let cssLang = Language(
        line: ["//"], block: ("/*", "*/"), directives: true,
        keywords: "important inherit initial unset none auto block inline flex grid absolute relative fixed static sticky hidden visible bold normal italic center left right solid dashed dotted transparent")

    private static let markupLang = Language(
        line: [], block: ("<!--", "-->"),
        keywords: "")

    private static let jsonLang = Language(
        line: [], strings: "\"",
        keywords: "true false null")

    private static let confLang = Language(
        line: ["#", ";"],
        keywords: "true false yes no null on off")

    private static let phpLang = Language(
        line: ["//", "#"], block: ("/*", "*/"), strings: "\"'", directives: true,
        keywords: "abstract and array as break callable case catch class clone const continue declare default do echo else elseif empty enddeclare endfor endforeach endif endswitch endwhile enum extends final finally fn for foreach function global goto if implements include include_once instanceof insteadof interface isset list match namespace new or print private protected public readonly require require_once return static switch throw trait try unset use var while xor yield true false null")

    static func language(for filename: String) -> Language? {
        switch (filename as NSString).pathExtension.lowercased() {
        case "swift":                                            return swiftLang
        case "c", "h", "m", "mm", "cpp", "cc", "cxx", "hpp", "hh",
             "cs", "java", "kt", "kts", "go", "rs", "scala", "dart": return cFamily
        case "js", "jsx", "mjs", "cjs", "ts", "tsx":             return jsLang
        case "py", "pyw":                                        return pythonLang
        case "rb", "gemspec", "rake":                            return rubyLang
        case "sh", "bash", "zsh", "fish", "command":             return shellLang
        case "sql":                                              return sqlLang
        case "css", "scss", "less", "sass":                      return cssLang
        case "html", "htm", "xml", "svg", "plist", "xib", "storyboard": return markupLang
        case "json", "lock":                                     return jsonLang
        case "yml", "yaml", "toml", "ini", "conf", "cfg", "properties", "env": return confLang
        case "php":                                              return phpLang
        default:                                                 return nil
        }
    }

    // MARK: - Rendering

    /// Builds the display string (gutter + source) and colours it in one shot.
    /// Returns the attributed text plus a note when the file had to be truncated.
    static func render(source: String, filename: String, font: UIFont) -> (text: NSAttributedString, truncatedAt: Int?) {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var truncatedAt: Int? = nil
        if lines.count > maxLines {
            truncatedAt = lines.count
            lines = Array(lines[0..<maxLines])
        }

        // The line-number gutter is baked into the same string rather than drawn in a
        // second view: a separate gutter would need scroll synchronisation, and the iOS 6
        // build's UITextView had no TextKit layout manager to hook for it.
        let width = max(2, String(lines.count).count)
        var display = ""
        var gutters: [NSRange] = []
        var loc = 0
        for (i, line) in lines.enumerated() {
            let prefix = String(format: "%\(width)d  ", i + 1)
            let plen = prefix.utf16.count
            gutters.append(NSRange(location: loc, length: plen))
            display += prefix
            display += line
            display += "\n"
            loc += plen + line.utf16.count + 1
        }

        let ns = display as NSString
        let theme = colors
        let attr = NSMutableAttributedString(string: display, attributes: [
            NSAttributedString.Key.font: font,
            NSAttributedString.Key.foregroundColor: theme.plain,
        ])

        if let lang = language(for: filename), ns.length <= maxHighlightLength {
            for span in scan(ns, lang) {
                attr.addAttribute(.foregroundColor, value: span.1, range: span.0)
            }
        }
        // Applied last so it wins: the tokenizer sees the gutter digits as numbers, and
        // a block comment spanning lines swallows the gutters in between.
        for g in gutters {
            attr.addAttribute(.foregroundColor, value: theme.gutter, range: g)
        }
        return (attr, truncatedAt)
    }

    // MARK: - Tokenizer

    private static func matches(_ c: [UInt16], _ i: Int, _ needle: [UInt16]) -> Bool {
        if needle.isEmpty || i + needle.count > c.count { return false }
        for k in 0..<needle.count where c[i + k] != needle[k] { return false }
        return true
    }

    private static func isDigit(_ u: UInt16) -> Bool { return u >= 48 && u <= 57 }

    private static func isIdentStart(_ u: UInt16) -> Bool {
        return (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || u == 95 || u == 36 || u >= 128
    }

    private static func isIdentPart(_ u: UInt16) -> Bool { return isIdentStart(u) || isDigit(u) }

    /// Number bodies: digits plus the hex/binary/octal letters, separators and dots.
    private static func isNumberPart(_ u: UInt16) -> Bool {
        return isDigit(u) || u == 46 || u == 95
            || (u >= 97 && u <= 102) || (u >= 65 && u <= 70)   // a-f A-F
            || u == 120 || u == 88 || u == 111 || u == 79       // x X o O
    }

    private static func scan(_ ns: NSString, _ lang: Language) -> [(NSRange, UIColor)] {
        let n = ns.length
        let theme = colors
        var c = [UInt16](repeating: 0, count: n)
        ns.getCharacters(&c, range: NSRange(location: 0, length: n))

        var spans: [(NSRange, UIColor)] = []
        let triple: [UInt16] = [34, 34, 34]
        var i = 0

        while i < n {
            let ch = c[i]

            // Block comment
            if let open = lang.blockOpen, let close = lang.blockClose, matches(c, i, open) {
                let start = i
                i += open.count
                while i < n && !matches(c, i, close) { i += 1 }
                if i < n { i += close.count } else { i = n }
                spans.append((NSRange(location: start, length: i - start), theme.comment))
                continue
            }

            // Line comment
            var matchedLineComment = false
            for lc in lang.lineComments where matches(c, i, lc) {
                let start = i
                while i < n && c[i] != 10 { i += 1 }
                spans.append((NSRange(location: start, length: i - start), theme.comment))
                matchedLineComment = true
                break
            }
            if matchedLineComment { continue }

            // Triple-quoted string (Swift multi-line literal, Python docstring)
            if lang.tripleQuotes && matches(c, i, triple) {
                let start = i
                i += 3
                while i < n && !matches(c, i, triple) { i += 1 }
                if i < n { i += 3 } else { i = n }
                spans.append((NSRange(location: start, length: i - start), theme.string))
                continue
            }

            // String. Deliberately terminated by a newline for ordinary quotes: a stray
            // apostrophe would otherwise tint the rest of the file. Backticks are the
            // exception because JS template literals genuinely span lines.
            if lang.stringDelims.contains(ch) {
                let start = i
                let multiline = (ch == 96)
                i += 1
                while i < n {
                    if c[i] == 92 { i += 2; continue }            // backslash escape
                    if c[i] == ch { i += 1; break }
                    if c[i] == 10 && !multiline { break }
                    i += 1
                }
                if i > n { i = n }
                spans.append((NSRange(location: start, length: min(i, n) - start), theme.string))
                continue
            }

            // Directive: #include, #if, @objc, @property
            if lang.directives && (ch == 35 || ch == 64) && i + 1 < n && isIdentStart(c[i + 1]) {
                let start = i
                i += 1
                while i < n && isIdentPart(c[i]) { i += 1 }
                spans.append((NSRange(location: start, length: i - start), theme.keyword))
                continue
            }

            // Identifier / keyword. Checked before numbers so `sha1` stays one token.
            if isIdentStart(ch) {
                let start = i
                while i < n && isIdentPart(c[i]) { i += 1 }
                let word = ns.substring(with: NSRange(location: start, length: i - start))
                if lang.keywords.contains(word) {
                    spans.append((NSRange(location: start, length: i - start), theme.keyword))
                }
                continue
            }

            // Number
            if isDigit(ch) {
                let start = i
                while i < n && isNumberPart(c[i]) { i += 1 }
                spans.append((NSRange(location: start, length: i - start), theme.number))
                continue
            }

            i += 1
        }
        return spans
    }
}
