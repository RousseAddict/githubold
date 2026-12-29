import UIKit

/// Shared loading / empty / error surface.
///
/// Used two ways — as a table's `backgroundView`, where it shows through exactly when
/// there are no rows, and as a plain overlay on the document screens.
final class ListStateView: UIView {

    var onRetry: (() -> Void)?

    /// Set by `attach(to:)`. Nil for the document screens, where this is a plain overlay.
    private weak var table: UITableView?

    private let stack = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .gray)
    private let iconView = UIImageView()
    private let label = UILabel()
    private let retryButton = UIButton(type: .system)
    private var readingTheme = false

    override init(frame: CGRect) {
        super.init(frame: frame)

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        spinner.hidesWhenStopped = true
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 44).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 44).isActive = true

        label.textAlignment = .center
        label.numberOfLines = 0
        label.font = Theme.font(.body)
        label.adjustsFontForContentSizeCategory = true

        retryButton.setTitle("Try Again", for: .normal)
        retryButton.titleLabel?.font = Theme.font(.body, weight: .semibold)
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        retryButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 20, bottom: 8, right: 20)
        retryButton.layer.cornerRadius = 10

        [spinner, iconView, label, retryButton].forEach(stack.addArrangedSubview)
        stack.setCustomSpacing(16, after: label)

        // Sits in the upper third rather than dead centre, so the message is not pushed
        // under the keyboard or below the fold by a large title.
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -32),
            NSLayoutConstraint(item: stack, attribute: .centerY, relatedBy: .equal,
                               toItem: self, attribute: .centerY, multiplier: 0.75, constant: 0),
        ])
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func retryTapped() { onRetry?() }

    /// Installs this as the table's background and takes over its separators, which would
    /// otherwise paint lines across the whole empty screen.
    func attach(to tableView: UITableView) {
        table = tableView
        frame = tableView.bounds
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.backgroundView = self
        hide()
    }

    private func setVisible(_ visible: Bool) {
        isHidden = !visible
        table?.separatorStyle = visible ? .none : .singleLine
    }

    /// List colours: the table's own background shows through.
    func applyTheme() {
        readingTheme = false
        restyle()
    }

    /// Reading colours, for an overlay that covers a themed document.
    func applyReadingTheme() {
        readingTheme = true
        restyle()
    }

    private func restyle() {
        let c = Theme.ui
        if readingTheme {
            backgroundColor = Theme.color(Theme.palette.background)
        } else {
            backgroundColor = table == nil ? c.background : .clear
        }
        label.textColor = c.secondaryLabel
        iconView.tintColor = c.tertiaryLabel
        retryButton.setTitleColor(c.accent, for: .normal)
        retryButton.backgroundColor = c.fill
        spinner.style = c.isDark ? .white : .gray
    }

    func showLoading() {
        setVisible(true)
        spinner.startAnimating()
        iconView.isHidden = true
        label.text = nil
        label.isHidden = true
        retryButton.isHidden = true
    }

    /// `canRetry` is false for the genuinely empty cases ("No repositories.") — there is
    /// nothing to retry there, and a button would imply the result was wrong.
    func show(message: String, canRetry: Bool, icon: Icon? = nil) {
        setVisible(true)
        spinner.stopAnimating()
        let glyph = icon ?? (canRetry ? .info : nil)
        iconView.image = glyph?.image(44)
        iconView.isHidden = glyph == nil
        label.text = message
        label.isHidden = false
        retryButton.isHidden = !canRetry
    }

    func hide() {
        setVisible(false)
        spinner.stopAnimating()
    }
}
