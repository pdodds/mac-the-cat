import AppKit

/// Hides the Mac's own pointer while another app is in front, and reads what shape it would have.
///
/// `CGDisplayHideCursor` only works for the app in front. Setting `SetsCursorInBackground` on our window server connection lifts that.
/// It is a private call, so it is looked up at run time and its absence is not fatal. The window server undoes the hiding by itself when
/// this process ends, however it ends.
final class SystemCursor {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
    private typealias Number = @convention(c) () -> Int32
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }      // -2: RTLD_DEFAULT
    }
    private let visible = symbol("CGCursorIsVisible", Number.self), seed = symbol("CGSCurrentCursorSeed", Number.self)
    private let lock = NSLock()
    private var wanted = false, hides = 0
    private var lastBeat = ProcessInfo.processInfo.systemUptime, watch: DispatchSourceTimer?

    /// False when this version of macOS no longer has the private calls.
    let canHide: Bool

    init() {
        if let id = Self.symbol("CGSMainConnectionID", Connection.self), let set = Self.symbol("CGSSetConnectionProperty", SetProperty.self) {
            canHide = set(id(), id(), "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
        } else { canHide = false }
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        t.schedule(deadline: .now() + 0.25, repeating: 0.25); t.setEventHandler { [weak self] in self?.check() }; t.resume(); watch = t
    }

    func hide() { lock.withLock { wanted = true; lastBeat = ProcessInfo.processInfo.systemUptime; if hides == 0 { conceal() } } }
    func show() { lock.withLock { wanted = false; reveal() } }

    private func conceal() { if canHide, CGDisplayHideCursor(CGMainDisplayID()) == .success { hides += 1 } }
    private func reveal() { while hides > 0 { CGDisplayShowCursor(CGMainDisplayID()); hides -= 1 } }

    /// Four times a second, off the main thread: hide the pointer again if something brought it back, and give it back if this app hangs.
    private func check() {
        DispatchQueue.main.async { [weak self] in guard let self else { return }; self.lock.withLock { self.lastBeat = ProcessInfo.processInfo.systemUptime } }
        lock.withLock {
            guard wanted else { return }
            if ProcessInfo.processInfo.systemUptime - lastBeat > 2 { reveal() } else if hides == 0 || visible?() == 1 { reveal(); conceal() }
        }
    }

    // ---- its shape
    enum Shape { case arrow, hand, other(NSImage, NSPoint) }
    private var lastSeed: Int32?, shape = Shape.arrow
    private static func same(_ a: NSCursor, _ b: NSCursor) -> Bool {
        a === b || a.hotSpot == b.hotSpot && a.image.size == b.image.size && a.image.tiffRepresentation == b.image.tiffRepresentation
    }
    /// What the app under the pointer asks for, looked up only when it changes.
    func currentShape() -> Shape {
        let s = seed?() ?? 0
        if s == lastSeed { return shape }
        lastSeed = s
        guard seed != nil, let c = NSCursor.currentSystem, c.image.size.width > 1 else { shape = .arrow; return shape }
        shape = Self.same(c, .arrow) ? .arrow : Self.same(c, .pointingHand) ? .hand : .other(c.image, c.hotSpot)
        return shape
    }
}
