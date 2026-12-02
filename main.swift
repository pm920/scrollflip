import Cocoa
import CoreGraphics

// ─────────────────────────────────────────────────────────────────────────────
// ScrollFlip — inverts mouse-wheel scrolling independently of the trackpad.
//
// macOS exposes a single global "natural scrolling" switch that applies to every
// pointing device. This taps the event stream, classifies each scroll event as
// trackpad-class or wheel-class, and negates only the ones you asked for.
// ─────────────────────────────────────────────────────────────────────────────

// Scroll-event fields. Several have no Swift enum case, so all are built from
// their raw HID values for consistency.
private let fDeltaY      = CGEventField(rawValue: 11)!   // line delta, vertical
private let fDeltaX      = CGEventField(rawValue: 12)!   // line delta, horizontal
private let fContinuous  = CGEventField(rawValue: 88)!   // pixel-based (trackpad/Magic Mouse)
private let fFixedY      = CGEventField(rawValue: 93)!
private let fFixedX      = CGEventField(rawValue: 94)!
private let fPointY      = CGEventField(rawValue: 96)!   // pixel delta, vertical
private let fPointX      = CGEventField(rawValue: 97)!   // pixel delta, horizontal
private let fPhase       = CGEventField(rawValue: 99)!   // trackpad gesture phase
private let fMomentum    = CGEventField(rawValue: 123)!  // post-flick momentum phase

// MARK: - Settings

final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    private init() {
        d.register(defaults: [
            Key.enabled: true,
            Key.mouseV: true,          // the whole point: wheel opposite the trackpad
            Key.mouseH: false,
            Key.trackpadV: false,      // trackpad keeps whatever macOS is set to
            Key.trackpadH: false,
        ])
    }

    enum Key {
        static let enabled   = "enabled"
        static let mouseV    = "reverseMouseVertical"
        static let mouseH    = "reverseMouseHorizontal"
        static let trackpadV = "reverseTrackpadVertical"
        static let trackpadH = "reverseTrackpadHorizontal"
    }

    var enabled: Bool   { get { d.bool(forKey: Key.enabled) }   set { d.set(newValue, forKey: Key.enabled) } }
    var mouseV: Bool    { get { d.bool(forKey: Key.mouseV) }    set { d.set(newValue, forKey: Key.mouseV) } }
    var mouseH: Bool    { get { d.bool(forKey: Key.mouseH) }    set { d.set(newValue, forKey: Key.mouseH) } }
    var trackpadV: Bool { get { d.bool(forKey: Key.trackpadV) } set { d.set(newValue, forKey: Key.trackpadV) } }
    var trackpadH: Bool { get { d.bool(forKey: Key.trackpadH) } set { d.set(newValue, forKey: Key.trackpadH) } }
}

// MARK: - Event tap

final class ScrollTap {
    static let shared = ScrollTap()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }

        let mask = (1 << CGEventType.scrollWheel.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,                 // active tap: may modify events
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, _ in handle(type: type, event: event) },
            userInfo: nil
        ) else { return false }

        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        tap = port
        source = src
        return true
    }

    func stop() {
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let src = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        CFMachPortInvalidate(port)
        tap = nil
        source = nil
    }

    fileprivate func reEnable() {
        if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }
    }
}

/// Negate one axis across all three representations macOS carries for it.
/// Order matters: writing the line delta clears the fixed-point value, so it
/// goes first and the finer-grained fields are restored after.
@inline(__always)
private func flip(_ e: CGEvent, line: CGEventField, fixed: CGEventField, point: CGEventField) {
    let l = e.getIntegerValueField(line)
    let f = e.getDoubleValueField(fixed)
    let p = e.getIntegerValueField(point)
    if l != 0 { e.setIntegerValueField(line, value: -l) }
    if f != 0 { e.setDoubleValueField(fixed, value: -f) }
    if p != 0 { e.setIntegerValueField(point, value: -p) }
}

private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
    // The system disables a tap that is slow to respond or that trips a secure
    // input window. Both are recoverable; just switch it back on.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        ScrollTap.shared.reEnable()
        return Unmanaged.passUnretained(event)
    }
    guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }

    let s = Settings.shared
    guard s.enabled else { return Unmanaged.passUnretained(event) }

    // Trackpads (and Magic Mouse) send pixel-precise events carrying a gesture
    // phase; a wheel sends discrete line clicks with no phase at all.
    let isTrackpad = event.getIntegerValueField(fContinuous) != 0
        || event.getIntegerValueField(fPhase) != 0
        || event.getIntegerValueField(fMomentum) != 0

    if isTrackpad ? s.trackpadV : s.mouseV { flip(event, line: fDeltaY, fixed: fFixedY, point: fPointY) }
    if isTrackpad ? s.trackpadH : s.mouseH { flip(event, line: fDeltaX, fixed: fFixedX, point: fPointX) }

    return Unmanaged.passUnretained(event)
}

// MARK: - Menu bar

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self
        rebuildMenu()

        if hasAccessibility(prompt: true) {
            startTapping()
        } else {
            // The grant lands asynchronously once the user flips the switch in
            // System Settings, so poll until it does rather than making them relaunch.
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] t in
                guard hasAccessibility(prompt: false) else { return }
                t.invalidate()
                self?.permissionTimer = nil
                self?.startTapping()
                self?.rebuildMenu()
            }
        }
    }

    private func startTapping() {
        if Settings.shared.enabled { ScrollTap.shared.start() }
        updateIcon()
    }

    private func updateIcon() {
        let ok = Settings.shared.enabled && ScrollTap.shared.isRunning
        let name = ok ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down.circle"
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "ScrollFlip")
        img?.isTemplate = true
        statusItem.button?.image = img
        statusItem.button?.appearsDisabled = !ok
    }

    // MARK: Menu construction

    private func rebuildMenu() {
        guard let menu = statusItem.menu else { return }
        menu.removeAllItems()

        if !hasAccessibility(prompt: false) {
            add(menu, "⚠️  Needs Accessibility permission", #selector(openAccessibilitySettings))
            menu.addItem(.separator())
        }

        add(menu, "Active", #selector(toggleEnabled), on: Settings.shared.enabled)
        menu.addItem(.separator())

        menu.addItem(header("Mouse wheel"))
        add(menu, "Reverse vertical", #selector(toggleMouseV), on: Settings.shared.mouseV, indent: 1)
        add(menu, "Reverse horizontal", #selector(toggleMouseH), on: Settings.shared.mouseH, indent: 1)

        menu.addItem(header("Trackpad"))
        add(menu, "Reverse vertical", #selector(toggleTrackpadV), on: Settings.shared.trackpadV, indent: 1)
        add(menu, "Reverse horizontal", #selector(toggleTrackpadH), on: Settings.shared.trackpadH, indent: 1)

        menu.addItem(.separator())
        add(menu, "Start at Login", #selector(toggleLaunchAtLogin), on: LaunchAtLogin.isEnabled)
        add(menu, "Quit ScrollFlip", #selector(quit))
        updateIcon()
    }

    private func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        return item
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector,
                     on: Bool? = nil, indent: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.indentationLevel = indent
        if let on { item.state = on ? .on : .off }
        menu.addItem(item)
        return item
    }

    // MARK: Actions

    @objc private func toggleEnabled() {
        Settings.shared.enabled.toggle()
        if Settings.shared.enabled { ScrollTap.shared.start() } else { ScrollTap.shared.stop() }
        rebuildMenu()
    }

    @objc private func toggleMouseV()    { Settings.shared.mouseV.toggle();    rebuildMenu() }
    @objc private func toggleMouseH()    { Settings.shared.mouseH.toggle();    rebuildMenu() }
    @objc private func toggleTrackpadV() { Settings.shared.trackpadV.toggle(); rebuildMenu() }
    @objc private func toggleTrackpadH() { Settings.shared.trackpadH.toggle(); rebuildMenu() }

    @objc private func toggleLaunchAtLogin() {
        LaunchAtLogin.isEnabled.toggle()
        rebuildMenu()
    }

    @objc private func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) { rebuildMenu() }
}

private func hasAccessibility(prompt: Bool) -> Bool {
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
    return AXIsProcessTrustedWithOptions(opts)
}

// MARK: - Launch at login

enum LaunchAtLogin {
    private static let label = Bundle.main.bundleIdentifier ?? "io.github.pm920.scrollflip"
    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        get { FileManager.default.fileExists(atPath: plistURL.path) }
        set { newValue ? enable() : disable() }
    }

    private static func enable() {
        let exe = Bundle.main.executablePath ?? ""
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [exe],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive",
        ]
        try? FileManager.default.createDirectory(
            at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try? PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: 0)
        try? data?.write(to: plistURL)
    }

    private static func disable() {
        try? FileManager.default.removeItem(at: plistURL)
    }
}

// MARK: - Entry point

// A second copy would flip every event back. The login agent starts the binary
// directly, so LaunchServices does not stop a duplicate; do it here.
if let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id)
       .contains(where: { $0.processIdentifier != getpid() }) {
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu-bar only, no Dock icon
app.run()
