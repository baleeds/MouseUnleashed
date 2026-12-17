import AppKit
import ServiceManagement

private enum Keys {
    static let enabled = "enabled"
    static let sensitivity = "sensitivity"
    static let invertH = "invertHorizontal"
    static let invertV = "invertVertical"
    static let follow = "followFingers"
    static let welcomed = "shownWelcome"
}

/// Finger-following sends the Dock the swipe events it reads from macOS 27 on.
private let followFingersAvailable =
    ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))

private enum Sensitivity: Int, CaseIterable {
    case low, medium, high
    var title: String { ["Low (longer swipe)", "Medium", "High (shorter swipe)"][rawValue] }
    var threshold: Float { [0.13, 0.085, 0.055][rawValue] }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    private let touch = MultitouchManager.shared
    private lazy var suppressor = ScrollSuppressor { [engine = touch.engine] in engine.shouldSuppressScroll }
    private var statusItem: NSStatusItem!
    private var watchdog: Timer?
    private let dock = DockSwipePoster()
    private var deviceWatcher: DeviceWatcher?

    func applicationDidFinishLaunching(_ notification: Notification) {
        migrateSettingsFromOldBundleID()
        defaults.register(defaults: [Keys.enabled: true, Keys.follow: true,
                                     Keys.sensitivity: Sensitivity.medium.rawValue])

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refreshIcon()

        touch.engine.onOutput = { [dock] output in
            if case .action(let action) = output {
                DispatchQueue.main.async { SystemActions.perform(action) }
            } else {
                dock.handle(output)
            }
        }
        DebugLog.write("launched; accessibility trusted: \(AXIsProcessTrusted())")
        applySettings()
        touch.start()

        requestAccessibility(prompt: true)

        // Bluetooth mice drop and reconnect across sleep; re-attach when that happens.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.restartTouch("Mac woke from sleep") }
        }
        deviceWatcher = DeviceWatcher { [weak self] event in
            // Give MultitouchSupport a moment to set the device up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self?.restartTouch("multitouch device \(event)")
            }
        }
        watchdog = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let reason = self.touch.restartReason() { self.restartTouch(reason) }
            if !self.suppressor.isRunning && AXIsProcessTrusted() {
                DebugLog.write("accessibility access granted")
                self.suppressor.start()
            }
        }

        if !defaults.bool(forKey: Keys.welcomed) {
            defaults.set(true, forKey: Keys.welcomed)
            showGuide()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        touch.stop()
    }

    // MARK: Settings

    /// Builds before 1.0 used the bundle ID local.mouseunleashed; carry their
    /// settings over once.
    private func migrateSettingsFromOldBundleID() {
        let all = [Keys.enabled, Keys.follow, Keys.sensitivity, Keys.invertH, Keys.invertV, Keys.welcomed]
        guard all.allSatisfy({ defaults.object(forKey: $0) == nil }),
              let old = UserDefaults(suiteName: "local.mouseunleashed") else { return }
        for key in all { if let value = old.object(forKey: key) { defaults.set(value, forKey: key) } }
    }

    private var sensitivity: Sensitivity {
        Sensitivity(rawValue: defaults.integer(forKey: Keys.sensitivity)) ?? .medium
    }

    private func applySettings() {
        DebugLog.write("settings: enabled \(defaults.bool(forKey: Keys.enabled)), " +
                       "follow fingers \(defaults.bool(forKey: Keys.follow)), sensitivity \(sensitivity)")
        touch.engine.apply(GestureSettings(
            enabled: defaults.bool(forKey: Keys.enabled),
            followFingers: followFingersAvailable && defaults.bool(forKey: Keys.follow),
            threshold: sensitivity.threshold,
            invertHorizontal: defaults.bool(forKey: Keys.invertH),
            invertVertical: defaults.bool(forKey: Keys.invertV)))
        refreshIcon()
    }

    private func refreshIcon() {
        let enabled = defaults.bool(forKey: Keys.enabled)
        let image = NSImage(systemSymbolName: enabled ? "magicmouse.fill" : "magicmouse",
                            accessibilityDescription: "Mouse Unleashed")
            ?? NSImage(systemSymbolName: "computermouse", accessibilityDescription: "Mouse Unleashed")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.appearsDisabled = !enabled
    }

    @discardableResult
    private func requestAccessibility(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        if trusted { suppressor.start() }
        return trusted
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        // Problems only; when everything works the menu stays quiet.
        var warned = false
        if !AXIsProcessTrusted() {
            menu.addItem(item("⚠︎ Allow Accessibility Access…", #selector(grantAccess)))
            warned = true
        }
        if touch.mouseCount == 0 {
            menu.addItem(info("⚠︎ No Magic Mouse connected"))
            warned = true
        }
        if warned { menu.addItem(.separator()) }

        menu.addItem(toggle("Gestures", Keys.enabled, #selector(toggleEnabled)))
        if followFingersAvailable {
            menu.addItem(toggle("Follow Fingers", Keys.follow, #selector(toggleFollow)))
        }

        let sensitivityMenu = NSMenu()
        for s in Sensitivity.allCases {
            let i = item(s.title, #selector(setSensitivity(_:)))
            i.tag = s.rawValue
            i.state = s == sensitivity ? .on : .off
            sensitivityMenu.addItem(i)
        }
        menu.addItem(submenu("Sensitivity", sensitivityMenu))

        let reverseMenu = NSMenu()
        reverseMenu.addItem(toggle("Left and Right", Keys.invertH, #selector(toggleInvertH)))
        reverseMenu.addItem(toggle("Up and Down", Keys.invertV, #selector(toggleInvertV)))
        menu.addItem(submenu("Reverse Direction", reverseMenu))

        menu.addItem(.separator())
        let login = item("Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item("Gesture Guide…", #selector(showGuide)))
        menu.addItem(item("About Mouse Unleashed", #selector(showAbout)))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Mouse Unleashed",
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func toggle(_ title: String, _ key: String, _ action: Selector) -> NSMenuItem {
        let i = item(title, action)
        i.state = defaults.bool(forKey: key) ? .on : .off
        return i
    }

    private func submenu(_ title: String, _ submenu: NSMenu) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.submenu = submenu
        return i
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    private func info(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    @objc private func toggleEnabled() {
        defaults.set(!defaults.bool(forKey: Keys.enabled), forKey: Keys.enabled)
        applySettings()
    }

    @objc private func toggleFollow() {
        defaults.set(!defaults.bool(forKey: Keys.follow), forKey: Keys.follow)
        applySettings()
    }

    @objc private func setSensitivity(_ sender: NSMenuItem) {
        defaults.set(sender.tag, forKey: Keys.sensitivity)
        applySettings()
    }

    @objc private func toggleInvertH() {
        defaults.set(!defaults.bool(forKey: Keys.invertH), forKey: Keys.invertH)
        applySettings()
    }

    @objc private func toggleInvertV() {
        defaults.set(!defaults.bool(forKey: Keys.invertV), forKey: Keys.invertV)
        applySettings()
    }

    @objc private func grantAccess() {
        if !requestAccessibility(prompt: true) {
            NSWorkspace.shared.open(URL(string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "Trackpad-style gestures for the Magic Mouse.",
                                         attributes: [.font: NSFont.systemFont(ofSize: 11)])
        ])
    }

    private func restartTouch(_ reason: String) {
        DebugLog.write("reconnecting: \(reason)")
        touch.start()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func showGuide() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Mouse Unleashed Gestures"
        alert.informativeText = """
        One finger: scroll
        Two fingers up: Mission Control (all open windows)
        Two fingers down: all windows of the current app
        Two fingers left or right: switch desktops

        With Follow Fingers on (macOS 27 and later), the screen moves with \
        your fingers. Let go past 40% of the way to finish, or flick.

        Setup: so macOS doesn't act on the same swipes, open System Settings \
        › Mouse › More Gestures and turn off "Swipe between pages" and \
        "Swipe between full-screen applications".
        """
        alert.addButton(withTitle: "Open Mouse Settings")
        alert.addButton(withTitle: "Done")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Mouse-Settings.extension")!)
        }
    }
}
