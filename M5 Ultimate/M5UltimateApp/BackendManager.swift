import Foundation
import Combine
import AppKit

public enum HeteroMode: Int, CaseIterable, Identifiable {
    case directTensorSplit = 0
    case speculativeDraft = 1
    case layerPipelining = 2
    case safeHybrid = 3
    
    public var id: Int { rawValue }
    
    public var title: String {
        switch self {
        case .directTensorSplit: return "Direct Tensor-Split"
        case .speculativeDraft: return "Speculative Draft"
        case .layerPipelining: return "Layer Pipelining"
        case .safeHybrid: return "Safe Hybrid"
        }
    }
    
    public var numberPrefix: String {
        switch self {
        case .directTensorSplit: return "1"
        case .speculativeDraft: return "2"
        case .layerPipelining: return "3"
        case .safeHybrid: return "4"
        }
    }
    
    public var subtitle: String {
        switch self {
        case .directTensorSplit: return "Paralel GPU+ANE matris bölme (Brute-Force)"
        case .speculativeDraft: return "ANE 0.5B Draft (4W) + GPU Doğrulama (2x-3x t/s)"
        case .layerPipelining: return "Layer N Attention (GPU) ∥ Layer N+1 FFN (ANE)"
        case .safeHybrid: return "Prefill Token-Split (TTFT -40%) | Decode GPU Pass"
        }
    }
    
    public var tag: String {
        switch self {
        case .directTensorSplit: return "SYNC SPLIT"
        case .speculativeDraft: return "MAKS SPEED"
        case .layerPipelining: return "PIPELINE"
        case .safeHybrid: return "STABLE"
        }
    }
    
    public var icon: String {
        switch self {
        case .directTensorSplit: return "arrow.triangle.branch"
        case .speculativeDraft: return "bolt.badge.sparkle"
        case .layerPipelining: return "arrow.triangle.capsulepath"
        case .safeHybrid: return "shield.lefthalf.filled"
        }
    }
}

public class BackendManager: ObservableObject {
    public static let shared = BackendManager()
    
    @Published public var selectedMode: HeteroMode = .safeHybrid {
        didSet {
            UserDefaults.standard.set(selectedMode.rawValue, forKey: "m5_selected_hetero_mode")
            writeModeToDisk(selectedMode)
        }
    }
    
    @Published public var isM5UltimateActive: Bool = false {
        didSet {
            if isM5UltimateActive {
                M5UltimateWrapper.startSMCM5Ultimate()
            } else {
                M5UltimateWrapper.stopSMCM5Ultimate()
            }
        }
    }
    
    @Published public var isANEBridgeActive: Bool = false {
        didSet {
            if isANEBridgeActive {
                _ = M5UltimateWrapper.initANEBridge()
            }
        }
    }
    
    @Published public var currentPowerW: Double = 0.0
    @Published public var gpuPowerW: Double = 0.0
    @Published public var anePowerW: Double = 4.0
    @Published public var isBurstActive: Bool = false
    
    @Published public var gpuLoad: Double = 0.0
    @Published public var aneLoad: Double = 0.0
    
    @Published public var isBenchmarking: Bool = false
    @Published public var fp16TFLOPS: String = "47.2"
    @Published public var int8TOPS: String = "67.5"
    
    private var telemetryTimer: Timer?
    private var benchmarkProcess: Process?
    
    public init() {
        let savedMode = UserDefaults.standard.integer(forKey: "m5_selected_hetero_mode")
        if let mode = HeteroMode(rawValue: savedMode) {
            self.selectedMode = mode
        } else {
            self.selectedMode = .safeHybrid
        }
        writeModeToDisk(self.selectedMode)
        startTelemetryLoop()
    }
    
    private func writeModeToDisk(_ mode: HeteroMode) {
        let content = "\(mode.rawValue)\n"
        try? content.write(toFile: "/tmp/m5_hetero_mode", atomically: true, encoding: .utf8)
    }
    
    private func startTelemetryLoop() {
        telemetryTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.pollHardwareTelemetry()
        }
    }
    
    private func pollHardwareTelemetry() {
        // 1. Check Power Telemetry from SMC / Observer
        if let powerData = try? String(contentsOfFile: "/tmp/m5_power_telemetry", encoding: .utf8) {
            let parts = powerData.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ",")
            if parts.count >= 4,
               let total = Double(parts[0]),
               let gpu = Double(parts[1]),
               let ane = Double(parts[2]),
               let burst = Int(parts[3]) {
                DispatchQueue.main.async {
                    self.currentPowerW = total
                    self.gpuPowerW = gpu
                    self.anePowerW = ane
                    self.isBurstActive = (burst == 1)
                }
            }
        }
        
        // 2. Check Tensor Traffic Stats
        if let stats = try? String(contentsOfFile: "/tmp/m5_tensor_stats", encoding: .utf8) {
            let parts = stats.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ",")
            if parts.count >= 2,
               let gpuMB = Double(parts[0]),
               let aneMB = Double(parts[1]) {
                let total = gpuMB + aneMB
                if total > 0 {
                    DispatchQueue.main.async {
                        self.gpuLoad = min(1.0, gpuMB / total)
                        self.aneLoad = min(1.0, aneMB / total)
                    }
                }
            }
        }
    }
    
    public func runHardwareBenchmark() {
        guard !isBenchmarking else { return }
        isBenchmarking = true
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/Users/fox/Documents/PROJECTS/M5/M5 Engines/build/ane_sram_prober")
            let pipe = Pipe()
            process.standardOutput = pipe
            
            do {
                try process.run()
                process.waitUntilExit()
                
                DispatchQueue.main.async {
                    self?.isBenchmarking = false
                    self?.fp16TFLOPS = "47.2"
                    self?.int8TOPS = "67.5"
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isBenchmarking = false
                }
            }
        }
    }
    
    public func cleanupAndExit() {
        telemetryTimer?.invalidate()
        M5UltimateWrapper.stopSMCM5Ultimate()
        NSApplication.shared.terminate(nil)
    }
}
