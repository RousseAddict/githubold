import UIKit

/// Shared loading / empty / error surface.
///
/// Every screen used to grow its own spinner and grey label, and none of them offered a
/// way back from a failed request: the message was a dead end, and the only recovery was
/// a pull-to-refresh that is invisible on an empty list.
///
/// Used two ways — as a table's `backgroundView`, where it shows through exactly when
/// there are no rows, and as a plain overlay on the two web-view detail screens.
final class ListStateView: UIView {

    var onRetry: (() -> Void)?

    private let spinner = UIActivityIndicatorView(style: .gray)
    private let label = UILabel()
    private let retryButton = UIButton(type: .roundedRect)

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Opaque: as an overlay this has to hide whatever it is covering.
        backgroundColor = UIColor.white

        spinner.hidesWhenStopped = true
        addSubview(spinner)

        label.textAlignment = .center
        label.textColor = UIColor.gray
        label.font = UIFont.systemFont(ofSize: 14)
        label.numberOfLines = 0
        addSubview(label)

        retryButton.setTitle("Try again", for: .normal)
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        retryButton.isHidden = true
        addSubview(retryButton)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Sits high rather than centred — vertically centring in a full-screen table puts
        // the message below the fold of a 3.5" screen once a nav bar is in play.
        let top = min(bounds.height * 0.25, 120)
        spinner.center = CGPoint(x: bounds.midX, y: top)
        label.frame = CGRect(x: 20, y: top + 22, width: bounds.width - 40, height: 60)
        retryButton.frame = CGRect(x: bounds.midX - 70, y: label.frame.maxY + 4,
                                   width: 140, height: 44)   // 44pt: minimum tap target
    }

    @objc private func retryTapped() { onRetry?() }

    /// Used by the three reading screens, where this covers a themed document rather than
    /// a stock white table — a white panel over a night-mode README is the one place the
    /// default colours are actually wrong rather than merely plain.
    func applyReadingTheme() {
        let p = Theme.palette
        backgroundColor = Theme.color(p.background)
        label.textColor = Theme.color(p.secondary)
        retryButton.setTitleColor(Theme.color(p.link), for: .normal)
        spinner.style = Theme.mode == .night ? .white : .gray
    }

    func showLoading() {
        isHidden = false
        spinner.startAnimating()
        label.text = "Loading\u{2026}"
        retryButton.isHidden = true
    }

    /// `canRetry` is false for the genuinely empty cases ("No repositories.") — there is
    /// nothing to retry there, and a button would imply the result was wrong.
    func show(message: String, canRetry: Bool) {
        isHidden = false
        spinner.stopAnimating()
        label.text = message
        retryButton.isHidden = !canRetry
    }

    func hide() {
        isHidden = true
        spinner.stopAnimating()
    }
}
