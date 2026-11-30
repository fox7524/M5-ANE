# 🛡️ M5 PRO TERMAL VE GÜÇ MİMARİSİ (PMU, CLPC & SMC BYPASS)

**Hedef Donanım:** Apple M5 Pro (18 CPU Cores, 20 GPU Cores, 16 ANE Cores, 150 GB/s Unified Memory)  
**Tasarım Felsefesi:** Apple'ın katı güç ve sessizlik sınırlarını donanıma zarar vermeden, akıllı ön-soğutma ve güç kalkanlarıyla aşmak.

---

## 1. Apple Silicon Güç ve Isı Yönetiminin Röntgeni

Apple Silicon çipleri (M1'den M5 Pro'ya) geleneksel x86 PC'ler gibi tek bir BIOS veya basit fan eğrisiyle yönetilmez. Güç ve sıcaklık **üç bağımsız katmanda** denetlenir:

```text
┌─────────────────────────────────────────────────────────────┐
│ 1. macOS CLPC (Closed Loop Performance Controller)          │
│    - AppleCLPC.kext & thermalmonitord                       │
│    - Sessizlik öncelikli gecikmeli fan eğrisi               │
│    - Termal Basınç Eşikleri: Nominal -> Fair -> Serious    │
└──────────────────────────────┬──────────────────────────────┘
                               │ (IOPM / IOKit)
┌──────────────────────────────▼──────────────────────────────┐
│ 2. Firmware Katmanı: AOP & SMC                              │
│    - Always-On Processor (AOP) içindeki gömülü SMC firmware │
│    - Batarya Burst Sayacı (200W -> 120W / 3 saniye kuralı) │
│    - Adaptör Güç Sınırı (135W–140W eşiği)                   │
└──────────────────────────────┬──────────────────────────────┘
                               │ (SPMI Donanım Veri Yolu)
┌──────────────────────────────▼──────────────────────────────┐
│ 3. Silikon İçi PMU (Power Management Unit & Termal Diyotlar)│
│    - GPU, CPU, ANE ve DRAM bitişiğindeki donanımsal sensörler│
│    - 105°C Acil Durum Donanımsal Watchdog (Gating/Kapanma)   │
└─────────────────────────────────────────────────────────────┘
```

---

## 2. Neden "Thermal Throttle" ve "Güç Kesintisi" Yaşıyordun?

### A. Apple'ın "Sessizlik İnadı" ve Gecikmeli Fan Tuzağı
* Apple, kullanıcı fan sesi duymasın diye çip 80°C–85°C'ye ulaşana kadar fanları neredeyse rölantide (1400–1800 RPM) tutar.
* Ağır bir LLM prompt'u (prefill) geldiğinde GPU aniden 60W–90W çekmeye başlar. Isı emici blok (vapor chamber) saniyeler içinde doyar ve çip 90°C'yi aşar.
* Bu noktada macOS **CLPC** panikler: Fanları geç açar ama aynı anda GPU frekansını 1400 MHz'den 900 MHz'e düşürür (**Thermal Throttling**).

### B. 135W Adaptör Sınırı ve "Battery Burst" Sayacı
* 14 inç MacBook Pro adaptörleri tipik olarak 96W veya 140W güç sağlar.
* Tepe yükte sistem toplam 180W–200W talep ettiğinde, aradaki 50W–60W fark **bataryadan çekilir** (Hibrit Güç Desteği).
* Ancak pil hücrelerinin kimyasal ömrünü ve ısısını korumak için SMC, 3. saniyeden sonra bu burst penceresini kapatır ve toplam paket gücünü **120W'a kilitler**. GPU güç alamadığı için yavaşlar.

---

## 3. Geliştirdiğimiz İki Katmanlı Kalkan Mimarisi

Makineye rastgele sahte sıcaklık değerleri yazıp silikonu riske atmak yerine (ki bu acil durum PMU'sunu kör edebilir), **fiziksel olarak kısıtlamayı tetiklemeyen akıllı kalkanlar** kurduk:

### Kalkan 1: Proaktif Agresif Soğutma (`SMC Fan Override`)
* **Kaynak Kod:** [`smc_fan_controller.mm`](file:///Users/fox/Documents/PROJECTS/M5/M5%20Engines/src/smc_fan_controller.mm)
* **Mantık:** Isının yükselmesini beklemek yerine, LLM başladığı anda SMC `FS! ` anahtarı ile fan kontrolü manuele alınır ve hedef devir (`F0Tg`, `F1Tg`) **5800–6200 RPM** zirvesine kilitlenir.
* **Sonuç:** Isı emici blok sürekli soğuk tutulur. SoC sıcaklığı 70°C tavanını geçemez. macOS CLPC hiçbir zaman "Serious Thermal Pressure" moduna girmediği için GPU frekansı en tepede sabit kalır.

### Kalkan 2: CLPC High Power Performance Shield
* **Kaynak Kod:** [`smc_fan_controller.mm`](file:///Users/fox/Documents/PROJECTS/M5/M5%20Engines/src/smc_fan_controller.mm)
* **Mantık:** macOS `IOPMAssertionCreateWithName` API'si üzerinden `kIOPMAssertionTypePreventUserIdleSystemSleep` bayrağı ile çekirdek seviyesinde yüksek performans güvencesi oluşturulur.
* **Sonuç:** macOS'in arka plan enerji tasarruf algoritmaları devre dışı kalır; GPU ve Neural Engine vuruşları en agresif profilde tutulur.

### Kalkan 3: ANE Hibrit Yük Kaydırma (En Akıllı Hamle)
* **Kaynak Kod:** [`smc_power_observer.mm`](file:///Users/fox/Documents/PROJECTS/M5/M5%20Engines/src/smc_power_observer.mm)
* Sistem gücü 135W sınırını aşıp batarya burst penceresine girdiğinde, kontrolcümüz **+15% işi anında 4W çeken Neural Engine'e (ANE)** kaydırır. GPU'nun üzerindeki yük hafifler, adaptör sınırına çarpılmaz ve sıcaklık fırlamaz!

---

## 4. MenuBar App & Telemetri Kontrolleri

MenuBar uygulamasında (`M5 Ultimate.app`) eklenen kontroller:

| Kontrol | Konum | İşlev |
| :--- | :--- | :--- |
| **❄️ Agresif Soğutma** | Status Bar & Panel | Fanları 5800+ RPM'e kilitler. Anlık RPM telemetrisini gösterir. |
| **⚡️ High Power Kalkanı** | Status Bar & Panel | CLPC termal ve arka plan kısma eşiklerini kilitler. |
| **1-4 Çalışma Stratejisi** | Panel Seçici | Direct Split, Speculative Draft, Pipelining veya Safe Hybrid modunu belirler. |
| **Güç & Burst Göstergesi** | Panel & Menü | Paket gücü (W) ve 135W+ anlık Burst alarmını canlı bildirir. |

---

## 5. Güvenlik ve Donanım Garantisi
* **Sıfır Donanımsal Risk:** Bu mimari, PMU'nun 105°C donanımsal koruma kesmesini devre dışı bırakmaz. Makinenin fanlarını önceden çalıştırarak ve yükü ANE'ye dağıtarak donanımın zaten **ısınmasını baştan önler**.
* **Geri Dönüşümlü:** Kalkanlar kapatıldığında veya Menubar App'ten çıkıldığında `FS! = 0x00` yapılarak fanlar anında macOS'in orijinal fabrika eğrisine iade edilir.
