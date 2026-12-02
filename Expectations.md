Bu projeye dair beklentilerim:
by Fox7524

1- Maderix'in ANE Github reposu ANE konusunda temel yardımcı olacak repolardan biri. kaçırmamak lazım kesinlikle.

2-Bu proje M5 çipi temel alınarak yazılıyor. 1.önceliğimiz benim ortamımda sorunsuz çalışması. ardından her kullanıcı için çalışır hale getirmek olacaktır.

3- Hem llama.cpp, hem apple mlx, hem oMLX+ için cluster sistemi desteklemeli, cluster sisteminde de 5 tip cluster vardır biliyorsun sen ne olduklarını, tensor level, layer level, ram level, moe level gibi gibi. bunları bu uygulama arayüzünden seçebilmeliyiz ve mac'ler arası iki mac'te bu uygulama açıksa bu uygulama tüm cluster işlemini yöneten ve kurulumunu hızlandıran+kolaylaştıran uygulama olacak. 

4-Bu proje aynı zamanda GPU+ANE paralel kullanımını sağlamalı. ve bu kullanımı sadece mlx veya gguf için değil bütün llama.cpp ve mlx için çalıştırılabilir olmalı. ayrıca bu uygulamada mesela bu GPU+ANE moduna geçildiği şartlar altında iken kullanılan arayüz ComfyUI, Hermes, LMStudio, Bionic, AnythingLM, Unsloth farketmeksizin ANE+GPU şeklinde çalıştırmalı LLM'leri.

5-GPU+ANE modu 4 tipte olacak. Spekülatif drafting, Layer pipeline, Tensor split, ve bir tane daha mod eklenebilir. bu modlar arasında gene m5 menubar app ile geçişleri manage edilecek. bu modların hepsi arayüz uygulaması farketmeksizin system wide çalışır halde olmalıdır.

6-Bu uygulama AI slop olmayacak

7-Her yeni klasörde, dosyada, dosya içi ve dosya dışı txt dosyalarıyla ve açıklama satırlarıyla sağlam ve AI slop olmayan bir dökümantasyona sahip olmak zorundadır.

8-Özellikle ANE prefill için muazzam ancak Token Generation kısmında memory bandwidth bottleneck yaratmaısn diye Full GPU olabilecek şekilde bir mod eklenmeli

9-MacOS power management sistemine dair manipülasyonla GPU+ANE ihtiyacı olan gücü çekebilecek şekilde bir manipülasyon yazılmalı, yani aşırı ısınma harici performans kesintileri yok edilmeli, gerekirse sınırlar zorlanabilir ama abartmadan.

10-"ANE çalışıyor" iddiası, telemetri sayacı > 0 VE FP32 referans parity testi geçmeden kabul edilmeyecektir. Sadece "müsait" demek yetmez; gerçekten evaluate edildiği kanıtlanmalıdır. (cblas_sgemm CPU fallback'i ANE sanılmasın.)

11-Nümerik doğruluk kapısı: Her ANE/GPU çıktısı, CPU FP32 cblas_sgemm referansına karşı açık bir FP16 tolerans eşiğiyle (örn. max_abs_error < 0.03) doğrulanmadan kabul edilmeyecektir. Sessiz garbage text yok; hata varsa token+channel indeksiyle raporlanır.

12-Sıfır-kopya disiplini: GPU↔ANE hot path'te RAM-to-RAM kopyası yasak. IOSurface 64-byte stride-aligned planar NCHW ([1,C,1,S]) zorunludur; DMA alignment fault'u önler.

13-Zarif fallback: ANE müsait değilse / hata verirse / beklenenden yavaşsa, çıktıyı ve API'yi bozmadan şeffaf şekilde full-GPU'a düşülecektir. Kullanıcı hata görmeyecek, sadece mod değişecektir.

14-Sihirli sayı yok: Split ratio (0.68), token threshold (32), SRAM bütçesi gibi değerler hardcoded sabit olmayacak; EMA/telemetry ile adaptif ölçülecektir. Donanıma göre runtime'da sorgulanacaktır.

15-Enjeksiyonda tek kaynak: Tek bir canonical dylib adı + aynı anda aktif tek enjeksiyon yolu olacaktır. libmetal_interceptor ile m5_godmode_interceptor'un çift yüklenip double-swizzle yaratması önlenecektir.

16-İdempotent deploy + temiz revert: LM Studio güncellemesi entegrasyonu sessizce kırmayacaktır; tek tıkla kurulum ve orijinal binary'leri birebir geri getiren tek tıkla revert olacaktır.

17-Sürdürülebilir > tepe performans: Raporlanan ve optimize edilen değer, termal zarf içindeki (ANE 4W) sustained throughput olacaktır; tek örneklem peak değil. 30sn/2dk/5dk ölçülerek thermal throttling kanıtlanacaktır.

18-Canlı telemetri zorunlu: Menubar app / dashboard, shared memory'den gerçek zamanlı ANE eval count, avg latency ve GPU/ANE split ratio gösterecektir; bayat veya sahte değer değil.

19-Bellek disiplini: Sınırsız RAM büyümesi yok; IOSurface tahsisleri buffer dealloc olduğunda bırakılacaktır (35GB leak dersi). Working set, ANE on-chip SRAM'a (48MB) sığacak şekilde boyutlanarak DRAM spill önlenecektir.

20-Modül testli teslim: Her yeni modül, pipeline'a bağlanmadan önce onu tek başına kanıtlayan çalıştırılabilir bir verification test binary'siyle gelecektir. "COMPLETED & VERIFIED" = runnable test PASS demektir; ggml-ane dersi (izole test edildi ama entegre edilmedi) tekrarlanmayacaktır.
