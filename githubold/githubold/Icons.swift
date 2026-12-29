import UIKit

/// The app's glyphs, drawn in code on a 20×20 grid in the spirit of GitHub's Octicons.
///
/// iOS 12 has no SF Symbols, and a folder of PNGs at three scales per glyph is harder to
/// keep consistent than one file of paths. Template images by default, so a cell or a bar
/// tints them; `colored` bakes a colour in for places that ignore tint (text attachments).
enum Icon: String {
    case repo, book, star, starFill, fork, folder, file, issueOpen, issueClosed
    case pullRequest, merged, commit, branch, tag, actions, play, bell, person
    case sliders, search, lock, check, xmark, dot, slash, clock, comment, eye
    case chevronRight, sun, moon, textSize, trash, gauge, info, archive, link

    private static var cache: [String: UIImage] = [:]

    /// A template image `size` points square.
    func image(_ size: CGFloat = 20) -> UIImage {
        let key = "\(rawValue)@\(size)"
        if let img = Icon.cache[key] { return img }
        let img = render(size, color: .black).withRenderingMode(.alwaysTemplate)
        Icon.cache[key] = img
        return img
    }

    /// The glyph with a colour baked in, for `NSTextAttachment`s, which do not take tint.
    func colored(_ color: UIColor, size: CGFloat = 14) -> UIImage {
        return render(size, color: color).withRenderingMode(.alwaysOriginal)
    }

    private func render(_ size: CGFloat, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
        return renderer.image { ctx in
            let g = ctx.cgContext
            g.scaleBy(x: size / 20, y: size / 20)
            color.setStroke()
            color.setFill()
            draw()
        }
    }

    // MARK: - Drawing helpers (20×20 space)

    private func stroke(_ p: UIBezierPath, _ w: CGFloat = 1.6) {
        p.lineWidth = w
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.stroke()
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> UIBezierPath {
        return UIBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    private func line(_ pts: [(CGFloat, CGFloat)]) -> UIBezierPath {
        let p = UIBezierPath()
        for (i, pt) in pts.enumerated() {
            let cg = CGPoint(x: pt.0, y: pt.1)
            if i == 0 { p.move(to: cg) } else { p.addLine(to: cg) }
        }
        return p
    }

    private func draw() {
        switch self {
        case .repo:
            let body = UIBezierPath(roundedRect: CGRect(x: 4, y: 2.5, width: 12.5, height: 15), cornerRadius: 1.8)
            stroke(body)
            stroke(line([(4, 13.5), (16.5, 13.5)]))
            stroke(line([(7.5, 2.5), (7.5, 13.5)]))
            stroke(line([(8.5, 16), (8.5, 19), (10, 18), (11.5, 19), (11.5, 16)]), 1.3)

        case .book:
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 10, y: 5.5))
            p.addQuadCurve(to: CGPoint(x: 2.5, y: 4.5), controlPoint: CGPoint(x: 6.5, y: 3.5))
            p.addLine(to: CGPoint(x: 2.5, y: 15.5))
            p.addQuadCurve(to: CGPoint(x: 10, y: 16.5), controlPoint: CGPoint(x: 6.5, y: 14.5))
            p.addQuadCurve(to: CGPoint(x: 17.5, y: 15.5), controlPoint: CGPoint(x: 13.5, y: 14.5))
            p.addLine(to: CGPoint(x: 17.5, y: 4.5))
            p.addQuadCurve(to: CGPoint(x: 10, y: 5.5), controlPoint: CGPoint(x: 13.5, y: 3.5))
            stroke(p)
            stroke(line([(10, 5.5), (10, 16.5)]))

        case .star, .starFill:
            let p = UIBezierPath()
            let cx: CGFloat = 10, cy: CGFloat = 10.6
            for i in 0..<10 {
                let r: CGFloat = i % 2 == 0 ? 8.2 : 3.6
                let a = CGFloat(i) * .pi / 5 - .pi / 2
                let pt = CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.close()
            if self == .starFill { p.fill() }
            stroke(p, 1.5)

        case .fork:
            stroke(circle(5.5, 4, 1.9)); stroke(circle(14.5, 4, 1.9)); stroke(circle(10, 16, 1.9))
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 5.5, y: 5.9))
            p.addLine(to: CGPoint(x: 5.5, y: 7.5))
            p.addQuadCurve(to: CGPoint(x: 8, y: 10), controlPoint: CGPoint(x: 5.5, y: 10))
            p.addLine(to: CGPoint(x: 12, y: 10))
            p.addQuadCurve(to: CGPoint(x: 14.5, y: 7.5), controlPoint: CGPoint(x: 14.5, y: 10))
            p.addLine(to: CGPoint(x: 14.5, y: 5.9))
            p.move(to: CGPoint(x: 10, y: 10))
            p.addLine(to: CGPoint(x: 10, y: 14.1))
            stroke(p)

        case .folder:
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 2, y: 5.2))
            p.addQuadCurve(to: CGPoint(x: 3.4, y: 3.8), controlPoint: CGPoint(x: 2, y: 3.8))
            p.addLine(to: CGPoint(x: 7.6, y: 3.8))
            p.addLine(to: CGPoint(x: 9.3, y: 5.6))
            p.addLine(to: CGPoint(x: 16.6, y: 5.6))
            p.addQuadCurve(to: CGPoint(x: 18, y: 7), controlPoint: CGPoint(x: 18, y: 5.6))
            p.addLine(to: CGPoint(x: 18, y: 14.8))
            p.addQuadCurve(to: CGPoint(x: 16.6, y: 16.2), controlPoint: CGPoint(x: 18, y: 16.2))
            p.addLine(to: CGPoint(x: 3.4, y: 16.2))
            p.addQuadCurve(to: CGPoint(x: 2, y: 14.8), controlPoint: CGPoint(x: 2, y: 16.2))
            p.close()
            p.fill()

        case .file:
            let p = line([(5, 2.5), (11.8, 2.5), (16, 6.7), (16, 17.5), (5, 17.5)])
            p.close()
            stroke(p, 1.5)
            stroke(line([(11.8, 2.5), (11.8, 6.7), (16, 6.7)]), 1.5)

        case .issueOpen:
            stroke(circle(10, 10, 7.6))
            circle(10, 10, 1.9).fill()

        case .issueClosed:
            stroke(circle(10, 10, 7.6))
            stroke(line([(6.6, 10.3), (9, 12.6), (13.5, 7.9)]), 1.8)

        case .pullRequest:
            stroke(circle(5.5, 4, 1.9)); stroke(circle(5.5, 16, 1.9)); stroke(circle(14.5, 16, 1.9))
            stroke(line([(5.5, 5.9), (5.5, 14.1)]))
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 14.5, y: 14.1))
            p.addLine(to: CGPoint(x: 14.5, y: 7))
            p.addQuadCurve(to: CGPoint(x: 12, y: 4.5), controlPoint: CGPoint(x: 14.5, y: 4.5))
            p.addLine(to: CGPoint(x: 9.2, y: 4.5))
            stroke(p)
            stroke(line([(10.9, 2.6), (9, 4.5), (10.9, 6.4)]))

        case .merged:
            stroke(circle(5.5, 4, 1.9)); stroke(circle(5.5, 16, 1.9)); stroke(circle(14.5, 11, 1.9))
            stroke(line([(5.5, 5.9), (5.5, 14.1)]))
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 5.5, y: 6))
            p.addQuadCurve(to: CGPoint(x: 12.6, y: 11), controlPoint: CGPoint(x: 6, y: 11))
            stroke(p)

        case .commit:
            stroke(circle(10, 10, 3.3))
            stroke(line([(1.8, 10), (6.7, 10)])); stroke(line([(13.3, 10), (18.2, 10)]))

        case .branch:
            stroke(circle(5.5, 4, 1.9)); stroke(circle(5.5, 16, 1.9)); stroke(circle(14.5, 5.5, 1.9))
            stroke(line([(5.5, 5.9), (5.5, 14.1)]))
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 14.5, y: 7.4))
            p.addQuadCurve(to: CGPoint(x: 5.6, y: 13.2), controlPoint: CGPoint(x: 14.5, y: 12.4))
            stroke(p)

        case .tag:
            let p = line([(2.5, 3.6), (2.5, 9.8), (10.4, 17.7), (17.6, 10.5), (9.7, 2.6), (3.5, 2.6)])
            p.close()
            stroke(p, 1.5)
            circle(6.6, 6.6, 1.4).fill()

        case .actions, .play:
            stroke(circle(10, 10, 7.8))
            let t = line([(8.2, 6.6), (13.6, 10), (8.2, 13.4)])
            t.close()
            t.fill()

        case .bell:
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 4.6, y: 14))
            p.addLine(to: CGPoint(x: 4.6, y: 9))
            p.addArc(withCenter: CGPoint(x: 10, y: 9), radius: 5.4, startAngle: .pi, endAngle: 0, clockwise: true)
            p.addLine(to: CGPoint(x: 15.4, y: 14))
            stroke(p)
            stroke(line([(3, 14.2), (17, 14.2)]))
            let clap = UIBezierPath()
            clap.move(to: CGPoint(x: 8.2, y: 16.4))
            clap.addQuadCurve(to: CGPoint(x: 11.8, y: 16.4), controlPoint: CGPoint(x: 10, y: 18.6))
            stroke(clap)

        case .person:
            stroke(circle(10, 6.6, 3.4))
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 3.4, y: 17.6))
            p.addQuadCurve(to: CGPoint(x: 16.6, y: 17.6), controlPoint: CGPoint(x: 10, y: 8.4))
            stroke(p)

        case .sliders:
            stroke(line([(3, 5), (17, 5)])); stroke(line([(3, 10), (17, 10)])); stroke(line([(3, 15), (17, 15)]))
            circle(7, 5, 2.2).fill(); circle(13, 10, 2.2).fill(); circle(9, 15, 2.2).fill()

        case .search:
            stroke(circle(8.5, 8.5, 5.6), 1.8)
            stroke(line([(12.6, 12.6), (17.2, 17.2)]), 2)

        case .lock:
            UIBezierPath(roundedRect: CGRect(x: 4.2, y: 8.6, width: 11.6, height: 9), cornerRadius: 2).fill()
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 6.8, y: 8.8))
            p.addLine(to: CGPoint(x: 6.8, y: 6.2))
            p.addArc(withCenter: CGPoint(x: 10, y: 6.2), radius: 3.2, startAngle: .pi, endAngle: 0, clockwise: true)
            p.addLine(to: CGPoint(x: 13.2, y: 8.8))
            stroke(p)

        case .check:
            stroke(line([(4.4, 10.6), (8.2, 14.2), (15.6, 6.2)]), 2.2)

        case .xmark:
            stroke(line([(5.5, 5.5), (14.5, 14.5)]), 2.1)
            stroke(line([(14.5, 5.5), (5.5, 14.5)]), 2.1)

        case .dot:
            circle(10, 10, 4.2).fill()

        case .slash:
            stroke(circle(10, 10, 7.6))
            stroke(line([(5, 15), (15, 5)]))

        case .clock:
            stroke(circle(10, 10, 7.6))
            stroke(line([(10, 5.6), (10, 10), (13, 12)]))

        case .comment:
            let p = UIBezierPath(roundedRect: CGRect(x: 2.5, y: 3.5, width: 15, height: 10.5), cornerRadius: 2.6)
            stroke(p)
            let tail = line([(6.5, 14), (6.5, 17.3), (10, 14)])
            tail.lineJoinStyle = .round
            stroke(tail)

        case .eye:
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 1.8, y: 10))
            p.addQuadCurve(to: CGPoint(x: 18.2, y: 10), controlPoint: CGPoint(x: 10, y: 1))
            p.addQuadCurve(to: CGPoint(x: 1.8, y: 10), controlPoint: CGPoint(x: 10, y: 19))
            stroke(p)
            circle(10, 10, 2.6).fill()

        case .chevronRight:
            stroke(line([(7.5, 4), (13.5, 10), (7.5, 16)]), 2)

        case .sun:
            circle(10, 10, 3.6).fill()
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                stroke(line([(10 + 6 * cos(a), 10 + 6 * sin(a)), (10 + 8.2 * cos(a), 10 + 8.2 * sin(a))]))
            }

        case .moon:
            let p = UIBezierPath()
            p.addArc(withCenter: CGPoint(x: 10, y: 10), radius: 7.4, startAngle: -1.1, endAngle: 2.6, clockwise: true)
            p.addQuadCurve(to: CGPoint(x: 10 + 7.4 * cos(-1.1), y: 10 + 7.4 * sin(-1.1)),
                           controlPoint: CGPoint(x: 6.5, y: 3.5))
            p.close()
            p.fill()

        case .textSize:
            stroke(line([(2.5, 16.5), (7, 5), (11.5, 16.5)]), 1.6)
            stroke(line([(4.2, 12.4), (9.8, 12.4)]), 1.4)
            stroke(line([(12.5, 16.5), (15, 9.8), (17.5, 16.5)]), 1.4)
            stroke(line([(13.4, 14.2), (16.6, 14.2)]), 1.2)

        case .trash:
            stroke(line([(3.5, 5.5), (16.5, 5.5)]))
            stroke(line([(8, 5.5), (8, 3.2), (12, 3.2), (12, 5.5)]))
            let p = line([(5, 5.5), (6, 17.4), (14, 17.4), (15, 5.5)])
            stroke(p)

        case .gauge:
            let p = UIBezierPath(arcCenter: CGPoint(x: 10, y: 12), radius: 7.6,
                                 startAngle: .pi * 0.9, endAngle: .pi * 2.1, clockwise: true)
            stroke(p)
            stroke(line([(10, 12), (13.6, 7.6)]), 1.8)
            circle(10, 12, 1.5).fill()

        case .info:
            stroke(circle(10, 10, 7.6))
            stroke(line([(10, 9), (10, 14)]), 1.8)
            circle(10, 6.2, 1.1).fill()

        case .archive:
            UIBezierPath(roundedRect: CGRect(x: 2.5, y: 3, width: 15, height: 4), cornerRadius: 1.2).fill()
            stroke(line([(4, 7.5), (4, 16.5), (16, 16.5), (16, 7.5)]))
            stroke(line([(8, 10.5), (12, 10.5)]))

        case .link:
            let a = UIBezierPath(roundedRect: CGRect(x: 2, y: 7, width: 9, height: 6), cornerRadius: 3)
            let b = UIBezierPath(roundedRect: CGRect(x: 9, y: 7, width: 9, height: 6), cornerRadius: 3)
            stroke(a); stroke(b)
        }
    }
}

/// An avatar placeholder: the login's first letter on a colour derived from it, so an
/// avatar that has not loaded (or never will) still tells people apart.
enum Avatar {
    static func placeholder(for login: String, size: CGFloat) -> UIImage {
        let palette = ["#0969DA", "#8250DF", "#1A7F37", "#BF3989", "#BC4C00", "#0550AE", "#6E7781"]
        var h: UInt32 = 0
        for b in login.utf8 { h = h &* 31 &+ UInt32(b) }
        let bg = Theme.color(palette[Int(h % UInt32(palette.count))])
        let letter = String(login.first ?? "?").uppercased()
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { _ in
            bg.setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: size, height: size)).fill()
            let font = UIFont.systemFont(ofSize: size * 0.46, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
            let s = letter as NSString
            let ts = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: (size - ts.width) / 2, y: (size - ts.height) / 2), withAttributes: attrs)
        }
    }

    /// Avatars are small and repeat across rows, so decoded images are kept in memory.
    private static let memory = NSCache<NSString, UIImage>()

    /// Loads `urlString` (resized server-side to `pixels`) into `view`, unless the view has
    /// since been given another URL — cells are reused while a fetch is in flight.
    static func load(_ urlString: String?, into view: UIImageView, login: String, points: CGFloat) {
        view.image = placeholder(for: login, size: points)
        guard let s = urlString, !s.isEmpty else { view.accessibilityIdentifier = nil; return }
        let px = Int(points * UIScreen.main.scale)
        let full = s + (s.contains("?") ? "&" : "?") + "s=\(px)"
        view.accessibilityIdentifier = full
        if let img = memory.object(forKey: full as NSString) { view.image = img; return }
        guard let url = URL(string: full) else { return }
        HTTPClient.request(url: url, timeout: 15) { [weak view] resp, _ in
            guard let resp = resp, resp.statusCode == 200, let img = UIImage(data: resp.data) else { return }
            memory.setObject(img, forKey: full as NSString)
            guard let view = view, view.accessibilityIdentifier == full else { return }
            view.image = img
        }
    }
}
