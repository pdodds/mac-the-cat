import AppKit

/// `--rehearse`: the cat follows a made-up mouse for a few seconds, over everything, while the real pointer stays yours. Prints how it went.
/// `--icon <folder>`: draws the app icon, for build.sh.
final class Rehearsal {
    func run(_ pet: Pet) {
        let r = NSScreen.main!.frame, start = CACurrentMediaTime() + 0.5
        pet.script = { now in // across the screen, a pause, a shake, then left alone until it sleeps
            let t = max(0, now - start), y = r.minY + r.height * 0.5
            if t < 2 { return NSPoint(x: r.minX + r.width * (0.2 + 0.25 * t), y: y + 160 * sin(t * 3)) }
            return NSPoint(x: r.minX + r.width * 0.7, y: y + 160 * sin(6))
        }
        pet.start()
        for (t, trick) in [(3.0, "pawLeft"), (4.0, "meow"), (5.5, "purr360")] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { pet.perform(trick) } }
        var states: [String] = [], spent: [String: (time: Double, frames: Int, busy: Double)] = [:], was = (CACurrentMediaTime(), 0, 0.0)
        let watch = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
            if states.last != pet.state { states.append(pet.state) }
            let t = CACurrentMediaTime(), a = spent[pet.state] ?? (0, 0, 0)
            spent[pet.state] = (a.time + t - was.0, a.frames + pet.frames - was.1, a.busy + pet.busyTime - was.2); was = (t, pet.frames, pet.busyTime)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) {
            watch.invalidate(); pet.stop()
            print(states.joined(separator: " > "))
            for (s, a) in spent.sorted(by: { $0.key < $1.key }) where a.frames > 0 {
                print(String(format: "%@: %.0f frames a second, %.1f ms each, %.0f%% of one core", s, Double(a.frames) / a.time, a.busy / Double(a.frames) * 1000, a.busy / a.time * 100))
            }
            exit(pet.frames > 100 ? 0 : 1)
        }
    }

    static func icon(to folder: URL) {
        do {
            let engine = try CatEngine(resources: Main.resources)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
                let s = CGFloat(px), c = Canvas.bitmap(width: px, height: px, density: 1)!, plate = CGRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
                c.addPath(CGPath(roundedRect: plate, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil)); c.setFillColor(CGColor(srgbRed: 0.914, green: 0.71, blue: 0.227, alpha: 1)); c.fillPath()
                guard let cat = engine.still("black", clip: "sit", at: 0, spot: CGPoint(x: s * 0.52, y: s * 0.8), scale: s * 0.0062, side: s, density: 1) else { throw CatEngine.Failure(text: "nothing drawn") }
                c.saveGState(); c.translateBy(x: 0, y: s); c.scaleBy(x: 1, y: -1); c.draw(cat, in: CGRect(x: 0, y: 0, width: s, height: s)); c.restoreGState()
                try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("icon_\(name).png"))
            }
        } catch { print("icon: \(error.localizedDescription)"); exit(1) }
    }
}
