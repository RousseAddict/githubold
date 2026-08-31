import UIKit

/// Transient confirmation for write actions.
///
/// Star, merge, close and mark-read all used to succeed in silence, which on a slow
/// connection is indistinguishable from the tap not registering. A UIAlertView would
/// demand a dismissal for something there is nothing to decide about, and iOS 6 has no
/// built-in transient banner, so this is a self-removing label.
enum Toast {

    /// Hosted on the nav controller's view, not the presenting controller's own: on a
    /// `UITableViewController` the latter *is* the scroll view, so the label would slide
    /// off with the content it was meant to float over.
    static func show(_ message: String, from vc: UIViewController) {
        show(message, in: vc.navigationController?.view ?? vc.view)
    }

    static func show(_ message: String, in view: UIView) {
        let label = UILabel()
        label.text = message
        label.font = UIFont.systemFont(ofSize: 14)
        label.textColor = UIColor.white
        label.textAlignment = .center
        label.backgroundColor = UIColor(white: 0, alpha: 0.8)
        label.layer.cornerRadius = 6
        label.layer.masksToBounds = true
        label.numberOfLines = 0
        // Never intercepts a tap — it floats over content the user may be reaching for.
        label.isUserInteractionEnabled = false

        let maxWidth = view.bounds.width - 60
        var size = label.sizeThatFits(CGSize(width: maxWidth, height: 200))
        size.width = min(maxWidth, size.width + 28)
        size.height += 18
        // Sits above the bottom edge, clear of a tab bar.
        label.frame = CGRect(x: (view.bounds.width - size.width) / 2,
                             y: view.bounds.height - size.height - 70,
                             width: size.width, height: size.height)
        label.autoresizingMask = [.flexibleTopMargin, .flexibleLeftMargin, .flexibleRightMargin]

        label.alpha = 0
        view.addSubview(label)
        UIView.animate(withDuration: 0.2, animations: { label.alpha = 1 },
                       completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 1.4, options: [],
                           animations: { label.alpha = 0 },
                           completion: { _ in label.removeFromSuperview() })
        })
    }
}
