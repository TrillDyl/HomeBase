import AppKit
import HomeBaseCore
import SwiftUI

/// Borderless windows refuse keyboard focus unless told otherwise.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The full-screen HomeBase window. Opening it hides other apps so the desktop
/// shows through; closing it puts back exactly the apps it hid.
@MainActor
final class Overlay {
    private let panel: KeyPanel
    private var hiddenApps: [NSRunningApplication] = []
    /// The last other app you used. Tracked as it changes, because a Dock click
    /// or Command-Tab puts HomeBase in front before `open` runs.
    private var previousApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?
    private(set) var isOpen = false

    init<Content: View>(content: Content) {
        panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false)
        panel.title = "HomeBase"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        // Below the Dock and menu bar, above ordinary windows.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        panel.contentView = host

        let front = NSWorkspace.shared.frontmostApplication
        if front != .current { previousApp = front }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != .current else { return }
            MainActor.assumeIsolated { self?.previousApp = app }
        }
    }

    func toggle() { isOpen ? close() : open() }

    func open() {
        guard !isOpen else { return }
        isOpen = true

        let me = NSRunningApplication.current
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let screen { panel.setFrame(screen.frame, display: true) }

        panel.alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
        fade(to: 1)

        hiddenApps = NSWorkspace.shared.runningApplications.filter {
            $0 != me && $0.activationPolicy == .regular && !$0.isHidden && !$0.isTerminated
        }
        hiddenApps.forEach { $0.hide() }
    }

    /// `returning` hands focus back to the app you came from. It is false when
    /// you have already switched to another app yourself.
    func close(returning: Bool = true) {
        guard isOpen else { return }
        isOpen = false

        hiddenApps.filter { !$0.isTerminated }.forEach { $0.unhide() }
        hiddenApps = []
        if returning {
            let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
            let target = previousApp.flatMap { $0.isTerminated ? nil : $0 } ?? finder
            target?.activate()
        }
        fade(to: 0) { [weak self] in
            guard let self, !self.isOpen else { return }
            self.panel.orderOut(nil)
        }
    }

    /// Esc leaves a text field first, then closes.
    func escape() {
        if panel.firstResponder is NSTextView {
            panel.makeFirstResponder(nil)
        } else {
            close()
        }
    }

    func owns(_ window: NSWindow?) -> Bool { window === panel }

    private func fade(to alpha: CGFloat, then done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
            panel.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { done?() }
        }
    }
}
