import SwiftUI
import AppKit

@main
struct M5UltimateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(width: 330)
                .background(Color(red: 0.05, green: 0.06, blue: 0.08))
                .preferredColorScheme(.dark)
        }
        .windowStyle(HiddenTitleBarWindowStyle())
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var modeMenuItems: [NSMenuItem] = []
    var fanItem: NSMenuItem!
    var shieldItem: NSMenuItem!
    var powerItem: NSMenuItem!
    var fp16Item: NSMenuItem!
    var int8Item: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .black)
            let title = "⚡︎M5"
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.systemCyan
            ]
            button.attributedTitle = NSAttributedString(string: title, attributes: attributes)
        }
        setupMenu()
    }

    func setupMenu() {
        let menu = NSMenu()
        
        let titleItem = NSMenuItem(title: "M5 PRO HETERO INFERENCE", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(NSMenuItem.separator())
        
        let openItem = NSMenuItem(title: "Denetim Masasını Aç...", action: #selector(openDashboard), keyEquivalent: "o")
        menu.addItem(openItem)
        menu.addItem(NSMenuItem.separator())
        
        // Mode Header
        let modeHeader = NSMenuItem(title: "Çalışma Modu:", action: nil, keyEquivalent: "")
        modeHeader.isEnabled = false
        menu.addItem(modeHeader)
        
        modeMenuItems.removeAll()
        for mode in HeteroMode.allCases {
            let item = NSMenuItem(
                title: "  \(mode.numberPrefix). \(mode.title) [\(mode.tag)]",
                action: #selector(modeSelected(_:)),
                keyEquivalent: "\(mode.id + 1)"
            )
            item.tag = mode.rawValue
            item.state = (BackendManager.shared.selectedMode == mode) ? .on : .off
            modeMenuItems.append(item)
            menu.addItem(item)
        }
        
        menu.addItem(NSMenuItem.separator())

        // Hardware Shields Header
        let shieldHeader = NSMenuItem(title: "Termal & Güç Kalkanları:", action: nil, keyEquivalent: "")
        shieldHeader.isEnabled = false
        menu.addItem(shieldHeader)

        fanItem = NSMenuItem(title: "  ❄️ Agresif Soğutma (Max Fan)", action: #selector(toggleMaxCooling), keyEquivalent: "f")
        menu.addItem(fanItem)

        shieldItem = NSMenuItem(title: "  ⚡️ High Power & CLPC Kalkanı", action: #selector(toggleHighPowerShield), keyEquivalent: "p")
        menu.addItem(shieldItem)

        menu.addItem(NSMenuItem.separator())
        
        // Live Telemetry Item
        powerItem = NSMenuItem(title: "  Anlık Güç: -- W", action: nil, keyEquivalent: "")
        powerItem.isEnabled = false
        menu.addItem(powerItem)
        
        fp16Item = NSMenuItem(title: "  FP16: 47.2 TFLOPS", action: nil, keyEquivalent: "")
        fp16Item.isEnabled = false
        menu.addItem(fp16Item)
        
        int8Item = NSMenuItem(title: "  INT8: 67.5 TOPS", action: nil, keyEquivalent: "")
        int8Item.isEnabled = false
        menu.addItem(int8Item)
        
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Donanım Testini Çalıştır", action: #selector(triggerBenchmark), keyEquivalent: "t"))
        
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Çıkış", action: #selector(quitApp), keyEquivalent: "q"))
        
        statusItem.menu = menu
        
        // Observe Telemetry
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.updateMenuTelemetry()
        }
    }
    
    @objc func modeSelected(_ sender: NSMenuItem) {
        if let mode = HeteroMode(rawValue: sender.tag) {
            BackendManager.shared.selectedMode = mode
            for item in modeMenuItems {
                item.state = (item.tag == mode.rawValue) ? .on : .off
            }
        }
    }
    
    private func updateMenuTelemetry() {
        let backend = BackendManager.shared
        for item in modeMenuItems {
            item.state = (item.tag == backend.selectedMode.rawValue) ? .on : .off
        }
        
        fanItem.state = backend.isMaxCoolingActive ? .on : .off
        let rpm = backend.currentFanRPM > 0 ? Int(backend.currentFanRPM) : (backend.isMaxCoolingActive ? 5800 : 1800)
        fanItem.title = "  ❄️ Agresif Soğutma [\(rpm) RPM]"

        shieldItem.state = backend.isHighPowerShieldActive ? .on : .off
        shieldItem.title = backend.isHighPowerShieldActive ? "  ⚡️ High Power Kalkanı [AKTİF]" : "  ⚡️ High Power Kalkanı [KAPALI]"

        let power = backend.currentPowerW > 0 ? backend.currentPowerW : 8.5
        powerItem.title = String(format: "  Anlık Güç: %.1f W %@", power, backend.isBurstActive ? "(BURST 135W+)" : "")
        fp16Item.title = "  FP16: \(backend.fp16TFLOPS) TFLOPS"
        int8Item.title = "  INT8: \(backend.int8TOPS) TOPS"
    }
    
    @objc func toggleMaxCooling() {
        BackendManager.shared.isMaxCoolingActive.toggle()
    }

    @objc func toggleHighPowerShield() {
        BackendManager.shared.isHighPowerShieldActive.toggle()
    }
    
    @objc func triggerBenchmark() {
        BackendManager.shared.runHardwareBenchmark()
    }
    
    @objc func openDashboard() {
        if let window = NSApplication.shared.windows.first {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    
    @objc func quitApp() {
        BackendManager.shared.cleanupAndExit()
    }
}
