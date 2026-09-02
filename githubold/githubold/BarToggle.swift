import UIKit

/// A two-way filter that fits a landscape navigation bar.
///
/// It replaces the `UISegmentedControl` that was the `titleView` on the notifications,
/// issue and ref-picker screens. That control could not be made to fit and no amount of
/// frame-setting was going to change it:
///
/// * On iOS 6 a segmented control **draws at its style's fixed height and ignores the
///   frame** — about 44pt for the default style. Assigned as a `titleView` with no frame
///   it asks for those 44pt, which is fine in the 44pt portrait bar and overlaps the
///   32pt landscape one. Shrinking the frame does nothing; that is why this looked
///   unfixable before.
/// * The one shorter style, `.bar` (~30pt), is set through a property Swift refuses to
///   import, and it paints itself with the app-wide `tintColor` — the solid blue strip
///   from the repo screen. 30pt in a 32pt bar is also no real margin.
///
/// Plain buttons in a plain view have neither problem: the height is exactly what the
/// frame says, on both OS versions, so 26pt clears the landscape bar with room on either
/// side. The look is white-on-dark because the bars stay `#24292F` in every reading
/// theme — see `Theme.applyAppearance`.
final class BarToggle: UIView {

    /// Called only for user taps, not for `select(_:)`, so a caller setting the initial
    /// state cannot trigger its own reload.
    var onChange: ((Int) -> Void)?

    private(set) var selectedIndex = 0
    private var buttons: [UIButton] = []

    /// Fixed widths rather than measured ones. Measuring means `sizeWithFont:`, which
    /// Swift will not import (deprecated before iOS 7), or `size(withAttributes:)`, which
    /// is iOS 7+ and would be an unrecognized selector on 6. Every title this is used with
    /// is one short word, and equal halves read better than ragged ones anyway.
    static let height: CGFloat = 26
    private static let segmentWidth: CGFloat = 78

    init(items: [String]) {
        super.init(frame: CGRect(x: 0, y: 0,
                                 width: BarToggle.segmentWidth * CGFloat(items.count),
                                 height: BarToggle.height))

        layer.cornerRadius = 4
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.cgColor
        layer.masksToBounds = true

        for (i, t) in items.enumerated() {
            let b = UIButton(type: .custom)
            b.frame = CGRect(x: CGFloat(i) * BarToggle.segmentWidth, y: 0,
                             width: BarToggle.segmentWidth, height: BarToggle.height)
            b.titleLabel?.font = UIFont.boldSystemFont(ofSize: 12)
            b.setTitle(t, for: .normal)
            b.tag = i
            b.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            addSubview(b)
            buttons.append(b)
        }
        applySelection()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func select(_ index: Int) {
        guard index != selectedIndex, index >= 0, index < buttons.count else { return }
        selectedIndex = index
        applySelection()
    }

    @objc private func tapped(_ sender: UIButton) {
        guard sender.tag != selectedIndex else { return }
        selectedIndex = sender.tag
        applySelection()
        onChange?(selectedIndex)
    }

    /// Filled white for the selected half, transparent for the other — the same inversion
    /// a segmented control uses, and the only pair that stays legible on the dark bar.
    private func applySelection() {
        for (i, b) in buttons.enumerated() {
            let on = (i == selectedIndex)
            b.backgroundColor = on ? UIColor.white : UIColor.clear
            b.setTitleColor(on ? Theme.color("#24292F") : UIColor.white, for: .normal)
        }
    }
}
