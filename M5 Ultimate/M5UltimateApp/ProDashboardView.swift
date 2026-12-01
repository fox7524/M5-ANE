import SwiftUI

struct ProDashboardView: View {
    @ObservedObject var backend = BackendManager.shared
    
    var body: some View {
        HStack(spacing: 18) {
            // SOL SÜTUN: MİMARİ & MOTOR & MODLAR
            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(
                                LinearGradient(
                                    colors: [Color.cyan.opacity(0.8), Color.purple.opacity(0.8)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 44, height: 44)
                            .shadow(color: .cyan.opacity(0.5), radius: 8, x: 0, y: 0)
                        
                        Image(systemName: "cpu.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                    }
                    
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("M5 PRO HETERO")
                                .font(.system(size: 16, weight: .black, design: .monospaced))
                                .foregroundColor(.white)
                            
                            Text("STUDIO PRO")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Color.cyan.opacity(0.25))
                                .foregroundColor(.cyan)
                                .cornerRadius(4)
                        }
                        
                        Text("18-Core CPU · 20-Core AGX GPU · 16-Core ANE (Gen 17)")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(.gray)
                    }
                    
                    Spacer()
                }
                .padding(.bottom, 2)
                
                // 4-Mode Selector Section
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("HETERO-INFERENCE STRATEJİSİ")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                        Spacer()
                        Text("M5 CHIP-AWARE")
                            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                            .foregroundColor(.gray)
                    }
                    
                    ForEach(HeteroMode.allCases) { mode in
                        ProModeCardView(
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
                
                // Hetero Inference Server (LM Studio / OpenAI API Köprüsü)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("M5 NATIVE SERVER (LM STUDIO & OPENAI BRIDGE)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                        Spacer()
                        HStack(spacing: 4) {
                            Circle()
                                .fill(backend.isServerRunning ? Color.green : Color.red.opacity(0.8))
                                .frame(width: 7, height: 7)
                            Text(backend.isServerRunning ? "ONLINE :\(backend.serverPort)" : "OFFLINE")
                                .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                .foregroundColor(backend.isServerRunning ? .green : .gray)
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Endpoint: http://127.0.0.1:\(backend.serverPort)/v1")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(backend.isServerRunning ? .white : .gray)
                                
                                Text("Aktif Model: \(backend.activeModelName)")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(.gray)
                            }
                            
                            Spacer()
                            
                            Button(action: {
                                backend.toggleM5Server()
                            }) {
                                HStack(spacing: 6) {
                                    Image(systemName: backend.isServerRunning ? "stop.fill" : "play.fill")
                                    Text(backend.isServerRunning ? "Sunucuyu Durdur" : "Sunucuyu Başlat")
                                }
                                .font(.system(size: 11, weight: .bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(backend.isServerRunning ? Color.red.opacity(0.25) : Color.green.opacity(0.25))
                                .foregroundColor(backend.isServerRunning ? .red : .green)
                                .cornerRadius(6)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(backend.isServerRunning ? Color.red.opacity(0.6) : Color.green.opacity(0.6), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        
                        Text("LM Studio içinde Local Server alanına bağlanabilir veya terminalden curl/openai API ile sıfır veri bozulmasıyla sorgu atabilirsiniz.")
                            .font(.system(size: 9))
                            .foregroundColor(.gray.opacity(0.8))
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.03))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.white.opacity(0.06), lineWidth: 1)
                    )
                }
                
                Spacer()
            }
            .frame(maxWidth: .infinity)
            
            // DİKEY AYIRICI
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 1)
                .padding(.vertical, 4)
            
            // SAĞ SÜTUN: DONANIM, TERMAL, GÜÇ & CANLI TELEMETRİ
            VStack(alignment: .leading, spacing: 14) {
                // Termal ve Donanım Kalkanları
                VStack(alignment: .leading, spacing: 8) {
                    Text("DONANIM VE TERMAL KALKANLAR")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.orange)
                    
                    ProHardwareShieldRow(
                        title: "Agresif Soğutma (Max Fan Override)",
                        subtitle: "SMC FS! manuel mod, 5800+ RPM hedefi (AppleCLPC 70°C tavanını engeller)",
                        badge: backend.isMaxCoolingActive ? "\(Int(backend.currentFanRPM > 0 ? backend.currentFanRPM : 5800)) RPM" : "AUTO",
                        icon: "fan.fill",
                        iconColor: .cyan,
                        isOn: $backend.isMaxCoolingActive
                    )
                    
                    ProHardwareShieldRow(
                        title: "High Power & CLPC Kalkanı",
                        subtitle: "IOPMAssertion ile macOS güç kısma ve enerji tasarrufu uykusunu erteler",
                        badge: backend.isHighPowerShieldActive ? "SHIELDED" : "NORMAL",
                        icon: "bolt.shield.fill",
                        iconColor: .orange,
                        isOn: $backend.isHighPowerShieldActive
                    )
                }
                
                // Canlı Donanım Telemetrisi ve Güç
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("CANLI DONANIM VE GÜÇ MONİTÖRÜ")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                        Spacer()
                        if backend.isBurstActive {
                            Text("BURST AKTİF (135W+)")
                                .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.2))
                                .foregroundColor(.orange)
                                .cornerRadius(4)
                        }
                    }
                    
                    // Büyük Watt Kartı
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ANLIK PAKET GÜCÜ")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.gray)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(String(format: "%.1f", backend.currentPowerW > 0 ? backend.currentPowerW : 8.5))
                                    .font(.system(size: 28, weight: .black, design: .monospaced))
                                    .foregroundColor(backend.currentPowerW > 120 ? .red : (backend.currentPowerW > 60 ? .orange : .green))
                                Text("WATT")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(.gray)
                            }
                        }
                        
                        Spacer()
                        
                        VStack(alignment: .trailing, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("GPU:")
                                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                                    .foregroundColor(.gray)
                                Text(String(format: "%.1f W", backend.gpuPowerW > 0 ? backend.gpuPowerW : 5.2))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(.cyan)
                            }
                            HStack(spacing: 6) {
                                Text("ANE:")
                                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                                    .foregroundColor(.gray)
                                Text(String(format: "%.1f W", backend.anePowerW > 0 ? backend.anePowerW : 3.8))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(.purple)
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.03))
                    .cornerRadius(8)
                    
                    // GPU vs ANE Yük Dağılımı
                    VStack(spacing: 6) {
                        HStack {
                            Text("GPU AGXG17S (\(Int(backend.gpuLoad * 100))%)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundColor(.cyan)
                            Spacer()
                            Text("ANE 16-Core (\(Int(backend.aneLoad * 100))%)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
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
                        .frame(height: 8)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(4)
                    }
                    
                    // Hesaplama Kapasitesi
                    HStack(spacing: 10) {
                        VStack(spacing: 2) {
                            Text("FP16 COMPUTE")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.gray)
                            Text("\(backend.fp16TFLOPS) TFLOPS")
                                .font(.system(size: 13, weight: .black, design: .monospaced))
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.04))
                        .cornerRadius(6)
                        
                        VStack(spacing: 2) {
                            Text("INT8 COMPUTE")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.gray)
                            Text("\(backend.int8TOPS) TOPS")
                                .font(.system(size: 13, weight: .black, design: .monospaced))
                                .foregroundColor(.cyan)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.04))
                        .cornerRadius(6)
                    }
                }
                .padding(10)
                .background(Color.black.opacity(0.25))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.white.opacity(0.06), lineWidth: 1)
                )
                
                // Actions (Benchmark & Exit)
                HStack(spacing: 10) {
                    Button(action: {
                        backend.runHardwareBenchmark()
                    }) {
                        HStack(spacing: 8) {
                            Image(systemName: backend.isBenchmarking ? "hourglass" : "bolt.fill")
                            Text(backend.isBenchmarking ? "Donanım Ölçülüyor..." : "Donanım Testini Çalıştır")
                        }
                        .font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.cyan.opacity(0.25))
                        .foregroundColor(.cyan)
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.cyan.opacity(0.5), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(backend.isBenchmarking)
                    
                    Button(action: {
                        backend.cleanupAndExit()
                    }) {
                        Text("Çıkış")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.08))
                            .foregroundColor(.gray)
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
                
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
        .padding(20)
        .frame(width: 860, height: 600)
        .background(
            ZStack {
                Color(red: 0.05, green: 0.06, blue: 0.08)
                RadialGradient(
                    gradient: Gradient(colors: [Color.cyan.opacity(0.09), Color.clear]),
                    center: .topLeading,
                    startRadius: 50,
                    endRadius: 500
                )
            }
        )
    }
}

struct ProModeCardView: View {
    let mode: HeteroMode
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? Color.cyan.opacity(0.3) : Color.white.opacity(0.05))
                        .frame(width: 32, height: 32)
                    
                    Image(systemName: mode.icon)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(isSelected ? .cyan : .gray)
                }
                
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("\(mode.numberPrefix). \(mode.title)")
                            .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold))
                            .foregroundColor(isSelected ? .white : .gray)
                        
                        Spacer()
                        
                        Text(mode.tag)
                            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(isSelected ? Color.cyan : Color.white.opacity(0.1))
                            .foregroundColor(isSelected ? .black : .gray)
                            .cornerRadius(3)
                    }
                    
                    Text(mode.subtitle)
                        .font(.system(size: 9.5))
                        .foregroundColor(isSelected ? Color.white.opacity(0.8) : Color.gray.opacity(0.7))
                        .lineLimit(2)
                }
            }
            .padding(8)
            .background(isSelected ? Color.cyan.opacity(0.14) : Color.white.opacity(0.03))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.cyan.opacity(0.65) : Color.white.opacity(0.06), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct ProHardwareShieldRow: View {
    let title: String
    let subtitle: String
    let badge: String
    let icon: String
    let iconColor: Color
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7)
                    .fill(isOn ? iconColor.opacity(0.2) : Color.white.opacity(0.04))
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(isOn ? iconColor : .gray)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(isOn ? .white : .gray)
                    
                    Spacer()
                    
                    Text(badge)
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(isOn ? iconColor.opacity(0.25) : Color.white.opacity(0.08))
                        .foregroundColor(isOn ? iconColor : .gray)
                        .cornerRadius(3)
                }

                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundColor(Color.gray.opacity(0.75))
                    .lineLimit(1)
            }

            Toggle("", isOn: $isOn)
                .toggleStyle(SwitchToggleStyle(tint: iconColor))
                .scaleEffect(0.75)
                .frame(width: 40)
        }
        .padding(8)
        .background(isOn ? iconColor.opacity(0.08) : Color.white.opacity(0.02))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isOn ? iconColor.opacity(0.4) : Color.white.opacity(0.05), lineWidth: 1)
        )
    }
}
