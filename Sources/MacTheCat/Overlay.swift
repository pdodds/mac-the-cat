import AppKit

/// One see-through window per screen, above everything, that lets every click through. The cat is a small layer in it, so a cat that
/// stands across two screens shows on both.
final class Overlay {
    private final class Pane {
        let window: NSWindow, frame: CGRect, cat = CALayer(), ripples = CALayer(), tip = CALayer()      // frame: in cat coordinates
        init(screen: NSScreen, frame: CGRect) {
            self.frame = frame
            window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
            window.ignoresMouseEvents = true; window.animationBehavior = .none; window.hidesOnDeactivate = false
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)))
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            window.setAccessibilityElement(false)
            let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size)), root = CALayer()
            view.layer = root; view.wantsLayer = true; window.contentView = view
            for l in [ripples, cat, tip] { l.anchorPoint = .zero; root.addSublayer(l) }
            ripples.frame = root.bounds; cat.isHidden = true; tip.isHidden = true
            window.setFrame(screen.frame, display: false)
        }
        /// From cat coordinates to this window's layers, whose y goes up.
        func local(_ r: CGRect) -> CGRect { CGRect(x: r.minX - frame.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height) }
        func put(_ l: CALayer, _ r: CGRect, _ image: Any?, _ alpha: Float) {
            guard let image, alpha > 0.004, r.intersects(frame) else { if !l.isHidden { l.isHidden = true; l.contents = nil }; return }
            l.isHidden = false; l.contents = image; l.opacity = alpha; l.frame = local(r)
        }
    }
    private var panes: [Pane] = []
    private(set) var origin = CGPoint.zero, size = CGSize.zero, density: CGFloat = 2          // origin: top left of all screens, in AppKit's coordinates

    func rebuild(visible: Bool) {
        close()
        let all = NSScreen.screens; guard let first = all.first else { return }
        let u = all.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        origin = CGPoint(x: u.minX, y: u.maxY); size = u.size; density = min(2, all.map(\.backingScaleFactor).max() ?? 2)
        panes = all.map { s in Pane(screen: s, frame: CGRect(x: s.frame.minX - u.minX, y: u.maxY - s.frame.maxY, width: s.frame.width, height: s.frame.height)) }
        if visible { show() }
    }
    func close() { panes.forEach { $0.window.close() }; panes = [] }
    func show() { panes.forEach { $0.window.orderFrontRegardless() } }
    func hide() { panes.forEach { $0.window.orderOut(nil) } }

    func toCat(_ p: NSPoint) -> CGPoint { CGPoint(x: p.x - origin.x, y: origin.y - p.y) }
    /// The screen under a point, or the nearest one.
    func screen(at p: CGPoint) -> (index: Int, frame: CGRect, view: NSView)? {
        func gap(_ r: CGRect) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }
        return panes.enumerated().min { gap($0.element.frame) < gap($1.element.frame) }.map { ($0.offset, $0.element.frame, $0.element.window.contentView!) }
    }

    func draw(cat: Any, in rect: CGRect, tip: (image: Any, rect: CGRect, alpha: Float)?, alpha: Float) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for p in panes { p.put(p.cat, rect, cat, alpha); p.put(p.tip, tip?.rect ?? .zero, tip?.image, (tip?.alpha ?? 0) * alpha) }
        CATransaction.commit()
    }

    /// The soft ring that spreads on the floor where a paw strikes.
    func ripple(at p: CGPoint, scale s: CGFloat, tilt: CGFloat) {
        for pane in panes where pane.frame.insetBy(dx: -60, dy: -60).contains(p) {
            let l = CAShapeLayer(), c = pane.local(CGRect(origin: p, size: .zero)).origin
            func ring(_ q: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: c.x - q, y: c.y - q * tilt, width: 2 * q, height: 2 * q * tilt), transform: nil) }
            l.path = ring(42 * s); l.opacity = 0; l.fillColor = CGColor(gray: 0, alpha: 0.07); l.strokeColor = CGColor(srgbRed: 0.965, green: 0.965, blue: 0.953, alpha: 1)
            let grow = CABasicAnimation(keyPath: "path"); grow.fromValue = ring(8 * s); grow.toValue = ring(42 * s)
            grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1)
            let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
            let thin = CABasicAnimation(keyPath: "lineWidth"); thin.fromValue = 3; thin.toValue = 0.5
            let all = CAAnimationGroup(); all.animations = [grow, fade, thin]; all.duration = 0.5
            CATransaction.begin(); CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
            pane.ripples.addSublayer(l); l.add(all, forKey: "ripple"); CATransaction.commit()
        }
    }
}
