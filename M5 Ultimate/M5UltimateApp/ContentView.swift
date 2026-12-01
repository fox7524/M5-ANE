import SwiftUI

struct ContentView: View {
    @ObservedObject var backend = BackendManager.shared
    
    var body: some View {
        VStack(spacing: 14) {
            // Header
            HStack(alignment: .center) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.cyan.opacity(0.8), Color.purple.opacity(0.8)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 36, height: 36)
                        .shadow(color: .cyan.opacity(0.5), radius: 6, x: 0, y: 0)
                    
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("M5 PRO HETERO")
                            .font(.system(size: 14, weight: .heavy, design: .monospaced))
                            .foregroundColor(.white)
                        
                        Text("ULTIMATE")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.cyan.opacity(0.25))
                            .foregroundColor(.cyan)
                            .cornerRadius(4)
                    }
                    
                    Text("18-Core CPU · 20-Core GPU · 16-Core ANE")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(.gray)
                }
                
                Spacer()
                
                if backend.isBurstActive {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6, height: 6)
                        Text("BURST")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.orange)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.15))
                    .cornerRadius(4)
                }
            }
            .padding(.top, 4)
            
            Divider().background(Color.white.opacity(0.1))
            
            // 4-Mode Selector Section
            VStack(alignment: .leading, spacing: 6) {
                Text("ÇALIŞMA STRATEJİSİ (HETERO-INFERENCE)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                
                ForEach(HeteroMode.allCases) { mode in
                    ModeCardView(
                        mode: mode,
                        isSelected: backend.selectedMode == mode,
                        action: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                backend.selectedMode = mode
                            }
                        }
                    )
                }
            }
            
            Divider().background(Color.white.opacity(0.1))

            // Hardcore Thermal Armor & CLPC Shields
            VStack(alignment: .leading, spacing: 6) {
                Text("DONANIM VE TERMAL KALKANLAR")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                
                // Toggle 1: Max Cooling Fan Override
                HardwareShieldRow(
                    title: "Agresif Soğutma (Max Fan)",
                    subtitle: backend.isMaxCoolingActive ? "Fanlar 5800+ RPM'de kilitli (70°C altı tavan)" : "macOS varsayılan fan eğrisi",
                    badge: backend.isMaxCoolingActive ? "\(Int(backend.currentFanRPM > 0 ? backend.currentFanRPM : 5800)) RPM" : "AUTO",
                    icon: "fan.fill",
                    iconColor: .cyan,
                    isOn: $backend.isMaxCoolingActive
                )
                
                // Toggle 2: High Power & CLPC Shield
                HardwareShieldRow(
                    title: "High Power & CLPC Kalkanı",
                    subtitle: backend.isHighPowerShieldActive ? "CLPC kısma ve uyku eşikleri ertelendi" : "Standart macOS güç eşikleri",
                    badge: backend.isHighPowerShieldActive ? "SHIELD" : "OFF",
                    icon: "bolt.shield.fill",
                    iconColor: .orange,
                    isOn: $backend.isHighPowerShieldActive
                )
            }
            
            Divider().background(Color.white.opacity(0.1))

            // M5 Native Hetero Server (LM Studio / OpenAI API Bridge)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("HETERO MOTORU (API SERVER)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.gray)
                    Spacer()
                    HStack(spacing: 4) {
                        Circle()
                            .fill(backend.isServerRunning ? Color.green : Color.red.opacity(0.7))
                            .frame(width: 6, height: 6)
                        Text(backend.isServerRunning ? "ONLINE :\(backend.serverPort)" : "OFFLINE")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundColor(backend.isServerRunning ? .green : .gray)
                    }
                }
                
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(backend.isServerRunning ? "127.0.0.1:\(backend.serverPort) (OpenAI Uyumlu)" : "Sunucu Durduruldu")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(backend.isServerRunning ? .white : .gray)
                        
                        Text(backend.isServerRunning ? "Model: \(backend.activeModelName)" : "LM Studio veya API için başlatın")
                            .font(.system(size: 8.5))
                            .foregroundColor(Color.gray.opacity(0.8))
                            .lineLimit(1)
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        backend.toggleM5Server()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: backend.isServerRunning ? "stop.fill" : "play.fill")
                            Text(backend.isServerRunning ? "Durdur" : "Başlat")
                        }
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(backend.isServerRunning ? Color.red.opacity(0.25) : Color.green.opacity(0.25))
                        .foregroundColor(backend.isServerRunning ? .red : .green)
                        .cornerRadius(5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(backend.isServerRunning ? Color.red.opacity(0.5) : Color.green.opacity(0.5), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(7)
                .background(Color.white.opacity(0.03))
                .cornerRadius(6)
            }
            
            Divider().background(Color.white.opacity(0.1))
            
            // Live Telemetry Panel
            VStack(spacing: 8) {
                HStack {
                    Text("DONANIM TELEMETRİSİ")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.gray)
                    Spacer()
                    Text(String(format: "%.1f W", backend.currentPowerW > 0 ? backend.currentPowerW : 8.5))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(backend.currentPowerW > 120 ? .red : (backend.currentPowerW > 60 ? .orange : .green))
                }
                
                // GPU vs ANE Load Bar
                VStack(spacing: 4) {
                    HStack {
                        Text("GPU (\(Int(backend.gpuLoad * 100))%)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                        Spacer()
                        Text("ANE (\(Int(backend.aneLoad * 100))%)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundColor(.purple)
                    }
                    
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(LinearGradient(colors: [.blue, .cyan], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(4, geo.size.width * CGFloat(backend.gpuLoad > 0 ? backend.gpuLoad : 0.68)))
                            
                            RoundedRectangle(cornerRadius: 3)
                                .fill(LinearGradient(colors: [.purple, .pink], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(4, geo.size.width * CGFloat(backend.aneLoad > 0 ? backend.aneLoad : 0.32)))
                        }
                    }
                    .frame(height: 6)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(3)
                }
                
                // Throughput Badges
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text("FP16:")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundColor(.gray)
                        Text("\(backend.fp16TFLOPS) TFLOPS")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.04))
                    .cornerRadius(4)
                    
                    HStack(spacing: 4) {
                        Text("INT8:")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundColor(.gray)
                        Text("\(backend.int8TOPS) TOPS")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.04))
                    .cornerRadius(4)
                }
            }
            .padding(8)
            .background(Color.black.opacity(0.3))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            
            // Actions
            HStack(spacing: 8) {
                Button(action: {
                    backend.runHardwareBenchmark()
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: backend.isBenchmarking ? "hourglass" : "bolt.fill")
                        Text(backend.isBenchmarking ? "Ölçülüyor..." : "Test Et")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.cyan.opacity(0.2))
                    .foregroundColor(.cyan)
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.cyan.opacity(0.4), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(backend.isBenchmarking)
                
                Button(action: {
                    backend.cleanupAndExit()
                }) {
                    Text("Çıkış")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.08))
                        .foregroundColor(.gray)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(
            ZStack {
                Color(red: 0.05, green: 0.06, blue: 0.08)
                RadialGradient(
                    gradient: Gradient(colors: [Color.cyan.opacity(0.08), Color.clear]),
                    center: .topTrailing,
                    startRadius: 20,
                    endRadius: 250
                )
            }
        )
    }
}

struct HardwareShieldRow: View {
    let title: String
    let subtitle: String
    let badge: String
    let icon: String
    let iconColor: Color
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isOn ? iconColor.opacity(0.2) : Color.white.opacity(0.04))
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(isOn ? iconColor : .gray)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(isOn ? .white : .gray)
                    
                    Spacer()
                    
                    Text(badge)
                        .font(.system(size: 8, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(isOn ? iconColor.opacity(0.25) : Color.white.opacity(0.08))
                        .foregroundColor(isOn ? iconColor : .gray)
                        .cornerRadius(3)
                }

                Text(subtitle)
                    .font(.system(size: 8.5))
                    .foregroundColor(Color.gray.opacity(0.7))
                    .lineLimit(1)
            }

            Toggle("", isOn: $isOn)
                .toggleStyle(SwitchToggleStyle(tint: iconColor))
                .scaleEffect(0.68)
                .frame(width: 35)
        }
        .padding(6)
        .background(isOn ? iconColor.opacity(0.07) : Color.white.opacity(0.02))
        .cornerRadius(6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isOn ? iconColor.opacity(0.35) : Color.white.opacity(0.05), lineWidth: 1)
        )
    }
}

struct ModeCardView: View {
    let mode: HeteroMode
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                // Number / Icon Box
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isSelected ? Color.cyan.opacity(0.25) : Color.white.opacity(0.05))
                        .frame(width: 26, height: 26)
                    
                    Image(systemName: mode.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(isSelected ? .cyan : .gray)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("\(mode.numberPrefix). \(mode.title)")
                            .font(.system(size: 10.5, weight: isSelected ? .bold : .semibold))
                            .foregroundColor(isSelected ? .white : .gray)
                        
                        Spacer()
                        
                        Text(mode.tag)
                            .font(.system(size: 8, weight: .heavy, design: .monospaced))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(isSelected ? Color.cyan : Color.white.opacity(0.1))
                            .foregroundColor(isSelected ? .black : .gray)
                            .cornerRadius(3)
                    }
                    
                    Text(mode.subtitle)
                        .font(.system(size: 8.8))
                        .foregroundColor(isSelected ? Color.white.opacity(0.75) : Color.gray.opacity(0.7))
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(6)
            .background(isSelected ? Color.cyan.opacity(0.12) : Color.white.opacity(0.03))
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isSelected ? Color.cyan.opacity(0.6) : Color.white.opacity(0.06), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
