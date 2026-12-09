# ⚡️ M5 TFLOPS STRES TESTİ KULLANIM REHBERİ (60 Saniyelik Gerçek Zamanlı GPU+ANE Benchmark)

**Amaç:** Seçili heterojen paylaşım modunu (Tensor Split / Speculative / Pipeline / Memory-Level) **tam 1 dakika boyunca** sanallaştırıp çalıştırmak ve **GPU / ANE / TOPLAM** TFLOPS değerlerini canlı olarak okutmak.  
**Hedef Donanım:** Apple M5 Pro (20-Core AGXG17S GPU + 16-Core ANE, 48GB UMA)

---

## 1. Bu Test NEDİR?

Bu test, **sentetik ama gerçek donanım üzerinde çalışan** bir eşzamanlı GEMM stres testidir:

```text
┌──────────────────────────────────────────────────────────────┐
│              60 SANİYE BOYUNCA EŞZAMANLI ÇALIŞIR             │
├───────────────────────────────┬──────────────────────────────┤
│   GPU (Metal MPS)             │   ANE (_ANEInMemoryModel)    │
│   MPSMatrixMultiplication     │   1x1 Conv = Linear Proj.    │
│   FP16, M_GPU token           │   FP16, M_ANE token          │
│   4096×4096 weight            │   4096×4096 weight (aynı W)  │
└───────────────┬───────────────┴───────────────┬──────────────┘
                │        her iterasyonda        │
                ▼                               ▼
        FLOP = 2 × M_GPU × K × N      FLOP = 2 × M_ANE × K × N
                └───────────────┬───────────────┘
                                ▼
              TFLOPS = toplam_FLOP / geçen_saniye / 1e12
```

* **K = 4096** (girdi boyutu), **N = 4096** (çıktı boyutu) — bir LLM katmanının FFN/attention projeksiyonunu temsil eder.
* GPU ve ANE **aynı anda** çalışır; biri diğerini beklemez (eşzamanlı dispatch).
* Her iterasyonda her iki motor da gerçek matris çarpımı yapar, FLOP'lar ayrı ayrı sayılır.

---

## 2. Bu Test NE DEĞİLDİR? (Kritik Ayrım)

| ✅ NEDİR | ❌ NE DEĞİLDİR |
|---|---|
| Gerçek eşzamanlı GPU+ANE çalıştırma | Tokens/saniye (t/s) ölçümü **değildir** |
| Mod-bazlı split oranını sanallaştırır | Gerçek LLM model inference'u **değildir** (GGUF/MLX modeli yüklenmez) |
| Sürdürülebilir (sustained) throughput | Peak TFLOPS **değildir** (küçük batch → memory-bound bölge) |
| ANE gerçekten `_ANEInMemoryModel` ile evaluate eder | Speculative decoding'ün kabul/red oranını ölçmez |
| 60 sn boyunca kesintisiz çalışır | Layer-pipeline'ın senkronization barrier maliyetini ölçmez |

> **Önemli:** Bu test "bu modun split oranı, bu workload shape'iyle ne kadar ham throughput verir?" sorusuna cevap verir. Gerçek model üzerindeki t/s kazancı için `run_m5_server.sh` + parity bridge kullanılır (bkz. ROADMAP Phase 1.10).

---

## 3. Dört Mod ve Ne Sanallaştırıyorlar?

Test, seçili moda göre **token split oranını** değiştirir:

| Mod | Ad | GPU Token | ANE Token | Split Oranı | Ne Sanallaştırır |
|---|---|---|---|---|---|
| 0 | **Direct Tensor-Split** | 88 | 40 | %69 / %31 | Paralel matris bölme (Brute-Force) — her katmanda satır/sütun bölünmesi |
| 1 | **Speculative Draft** | 96 | 32 | %75 / %25 | ANE draft model + GPU doğrulama — ANE hafif, GPU ağır çalışır |
| 2 | **Layer Pipeline** | 64 | 64 | %50 / %50 | Layer N Attention (GPU) ∥ Layer N+1 FFN (ANE) — eşit yük paylaşımı |
| 3 | **Safe Hybrid (Memory-Level)** | 80 | 48 | %62.5 / %37.5 | Prefill token-split + Decode GPU pass-through — RAM-level paylaşım |

* Her modda **aynı weight matrisi** (4096×4096 FP16) kullanılır; sadece token dağılımı değişir.
* Mod 2'de (Pipeline) GPU ve ANE eşit iş yapar → TFLOPS değerleri de eşit çıkar (doğrulama: 5.65 / 5.65).

---

## 4. Nasıl Çalıştırılır?

### A. App İçi (Ana Yol — Önerilen)

1. Menubar'da **⚡︎M5** simgesine **sağ tık** yap → **"Ana Kontrol Merkezini Aç (Pro Studio)..."**
2. Sol panelde **"HETEROJEN ÇIKARIM REJİMİ"** bölümünden modunu seç:
   * `1. Direct Tensor-Split` (SYNC SPLIT)
   * `2. Speculative Draft` (MAKS SPEED)
   * `3. Layer Pipelining` (PIPELINE)
   * `4. Safe Hybrid` (STABLE)
3. Sağ panelde **"TFLOPS STRES TESTİ (1 DAKİKA)"** bölümünde:
   * **"1 Dk TFLOPS Testini Başlat"** butonuna bas.
   * 60 sn boyunca **GPU / ANE / TOPLAM** değerleri her 0.25 sn'de canlı güncellenir.
   * İlerleme çubuğu + "Kalan: X sn" sayacı görünür.
   * **"Testi Durdur"** butonuyla erken kesilebilir.
4. Test bitince **TOPLAM** değeri yeşil renkte sabitlenir — bu, o modun 60 saniyelik gerçek TFLOPS skorudur.

> **İpucu:** Mod değiştirdikten sonra testi yeniden başlat; split oranı yeni moda göre ayarlanır.

### B. Komut Satırı (Hızlı Doğrulama)

* **2 sn'lik doğrulama test'i** (mevcut binary):
  ```bash
  cd "M5 Engines/tests" && ./test_tflops_benchmark
  ```
  Bu, Mode 0'da 2 saniye çalışır ve GPU/ANE/TOTAL > 0 olduğunu assert eder. Geçerse motor sağlam demektir.

* **Tam 60 sn'lik test** (app'in tam kod yolu — wrapper üzerinden):
  App'i açıp butona basmak en doğrusudur. CLI'da eşdevali, `M5UltimateWrapper.startTFlopsBenchmarkWithMode:durationSec:` çağrısıdır; app içi buton tam olarak bunu tetikler.

---

## 5. Sonuçlar Nasıl Okunur?

```text
GPU:      7.50 TFLOPS   ← GPU'nun bu workload'daki sürdürülebilir hızı
ANE:      3.41 TFLOPS   ← ANE'nin bu workload'daki sürdürülebilir hızı (~4W)
TOPLAM:   10.91 TFLOPS  ← İkisinin eşzamanlı toplam throughput'u
Iterasyon: 152,478      ← 60 sn içinde tamamlanan GEMM sayısı
```

* **GPU + ANE > TOPLAM değil, TOPLAM = GPU + ANE** — çünkü eşzamanlı çalışıp FLOP'ları topluyoruz.
* **ANE ~3-4 TFLOPS @ 4W** değeri, stress test bulgularınla (19 TFLOPS peak / 4W sustained) tutarlıdır; küçük batch'te ANE daha düşük çıkar, bu normaldir.
* **~7-8 GPU TFLOPS** küçük batch (M=88) memory-bound bölgedir; "47 TFLOPS" peak iddiasıyla çelişmez — farklı workload shape'i.

### Doğrulanmış Referans Değerleri (12.09, local çalıştırma)

| Mod | GPU | ANE | TOPLAM | Not |
|---|---|---|---|---|
| Tensor Split | 7.50 | 3.41 | **10.91** | 88/40 split |
| Speculative Draft | 8.06 | 2.69 | 10.75 | 96/32 split, GPU ağırlıklı |
| Layer Pipeline | 5.65 | 5.65 | **11.30** | 64/64 eşit split — en dengeli |
| Safe Hybrid | 6.61 | 3.97 | 10.58 | 80/48, memory-level |

> ⚠️ Bu değerler **local oturumda** (agent + test aynı anda) alındı. Harici/sakin sistemde çalıştırıldığında GPU tarafı belirgin şekilde yükselecektir; ANE tarafı (~3-4 TFLOPS @ 4W) termal zarf nedeniyle daha stabil kalır.

---

## 6. Dikkat Edilecekler (Caveats)

1. **Local kaynak çakışması:** Test çalışırken başka ağır süreçler (agent oturumu, tarayıcı, derleme) GPU/CPU/ANE'yi paylaşır ve sayıları aşağı çeker. **Kanonik değer için sakin sistemde çalıştır.**
2. **ANE model compile/load süresi 60 sn'e dahil DEĞİLDİR:** `_ANEInMemoryModel` bir kez derlenip yüklenir, sonra sayaç başlar. Yani sonuçlar saf evaluate hızını yansıtır.
3. **Küçük batch = memory-bound:** M=88 token ile 4096×4096 GEMM, compute değil memory/latency bound'dur. Bu yüzden peak 47 TFLOPS'tan düşük çıkar — bu bir hata değil, workload shape'inin doğasıdır.
4. **Sanallaştırılmış split:** Test, modun split oranını uygulayıp ham throughput'ü ölçer; gerçek inference'daki senkronization barrier, speculative kabul/red gibi dinamikleri ölçmez. Onlar için parity bridge + `run_m5_server.sh` kullanılır.
5. **Aynı weight matrisi:** GPU ve ANE aynı 4096×4096 FP16 weight'i kullanır; bu, gerçek modelde farklı katmanların farklı weight'ler kullanmasından farklıdır ama throughput ölçümü için yeterlidir.

---

## 7. Kaynak Dosyalar

| Dosya | Görev |
|---|---|
| [`m5_tflops_benchmark.h`](M5%20Engines/include/m5_tflops_benchmark.h) | C API: `start / stop / get_status` + status struct |
| [`m5_tflops_benchmark.mm`](M5%20Engines/src/m5_tflops_benchmark.mm) | Implementasyon: Metal MPS + ANE `_ANEInMemoryModel`, 60 sn loop, FLOP sayacı |
| [`test_tflops_benchmark.mm`](M5%20Engines/tests/test_tflops_benchmark.mm) | 2 sn'lik doğrulama test'i (assert tabanlı) |
| [`M5UltimateWrapper.mm`](M5%20Ultimate/M5UltimateApp/M5UltimateWrapper.mm) | Swift ↔ C köprüsü: `startTFlopsBenchmarkWithMode:durationSec:` |
| [`BackendManager.swift`](M5%20Ultimate/M5UltimateApp/BackendManager.swift) | App state: `isBenchmarking`, `benchmarkGpuTFlops` vb. + 0.25 sn polling |
| [`ProDashboardView.swift`](M5%20Ultimate/M5UltimateApp/ProDashboardView.swift) | UI: GPU/ANE/TOPLAM kartları, ilerleme çubuğu, başlat/durdur butonları |

---

## 8. Sık Sorulan Sorular

**S: Neden TOPLAM, GPU+ANE'den fazla değil?**  
C: Eşzamanlı çalışıp FLOP'ları topluyoruz; TOPLAM = GPU + ANE. Paralellik kazancı, her birinin ayrı çalıştırılmasından daha kısa sürede aynı işi bitirmesidir.

**S: ANE neden sadece ~3-4 TFLOPS gösteriyor?**  
C: Küçük batch (M=40) ANE'nin SRAM'ini tam doldurmaz; peak 19 TFLOPS büyük working set'te çıkar. 4W termal zarf içinde sustained değer budur.

**S: Testi erken durdurursam sonuç geçerli mi?**  
C: Hayır, "Kalan: X sn" sayacı sıfırlanmadan durdurulursa sonuç tam 60 sn'lik değildir. Yeniden başlat.

**S: Mod değiştirmek testi otomatik günceller mi?**  
C: Hayır, mod seçimi bir sonraki test başlatılmasında geçerli olur. Çalışan testi etkilemez.