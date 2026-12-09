import SwiftUI

struct ProDashboardView: View {
    @ObservedObject var backend = BackendManager.shared
    
    var body: some View {
        HStack(spacing: 0) {
            // SOL SÜTUN: MİMARİ & LM STUDIO HOOK
            VStack(alignment: .leading, spacing: 16) {
                // Header
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("M5 PRO")
                            .font(.system(size: 18, weight: .black, design: .monospaced))
                            .foregroundColor(.white)
                        
                        Text("HETERO STUDIO")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(red: 0.0, green: 0.88, blue: 0.95).opacity(0.15))
                            .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                            .cornerRadius(3)
                    }
                    
                    Text("18-Core CPU · 20-Core AGXG17S GPU · 16-Core ANE Gen 17")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(.gray)
                }
                
                Divider().background(Color.white.opacity(0.08))
                
                // Section: Inference Modes (Clean Minimalist List)
                VStack(alignment: .leading, spacing: 8) {
                    Text("HETEROJEN ÇIKARIM REJİMİ")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.gray)
                    
                    VStack(spacing: 4) {
                        ForEach(HeteroMode.allCases) { mode in
                            let isSelected = backend.selectedMode == mode
                            Button(action: {
                                backend.selectedMode = mode
                            }) {
                                HStack(spacing: 10) {
                                    Rectangle()
                                        .fill(isSelected ? Color(red: 0.0, green: 0.88, blue: 0.95) : Color.clear)
                                        .frame(width: 2.5, height: 28)
                                    
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        HStack {
                                            Text("\(mode.numberPrefix). \(mode.title)")
                                                .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                                                .foregroundColor(isSelected ? .white : Color.gray.opacity(0.8))
                                            
                                            Spacer()
                                            
                                            Text(mode.tag)
                                                .font(.system(size: 8, weight: .heavy, design: .monospaced))
                                                .foregroundColor(isSelected ? Color(red: 0.0, green: 0.88, blue: 0.95) : Color.gray.opacity(0.4))
                                        }
                                        
                                        Text(mode.subtitle)
                                            .font(.system(size: 9))
                                            .foregroundColor(isSelected ? Color.white.opacity(0.7) : Color.gray.opacity(0.6))
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                                .background(isSelected ? Color.white.opacity(0.03) : Color.clear)
                                .cornerRadius(4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                
                Divider().background(Color.white.opacity(0.08))
                
                // Section: LM Studio Direct Binary Injection Console
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("LM STUDIO DOĞRUDAN ENJEKSİYON")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.gray)
                        Spacer()
                        Text(backend.isLMStudioInjected ? "HOOK DEVREDE" : "BEKLEMEDE")
                            .font(.system(size: 8, weight: .heavy, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(backend.isLMStudioInjected ? Color.green.opacity(0.15) : Color.gray.opacity(0.15))
                            .foregroundColor(backend.isLMStudioInjected ? .green : .gray)
                            .cornerRadius(3)
                    }
                    
                    VStack(alignment: .leading, spacing: 6) {
                        Text("LM Studio llama.cpp backend'ine dinamik GGML_BACKEND_PATH ile temiz ANE+GPU bağlanır. Orijinal ikililer bozulmaz, 100% geri alınabilir.")
                            .font(.system(size: 9.5))
                            .foregroundColor(.gray.opacity(0.8))
                            .lineSpacing(2)
                        
                        HStack(spacing: 8) {
                            Button(action: {
                                backend.toggleLMStudioInjection()
                            }) {
                                HStack(spacing: 6) {
                                    Image(systemName: backend.isLMStudioInjected ? "arrow.uturn.backward" : "bolt.badge.shield.half.filled")
                                    Text(backend.isInjecting ? "İşleniyor..." : (backend.isLMStudioInjected ? "Enjeksiyonu Kaldır (Revert)" : "LM Studio'ya Enjekte Et"))
                                }
                                .font(.system(size: 11, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(backend.isLMStudioInjected ? Color.red.opacity(0.18) : Color(red: 0.0, green: 0.88, blue: 0.95).opacity(0.18))
                                .foregroundColor(backend.isLMStudioInjected ? .red : Color(red: 0.0, green: 0.88, blue: 0.95))
                                .cornerRadius(5)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .stroke(backend.isLMStudioInjected ? Color.red.opacity(0.4) : Color(red: 0.0, green: 0.88, blue: 0.95).opacity(0.4), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(backend.isInjecting)
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.02))
                    .cornerRadius(6)
                }
                
                Divider().background(Color.white.opacity(0.08))

                // Section: Multi-Mac Heterogeneous Cluster
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("ÇOKLU-MAC KÜME SİSTEMİ (CLUSTER)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.gray)
                        Spacer()
                        Text("5 MOD DESTEKLİ")
                            .font(.system(size: 8, weight: .heavy, design: .monospaced))
                            .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                    }

                    HStack(spacing: 5) {
                        Circle()
                            .fill(backend.discoveredPeerCount > 0 ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(backend.discoveredPeerInfo)
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundColor(.gray.opacity(0.9))
                    }

                    Picker("", selection: $backend.clusterModeIndex) {
                        Text("TP").tag(0)
                        Text("Pipeline").tag(1)
                        Text("RAM Pool").tag(2)
                        Text("MoE").tag(3)
                        Text("Draft").tag(4)
                    }
                    .pickerStyle(.segmented)

                    if !backend.clusterPrimaryCmd.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ana Düğüm (Master):")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundColor(.gray)
                            Text(backend.clusterPrimaryCmd)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                                .lineLimit(1)
                        }
                        .padding(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.3))
                        .cornerRadius(4)
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.02))
                .cornerRadius(6)
                
                Spacer()
            }
            .padding(22)
            .frame(maxWidth: .infinity)
            
            // Dikey İnce Ayırıcı
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(width: 1)
            
            // SAĞ SÜTUN: DONANIM, TERMAL, GÜÇ & HESAPLAMA
            VStack(alignment: .leading, spacing: 16) {
                // Large Monolithic Watt Display
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("M5 PRO ÇİP GÜÇ TÜKETİMİ")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.gray)
                        Spacer()
                        if backend.isBurstActive {
                            Text("BURST MOD (135W+)")
                                .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                                .foregroundColor(.orange)
                        }
                    }
                    
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(String(format: "%.1f", backend.currentPowerW > 0 ? backend.currentPowerW : 8.5))
                            .font(.system(size: 38, weight: .black, design: .monospaced))
                            .foregroundColor(.white)
                        
                        Text("WATT")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(.gray)
                        
                        Spacer()
                        
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("GPU: \(String(format: "%.1f W", backend.gpuPowerW > 0 ? backend.gpuPowerW : 5.2))")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                            Text("ANE: \(String(format: "%.1f W", backend.anePowerW > 0 ? backend.anePowerW : 3.8))")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(.purple)
                        }
                    }
                }
                
                Divider().background(Color.white.opacity(0.08))
                
                // Thermal & Hardware Shields
                VStack(alignment: .leading, spacing: 10) {
                    Text("DONANIM VE TERMAL KALKANLAR")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.gray)
                    
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Agresif Soğutma (Max Fan Override)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(backend.isMaxCoolingActive ? .white : .gray)
                            Text("SMC FS! 5800+ RPM kilidi (AppleCLPC 70°C kısmasını önler)")
                                .font(.system(size: 9))
                                .foregroundColor(.gray.opacity(0.7))
                        }
                        Spacer()
                        Toggle("", isOn: $backend.isMaxCoolingActive)
                            .toggleStyle(SwitchToggleStyle(tint: Color(red: 0.0, green: 0.88, blue: 0.95)))
                            .scaleEffect(0.7)
                            .frame(width: 36)
                    }
                    
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("High Power & CLPC Kalkanı")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(backend.isHighPowerShieldActive ? .white : .gray)
                            Text("IOPMAssertion uyku ve termal frekans düşürme engelleyici")
                                .font(.system(size: 9))
                                .foregroundColor(.gray.opacity(0.7))
                        }
                        Spacer()
                        Toggle("", isOn: $backend.isHighPowerShieldActive)
                            .toggleStyle(SwitchToggleStyle(tint: Color.orange))
                            .scaleEffect(0.7)
                            .frame(width: 36)
                    }
                }
                
                Divider().background(Color.white.opacity(0.08))
                
                // Hardware Utilization
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("GPU AGXG17S (\(Int(backend.gpuLoad * 100))%)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                        Spacer()
                        Text("ANE 16-Core (\(Int(backend.aneLoad * 100))%)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.purple)
                    }
                    
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            Rectangle()
                                .fill(Color(red: 0.0, green: 0.88, blue: 0.95))
                                .frame(width: max(4, geo.size.width * CGFloat(backend.gpuLoad > 0 ? backend.gpuLoad : 0.68)))
                            Rectangle()
                                .fill(Color.purple)
                                .frame(width: max(4, geo.size.width * CGFloat(backend.aneLoad > 0 ? backend.aneLoad : 0.32)))
                        }
                    }
                    .frame(height: 4)
                    .background(Color.white.opacity(0.08))
                    
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Text("FP16:")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(.gray)
                            Text("\(backend.fp16TFLOPS) TFLOPS")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                        }
                        
                        HStack(spacing: 4) {
                            Text("INT8:")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(.gray)
                            Text("\(backend.int8TOPS) TOPS")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                        }
                    }
                    .padding(.top, 2)
                }
                
                Spacer()
                
                // ⚡️ 60-Second Real-Time TFLOPS Stress Benchmark
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("TFLOPS STRES TESTİ (1 DAKİKA)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.gray)
                        Spacer()
                        Text(backend.selectedMode.title.uppercased())
                            .font(.system(size: 8, weight: .heavy, design: .monospaced))
                            .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                    }

                    // 3-Way TFLOPS Readout (ANE / GPU / TOTAL)
                    HStack(spacing: 8) {
                        VStack(spacing: 2) {
                            Text("GPU")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundColor(.gray)
                            Text(String(format: "%.2f", backend.benchmarkGpuTFlops))
                                .font(.system(size: 14, weight: .black, design: .monospaced))
                                .foregroundColor(Color(red: 0.0, green: 0.88, blue: 0.95))
                            Text("TFLOPS")
                                .font(.system(size: 7.5, design: .monospaced))
                                .foregroundColor(.gray)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.03))
                        .cornerRadius(5)

                        VStack(spacing: 2) {
                            Text("ANE")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundColor(.gray)
                            Text(String(format: "%.2f", backend.benchmarkAneTFlops))
                                .font(.system(size: 14, weight: .black, design: .monospaced))
                                .foregroundColor(.purple)
                            Text("TFLOPS")
                                .font(.system(size: 7.5, design: .monospaced))
                                .foregroundColor(.gray)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.03))
                        .cornerRadius(5)

                        VStack(spacing: 2) {
                            Text("TOPLAM")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundColor(.gray)
                            Text(String(format: "%.2f", backend.benchmarkTotalTFlops))
                                .font(.system(size: 14, weight: .black, design: .monospaced))
                                .foregroundColor(backend.benchmarkCompleted ? Color.green : .white)
                            Text("TFLOPS")
                                .font(.system(size: 7.5, design: .monospaced))
                                .foregroundColor(.gray)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.03))
                        .cornerRadius(5)
                    }

                    // Progress Bar & Countdown
                    if backend.isBenchmarking {
                        VStack(spacing: 4) {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(Color.white.opacity(0.1))
                                    Rectangle()
                                        .fill(LinearGradient(colors: [Color(red: 0.0, green: 0.88, blue: 0.95), .purple], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(4, g.size.width * CGFloat(backend.benchmarkProgress)))
                                }
                            }
                            .frame(height: 5)
                            .cornerRadius(2.5)

                            HStack {
                                Text("Kalan: \(backend.benchmarkRemainingSec) sn")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(.orange)
                                Spacer()
                                Text("İterasyon: \(backend.benchmarkTotalIterations)")
                                    .font(.system(size: 8.5, design: .monospaced))
                                    .foregroundColor(.gray)
                            }
                        }
                    }

                    // Action Controls
                    HStack(spacing: 8) {
                        Button(action: {
                            if backend.isBenchmarking {
                                backend.cancelBenchmark()
                            } else {
                                backend.startOneMinuteBenchmark()
                            }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: backend.isBenchmarking ? "stop.fill" : "play.fill")
                                Text(backend.isBenchmarking ? "Testi Durdur" : (backend.benchmarkCompleted ? "Testi Yeniden Başlat (60 sn)" : "1 Dk TFLOPS Testini Başlat"))
                            }
                            .font(.system(size: 11, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(backend.isBenchmarking ? Color.orange.opacity(0.25) : Color.white.opacity(0.06))
                            .foregroundColor(backend.isBenchmarking ? .orange : .white)
                            .cornerRadius(5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(backend.isBenchmarking ? Color.orange : Color.white.opacity(0.1), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)

                        Button(action: {
                            backend.cleanupAndExit()
                        }) {
                            Text("Çıkış")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.04))
                                .foregroundColor(.gray)
                                .cornerRadius(5)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .frame(width: 820, height: 500)
        .background(Color(red: 0.06, green: 0.065, blue: 0.075))
    }
}
