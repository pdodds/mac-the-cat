import AppKit
import Carbon.HIToolbox
import ServiceManagement

@main enum Main {
    static func main() {
        Settings.register()
        let args = CommandLine.arguments, app = NSApplication.shared
        if let i = args.firstIndex(of: "--icon"), i + 1 < args.count { Rehearsal.icon(to: URL(fileURLWithPath: args[i + 1])); return }
        if args.contains("--open-at-login") {
            do { try SMAppService.mainApp.register() } catch { print("Open at Login: \(error.localizedDescription)"); exit(1) }
            print(SMAppService.mainApp.status == .enabled ? "Open at Login is on" : "Allow Mac the Cat in System Settings > General > Login Items"); return
        }
        app.setActivationPolicy(.accessory)
        let delegate = App(); app.delegate = delegate
        if args.contains("--rehearse") { delegate.rehearsal = Rehearsal() }
        withExtendedLifetime(delegate) { app.run() }
    }
    static let resources = Bundle.main.resourceURL!
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var rehearsal: Rehearsal?
    private var pet: Pet?, item: NSStatusItem?, hotKey: EventHotKeyRef?
    private var faces: [String: NSImage] = [:]

    func applicationDidFinishLaunching(_ n: Notification) {
        if rehearsal == nil, let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 { NSApp.terminate(nil); return }   // one cat is enough
        do { pet = try Pet(resources: Main.resources) } catch { failed(error); NSApp.terminate(nil); return }
        pet?.onFailure = { [weak self] in Settings.isOn = false; self?.failed($0); self?.refresh() }
        if let rehearsal { rehearsal.run(pet!); return }
        let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); item = s
        s.button?.image = Self.glyph; s.button?.setAccessibilityLabel("Mac the Cat")
        let menu = NSMenu(); menu.delegate = self; s.menu = menu
        registerHotKey()
        if Settings.isOn { pet?.start() }
        refresh()
    }
    func applicationWillTerminate(_ n: Notification) { pet?.stop() }
    /// Opening the app again brings up the menu at the pointer, for when the menu bar is hidden or too full to show the cat.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool {
        DispatchQueue.main.async { [weak self] in self?.item?.menu?.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
        return false
    }

    private func failed(_ e: Error) {
        let a = NSAlert(); a.messageText = "The cat has stopped"; a.informativeText = "Your normal pointer is back.\n\n\(e.localizedDescription)"
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    private func refresh() { item?.button?.appearsDisabled = pet?.isRunning != true }

    /// The cat of the web page's own icon.
    private static let glyph: NSImage = {
        let i = NSImage(contentsOf: Main.resources.appendingPathComponent("page/glyph.svg")) ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: nil)!
        i.size = NSSize(width: 18, height: 18); i.isTemplate = true; return i
    }()

    // ---------------------------------------------------------------- menu
    func menuNeedsUpdate(_ m: NSMenu) {
        guard let pet else { return }
        m.removeAllItems()
        func add(_ title: String, _ on: Bool? = nil, to menu: NSMenu? = nil, image: NSImage? = nil, _ run: @escaping () -> Void) -> NSMenuItem {
            let i = ActionItem(title, run); i.image = image; if let on { i.state = on ? .on : .off }; (menu ?? m).addItem(i); return i
        }
        func sub(_ title: String) -> NSMenu { let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""), s = NSMenu(title: title); i.submenu = s; m.addItem(i); return s }

        let on = add("Use the Cat as Pointer", pet.isRunning) { [weak self] in self?.toggle() }
        on.keyEquivalent = "c"; on.keyEquivalentModifierMask = [.control, .option, .command]
        m.addItem(.separator())
        let animals = sub("Animal")
        for a in pet.engine.animals { _ = add(a.label, a.id == Settings.animal, to: animals, image: face(a.id)) { pet.setAnimal(a.id) } }
        let sizes = sub("Size")
        for (name, v) in Settings.sizes { _ = add(name, abs(v - Settings.size) < 0.01, to: sizes) { pet.setSize(v) } }
        let tricks = sub("Tricks")
        for (name, t) in [("Meow", "meow"), ("Purr", "purr360"), ("Tumble", "spinFall"), ("Roll", "roll"), ("Stretch", "stretch"), ("Load", "loading")] { add(name, to: tricks) { pet.perform(t) }.isEnabled = pet.isRunning }
        tricks.autoenablesItems = false
        m.addItem(.separator())
        _ = add("Mark the Exact Point", Settings.tip) { Settings.tip.toggle() }
        _ = add("Hide While Typing", Settings.typing) { Settings.typing.toggle() }
        _ = add("Sounds", Settings.sound) { Settings.sound.toggle(); pet.sounds.isOn = Settings.sound }
        _ = add("Open at Login", SMAppService.mainApp.status == .enabled) { [weak self] in
            do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } }
            catch { let a = NSAlert(error: error); NSApp.activate(ignoringOtherApps: true); a.runModal() }
            self?.refresh()
        }
        m.addItem(.separator())
        _ = add("Quit Mac the Cat") { NSApp.terminate(nil) }
    }
    private func face(_ id: String) -> NSImage? {
        if let f = faces[id] { return f }
        let f = pet?.engine.face(id, side: 24).map { NSImage(cgImage: $0, size: NSSize(width: 24, height: 24)) }; faces[id] = f; return f
    }
    func toggle() {
        guard let pet else { return }
        pet.forgetPause(); pet.isRunning ? pet.stop() : pet.start(); Settings.isOn = pet.isRunning; refresh()
    }

    /// Control-Option-Command-C, anywhere: a way back to the normal pointer that needs no pointing. This kind of shortcut needs no permission.
    private func registerHotKey() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in Unmanaged<App>.fromOpaque(me!).takeUnretainedValue().toggle(); return noErr }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature: 0x43415421, id: 1), GetApplicationEventTarget(), 0, &hotKey)
    }
}

private final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) { self.run = run; super.init(title: title, action: #selector(go), keyEquivalent: ""); target = self }
    required init(coder: NSCoder) { fatalError() }
    @objc private func go() { run() }
}
