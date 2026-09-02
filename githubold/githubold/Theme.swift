import UIKit

/// Reading theme, text size, and the app-wide appearance proxy.
///
/// Cheap to add because the app has exactly two rendering chokepoints: `Util.htmlDocument`
/// is the only CSS in the binary, and `CodeVC`/`Syntax` take a single font. Dynamic Type
/// is iOS 7+, so the size is a manual multiplier rather than a system text style.
enum Theme {

    // MARK: - Stored settings

    enum Mode: Int {
        case light = 0
        case sepia = 1
        case night = 2

        var name: String {
            switch self {
            case .light: return "Light"
            case .sepia: return "Sepia"
            case .night: return "Night"
            }
        }
    }

    private static let modeKey = "theme.mode"
    private static let scaleKey = "theme.scalePercent"

    /// Bumped on every change. A screen that has already drawn compares this in
    /// `viewWillAppear` and redraws only when it has moved — no notification to register
    /// for and nothing to unsubscribe from in `deinit`.
    private(set) static var revision = 0

    static var mode: Mode = Mode(rawValue: UserDefaults.standard.integer(forKey: modeKey)) ?? .light {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: modeKey)
            revision += 1
        }
    }

    /// Percent rather than a fraction: `UserDefaults.integer` returns 0 for a key that was
    /// never written, which is unambiguous here — a 0% scale is not a legal value.
    static let scaleChoices = [85, 100, 115, 130]

    static var scalePercent: Int = {
        let stored = UserDefaults.standard.integer(forKey: scaleKey)
        return scaleChoices.contains(stored) ? stored : 100
    }() {
        didSet {
            UserDefaults.standard.set(scalePercent, forKey: scaleKey)
            revision += 1
        }
    }

    static var scale: CGFloat { return CGFloat(scalePercent) / 100.0 }

    static func scaleName(_ percent: Int) -> String {
        switch percent {
        case 85:  return "Small"
        case 115: return "Large"
        case 130: return "Larger"
        default:  return "Normal"
        }
    }

    // MARK: - Palette

    /// Held as CSS hex strings because the web view is the primary consumer; `color(_:)`
    /// derives the UIKit form for the code viewer so the two can never drift apart.
    struct Palette {
        let background: String
        let text: String
        let secondary: String
        let link: String
        let codeBackground: String
        let border: String

        let plain: String
        let comment: String
        let string: String
        let keyword: String
        let number: String
        let gutter: String
    }

    private static let lightPalette = Palette(
        background: "#FFFFFF", text: "#24292F", secondary: "#8A9199",
        link: "#0969DA", codeBackground: "#F6F8FA", border: "#E1E4E8",
        plain: "#24292F", comment: "#6A737D", string: "#032F62",
        keyword: "#D73A49", number: "#005CC5", gutter: "#B0B8C0")

    private static let sepiaPalette = Palette(
        background: "#F4ECD8", text: "#3B3228", secondary: "#8A7A63",
        link: "#8A5A2B", codeBackground: "#EAE0C8", border: "#DCCFB4",
        plain: "#3B3228", comment: "#8A7A63", string: "#2A5A2A",
        keyword: "#9B3535", number: "#7A4A12", gutter: "#B0A188")

    private static let nightPalette = Palette(
        background: "#1C1F24", text: "#C9D1D9", secondary: "#8B949E",
        link: "#58A6FF", codeBackground: "#22272E", border: "#30363D",
        plain: "#C9D1D9", comment: "#8B949E", string: "#A5D6FF",
        keyword: "#FF7B72", number: "#79C0FF", gutter: "#6E7681")

    static var palette: Palette {
        switch mode {
        case .light: return lightPalette
        case .sepia: return sepiaPalette
        case .night: return nightPalette
        }
    }

    static func color(_ hex: String) -> UIColor {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard let v = UInt32(s, radix: 16) else { return UIColor.black }
        return UIColor(red:   CGFloat((v >> 16) & 0xFF) / 255.0,
                       green: CGFloat((v >> 8) & 0xFF) / 255.0,
                       blue:  CGFloat(v & 0xFF) / 255.0,
                       alpha: 1)
    }

    // MARK: - Appearance proxy

    /// GitHub's own mark colour, and the blue it uses for links and controls. The bars stay
    /// this dark in every reading mode — the theme is about the document, not the chrome.
    private static let brand = color("#24292F")
    private static let accent = color("#0969DA")

    /// iOS 6 and 7 disagree about `tintColor` on a bar: on 6 it tints the bar itself, on 7
    /// that became `barTintColor` and `tintColor` became the *button* colour. The check has
    /// to be at runtime — the Xcode deployment target is 7.0, so `#available` is a constant
    /// true here even though the binary is vtool-patched down to 6.0.
    static var isIOS7OrLater: Bool {
        return UIDevice.current.systemVersion.compare("7.0", options: .numeric) != .orderedAscending
    }

    /// The iOS 6 spelling of a text-attribute key, read out of UIKit at runtime.
    ///
    /// `UITextAttributeFont` and friends are still real exported symbols, but Swift refuses
    /// to import anything deprecated before iOS 7 — and hardcoding their string values would
    /// be a guess. `dlsym` against the already-loaded image returns the constant itself.
    /// `RTLD_DEFAULT` is the pseudo-handle for the global scope, so there is nothing to open
    /// or close.
    private static func legacyKey(_ symbol: String) -> NSAttributedString.Key? {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let sym = dlsym(rtldDefault, symbol),
              let value = sym.assumingMemoryBound(to: Unmanaged<NSString>?.self).pointee
        else { return nil }
        return NSAttributedString.Key(rawValue: value.takeUnretainedValue() as String)
    }

    private static let legacyFontKey = legacyKey("UITextAttributeFont")
    private static let legacyColorKey = legacyKey("UITextAttributeTextColor")

    static func applyAppearance(to window: UIWindow) {
        let nav = UINavigationBar.appearance()
        nav.barStyle = .black          // also gives iOS 7 a light status bar over the dark bar
        nav.titleTextAttributes = titleAttributes(font: UIFont.boldSystemFont(ofSize: 17),
                                                  color: UIColor.white)

        if isIOS7OrLater {
            nav.barTintColor = brand
            nav.tintColor = UIColor.white
            nav.isTranslucent = false
            // Window tint is what iOS 7 buttons inherit; UIView.tintColor does not exist on
            // iOS 6 and touching it there would be an unrecognized selector.
            window.tintColor = accent
            UITabBar.appearance().tintColor = accent
        } else {
            nav.tintColor = brand
            // iOS 6's equivalent of a tab tint; the bar itself stays the system black.
            UITabBar.appearance().selectedImageTintColor = accent
        }

        // There is deliberately no `UISegmentedControl.appearance()` here: the app no
        // longer contains one. On iOS 6 that class draws at a fixed per-style height and
        // its compact style fills itself with this tint, which is what turned the repo
        // sub-header into a solid blue strip. `BarToggle` and the repo strip are plain
        // buttons instead.
    }

    /// Title attributes for a bar or segment title, in the form the running OS reads.
    ///
    /// This is not cosmetic pedantry: `setTitleTextAttributes` only learned the
    /// `NSAttributedString` keys in iOS 7. On iOS 6 it reads the `UITextAttribute*` keys and
    /// silently ignores everything else — which is why the segment font here appeared to do
    /// nothing at 11pt and again at 9pt. Both keys are supplied; each OS ignores the one it
    /// does not recognise, and an unknown key is harmless to either.
    static func titleAttributes(font: UIFont, color: UIColor? = nil) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key.font: font]
        if let k = legacyFontKey { attrs[k] = font }
        if let color = color {
            attrs[NSAttributedString.Key.foregroundColor] = color
            if let k = legacyColorKey { attrs[k] = color }
        }
        return attrs
    }

    // MARK: - Buttons

    /// The two button weights this app uses outside a table: filled for the one action a
    /// screen exists for, outlined for everything else.
    ///
    /// Drawn by hand rather than with `UIButton(type: .roundedRect)`, which is bare blue
    /// text on iOS 7 and a grey bevel on iOS 6 — weightless on one, dated on the other,
    /// and different enough between them that a screen can only be composed for one.
    static func style(_ b: UIButton, filled: Bool, color: UIColor? = nil) {
        let tint = color ?? brand
        b.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        b.backgroundColor = filled ? tint : UIColor.white
        b.setTitleColor(filled ? UIColor.white : tint, for: .normal)
        b.layer.cornerRadius = 6
        b.layer.borderWidth = filled ? 0 : 1
        b.layer.borderColor = UIColor(white: 0.80, alpha: 1).cgColor
    }

    /// Matches a search bar to the nav bar above it. Applied per instance rather than
    /// through `UISearchBar.appearance()`: there is one search bar in the app, and the
    /// proxy would also catch any bar UIKit builds inside a system controller.
    ///
    /// Same iOS 6/7 split as the nav bar. `barStyle` is deliberately not set here — unlike
    /// `UINavigationBar` it is not reliably honoured on a search bar across both versions,
    /// and the bar colour alone is what was asked for.
    static func applyBarStyle(to searchBar: UISearchBar) {
        if isIOS7OrLater {
            searchBar.barTintColor = brand
            // Otherwise Cancel inherits the window's accent blue, which is thin against
            // this background. The field itself stays light, so its text is unaffected.
            searchBar.tintColor = UIColor.white
            searchBar.isTranslucent = false
        } else {
            searchBar.tintColor = brand
        }
    }
}
