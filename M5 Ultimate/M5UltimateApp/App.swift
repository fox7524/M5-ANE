import SwiftUI
import AppKit

@main
struct M5UltimateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var proDashboardWindow: NSWindow?
    var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 1. Setup Status Item in Menu Bar
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .black)
            let title = "⚡︎M5"
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.systemCyan
            ]
            button.attributedTitle = NSAttributedString(string: title, attributes: attributes)
            button.target = self
            button.action = #selector(togglePopover)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // 2. Setup Popover for Quick Fine-Tuning
        popover = NSPopover()
        popover.contentSize = NSSize(width: 290, height: 360)
        popover.behavior = .transient
        popover.animates = true
        
        let contentView = ContentView(onOpenProDashboard: { [weak self] in
            self?.popover.performClose(nil)
            self?.openProDashboardWindow()
        })
        popover.contentViewController = NSHostingController(rootView: contentView)

        // 3. Event monitor to close popover when clicked outside
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if let pop = self?.popover, pop.isShown {
                pop.performClose(nil)
            }
        }

        // 4. Start HUD Update Timer for Menu Bar
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            self?.updateMenuBarTitle()
        }

        // 5. Hidden Easter Egg: bare "E" key while popover is open
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.popover.isShown else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods.isEmpty, event.charactersIgnoringModifiers?.lowercased() == "e" {
                self.revealEasterEgg()
                return nil
            }
            return event
        }
    }

    private func revealEasterEgg() {
        guard let button = statusItem.button else { return }
        let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .black)
        button.attributedTitle = NSAttributedString(string: "E ⚡︎ ESŞ", attributes: [
            .font: font,
            .foregroundColor: NSColor.systemPink
        ])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.updateMenuBarTitle()
        }
    }

    private func updateMenuBarTitle() {
        guard let button = statusItem.button else { return }
        let bm = BackendManager.shared
        let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .black)
        
        var title = "⚡︎M5"
        var color = NSColor.systemCyan
        
        if bm.isEvaluating && bm.liveTPS > 0.0 {
            title = String(format: "⚡︎M5 [%.1f t/s]", bm.liveTPS)
            color = NSColor.systemGreen
        }
        
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        button.attributedTitle = NSAttributedString(string: title, attributes: attributes)
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        let currentEvent = NSApp.currentEvent

        // Sağ tık durumunda hızlı menü
        if currentEvent?.type == .rightMouseUp {
            showContextMenu()
            return
        }

        // Sol tık: Popover Aç / Kapa
        if popover.isShown {
            popover.performClose(sender)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "M5 PRO HETERO ULTIMATE", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Ana Kontrol Merkezini Aç (Pro Studio)...", action: #selector(openProDashboardWindow), keyEquivalent: "o"))
        menu.addItem(NSMenuItem(title: "Hızlı Ayarlar (Popover)", action: #selector(togglePopover), keyEquivalent: "p"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Çıkış", action: #selector(quitApp), keyEquivalent: "q"))
        
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil // Popover ile çakışmaması için temizle
    }

    @objc func openProDashboardWindow() {
        if let window = proDashboardWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let proView = ProDashboardView()
        let hostingController = NSHostingController(rootView: proView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 500),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.setFrameAutosaveName("M5ProDashboardWindow")
        window.title = "M5 PRO HETERO · STUDIO CONTROL CENTER"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1.0)
        window.contentViewController = hostingController
        window.isReleasedWhenClosed = false

        self.proDashboardWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func quitApp() {
        BackendManager.shared.cleanupAndExit()
    }
}
