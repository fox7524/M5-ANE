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

10-
11-
12-
13-
14-
15-
16-
17-
18-
19-
20-
