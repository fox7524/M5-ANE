# M5 Pro Heterojen (ANE + GPU) LLM Mimari ve Sayısal Doğruluk Uygulama Planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Apple M5 Pro (18 CPU, 20 GPU, ANE) donanımında "Garbage Text" ve senkronizasyon duvarı problemlerini sıfırlayarak; 64-byte hizalı planar 4D NCHW zero-copy IOSurface düzeni, Prefill token-splitting, kilit-siz nanosecond EMA zamanlayıcı, SMC feed-forward güç adaptasyonu ve akıllı Metal interceptor ile uçtan uca sayısal doğruluk ve maksimum TFLOPS sağlamak.

**Architecture:** Ağırlık bölme (weight-splitting) yerine Prefill aşamasında ($M \ge 32$) girdi aktivasyon matrisini ($X$) token ekseninde GPU ve ANE'ye paylaştıran "Token-Splitting" mimarisi; Decode aşamasında ($M < 32$) sıfır ek yükle GPU pass-through; ANE için 64-byte satır hizalı planar 4D NCHW ([1, C, 1, S]) FP16 bellek düzeni ve `[device newBufferWithIOSurface:]` ile DRAM zero-copy paylaşımı; `CNTVCT_EL0` donanım zamanlayıcısı ve kilit-siz (lock-free) WFE uyku mekanizmalı EMA kontrolcüsü.

**Tech Stack:** Objective-C++, C++20, Apple Metal & MPS (`MetalPerformanceShaders`), Apple Neural Engine Private APIs (`_ANEClient`, `_ANEInMemoryModel`, `_ANERequest`, `_ANEIOSurfaceObject`), Accelerate.framework (`cblas_sgemm`), IOKit / IOReport private APIs, ARM64 Inline Assembly (`cntvct_el0`, `cntfrq_el0`, `wfe`).

***

### Eşzamanlı Yerel Model (Qwen 2.5 / 3.8 27B Coder) İle Çalışma ve Çakışma Önleme Protokolü

Projede gerektiğinde yerel bir kodlama modeli (Qwen 27B) kullanıcı tarafından devreye sokulabilmektedir:

1. **İsteğe Bağlı Çalışma ve İş Dağıtımı:** Yerel model her an aktif değildir; ihtiyaç duyulduğunda kullanıcıya danışılarak belirli görevler (örneğin veri formatlama, test case üretimi) ona delege edilebilir.
2. **İzole Edilmiş Modüler Dizinler:** Yeni heterojen altyapı modülleri ve doğrulama araçları çakışmayı önlemek için `M5 Engines/hetero/` (veya `include/`, `tests/`, `tools/`) altındaki net sınırlarla ayrılmış dosyalarda geliştirilecek, var olan ortak dosyalar (örneğin `m5_godmode_interceptor.mm`) düzenlenmeden önce harici değişiklik olup olmadığı (`git status` / mtime) kontrol edilecektir.
3. **Atomik ve Tahribatsız Düzenlemeler:** Diğer modelin yazdığı kodları ezmeden, modüler C++20 bileşenleri (`AdaptiveHeteroScheduler`, `smc_power_observer`, `test_parity_bridge`) olarak entegre edilecektir.
4. **Pedagojik Geliştirme (Teach While Doing) & Kör Kodlamayı Engelleme (Anti-Vibecoding):** Her aşamada Apple Silicon (M5 Pro) donanım dinamikleri (DART DMA, planar 4D NCHW, SRAM spilling, WFE spin-lock maliyetleri) kullanıcıya teknik detaylarıyla açıklanacak; tüm adımlar kesin sayısal referans testleriyle doğrulanacaktır.
5. **Belirsizlik Durumunda Onay Alma:** Kritik mimari kararlarda veya belirsiz noktalarda daima kullanıcıya soru sorulacaktır.

***

### Dosya Haritası ve Görev Sorumlulukları

1. `M5 Engines/tests/test_parity_bridge.mm`
   * Sorumluluk: 4096x4096 linear katman ($W$) ve 128x4096 ($X$) için 64-byte hizalı 4D NCHW dönüştürücü, GPU (MPS) + ANE (1x1 conv) token-split (88 / 40) çalıştırma, CPU FP32 `cblas_sgemm` referansı ile max\_abs\_error < 1e-2 doğrulaması.
2. `M5 Engines/tools/ane_sram_prober.mm`
   * Sorumluluk: M5 ANE on-chip SRAM kapasitesini (2MB - 128MB taraması) ve bellek dökülme (spill) eşiğini bulma; MIL derleyicisinde native INT8 ve W4A16 LUT palettization desteğini ve hız/güç profilini test etme.
3. `M5 Engines/include/AdaptiveHeteroScheduler.hpp` & `M5 Engines/src/AdaptiveHeteroScheduler.mm`
   * Sorumluluk: Sıfır spin-lock (WFE, `MTLSharedEvent`, `dispatch_semaphore`), `CNTVCT_EL0` nanosaniye telemetrisi ve $\alpha=0.25$ EMA ile dinamik token-split kontrolcüsü.
4. `M5 Engines/src/smc_power_observer.mm`
   * Sorumluluk: IOKit / IOReport ile 10ms periyotla SoC/GPU/ANE güç tüketimini izleme, 135W üzeri 2.5s burst sonrası ANE'ye feed-forward yük kaydırma.
5. `M5 Engines/m5_godmode_interceptor.mm`
   * Sorumluluk: `libmetal_interceptor.dylib` kancalarını güncelleyerek $M < 32$ ise GPU pass-through, $M \ge 32$ ve $K \ge 1024$ ise önbelleklenmiş NCHW IOSurface ile paralel ANE+GPU pipeline tetikleme.

***

### Task 1: Sayısal Doğruluk Köprüsü ve Zero-Copy Düzen Dönüştürücü (test\_parity\_bridge.mm)

**Files:**

* Create: `M5 Engines/tests/test_parity_bridge.mm`

* Build/Run: `M5 Engines/build_test_parity.sh`

* [ ] **Step 1: Test dizini ve build scriptini hazırla**

Dizin yapısını oluştur ve Clang derleme bayraklarını (`-O3 -framework Metal -framework MetalPerformanceShaders -framework Accelerate -framework Foundation -framework IOSurface -framework CoreML -F/System/Library/PrivateFrameworks -framework AppleNeuralEngine`) içeren derleme betiğini yaz.

* [ ] **Step 2: test\_parity\_bridge.mm kaynak kodunu yaz**

`test_parity_bridge.mm` içinde:

1. `generate_random_fp16` ile $W$ (4096x4096) ve $X$ (128x4096) matrislerini üret.
2. $W$ matrisini model yükleme aşamasında ANE'nin zorunlu kıldığı 64-byte satır hizalı (stride-aligned), planar 4D NCHW ([1, C, 1, S] = [1, 4096, 1, 4096]) düzenine çevirip `IOSurface` içerisine yerleştir.
3. $X$'i token bazında 88 token GPU'ya, 40 token ANE'ye böl.
4. GPU tarafında `[device newBufferWithIOSurface:offset:options:]` kullanarak sıfır-kopyalama ile MPS `MPSMatrixMultiplication` çalıştır.
5. ANE tarafında `_ANEInMemoryModelDescriptor` ve `_ANEInMemoryModel` üzerinden $1 \times 1$ conv çalıştır.
6. CPU `cblas_sgemm` referansıyla birleştirilmiş $Y = [Y_{GPU}; Y_{ANE}]$ çıktısını kıyasla (`max_abs_error < 1e-2`).

* [ ] **Step 3: Derle ve çalıştırarak sayısal doğruluğu doğrula**

Run: `clang++ -O3 -std=c++20 -fobjc-arc -framework Metal -framework MetalPerformanceShaders -framework Accelerate -framework Foundation -framework IOSurface -F/System/Library/PrivateFrameworks -framework AppleNeuralEngine "M5 Engines/tests/test_parity_bridge.mm" -o "M5 Engines/tests/test_parity_bridge" && "M5 Engines/tests/test_parity_bridge"`
Expected: `[PARITY BRIDGE] SUCCESS: max_abs_error < 0.0100 (Passes numerical parity!)`

***

### Task 2: M5 ANE On-Chip SRAM Tavanını ve Native INT8/W4A16 Palettization Ölçümü (ane\_sram\_prober.mm)

**Files:**

* Create: `M5 Engines/tools/ane_sram_prober.mm`

* Build/Run: `M5 Engines/build_sram_prober.sh`

* [ ] **Step 1: ane\_sram\_prober.mm kaynak kodunu yaz**

`ane_sram_prober.mm` içinde:

1. 2 MB'dan 128 MB'a kadar 2 MB'lık adımlarla kanal ($C$) ve uzamsal ($S$) boyutları süpürerek MIL $1 \times 1$ conv grafiği derle.
2. `cntvct_el0` donanım sayacı ile nanosaniye hassasiyetinde ANE çalıştırma süresini ve TFLOPS değerini hesapla.
3. TFLOPS'un aniden kırıldığı ve dökülme (spill) gerçekleştiği SRAM tavanını (Cliff) tespit et.
4. MIL içinde `constexpr` 8-bit (int8) ve 4-bit palettized (uint4 LUT / `constexpr_lut`) ağırlık bloklarını derleyip M5 ANE derleyicisinin kabul durumunu ve hız/bant genişliği kazancını logla.

* [ ] **Step 2: Derle ve M5 Pro ANE üzerinde çalıştır**

Run: `clang++ -O3 -std=c++20 -fobjc-arc -framework Foundation -framework IOSurface -F/System/Library/PrivateFrameworks -framework AppleNeuralEngine "M5 Engines/tools/ane_sram_prober.mm" -o "M5 Engines/tools/ane_sram_prober" && "M5 Engines/tools/ane_sram_prober"`
Expected: SRAM cliff sınırını (ör. 32 MB veya 64 MB) ve native quant test sonucunu net olarak raporlamak.

***

### Task 3: Kilit-siz (Lock-Free) Nanosaniye Adaptif Yük Dengeleyici (AdaptiveHeteroScheduler)

**Files:**

* Create: `M5 Engines/include/AdaptiveHeteroScheduler.hpp`

* Create: `M5 Engines/src/AdaptiveHeteroScheduler.mm`

* Test: `M5 Engines/tests/test_scheduler.mm`

* [ ] **Step 1: AdaptiveHeteroScheduler başlık dosyasını (HPP) yaz**

1. CPU WFE (Wait-For-Event) uyku mekanizması için `MTLSharedEvent` (GPU için) ve `dispatch_semaphore_t` (ANE için) senkronizasyon protokolünü tanımla.
2. ARM64 `cntvct_el0` ve `cntfrq_el0` inline assembly nanosaniye zamanlama fonksiyonlarını ekle.
3. `std::atomic<double> m_split_ratio` (başlangıç: 0.68) ve $\alpha = 0.25$ katsayılı EMA filtreleme mantığını tanımla.
4. Token bölme fonksiyonu: `std::pair<size_t, size_t> calculate_token_split(size_t total_tokens)`.

* [ ] **Step 2: AdaptiveHeteroScheduler.mm kaynak kodunu yaz**

1. `record_gpu_execution(uint64_t start_tick, uint64_t end_tick)` ve `record_ane_execution(uint64_t start_tick, uint64_t end_tick)`.
2. Eğer $t_{GPU} > t_{ANE}$ ise ANE'ye verilen token payını EMA ile kademeli artır; tersi durumda azalt.
3. Kilit-siz atomik güncellemelerle sıfır mutex çekişmesi sağla.

* [ ] **Step 3: test\_scheduler.mm ile birim testi hazırla ve çalıştır**

Run: `clang++ -O3 -std=c++20 -fobjc-arc -I"M5 Engines/include" -framework Metal -framework Foundation "M5 Engines/tests/test_scheduler.mm" "M5 Engines/src/AdaptiveHeteroScheduler.mm" -o "M5 Engines/tests/test_scheduler" && "M5 Engines/tests/test_scheduler"`
Expected: CPU spin-lock yapmadan nanosaniye seviyesinde EMA denge noktasına ulaşıldığını doğrulamak.

***

### Task 4: SMC 200W -> 120W Güç Düşüşünü Öngören İleri Beslemeli Güç Kancası (smc\_power\_observer.mm)

**Files:**

* Create: `M5 Engines/include/smc_power_observer.h`

* Create: `M5 Engines/src/smc_power_observer.mm`

* Test: `M5 Engines/tests/test_smc_observer.mm`

* [ ] **Step 1: smc\_power\_observer.mm yazımı**

1. macOS `IOReport` özel API'leri (`IOReportCopyChannelsInGroup`, `IOReportCreateSubscription`) üzerinden CPU, GPU, ANE ve DRAM anlık güç tüketimlerini (mW) 10 ms periyotla okuyan arka plan thread'i oluştur.
2. Toplam SoC + DRAM paket gücü 135W eşiğini aştığı an batarya burst sayacını başlat.
3. 2.5 saniye dolduğunda veya GPU gücünde ardışık düşüş başladığında `AdaptiveHeteroScheduler::get_instance().apply_feed_forward_bias(0.15)` çağrısı yaparak yükün %15'ini anında ANE'ye kaydır.

* [ ] **Step 2: Test scripti ile doğrulama**

Run: `clang++ -O3 -std=c++20 -fobjc-arc -I"M5 Engines/include" -framework Foundation -framework IOKit "M5 Engines/tests/test_smc_observer.mm" "M5 Engines/src/smc_power_observer.mm" "M5 Engines/src/AdaptiveHeteroScheduler.mm" -o "M5 Engines/tests/test_smc_observer" && "M5 Engines/tests/test_smc_observer"`
Expected: 10 ms aralıklarla telemetrinin aktığını ve 135W simülasyonunda feed-forward bias'ın tetiklendiğini loglamak.

***

### Task 5: libmetal\_interceptor.dylib Akıllı Eşik Yönlendiricisi ve Prefill Entegrasyonu

**Files:**

* Modify: `M5 Engines/m5_godmode_interceptor.mm`

* Build/Run: `M5 Engines/build_interceptor.sh`

* [ ] **Step 1: m5\_godmode\_interceptor.mm'e akıllı yönlendirme mantığını ekle**

1. `dispatchThreadgroups:` ve `dispatchThreads:` kancalarında $M, N, K$ matris boyutlarını yakala.
2. Eşik Kontrolü:
   * Eğer $M < 32$ (Decode): Sıfır IOSurface senkronizasyon maliyeti ile doğrudan orijinal Metal komut kuyruğuna delege et.
   * Eğer $M \ge 32$ ve $K \ge 1024$ (Prefill): Önbelleğe alınmış 64-byte 4D NCHW IOSurface ağırlığı ile `AdaptiveHeteroScheduler` üzerinden paralel GPU + ANE token-split icrasını tetikle.
3. Eski hatalı Unix Domain Socket IPC yerine bellek-içi (in-process) `_ANEInMemoryModel` ve `[MTLDevice newBufferWithIOSurface:]` zero-copy bağlayıcısını entegre et.

* [ ] **Step 2: Dinamik kütüphaneyi derle ve smoke testini tamamla**

Run: `clang++ -O3 -dynamiclib -std=c++20 -fobjc-arc -I"M5 Engines/include" -framework Metal -framework MetalPerformanceShaders -framework Accelerate -framework Foundation -framework IOSurface -F/System/Library/PrivateFrameworks -framework AppleNeuralEngine -framework IOKit "M5 Engines/m5_godmode_interceptor.mm" "M5 Engines/src/AdaptiveHeteroScheduler.mm" "M5 Engines/src/smc_power_observer.mm" -o "M5 Engines/m5_godmode_interceptor.dylib"`
Expected: `m5_godmode_interceptor.dylib` hatasız derlenir ve hem llama.cpp hem MLX ile test edilmeye hazır hale gelir.

***

### Doğrulama ve Kabul Kriterleri (Acceptance Criteria)

1. **Sayısal Doğruluk:** `test_parity_bridge` testinde CPU FP32 referansına karşı $max\_abs\_error < 10^{-2}$.
2. **SRAM ve Quant Analizi:** M5 Pro ANE SRAM eşiği (cliff) ve INT8/W4A16 desteği kesinleşir.
3. **CPU Ek Yükü:** Kilit-siz WFE ve EMA kontrolcüsünün CPU yükü < 0.5W kalır.
4. **SMC Adaptasyonu:** 135W güç sınırında GPU frekans düşürmeden önce ANE payı %15 artırılarak donma/gecikme engellenir.
5. **Akıllı Yönlendirme:** Decode ($M < 32$) sıfır ek yükle GPU'da akar, Prefill ($M \ge 32$) ANE+GPU paralel yürütülür.
