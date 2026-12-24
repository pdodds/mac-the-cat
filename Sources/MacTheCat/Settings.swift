import Foundation

enum Settings {
    private static let d = UserDefaults.standard
    static func register() { d.register(defaults: ["on": true, "animal": "black", "size": 0.75, "tip": true, "sound": false, "typing": true]) }
    static var isOn: Bool { get { d.bool(forKey: "on") } set { d.set(newValue, forKey: "on") } }
    static var animal: String { get { d.string(forKey: "animal") ?? "black" } set { d.set(newValue, forKey: "animal") } }
    static var size: Double { get { min(3, max(0.2, d.double(forKey: "size"))) } set { d.set(newValue, forKey: "size") } }
    static var tip: Bool { get { d.bool(forKey: "tip") } set { d.set(newValue, forKey: "tip") } }
    static var sound: Bool { get { d.bool(forKey: "sound") } set { d.set(newValue, forKey: "sound") } }
    static var typing: Bool { get { d.bool(forKey: "typing") } set { d.set(newValue, forKey: "typing") } }
    /// The web page draws the cat at 1.16 points per unit; a standing cat is about 100 units tall.
    static let sizes: [(String, Double)] = [("Small", 0.5), ("Medium", 0.75), ("Large (as on the Web Page)", 1.16)]
}
