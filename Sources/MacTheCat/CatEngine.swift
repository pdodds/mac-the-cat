import AppKit
import JavaScriptCore

/// The animation code of the web page, running in JavaScriptCore. Everything here is in points, y down, from the top left of all screens.
final class CatEngine {
    struct Frame { var rect: CGRect; var state: String; var away: CGFloat; var scale: CGFloat }
    struct Failure: LocalizedError { let text: String; var errorDescription: String? { text } }
    static let resting: Set<String> = ["idle", "sit", "lieDown", "sleep"]

    var onHit: (String, CGPoint, CGFloat) -> Void = { _, _, _ in }
    var onMeow: (Double) -> Void = { _ in }
    var onState: (String, String) -> Void = { _, _ in }

    private let js: JSContext, host: JSValue, states: [String]
    private var error: String?, scale: CGFloat = 1
    private let sheets = Sheets()

    init(resources: URL) throws {
        guard let js = JSContext() else { throw Failure(text: "JavaScriptCore did not start") }
        self.js = js
        var broken: String?
        js.exceptionHandler = { _, e in broken = "\(e?.toString() ?? "?") \(e?.objectForKeyedSubscript("stack")?.toString() ?? "")" }
        for name in ["page/js/pose", "page/js/rig", "page/js/clips", "page/js/dog", "page/js/hamster", "page/js/rabbit", "page/js/controller", "host"] {
            let url = resources.appendingPathComponent("\(name).js")
            js.evaluateScript(try String(contentsOf: url, encoding: .utf8), withSourceURL: url)
            if let broken { throw Failure(text: "\(name).js: \(broken)") }
        }
        host = js.objectForKeyedSubscript("Host")
        states = host.objectForKeyedSubscript("STATES").toArray() as? [String] ?? []
        js.exceptionHandler = { [weak self] _, e in self?.error = e?.toString() ?? "?" }

        let native = JSValue(newObjectIn: js)!
        let hit: @convention(block) (String, Double, Double) -> Void = { [weak self] side, x, y in self?.onHit(side, CGPoint(x: x, y: y), self?.scale ?? 1) }
        let meow: @convention(block) (Double) -> Void = { [weak self] loud in self?.onMeow(loud) }
        let state: @convention(block) (String, String) -> Void = { [weak self] now, before in self?.onState(now, before) }
        native.setObject(hit, forKeyedSubscript: "hit" as NSString)
        native.setObject(meow, forKeyedSubscript: "meow" as NSString)
        native.setObject(state, forKeyedSubscript: "state" as NSString)
        js.setObject(native, forKeyedSubscript: "Native" as NSString)
    }

    @discardableResult private func call(_ name: String, _ args: Any...) -> JSValue? { host.invokeMethod(name, withArguments: args) }

    struct Animal { let id: String, label: String }
    lazy var animals: [Animal] = (call("animals")?.toArray() as? [[String: String]] ?? []).compactMap { d in
        d["id"].flatMap { id in d["label"].map { Animal(id: id, label: $0) } }
    }
    var voice: (animal: String, kind: String, coat: String) {
        let v = call("voice")?.toDictionary() as? [String: String] ?? [:]
        return (v["animal"] ?? "cat", v["kind"] ?? "cat", v["coat"] ?? "black")
    }

    func start(at p: CGPoint, animal: String, size: Double, calm: Bool) { call("start", ["x": p.x, "y": p.y, "animal": animal, "size": size, "calm": calm]) }
    func setAnimal(_ id: String) { call("animal", id) }
    func setSize(_ v: Double) { call("size", v) }
    func setCalm(_ on: Bool) { call("calm", on) }
    func setBounds(_ s: CGSize) { call("bounds", s.width, s.height) }
    func setView(_ r: CGRect) { call("view", r.minX, r.minY, r.maxX, r.maxY) }
    func move(_ p: CGPoint, _ t: TimeInterval) { call("move", p.x, p.y, t * 1000) }
    func press(_ side: String, _ p: CGPoint, _ t: TimeInterval) { call("press", side, p.x, p.y, t * 1000) }
    func scroll(_ dx: Double, _ dy: Double, _ t: TimeInterval) { call("scroll", dx, dy, t * 1000) }
    func meow(loud: Bool) { call("meow", loud ? 1 : 0) }
    func grab() -> Bool { call("grab")?.toBool() ?? false }
    func drop() { call("drop") }
    func trigger(_ clip: String) { call("trigger", clip) }

    /// Moves the cat on by `dt` seconds and draws it. Throws when the script failed, so that the caller can give the real pointer back.
    func frame(dt: Double, at t: TimeInterval, density: CGFloat) throws -> (Frame, IOSurface) {
        error = nil
        let n = Int(call("frame", dt, t * 1000, density)?.toInt32() ?? 0)
        if let error { throw Failure(text: error) }
        let o: [Double] = numbers("out", 8) { Array($0) } ?? []
        guard n > 0, o.count == 8, o.allSatisfy(\.isFinite) else { throw Failure(text: "empty frame") }
        scale = o[6]
        guard let (surface, sheet) = sheets.next(width: Int(o[2] * density), height: Int(o[3] * density), density: density) else { throw Failure(text: "no bitmap") }
        surface.lock(options: [], seed: nil)
        sheet.clear(CGRect(x: 0, y: 0, width: o[2] + 1, height: o[3] + 1))
        numbers("buffer", n) { Canvas.replay($0, on: sheet) }
        sheet.flush(); surface.unlock(options: [], seed: nil)
        let state = states.indices.contains(Int(o[4])) ? states[Int(o[4])] : "idle"
        return (Frame(rect: CGRect(x: o[0], y: o[1], width: o[2], height: o[3]), state: state, away: o[5], scale: o[6]), surface)
    }

    /// One animal, standing still, on a square picture. `spot` is where it stands.
    func still(_ id: String, clip: String, at t: Double, spot: CGPoint, scale: CGFloat, side: CGFloat, density: CGFloat) -> CGImage? {
        guard let c = Canvas.bitmap(width: Int(side * density), height: Int(side * density), density: density) else { return nil }
        let n = Int(call("still", id, clip, t, spot.x, spot.y, scale, density)?.toInt32() ?? 0)
        numbers("buffer", n) { Canvas.replay($0, on: c) }
        return c.makeImage()
    }
    /// The face the web page shows on its round buttons.
    func face(_ id: String, side: CGFloat, density: CGFloat = 2) -> CGImage? {
        guard let b = call("badge", id)?.toArray() as? [Double], b.count == 3 else { return nil }
        let k = side / 44
        return still(id, clip: "sit", at: 0, spot: CGPoint(x: b[0] * k, y: b[1] * k), scale: b[2] * k, side: side, density: density)
    }

    @discardableResult private func numbers<T>(_ name: String, _ n: Int, _ use: (UnsafeBufferPointer<Double>) -> T) -> T? {
        let ctx = js.jsGlobalContextRef
        guard n > 0, let ref = host.objectForKeyedSubscript(name)?.jsValueRef, let obj = JSValueToObject(ctx, ref, nil),
              JSObjectGetTypedArrayLength(ctx, obj, nil) >= n, let p = JSObjectGetTypedArrayBytesPtr(ctx, obj, nil) else { return nil }
        return use(UnsafeBufferPointer(start: p.assumingMemoryBound(to: Double.self), count: n))
    }
}
