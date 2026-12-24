import AVFoundation

/// The recordings of the web page, played by the same rules: a pat for a paw, a call for the volume, long ones while it purrs, rolls or sleeps.
final class Sounds {
    private struct Voice: Decodable { var loud, soft: [String]; var happy, sleep: String; var wait, again: Double? }
    private struct Book: Decodable { var loops: [String: [Double]]; var voices: [String: Voice] }
    private struct Playing { let player: AVAudioPlayerNode, speed: AVAudioUnitVarispeed; var goal: Float, fade: Double }

    var isOn = false { didSet { if !isOn { stop() } } }
    var who: () -> (animal: String, kind: String, coat: String) = { ("cat", "cat", "black") }

    private let folder: URL, book: Book
    private var engine = AVAudioEngine(), buffers: [String: AVAudioPCMBuffer] = [:]
    private var loops: [String: Playing] = [:], shots: [ObjectIdentifier: Playing] = [:]
    private var lastPlayed: [String: TimeInterval] = [:], lastHeard = 0.0, turn = 0, sleepingSince = 0.0

    init(resources: URL) throws {
        folder = resources.appendingPathComponent("page/sounds")
        book = try JSONDecoder().decode(Book.self, from: Data(contentsOf: folder.appendingPathComponent("sounds.json")))
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in self?.stop() }   // other headphones
    }

    // ---- what happened
    func paw(_ side: String) { play(side == "both" ? "pats" : "pat", vary: 0.16) }
    func meow(_ loud: Double) {
        let v = voice; DispatchQueue.main.asyncAfter(deadline: .now() + (v.wait ?? 0)) { [weak self] in self?.call(v, loud > 0.5) }      // the rabbit lifts its foot first
    }
    func change(to s: String, from before: String) {
        if s == "stretch" { play("rub") } else if before == "stretch", s != "spinFall" { play("drop") }
        if s == "spinFall" { play("fall", vary: 0) }
        if s == "sleep" { sleepingSince = now }
    }
    func frame(_ state: String, dt: Double) {
        guard isOn else { return }
        let v = voice
        for name in Set(loops.keys).union([v.happy, "roll", v.sleep]) {
            let want = name == v.happy && state == "purr360" || name == "roll" && state == "roll" || name == v.sleep && state == "sleep" && now - sleepingSince < 14      // it drops off after a while
            let long = name == v.sleep, roll = name == "roll"
            if want, loops[name] == nil { begin(name, rate: roll ? 1 : pitch, fade: long ? 1.2 : roll ? 0.08 : 0.35) }
            else if !want { loops[name]?.goal = 0; loops[name]?.fade = long ? 1.6 : roll ? 0.12 : 0.6 }
            guard let p = loops[name] else { continue }
            let step = Float(dt / p.fade), d = p.goal - p.player.volume
            p.player.volume += abs(d) < step ? d : d > 0 ? step : -step
            if p.goal == 0, p.player.volume <= 0 { drop(p); loops[name] = nil }
        }
        if !loops.isEmpty || !shots.isEmpty { lastHeard = now } else if engine.isRunning, now - lastHeard > 8 { engine.stop() }
    }

    // ---- how
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var voice: Voice { let w = who(); return book.voices[w.animal] ?? book.voices[w.kind] ?? book.voices["cat"]! }
    private var pitch: Float { ["orange": 0.88, "black": 1.06][who().coat] ?? 1 }                      // the orange cat is the bigger one
    private func call(_ v: Voice, _ loud: Bool) {
        let n: String
        if loud { turn = (turn + 1 + Int.random(in: 0...1)) % v.loud.count; n = v.loud[turn] } else { n = v.soft.randomElement()! }
        guard play(n, rate: pitch, gap: loud ? 0.7 : 0.35, group: "meow"), loud, let again = v.again else { return }
        let second = v.loud[(turn + 1) % v.loud.count], animal = who().animal                          // barks are short: two in one breath
        DispatchQueue.main.asyncAfter(deadline: .now() + again) { [weak self] in if self?.who().animal == animal { self?.play(second, gain: 0.8) } }
    }
    private func buffer(_ name: String) -> AVAudioPCMBuffer? {
        if let b = buffers[name] { return b }
        guard let f = try? AVAudioFile(forReading: folder.appendingPathComponent("\(name).mp3")) else { return nil }
        let rate = f.processingFormat.sampleRate, cut = book.loops[name] ?? [0, Double(f.length) / rate], from = AVAudioFramePosition(cut[0] * rate), n = AVAudioFrameCount(min(cut[1] * rate, Double(f.length - from)))
        guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n) else { return nil }
        f.framePosition = from; do { try f.read(into: b, frameCount: n) } catch { return nil }
        buffers[name] = b; return b
    }
    private func make(_ b: AVAudioPCMBuffer, rate: Float, volume: Float) -> Playing? {
        let p = Playing(player: AVAudioPlayerNode(), speed: AVAudioUnitVarispeed(), goal: 1, fade: 0.2)
        engine.attach(p.player); engine.attach(p.speed)
        engine.connect(p.player, to: p.speed, format: b.format); engine.connect(p.speed, to: engine.mainMixerNode, format: b.format)
        p.speed.rate = rate; p.player.volume = volume
        if !engine.isRunning { do { try engine.start() } catch { NSLog("Mac the Cat: no sound: %@", "\(error)"); drop(p); return nil } }
        lastHeard = now; return p
    }
    private func drop(_ p: Playing) { p.player.stop(); engine.detach(p.player); engine.detach(p.speed) }
    @discardableResult private func play(_ name: String, rate: Float = 1, vary: Float = 0.1, gain: Float = 1, gap: Double = 0.04, group: String? = nil) -> Bool {
        guard isOn, now - (lastPlayed[group ?? name] ?? -9) >= gap, let b = buffer(name), let p = make(b, rate: rate * (1 + .random(in: -0.5...0.5) * vary), volume: gain) else { return false }
        lastPlayed[group ?? name] = now
        let id = ObjectIdentifier(p.player); shots[id] = p
        p.player.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { [weak self] _ in DispatchQueue.main.async { if let self, let p = self.shots.removeValue(forKey: id) { self.drop(p) } } }
        p.player.play(); return true
    }
    private func begin(_ name: String, rate: Float, fade: Double) {
        guard let b = buffer(name), var p = make(b, rate: rate, volume: 0) else { return }
        p.fade = fade; p.player.scheduleBuffer(b, at: nil, options: .loops); p.player.play(); loops[name] = p
    }
    private func stop() { engine.stop(); engine = AVAudioEngine(); loops = [:]; shots = [:] }
}
