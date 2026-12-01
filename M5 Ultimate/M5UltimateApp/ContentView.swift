import SwiftUI

struct ContentView: View {
    @ObservedObject var backend = BackendManager.shared
    var onOpenProDashboard: (() -> Void)? = nil
    
    var body: some View {
        VStack(spacing: 11) {
            // Header (Menubar Popover)
            HStack(alignment: .center, spacing: 8) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.cyan.opacity(0.85), Color.purple.opacity(0.85)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 30, height: 30)
                        .shadow(color: .cyan.opacity(0.4), radius: 5, x: 0, y: 0)
                    
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                }
                
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text("M5 PRO HETERO")
                            .font(.system(size: 12.5, weight: .heavy, design: .monospaced))
                            .foregroundColor(.white)
                        
                        Text("POP")
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Color.cyan.opacity(0.25))
                            .foregroundColor(.cyan)
                            .cornerRadius(3)
                    }
                    
                    Text("18-Core CPU · 20-Core GPU · 16-Core ANE")
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                        .foregroundColor(.gray)
                }
                
                Spacer()
                
                if backend.isBurstActive {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 5, height: 5)
                        Text("BURST")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.orange)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.15))
                    .cornerRadius(3)
                }
            }
            .padding(.top, 2)
            
            Divider().background(Color.white.opacity(0.1))
            
            // 4-Mode Selector Section (Kompakt Popover)
            VStack(alignment: .leading, spacing: 5) {
                Text("ÇALIŞMA STRATEJİSİ")
                    .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                
                ForEach(HeteroMode.allCases) { mode in
                    ModeCardView(
                        mode: mode,
                        isSelected: backend.selectedMode == mode,
                        action: {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                                backend.selectedMode = mode
                            }
                        }
                    )
                }
            }
            
            Divider().background(Color.white.opacity(0.1))

            // M5 Native Hetero Server (LM Studio / OpenAI API Bridge)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("HETERO MOTORU")
                        .font(.system(size: 8.8, weight: .bold, design: .monospaced))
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
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(backend.isServerRunning ? "127.0.0.1:\(backend.serverPort) (OpenAI)" : "Sunucu Durduruldu")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(backend.isServerRunning ? .white : .gray)
                        
                        Text(backend.isServerRunning ? "\(backend.activeModelName)" : "LM Studio veya API için başlatın")
                            .font(.system(size: 8.2))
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
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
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
                .padding(6)
                .background(Color.white.opacity(0.03))
                .cornerRadius(6)
            }
            
            Divider().background(Color.white.opacity(0.1))

            // Donanım & Termal Kalkanlar
            VStack(alignment: .leading, spacing: 5) {
                Text("TERMAL VE GÜÇ KALKANLARI")
                    .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                
                HardwareShieldRow(
                    title: "Agresif Soğutma (Max Fan)",
                    subtitle: backend.isMaxCoolingActive ? "5800+ RPM kilidi (70°C altı)" : "macOS fan eğrisi",
                    badge: backend.isMaxCoolingActive ? "\(Int(backend.currentFanRPM > 0 ? backend.currentFanRPM : 5800)) RPM" : "AUTO",
                    icon: "fan.fill",
                    iconColor: .cyan,
                    isOn: $backend.isMaxCoolingActive
                )
                
                HardwareShieldRow(
                    title: "High Power & CLPC Kalkanı",
                    subtitle: backend.isHighPowerShieldActive ? "CLPC kısma ertelendi" : "Standart güç eşikleri",
                    badge: backend.isHighPowerShieldActive ? "SHIELD" : "OFF",
                    icon: "bolt.shield.fill",
                    iconColor: .orange,
                    isOn: $backend.isHighPowerShieldActive
                )
            }
            
            Divider().background(Color.white.opacity(0.1))
            
            // Mini Telemetry & Open Pro Dashboard Button
            VStack(spacing: 8) {
                HStack {
                    Text("GÜÇ: \(String(format: "%.1f W", backend.currentPowerW > 0 ? backend.currentPowerW : 8.5))")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(backend.currentPowerW > 120 ? .red : (backend.currentPowerW > 60 ? .orange : .green))
                    Spacer()
                    Text("FP16: \(backend.fp16TFLOPS) · INT8: \(backend.int8TOPS)")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.gray)
                }
                
                Button(action: {
                    onOpenProDashboard?()
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "macwindow.on.rectangle")
                        Text("Ana Kontrol Merkezini Aç (Pro Studio)")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        LinearGradient(
                            colors: [Color.cyan.opacity(0.35), Color.purple.opacity(0.35)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .foregroundColor(.white)
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.cyan.opacity(0.6), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 320)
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
        HStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(isOn ? iconColor.opacity(0.2) : Color.white.opacity(0.04))
                    .frame(width: 24, height: 24)
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(isOn ? iconColor : .gray)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 9.8, weight: .bold))
                        .foregroundColor(isOn ? .white : .gray)
                    
                    Spacer()
                    
                    Text(badge)
                        .font(.system(size: 7.5, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(isOn ? iconColor.opacity(0.25) : Color.white.opacity(0.08))
                        .foregroundColor(isOn ? iconColor : .gray)
                        .cornerRadius(3)
                }

                Text(subtitle)
                    .font(.system(size: 8))
                    .foregroundColor(Color.gray.opacity(0.7))
                    .lineLimit(1)
            }

            Toggle("", isOn: $isOn)
                .toggleStyle(SwitchToggleStyle(tint: iconColor))
                .scaleEffect(0.65)
                .frame(width: 32)
        }
        .padding(5)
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
            HStack(alignment: .top, spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(isSelected ? Color.cyan.opacity(0.25) : Color.white.opacity(0.05))
                        .frame(width: 24, height: 24)
                    
                    Image(systemName: mode.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(isSelected ? .cyan : .gray)
                }
                
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack {
                        Text("\(mode.numberPrefix). \(mode.title)")
                            .font(.system(size: 9.8, weight: isSelected ? .bold : .semibold))
                            .foregroundColor(isSelected ? .white : .gray)
                        
                        Spacer()
                        
                        Text(mode.tag)
                            .font(.system(size: 7.5, weight: .heavy, design: .monospaced))
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 1)
                            .background(isSelected ? Color.cyan : Color.white.opacity(0.1))
                            .foregroundColor(isSelected ? .black : .gray)
                            .cornerRadius(3)
                    }
                    
                    Text(mode.subtitle)
                        .font(.system(size: 8.2))
                        .foregroundColor(isSelected ? Color.white.opacity(0.75) : Color.gray.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .padding(5)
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
