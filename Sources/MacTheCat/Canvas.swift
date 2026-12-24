import CoreGraphics
import IOSurface

/// Replays the drawing that Resources/host.js wrote down, with the rules of a web canvas.
///
/// Where the two differ: a canvas keeps its path after filling it and Core Graphics does not, so the path is kept here, already in
/// the coordinates of the picture. Only clipping is left to the context's own saved state.
enum Canvas {
    private struct State {
        var ctm = CGAffineTransform.identity
        var fill: [CGFloat] = [0, 0, 0, 1], stroke: [CGFloat] = [0, 0, 0, 1]
        var width: CGFloat = 1, cap = CGLineCap.butt, join = CGLineJoin.miter, alpha: CGFloat = 1
    }
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    static func bitmap(width: Int, height: Int, density: CGFloat, on s: IOSurface? = nil) -> CGContext? {
        guard let c = CGContext(data: s?.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: s?.bytesPerRow ?? 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(height)); c.scaleBy(x: density, y: -density)       // points, y down
        return c
    }

    static func replay(_ v: UnsafeBufferPointer<Double>, on c: CGContext) {
        var s = State(), stack: [State] = [], path = CGMutablePath(), i = 0
        func pt(_ k: Int) -> CGPoint { CGPoint(x: v[i + k], y: v[i + k + 1]) }
        func fine(_ n: Int) -> Bool { for k in 1...n where !v[i + k].isFinite { return false }; return true }
        func colour(_ q: [CGFloat]) -> CGColor { CGColor(colorSpace: space, components: [q[0], q[1], q[2], q[3] * s.alpha])! }
        while i < v.count {
            switch Int(v[i]) {
            case 0: stack.append(s); c.saveGState(); i += 1
            case 1: if let q = stack.popLast() { s = q; c.restoreGState() }; i += 1
            case 2: s.ctm = CGAffineTransform(a: v[i + 1], b: v[i + 2], c: v[i + 3], d: v[i + 4], tx: v[i + 5], ty: v[i + 6]).concatenating(s.ctm); i += 7
            case 3: path = CGMutablePath(); i += 1
            case 4: if !path.isEmpty { path.closeSubpath() }; i += 1
            case 5: if fine(2) { path.move(to: pt(1), transform: s.ctm) }; i += 3
            case 6: if fine(2) { path.isEmpty ? path.move(to: pt(1), transform: s.ctm) : path.addLine(to: pt(1), transform: s.ctm) }; i += 3
            case 7: if fine(4) { if path.isEmpty { path.move(to: pt(1), transform: s.ctm) }; path.addQuadCurve(to: pt(3), control: pt(1), transform: s.ctm) }; i += 5
            case 8: if fine(6) { if path.isEmpty { path.move(to: pt(1), transform: s.ctm) }; path.addCurve(to: pt(5), control1: pt(1), control2: pt(3), transform: s.ctm) }; i += 7
            case 9:
                if fine(5), v[i + 3] >= 0 { path.addArc(center: pt(1), radius: v[i + 3], startAngle: v[i + 4], endAngle: v[i + 5], clockwise: v[i + 6] != 0, transform: s.ctm) }
                i += 7
            case 10: // the floor shadow is many large, almost clear layers: smooth edges cost most of a frame there and cannot be seen
                c.setShouldAntialias(s.fill[3] * s.alpha > 0.04)
                c.setFillColor(colour(s.fill)); c.addPath(path); c.fillPath(); c.setShouldAntialias(true); i += 1
            case 11: // the pen is as wide, and as squashed, as the coordinates in force now
                if abs(s.ctm.a * s.ctm.d - s.ctm.b * s.ctm.c) > 1e-9, s.width > 0 {
                    var back = s.ctm.inverted()
                    c.saveGState(); c.concatenate(s.ctm)
                    c.setStrokeColor(colour(s.stroke)); c.setLineWidth(s.width); c.setLineCap(s.cap); c.setLineJoin(s.join)
                    if let p = path.copy(using: &back) { c.addPath(p); c.strokePath() }
                    c.restoreGState()
                }
                i += 1
            case 12: if path.isEmpty { c.clip(to: .zero) } else { c.addPath(path); c.clip() }; i += 1
            case 13: s.fill = [v[i + 1], v[i + 2], v[i + 3], v[i + 4]]; i += 5
            case 14: s.stroke = [v[i + 1], v[i + 2], v[i + 3], v[i + 4]]; i += 5
            case 15: s.width = v[i + 1]; i += 2
            case 16: s.cap = CGLineCap(rawValue: Int32(v[i + 1])) ?? .butt; i += 2
            case 17: s.join = CGLineJoin(rawValue: Int32(v[i + 1])) ?? .miter; i += 2
            case 18: s.alpha = v[i + 1]; i += 2
            default: assertionFailure("unknown drawing code \(v[i])"); return
            }
        }
        for _ in stack { c.restoreGState() }
    }
}

/// Pictures in memory that the window server reads directly, so that no frame is copied on its way to the screen. Three take turns:
/// one on the screen, one on its way, one being drawn.
final class Sheets {
    private var all: [(surface: IOSurface, context: CGContext)] = [], turn = 0

    func next(width: Int, height: Int, density: CGFloat) -> (surface: IOSurface, context: CGContext)? {
        if all.first?.surface.width != width || all.first?.surface.height != height {
            all = (0..<3).compactMap { _ in
                guard let s = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: 0x42475241 /* BGRA */]),
                      let c = Canvas.bitmap(width: width, height: height, density: density, on: s) else { return nil }
                if let p = Canvas.space.copyPropertyList() { IOSurfaceSetValue(s, kIOSurfaceColorSpace, p) }
                return (s, c)
            }
        }
        guard all.count == 3 else { return nil }
        for _ in 0..<3 { turn = (turn + 1) % 3; if !all[turn].surface.isInUse { break } }
        return all[turn]
    }
}
