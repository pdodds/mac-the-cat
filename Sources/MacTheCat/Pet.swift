import AppKit

/// Runs the cat: reads the mouse, moves the cat on, draws it, and keeps the Mac's own pointer hidden meanwhile.
final class Pet: NSObject {
    let engine: CatEngine, sounds: Sounds
    var onFailure: (Error) -> Void = { _ in }
    private(set) var isRunning = false
    private(set) var frames = 0, busyTime = 0.0, state = "idle"

    private let overlay = Overlay(), cursor = SystemCursor(), volume = Volume()
    private let tips = TipImages()
    private var link: CADisplayLink?, linkScreen = -1, monitors: [Any] = [], timer: Timer?
    private var last = 0.0, lastPoint = CGPoint(x: -1, y: -1), lastMoved = 0.0, lastInput = 0.0
    private var dragFrom: CGPoint?, gripping = false, failures = 0
    private var alpha: Float = 1, tipAlpha: Float = 0

    /// Stands in for the mouse in a rehearsal; the real pointer then stays as it is.
    var script: ((TimeInterval) -> NSPoint)?

    init(resources: URL) throws {
        engine = try CatEngine(resources: resources); sounds = try Sounds(resources: resources)
        super.init()
        sounds.isOn = Settings.sound; sounds.who = { [unowned self] in engine.voice }
        overlay.rebuild(visible: false)
        engine.start(at: overlay.toCat(NSEvent.mouseLocation), animal: Settings.animal, size: Settings.size, calm: calm)
        engine.setBounds(overlay.size)
        engine.onHit = { [unowned self] side, p, s in sounds.paw(side); if !calm { overlay.ripple(at: p, scale: side == "both" ? s * 1.4 : s, tilt: sin(22 * .pi / 180)) } }
        engine.onMeow = { [unowned self] in sounds.meow($0) }
        engine.onState = { [unowned self] in state = $0; sounds.change(to: $0, from: $1) }
        volume.onChange = { [unowned self] up in guard isRunning else { return }; reveal(); engine.meow(loud: up) }

        let c = NotificationCenter.default, w = NSWorkspace.shared.notificationCenter, d = DistributedNotificationCenter.default()
        c.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        w.addObserver(self, selector: #selector(calmChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        // the lock screen and another user's session need the real pointer
        for n in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] { w.addObserver(self, selector: #selector(leave), name: n, object: nil) }
        for n in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] { w.addObserver(self, selector: #selector(comeBack), name: n, object: nil) }
        d.addObserver(self, selector: #selector(locked), name: .init("com.apple.screenIsLocked"), object: nil)
        d.addObserver(self, selector: #selector(unlocked), name: .init("com.apple.screenIsUnlocked"), object: nil)
    }

    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var isLocked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false

    // ---------------------------------------------------------------- on and off
    func start() {
        guard !isRunning else { return }
        if isLocked { paused = true; return }               // opened behind the lock screen, which needs the real pointer: begin at the unlock
        isRunning = true; failures = 0; last = 0; lastInput = CACurrentMediaTime(); lastMoved = lastInput; alpha = 1
        overlay.show(); listen(); follow(overlay.toCat(point(lastInput)))
        if script == nil { cursor.hide() }
    }
    func stop() {
        guard isRunning else { return }
        isRunning = false; cursor.show(); release()
        link?.invalidate(); link = nil; linkScreen = -1; timer?.invalidate(); timer = nil
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        sounds.frame("", dt: 1); overlay.hide()
    }
    private var paused = false                              // the screen is locked or asleep
    @objc private func leave() { if isRunning { stop(); paused = true } }
    @objc private func comeBack() { if paused, !isLocked { paused = false; start() } }
    @objc private func locked() { isLocked = true; leave() }
    @objc private func unlocked() { isLocked = false; comeBack() }
    func forgetPause() { paused = false }
    var isOn: Bool { isRunning || paused }
    @objc private func calmChanged() { engine.setCalm(calm) }
    @objc private func screensChanged() {
        overlay.rebuild(visible: isRunning); engine.setBounds(overlay.size); linkScreen = -1
        lastPoint = CGPoint(x: -1, y: -1); if isRunning { follow(overlay.toCat(point(CACurrentMediaTime()))) }
    }

    func setSize(_ v: Double) { Settings.size = v; engine.setSize(v); reveal() }
    func setAnimal(_ id: String) { Settings.animal = id; engine.setAnimal(id); reveal() }
    func perform(_ trick: String) { reveal(); engine.trigger(trick) }

    // ---------------------------------------------------------------- the mouse
    private func listen() {
        // Mouse events meant for other apps can be watched without any permission; typing cannot, and is not.
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .scrollWheel]
        if script == nil {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] in self?.handle($0) }) { monitors.append(m) }
            if let m = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] in self?.handle($0); return $0 }) { monitors.append(m) }
        }
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in // events do not reach us everywhere, such as in our own menu
            guard let self, link?.isPaused == true, hypot(point(0).x - overlay.origin.x - lastPoint.x, overlay.origin.y - point(0).y - lastPoint.y) > 0.5 else { return }
            wake()
        }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func point(_ t: TimeInterval) -> NSPoint { script?(t) ?? NSEvent.mouseLocation }
    private func location(_ e: NSEvent) -> CGPoint {
        guard let p = e.cgEvent?.location, let main = NSScreen.screens.first else { return overlay.toCat(NSEvent.mouseLocation) }
        return overlay.toCat(NSPoint(x: p.x, y: main.frame.maxY - p.y))
    }
    private func handle(_ e: NSEvent) {
        let p = location(e), t = e.timestamp
        switch e.type {
        case .scrollWheel:
            let k = e.hasPreciseScrollingDeltas ? 1.0 : 16.0
            if e.scrollingDeltaX != 0 || e.scrollingDeltaY != 0 { wake(); engine.scroll(-e.scrollingDeltaX * k, -e.scrollingDeltaY * k, t) }
            return
        case .leftMouseDown where !e.modifierFlags.contains(.control): dragFrom = p; press("left", p, t)
        case .leftMouseDown, .rightMouseDown: press("right", p, t)
        case .otherMouseDown: press("both", p, t)
        case .leftMouseUp: release()
        case .leftMouseDragged:
            moved(p, t)
            if let a = dragFrom, !gripping, hypot(p.x - a.x, p.y - a.y) > 4 { gripping = engine.grab() }        // it takes hold of what is dragged
        default: moved(p, t)
        }
    }
    private func press(_ side: String, _ p: CGPoint, _ t: TimeInterval) { wake(); lastPoint = p; lastMoved = CACurrentMediaTime(); engine.press(side, p, t) }
    private func moved(_ p: CGPoint, _ t: TimeInterval) {
        guard hypot(p.x - lastPoint.x, p.y - lastPoint.y) > 0.01 else { return }
        wake(); lastPoint = p; lastMoved = CACurrentMediaTime(); engine.move(p, t)
    }
    private func release() { dragFrom = nil; if gripping { gripping = false; engine.drop() } }
    private func reveal() { lastMoved = CACurrentMediaTime(); wake() }
    private func wake() {
        lastInput = CACurrentMediaTime()
        if let link, link.isPaused { last = 0; link.isPaused = false }
    }

    // ---------------------------------------------------------------- frames
    /// Keeps step with the screen the pointer is on.
    private func follow(_ p: CGPoint) {
        guard let s = overlay.screen(at: p), s.index != linkScreen || link == nil else { return }
        linkScreen = s.index; engine.setView(s.frame); link?.invalidate()
        let l = s.view.displayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l; rate = 0
    }
    private var rate: Float = 0
    private func pace(_ fps: Float) { // a resting cat does not need every frame
        guard fps != rate else { return }; rate = fps
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: min(fps, 60), maximum: fps, preferred: fps)
    }

    /// The Mac hides its pointer while you type; a film in full screen does so when the mouse is left alone. The cat does the same.
    private func shouldHide(_ now: TimeInterval) -> Bool {
        let idle = now - lastMoved; if idle < 0.4 { return false }
        if idle > 3, NSApp.currentSystemPresentationOptions.contains(.fullScreen) { return true }
        let key = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)      // only when, never what
        if key < 0.2, CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: [.maskCommand, .maskControl]) { lastTyped = now - key }
        return Settings.typing && lastTyped > lastMoved
    }
    private var lastTyped = 0.0

    @objc private func tick(_ l: CADisplayLink) {
        guard isRunning else { return }
        let now = CACurrentMediaTime(), dt = min(last == 0 ? 1.0 / 60 : now - last, 0.05); last = now
        guard dt > 0 else { return }
        if script == nil, gripping, NSEvent.pressedMouseButtons & 1 == 0 { release() }        // the button came up where we could not see it
        let p = overlay.toCat(point(now)); moved(p, now); follow(p)

        let hidden = shouldHide(now), fade = Float(1 - exp(-dt / (hidden ? 0.08 : 0.04)))
        alpha += ((hidden ? 0 : 1) - alpha) * fade; if hidden, alpha < 0.01 { alpha = 0 }
        do {
            let (f, image) = try engine.frame(dt: dt, at: now, density: overlay.density)
            failures = 0; frames += 1
            // the web page only marks the exact spot while the cat is busy somewhere else
            let lost = f.away > (f.state == "spinFall" || f.state == "purr360" ? 16 : 70), want: Float = Settings.tip || lost ? 1 : 0
            tipAlpha += (want - tipAlpha) * Float(1 - exp(-dt / 0.08)); if want == 0, tipAlpha < 0.02 { tipAlpha = 0 }
            let tip = tips.image(for: cursor.currentShape())
            overlay.draw(cat: image, in: f.rect, tip: (tip.image, CGRect(x: p.x - tip.spot.x, y: p.y - tip.spot.y, width: tip.size.width, height: tip.size.height), tipAlpha), alpha: alpha)
            sounds.frame(alpha > 0 ? f.state : "", dt: dt)
            pace(now - lastInput < 0.6 || !CatEngine.resting.contains(f.state) ? 120 : f.state == "sleep" ? 15 : 30)
            if alpha == 0 { l.isPaused = true }
        } catch {
            failures += 1; NSLog("Mac the Cat: %@", error.localizedDescription)
            if failures > 5 { stop(); onFailure(error) }                 // no cat is worse than an ordinary pointer
        }
        busyTime += CACurrentMediaTime() - now
    }
}

/// What marks the exact point of a click: a small dot at the tip of the paw, or the shape the app asks for, such as a text bar.
final class TipImages {
    struct Tip { let image: Any, size: CGSize, spot: CGPoint }
    private lazy var dot = Self.dot(CGColor(srgbRed: 0.02, green: 0.02, blue: 0.02, alpha: 1))
    private lazy var amber = Self.dot(CGColor(srgbRed: 0.918, green: 0.718, blue: 0.235, alpha: 1))
    private var last: (NSImage, Tip)?

    func image(for shape: SystemCursor.Shape) -> Tip {
        switch shape {
        case .arrow: return dot
        case .hand: return amber                              // a link
        case let .other(image, spot):
            if let last, last.0 === image { return last.1 }
            let t = Tip(image: image.layerContents(forContentsScale: 2), size: image.size, spot: spot); last = (image, t); return t
        }
    }
    private static func dot(_ fill: CGColor) -> Tip {
        let side: CGFloat = 12, c = Canvas.bitmap(width: 24, height: 24, density: 2)!
        for (r, colour) in [(4.4, CGColor(srgbRed: 0.965, green: 0.965, blue: 0.953, alpha: 1)), (2.8, fill)] { c.setFillColor(colour); c.fillEllipse(in: CGRect(x: 6 - r, y: 6 - r, width: 2 * r, height: 2 * r)) }
        return Tip(image: c.makeImage()!, size: CGSize(width: side, height: side), spot: CGPoint(x: 6, y: 6))
    }
}
