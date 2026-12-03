import SwiftUI

struct ContentView: View {
    @ObservedObject var backend = BackendManager.shared
    var onOpenProDashboard: (() -> Void)? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Bar
            HStack(alignment: .firstTextBaseline) {
                Text("M5 PRO")
                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                    .foregroundColor(.white)
                
                Text("HETERO CORE")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                
                Spacer()
                
                if backend.isEvaluating && backend.liveTPS > 0 {
                    Text(String(format: "⚡︎ %.1f t/s", backend.liveTPS))
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(Color.green.opacity(0.2))
                        .foregroundColor(.green)
                        .cornerRadius(2)
                } else if backend.isBurstActive {
                    Text("BURST 135W")
                        .font(.system(size: 8, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(Color.orange.opacity(0.2))
                        .foregroundColor(.orange)
                        .cornerRadius(2)
                } else {
                    Text(String(format: "%.1f W", backend.currentPowerW > 0 ? backend.currentPowerW : 8.5))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.gray)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)
            
            Divider().background(Color.white.opacity(0.08))
            
            // Section 1: LM Studio Hook / Direct Binary Injection
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("LM STUDIO ENJEKSİYONU")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.gray)
                    Spacer()
                    Circle()
                        .fill(backend.isLMStudioInjected ? Color.green : Color.red.opacity(0.8))
                        .frame(width: 5, height: 5)
                }
                
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(backend.isLMStudioInjected ? "M5 ANE+GPU Aktif" : "LM Studio Orijinal")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                        Text(backend.isLMStudioInjected ? "ANE+Metal hibrit devrede" : "Stok çalışma modu")
                            .font(.system(size: 9))
                            .foregroundColor(.gray)
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        backend.toggleLMStudioInjection()
                    }) {
                        Text(backend.isInjecting ? "..." : (backend.isLMStudioInjected ? "Kaldır" : "Enjekte Et"))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(backend.isLMStudioInjected ? Color.red.opacity(0.15) : Color(red: 0.0, green: 0.88, blue: 0.95).opacity(0.15))
                            .foregroundColor(backend.isLMStudioInjected ? .red : Color(red: 0.0, green: 0.88, blue: 0.95))
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .disabled(backend.isInjecting)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            
            Divider().background(Color.white.opacity(0.08))
            
            // Section 2: Inference Strategy (Clean List, Zero Card Soup)
            VStack(alignment: .leading, spacing: 6) {
                Text("ÇALIŞMA STRATEJİSİ")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                
                VStack(spacing: 2) {
                    ForEach(HeteroMode.allCases) { mode in
                        let isSelected = backend.selectedMode == mode
                        Button(action: {
                            backend.selectedMode = mode
                        }) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(isSelected ? Color(red: 0.0, green: 0.88, blue: 0.95) : Color.white.opacity(0.15))
                                    .frame(width: 6, height: 6)
                                
                                Text("\(mode.numberPrefix). \(mode.title)")
                                    .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                                    .foregroundColor(isSelected ? .white : Color.gray)
                                
                                Spacer()
                                
                                Text(mode.tag)
                                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(isSelected ? Color(red: 0.0, green: 0.88, blue: 0.95) : Color.gray.opacity(0.5))
                            }
                            .padding(.vertical, 4.5)
                            .padding(.horizontal, 6)
                            .background(isSelected ? Color.white.opacity(0.04) : Color.clear)
                            .cornerRadius(4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            
            Divider().background(Color.white.opacity(0.08))
            
            // Section 3: Thermal & Power Shields
            VStack(alignment: .leading, spacing: 6) {
                Text("TERMAL VE GÜÇ KALKANI")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                
                HStack {
                    Text("Agresif Soğutma (5800 RPM)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(backend.isMaxCoolingActive ? .white : .gray)
                    Spacer()
                    Toggle("", isOn: $backend.isMaxCoolingActive)
                        .toggleStyle(SwitchToggleStyle(tint: Color(red: 0.0, green: 0.88, blue: 0.95)))
                        .scaleEffect(0.65)
                        .frame(width: 32)
                }
                
                HStack {
                    Text("High Power & CLPC Kalkanı")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(backend.isHighPowerShieldActive ? .white : .gray)
                    Spacer()
                    Toggle("", isOn: $backend.isHighPowerShieldActive)
                        .toggleStyle(SwitchToggleStyle(tint: Color.orange))
                        .scaleEffect(0.65)
                        .frame(width: 32)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            
            Divider().background(Color.white.opacity(0.08))
            
            // Footer: Open Studio Dashboard
            Button(action: {
                onOpenProDashboard?()
            }) {
                HStack {
                    Text("Pro Studio Kontrol Merkezini Aç")
                        .font(.system(size: 10.5, weight: .bold))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
            .buttonStyle(.plain)
        }
        .frame(width: 290)
        .background(Color(red: 0.07, green: 0.075, blue: 0.085))
    }
}
