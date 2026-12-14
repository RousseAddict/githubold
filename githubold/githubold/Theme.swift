import UIKit

/// Reading theme, text size, colours and fonts for the whole app.
///
/// iOS 12 has no system dark mode, so the three reading modes drive everything here: Light
/// and Sepia keep light bars and lists, Night turns the bars, lists and documents dark
/// together. Screens compare `revision` in `viewWillAppear` and restyle only when it moved.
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
    /// `viewWillAppear` and redraws only when it has moved.
    private(set) static var revision = 0

    static var mode: Mode = Mode(rawValue: UserDefaults.standard.integer(forKey: modeKey)) ?? .light {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: modeKey)
            revision += 1
            cachedUI = nil
            if let w = UIApplication.shared.keyWindow { restyle(w) }
        }
    }

    /// The reading-text multiplier (README, threads, code). Lists follow Dynamic Type.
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

    // MARK: - Reading palette (CSS hex, shared by the web view and the code viewer)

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
        background: "#FFFFFF", text: "#1F2328", secondary: "#656D76",
        link: "#0969DA", codeBackground: "#F6F8FA", border: "#D0D7DE",
        plain: "#1F2328", comment: "#6E7781", string: "#0A3069",
        keyword: "#CF222E", number: "#0550AE", gutter: "#8C959F")

    private static let sepiaPalette = Palette(
        background: "#F7F0E1", text: "#3B3228", secondary: "#85745E",
        link: "#8A5A2B", codeBackground: "#EDE3CC", border: "#DCCFB4",
        plain: "#3B3228", comment: "#8A7A63", string: "#2A5A2A",
        keyword: "#9B3535", number: "#7A4A12", gutter: "#B0A188")

    private static let nightPalette = Palette(
        background: "#0D1117", text: "#E6EDF3", secondary: "#8D96A0",
        link: "#4493F8", codeBackground: "#161B22", border: "#30363D",
        plain: "#E6EDF3", comment: "#8B949E", string: "#A5D6FF",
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
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return UIColor.gray }
        return UIColor(red:   CGFloat((v >> 16) & 0xFF) / 255.0,
                       green: CGFloat((v >> 8) & 0xFF) / 255.0,
                       blue:  CGFloat(v & 0xFF) / 255.0,
                       alpha: 1)
    }

    // MARK: - Interface colours

    struct Colors {
        let isDark: Bool
        /// Plain lists and full-screen backgrounds.
        let background: UIColor
        /// Grouped tables (Profile, Settings) and the space around cards.
        let groupedBackground: UIColor
        /// Cells in a grouped table, cards in a header.
        let cell: UIColor
        let label: UIColor
        let secondaryLabel: UIColor
        let tertiaryLabel: UIColor
        let separator: UIColor
        /// Chips, pill backgrounds, the placeholder behind an avatar.
        let fill: UIColor
        let selection: UIColor
        let accent: UIColor
        /// Bar colour; nil keeps the stock translucent white bar.
        let bar: UIColor?

        let open: UIColor
        let closed: UIColor
        let merged: UIColor
        let draft: UIColor
        let success: UIColor
        let failure: UIColor
        let pending: UIColor
        let destructive: UIColor
    }

    private static var cachedUI: Colors?

    static var ui: Colors {
        if let c = cachedUI { return c }
        let c: Colors
        switch mode {
        case .light:
            c = Colors(isDark: false,
                       background: .white, groupedBackground: color("#F2F2F7"), cell: .white,
                       label: color("#1F2328"), secondaryLabel: color("#656D76"),
                       tertiaryLabel: color("#A0A7AF"), separator: color("#D8DEE4"),
                       fill: color("#EEF1F4"), selection: color("#E6EAEF"),
                       accent: color("#0969DA"), bar: nil,
                       open: color("#1A7F37"), closed: color("#CF222E"), merged: color("#8250DF"),
                       draft: color("#6E7781"), success: color("#1A7F37"), failure: color("#CF222E"),
                       pending: color("#BF8700"), destructive: color("#D1242F"))
        case .sepia:
            c = Colors(isDark: false,
                       background: color("#F7F0E1"), groupedBackground: color("#EDE3CC"),
                       cell: color("#FAF5EA"),
                       label: color("#3B3228"), secondaryLabel: color("#85745E"),
                       tertiaryLabel: color("#AE9F87"), separator: color("#DCCFB4"),
                       fill: color("#EDE3CC"), selection: color("#E8DCC2"),
                       accent: color("#8A5A2B"), bar: color("#F2E9D6"),
                       open: color("#2F7A3A"), closed: color("#A8352F"), merged: color("#7A4FA8"),
                       draft: color("#857660"), success: color("#2F7A3A"), failure: color("#A8352F"),
                       pending: color("#A0700E"), destructive: color("#B3372F"))
        case .night:
            c = Colors(isDark: true,
                       background: color("#0D1117"), groupedBackground: color("#010409"),
                       cell: color("#161B22"),
                       label: color("#E6EDF3"), secondaryLabel: color("#8D96A0"),
                       tertiaryLabel: color("#6E7681"), separator: color("#30363D"),
                       fill: color("#21262D"), selection: color("#1F2630"),
                       accent: color("#4493F8"), bar: color("#161B22"),
                       open: color("#3FB950"), closed: color("#F85149"), merged: color("#A371F7"),
                       draft: color("#8B949E"), success: color("#3FB950"), failure: color("#F85149"),
                       pending: color("#D29922"), destructive: color("#F85149"))
        }
        cachedUI = c
        return c
    }

    // MARK: - Fonts

    /// A system font at a Dynamic Type style, with a weight, that scales with the user's
    /// iOS text size setting.
    static func font(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        guard weight != .regular else { return base }
        let sized = UIFont.systemFont(ofSize: base.pointSize, weight: weight)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: sized,
                                                             maximumPointSize: base.pointSize * 1.6)
    }

    static func mono(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        if #available(iOS 13.0, *) {
            return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        }
        let name = weight == .regular ? "Menlo-Regular" : "Menlo-Bold"
        return UIFont(name: name, size: size) ?? UIFont.systemFont(ofSize: size)
    }

    // MARK: - Bars

    /// Before any view controller exists: an appearance proxy only applies to views
    /// created after it is set.
    static func applyAppearance(to window: UIWindow) {
        let c = ui
        window.tintColor = c.accent
        // iOS 13+ (the simulator used for previews): system sheets and keyboards follow
        // the app's theme rather than the device's own dark mode. iOS 12 has neither.
        if #available(iOS 13.0, *) { window.overrideUserInterfaceStyle = c.isDark ? .dark : .light }

        let nav = UINavigationBar.appearance()
        styleNavBar(nav, c)
        let tab = UITabBar.appearance()
        styleTabBar(tab, c)

        // keyboardAppearance is not an appearance selector (UIKit asserts on it), so each
        // text input sets its own from `ui.isDark`.
    }

    /// The proxy does not reach bars that already exist, so a mode change walks the
    /// controller tree and restyles them in place.
    static func restyle(_ window: UIWindow) {
        applyAppearance(to: window)
        let c = ui
        func walk(_ vc: UIViewController?) {
            guard let vc = vc else { return }
            if let nav = vc as? UINavigationController {
                styleNavBar(nav.navigationBar, c)
                styleToolbar(nav.toolbar, c)
            }
            if let tabs = vc as? UITabBarController { styleTabBar(tabs.tabBar, c) }
            vc.children.forEach(walk)
            if let p = vc.presentedViewController { walk(p) }
            vc.setNeedsStatusBarAppearanceUpdate()
        }
        walk(window.rootViewController)
    }

    private static func styleNavBar(_ bar: UINavigationBar, _ c: Colors) {
        bar.barStyle = c.isDark ? .black : .default
        bar.barTintColor = c.bar
        bar.tintColor = c.accent
        bar.isTranslucent = true
        bar.titleTextAttributes = [.foregroundColor: c.label]
        bar.largeTitleTextAttributes = [.foregroundColor: c.label]
        // iOS 13+ reads appearance objects instead, and from iOS 15 a bar at the scroll edge
        // is transparent unless told otherwise. Only the preview simulator gets here; the
        // goal is that it looks like the iOS 12 bars above.
        if #available(iOS 13.0, *) {
            let a = UINavigationBarAppearance()
            a.configureWithDefaultBackground()
            if let bg = c.bar { a.backgroundColor = bg.withAlphaComponent(0.94) }
            a.titleTextAttributes = [.foregroundColor: c.label]
            a.largeTitleTextAttributes = [.foregroundColor: c.label]
            bar.standardAppearance = a
            bar.compactAppearance = a
            bar.scrollEdgeAppearance = a
        }
    }

    private static func styleTabBar(_ bar: UITabBar, _ c: Colors) {
        bar.barStyle = c.isDark ? .black : .default
        bar.barTintColor = c.bar
        bar.tintColor = c.accent
        bar.unselectedItemTintColor = c.secondaryLabel
        bar.isTranslucent = true
        if #available(iOS 13.0, *) {
            let a = UITabBarAppearance()
            a.configureWithDefaultBackground()
            if let bg = c.bar { a.backgroundColor = bg.withAlphaComponent(0.94) }
            bar.standardAppearance = a
            if #available(iOS 15.0, *) { bar.scrollEdgeAppearance = a }
        }
    }

    static func styleToolbar(_ bar: UIToolbar, _ c: Colors = ui) {
        bar.barStyle = c.isDark ? .black : .default
        bar.barTintColor = c.bar
        bar.tintColor = c.accent
        bar.isTranslucent = true
        if #available(iOS 13.0, *) {
            let a = UIToolbarAppearance()
            a.configureWithDefaultBackground()
            if let bg = c.bar { a.backgroundColor = bg.withAlphaComponent(0.94) }
            bar.standardAppearance = a
            if #available(iOS 15.0, *) { bar.scrollEdgeAppearance = a }
        }
    }

    // MARK: - Tables and cells

    static func style(_ table: UITableView) {
        let c = ui
        table.backgroundColor = table.style == .grouped ? c.groupedBackground : c.background
        table.separatorColor = c.separator
        table.indicatorStyle = c.isDark ? .white : .default
        table.backgroundView?.backgroundColor = table.backgroundColor
    }

    /// Colours for a cell built from the stock styles. `grouped` picks the card colour.
    static func style(_ cell: UITableViewCell, grouped: Bool = false) {
        let c = ui
        cell.backgroundColor = grouped ? c.cell : c.background
        cell.textLabel?.textColor = c.label
        cell.detailTextLabel?.textColor = c.secondaryLabel
        cell.tintColor = c.accent
        let sel = UIView()
        sel.backgroundColor = c.selection
        cell.selectedBackgroundView = sel
    }

    // MARK: - Buttons

    /// The two button weights used outside a table: filled for the one action a screen
    /// exists for, tinted-outline for the rest.
    static func style(_ b: UIButton, filled: Bool, color: UIColor? = nil) {
        let c = ui
        let tint = color ?? c.accent
        b.titleLabel?.font = font(.body, weight: .semibold)
        b.titleLabel?.adjustsFontForContentSizeCategory = true
        b.backgroundColor = filled ? tint : c.cell
        b.setTitleColor(filled ? UIColor.white : tint, for: .normal)
        b.setTitleColor((filled ? UIColor.white : tint).withAlphaComponent(0.5), for: .highlighted)
        b.setTitleColor((filled ? UIColor.white : tint).withAlphaComponent(0.4), for: .disabled)
        b.layer.cornerRadius = 10
        b.layer.borderWidth = filled ? 0 : 1
        b.layer.borderColor = filled ? nil : c.separator.cgColor
        b.contentEdgeInsets = UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
    }

    // MARK: - Languages

    /// GitHub's linguist colours for the languages a repo row is likely to show.
    static func languageColor(_ name: String) -> UIColor {
        let map: [String: String] = [
            "Swift": "#F05138", "Objective-C": "#438EFF", "Objective-C++": "#6866FB",
            "C": "#555555", "C++": "#F34B7D", "C#": "#178600", "JavaScript": "#F1E05A",
            "TypeScript": "#3178C6", "Python": "#3572A5", "Go": "#00ADD8", "Rust": "#DEA584",
            "Java": "#B07219", "Kotlin": "#A97BFF", "Ruby": "#701516", "Shell": "#89E051",
            "HTML": "#E34C26", "CSS": "#563D7C", "SCSS": "#C6538C", "PHP": "#4F5D95",
            "Dart": "#00B4AB", "Lua": "#000080", "Vue": "#41B883", "Dockerfile": "#384D54",
            "Makefile": "#427819", "Perl": "#0298C3", "Haskell": "#5E5086", "Elixir": "#6E4A7E",
            "Scala": "#C22D40", "Assembly": "#6E4C13", "Jupyter Notebook": "#DA5B0B",
            "TeX": "#3D6117", "Vim Script": "#199F4B", "Nix": "#7E7EFF", "HCL": "#844FBA",
            "Zig": "#EC915C", "Logos": "#A70A41", "Markdown": "#083FA1", "PowerShell": "#012456",
        ]
        return color(map[name] ?? "#8B949E")
    }
}
