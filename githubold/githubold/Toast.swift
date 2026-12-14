import UIKit

/// Transient confirmation for write actions: star, merge, close, mark read.
///
/// A blurred pill above the tab bar that removes itself. An alert would demand a dismissal
/// for something there is nothing to decide about.
enum Toast {

    /// Hosted on the nav controller's view, not the presenting controller's own: on a
    /// `UITableViewController` the latter *is* the scroll view, so the pill would slide off
    /// with the content it was meant to float over.
    static func show(_ message: String, icon: Icon? = .check, from vc: UIViewController) {
        show(message, icon: icon, in: vc.navigationController?.view ?? vc.view)
    }

    static func show(_ message: String, icon: Icon? = .check, in view: UIView) {
        let dark = Theme.ui.isDark
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: dark ? .light : .dark))
        blur.layer.cornerRadius = 18
        blur.layer.masksToBounds = true
        blur.isUserInteractionEnabled = false

        let label = UILabel()
        label.text = message
        label.font = Theme.font(.subheadline, weight: .semibold)
        label.textColor = dark ? .black : .white
        label.numberOfLines = 0
        label.textAlignment = .center

        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        if let icon = icon {
            let iv = UIImageView(image: icon.image(16))
            iv.tintColor = label.textColor
            row.addArrangedSubview(iv)
        }
        row.addArrangedSubview(label)
        row.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -10),
            row.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -16),
        ])

        blur.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(blur)
        NSLayoutConstraint.activate([
            blur.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            blur.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            blur.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
        ])

        blur.alpha = 0
        blur.transform = CGAffineTransform(translationX: 0, y: 12)
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8,
                       initialSpringVelocity: 0, options: [], animations: {
            blur.alpha = 1
            blur.transform = .identity
        }, completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 1.6, options: [], animations: {
                blur.alpha = 0
            }, completion: { _ in blur.removeFromSuperview() })
        })
    }
}
