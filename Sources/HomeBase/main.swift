import AppKit
import Carbon.HIToolbox
import HomeBaseCore
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store: Store
    private let calendar: CalendarFeed
    private let shelf: PictureShelf
    private var overlay: Overlay!
    private var quickAdd: QuickAdd!
    private let hotKeys = HotKeys()
    private var statusItem: NSStatusItem!
    private var stopSignal: DispatchSourceSignal?

    override init() {
        // HOMEBASE_DATA points at another folder, for trying things out safely.
        let sample = ProcessInfo.processInfo.environment["HOMEBASE_DATA"].map { URL(fileURLWithPath: $0) }
        let folder = sample ?? URL.applicationSupportDirectory.appendingPathComponent("HomeBase")
        store = Store(folder: folder)
        shelf = PictureShelf(home: folder)
        calendar = CalendarFeed(sampleFolder: sample)
        super.init()
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        overlay = Overlay(content: HomeView(close: { [weak self] in self?.overlay.close() })
            .environmentObject(store).environmentObject(calendar).environmentObject(shelf))
        quickAdd = QuickAdd(store: store)
        // Shows changes Claude makes right away.
        store.watch()
        buildMenus()

        var refused: [String] = []
        if !hotKeys.register(key: kVK_ANSI_H, modifiers: controlKey | optionKey, action: { [weak self] in self?.toggleHome() }) {
            refused.append(Shortcut.open)
        }
        if !hotKeys.register(key: kVK_ANSI_N, modifiers: controlKey | optionKey, action: { [weak self] in self?.quickAdd.toggle() }) {
            refused.append(Shortcut.quickAdd)
        }
        if !refused.isEmpty { NSLog("HomeBase: macOS refused shortcuts %@", refused.joined(separator: ", ")) }

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.overlay.owns(event.window), self.shelf.handles(event) { return nil }
            guard event.keyCode == UInt16(kVK_Escape) else { return event }
            if self.quickAdd.owns(event.window) { self.quickAdd.close(); return nil }
            if self.overlay.owns(event.window) { self.overlay.escape(); return nil }
            return event
        }

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(unlocked), name: .init("com.apple.screenIsUnlocked"), object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(woke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(dayChanged), name: .NSCalendarDayChanged, object: nil)

        // Quit cleanly on SIGTERM, so hidden apps always come back.
        signal(SIGTERM, SIG_IGN)
        stopSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        stopSignal?.setEventHandler { NSApp.terminate(nil) }
        stopSignal?.resume()

        LoginItem.enableOnFirstRun()
        openHome()
    }

    // MARK: Opening

    private func openHome() {
        store.refreshDay()
        calendar.refresh()
        quickAdd.close()
        shelf.opening(alreadyOpen: overlay.isOpen)
        overlay.open()
    }

    private func toggleHome() { overlay.isOpen ? overlay.close() : openHome() }

    /// Opens HomeBase at the first unlock of the day, from 4 am on.
    private func openIfFirstToday() {
        let now = Date()
        guard Calendar.current.component(.hour, from: now) >= 4,
              UserDefaults.standard.string(forKey: "lastMorning") != Day(now).key else { return }
        UserDefaults.standard.set(Day(now).key, forKey: "lastMorning")
        openHome()
    }

    @objc private func unlocked() { openIfFirstToday() }

    /// Covers Macs that wake without asking for a password.
    @objc private func woke() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            if session?["CGSSessionScreenIsLocked"] as? Bool != true { self?.openIfFirstToday() }
        }
    }

    @objc private func dayChanged() {
        DispatchQueue.main.async {
            self.store.refreshDay()
            self.calendar.refresh()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openHome()
        return false
    }

    func applicationDidBecomeActive(_ note: Notification) {
        // Command-Tab to HomeBase opens it too.
        if overlay != nil, !overlay.isOpen { openHome() }
    }

    func applicationDidResignActive(_ note: Notification) {
        overlay?.close(returning: false)
        store.save()
    }

    func applicationWillTerminate(_ note: Notification) {
        overlay?.close()
        store.save()
    }

    // MARK: Menus

    private func buildMenus() {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "Quit HomeBase", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        // Without an Edit menu, copy and paste shortcuts do nothing.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        for menu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "house", accessibilityDescription: "HomeBase")
        let menu = NSMenu()
        let items: [(String, Selector)] = [
            ("Open HomeBase   \(Shortcut.open)", #selector(menuOpen)),
            ("Quick add   \(Shortcut.quickAdd)", #selector(menuQuickAdd)),
        ]
        for (title, action) in items {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit HomeBase", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        statusItem.menu = menu
    }

    @objc private func menuOpen() { openHome() }
    @objc private func menuQuickAdd() { quickAdd.open() }
}

enum Shortcut {
    static let open = "⌃⌥H"
    static let quickAdd = "⌃⌥N"
}

@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("HomeBase: login item: %@", error.localizedDescription)
        }
    }

    /// Only once, and only for an installed copy, so turning it off sticks.
    static func enableOnFirstRun() {
        guard Bundle.main.bundlePath.contains("/Applications/"),
              !UserDefaults.standard.bool(forKey: "loginItemOffered") else { return }
        UserDefaults.standard.set(true, forKey: "loginItemOffered")
        set(true)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
