# Kodun yapısı

## Dosyalar

| Dosya | Sorumluluk |
| --- | --- |
| `Sources/App.swift` | Uygulama yaşam döngüsü, iki menü öğesi, SwiftUI paneli, güncelleme zamanlayıcısı |
| `Sources/Usage.swift` | Kullanım modeli, yüzde ve zaman dönüşümleri, JSON ayrıştırma ve hata metinleri |
| `Sources/Providers.swift` | Codex alt süreci, Claude kimlik bilgisi okuma ve HTTPS sorgusu |
| `Sources/PanelPlacement.swift` | Pencereyi kullanılabilir ekran alanına yerleştiren saf hesaplama |
| `Tests/main.swift` | Ağsız modeller, ayrıştırıcılar, süreç iletişimi ve panel konumu kontrolleri |
| `build.sh` | Yerel veya universal `.app` derleme, kaynak ve lisans dosyaları, imza |
| `package.sh` | Test, universal derleme, DMG, eksiksiz kaynak arşivi ve SHA-256 toplamları |

## Uygulama yaşam döngüsü

`TopBarApp.main()` bir `NSApplication` açar, `.accessory` ilkesiyle Dock simgesini gizler ve `AppDelegate` nesnesini uygulama çalıştığı sürece tutar. Aynı paket kimliğiyle ikinci kopya açılmışsa yeni kopya kapanır.

`AppDelegate.applicationDidFinishLaunching()` Codex, Claude, Gemini ve Copilot için dört `NSStatusItem` oluşturur. Her öğenin kalıcı `autosaveName` değeri vardır. Dört gösterge de paneldeki kartlarla aynı paketlenmiş PNG simgelerini kullanır. `UsageStore.start()` veri okumayı ve seçilmiş dakika aralığındaki zamanlayıcıyı başlatır. `refreshMinutes` tercihi 1–10 aralığında değilse varsayılan 5 dakika kullanılır. `setRefreshMinutes()` seçimi kaydeder, önceki zamanlayıcıyı iptal eder ve yeni zamanlayıcıyı başlatır.

Menü öğelerinden birini tıklamak ortak `NSPopover` panelini açar veya kapatır. Panel bir `NSHostingController` içindeki SwiftUI `LimitsPanel` görünümüdür. `PanelController.resizeToContent()` tam içeriği ayrı bir `NSHostingView` üzerinden ölçer ve AppKit panel boyutunu ekranın kullanılabilir yüksekliğine kadar büyütür veya küçültür. `PanelContent` yalnızca kaydırılabilir görünümü sağlar; sabit yükseklik veya SwiftUI ölçüm bildirimi kullanmaz. Hosting controller’ın otomatik boyut sınırları kapalıdır; eski minimum yükseklik korunmaz. Sağlayıcı veya dil değişimleri aynı ölçüm yolunu kullanır; sığmayan içerik kaydırılır. `PanelPlacement.fit()` pencereyi ekranın `visibleFrame` alanının sekiz piksel içine sığdırır. Farklı monitör başlangıç koordinatları da hesaba katılır.

## Veri modeli

`UsageWindow` bir kota penceresini temsil eder: kimlik, başlık, kullanılan yüzde ve isteğe bağlı yenilenme zamanı. Kalan oran `max(0, min(100, 100 - used))` ile hesaplanır. Görünen tam sayı en yakın değere yuvarlanır.

`UsageSnapshot` pencere listesini, abonelik türünü ve okuma zamanını tutar. Menü çubuğunun oranı genel kısa dönem ve haftalık pencerelerin minimumudur. Sonnet/Opus gibi model kotaları panelde listelenir, genel menü oranını değiştirmez.

JSON sayısı olarak boolean, sonlu olmayan değer veya negatif kullanım kabul edilmez. Eksik veri %0 yapılmaz. Tek bir geçerli pencere kaldıysa gösterilebilir; hiç geçerli pencere yoksa açıklayıcı hata döner.

## Codex akışı

`Providers.codexPath()` yalnızca kodda tanımlı kurulum yollarını kontrol eder. `Providers.codex()` kısa ömürlü bir `codex app-server` süreci açar; telemetri `analytics.enabled=false` ile kapatılır.

Sıralama: `initialize` → `initialized` → `account/rateLimits/read`. `PipeProcess` satırla ayrılan JSON yanıtlarından beklenen isteğin kimliğini seçer. Okuma `poll` ile zaman aşımına tabi tutulur; toplam bekleme varsayılan olarak 25 saniyedir. Biriktirilen yanıtın üst sınırı 1 MiB’dir. Alt süreç hata çıktısı kaydedilmez. Süreç iletişimi tamamlandığında açık dosya uçları kapanır ve kalan alt süreç sonlandırılır. Model veya konuşma isteği gönderilmez.

`UsageParser.codex()` önce `rateLimitsByLimitId.codex` alanını, ardından eski `rateLimits` biçimini destekler. `usedPercent`, `windowDurationMins`, Unix saniyesi olan `resetsAt` ve varsa `planType` okunur.

## GitHub Copilot CLI

Uygulama kurulu `copilot` komutunu `--headless --stdio --no-auto-update --disable-builtin-mcps` ile başlatır. CLI’nin kendi oturumuyla `account.getQuota` sorgusunu gönderir. Bu sorgu model çağrısı veya yeni bir sohbet başlatmaz. Menüde öncelikle `premium_interactions` kotası, yoksa sınırlı sohbet ve tamamlama kotaları gösterilir. Sınırsız kotalar yüzdeye dönüştürülmez.

## Gemini (Antigravity)

`agy` kuruluysa Gemini ilk açılışta etkinleşir. Her yenilemede `agy -p /usage` komutu kullanılır. `Gemini Models` satırları kalan yüzdeyi ve UTC yenilenme zamanını verir. Sıfır zaman damgasında yenilenme tarihi gizlenir. Oturum yönetimi Antigravity CLI üzerinden yürür.

## Claude akışı

Claude sorgusu yalnızca kullanıcı bağlantıyı etkinleştirdiyse başlar. Kimlik bilgisi dosyası varsa önce dosya, yoksa `security find-generic-password` aracılığıyla Anahtar Zinciri okunur. `CLAUDE_CONFIG_DIR` tanımlıysa dosya konumu oradan türetilir; Finder’dan açılan uygulamalar Terminal ortam değişkenlerini otomatik almaz.

Yalnızca `claudeAiOauth.accessToken` kullanılır. Boş veya satır sonu içeren token reddedilir; biliniyorsa sona erme zamanı ve `user:profile` kapsamı kontrol edilir. Başka token türleri kullanılmaz.

İstek sabit HTTPS adresine `Authorization: Bearer` ve Anthropic beta başlığıyla gönderilir. `URLSessionConfiguration.ephemeral` kullanılır; disk önbelleği ve çerez deposu kapalıdır. `NoRedirect` HTTP yönlendirmelerini reddeder. TLS doğrulaması macOS’un varsayılan davranışıdır. İstek/yanıt zaman aşımı 20/25 saniyedir.

`UsageParser.claude()` `utilization` alanını doğrudan yüzde kabul eder; kesir olarak tekrar çarpmaz. ISO 8601 zaman damgaları kesirli saniyeyle veya kesirsiz okunur. 401/403 oturum hatasıdır. 429 yanıtında sunucunun belirttiği süre veya HTTP tarihi beklenir. Süre belirtilmemişse bir sonraki yenilemede tekrar denenir. Sunucuya erişilemediğinde aynı yenileme döngüsü Claude Desktop’ın kaydettiği en güncel kota ölçümünü okur. Beş saatten eski ölçümler eski veri olarak işaretlenir. Birden fazla organizasyona ait kayıt varsa bu kaynak kullanılmaz. Panel ölçüm zamanını gösterir.

## Eşzamanlılık ve veri saklama

`UsageStore` ana aktörde çalışır ve `@Published` alanlarla paneli günceller. Sağlayıcı işleri `Task.detached(priority: .utility)` ile arka plana alınır. Her sağlayıcı için yükleniyor bayrağı yinelenen sorguyu engeller. Manuel yenilemenin 30 saniyelik sınırı otomatik zamanlayıcıdan ayrıdır.

Son başarılı anlık görüntü ve hata bellekte tutulur. Yeni okuma başarısız olursa eski görüntü korunur ve `!` / **Eski veri** olarak işaretlenir.

`UserDefaults` sağlayıcıların görünürlüğünü, Claude bağlantı tercihini, otomatik güncelleme aralığını ve dil seçimini tutar; AppKit ayrıca menü öğesi konumlarını yönetebilir. Kullanım yüzdeleri ve hesaplanan token toplamları uygulama tarafından diske yazılmaz. Uygulama mevcut oturum dosyalarını değiştirmez ve token yenilemez.

Sağlayıcı görünürlüğü yalnızca `setCodexVisible()` / `setClaudeVisible()` / `setGeminiVisible()` / `setCopilotVisible()` üzerinden değiştirilir; son açık sağlayıcı kapatılamaz. Tüm tercihler kapalıysa başlangıçta Codex açılarak kayıt onarılır. Kapalı sağlayıcı için yeni sorgu başlatılmaz. Devam eden sorgu tamamlanabilir; görünürlük değişiminden önce başlayan sorguların sonucu veya hatası uygulanmaz. Panelin dayandığı menü öğesi gizleniyorsa panelin dayanağı açık kalan öğeye taşınır.

## Sınırlar ve güven varsayımları

- Kullanıcı hesabındaki Codex çalıştırılabilir dosyası ve kimlik bilgisi kaynağı güvenilir kabul edilir. Uygulama yüklenen CLI’ın imzasını doğrulamaz.
- Claude kullanım adresi genel ve resmî olarak belgelenmiş bir API değildir; yanıt biçimi değişebilir.
- Claude yanıtı `URLSession.data(for:)` ile belleğe tamamen alınır; Codex’teki 1 MiB sınırı Claude yanıtına uygulanmaz. Sabit hizmet adresi ve TLS dışında ayrı yanıt boyutu sınırı yoktur.
- HTTP 429 bekleme süresi uygulama yeniden başlatıldığında sıfırlanır.
- macOS menü öğelerini boş alan veya kullanıcı ayarları nedeniyle gizleyebilir; yalnızca bir sürecin çalışması görünürlüğü kanıtlamaz.
- Apple Silicon’da canlı kullanım doğrulandı. Intel dilimi derlenir ve paket yapısı kontrol edilir; Intel donanımında canlı test yapılmadı.

## Yerelleştirme

`Localization.swift` yedi dilin metinlerini, biçimlendirme yer tutucularını ve tarih yerellerini içerir. `UsageStore.setLanguage()` tercihi kaydeder ve görünümü günceller. Sağlayıcı hataları metin yerine hata olarak saklanır; mevcut hata ve kota başlıkları dil değiştiğinde yeni bir sorgu gerektirmeden çevrilir. Sistem hataları genel, çevrilmiş bir okuma hatasıyla gösterilir.

## Maskotların durum takibi

Codex, Claude ve Gemini için `CompletionMarks` son bitiş, yeni iş başlangıcı ve kullanıcı tıklaması zamanlarını sağlayıcı bazında `UserDefaults` içinde saklar. Görev içeriği saklanmaz. Menü çubuğunda ilgili sağlayıcıya, panelde maskotuna veya açma okuna tıklamak yalnızca o sağlayıcının tikini kaldırır. Eski bir oturumdaki araç çağrısı yeni iş sayılmaz. Bitiş durumu 20 saniye sonra sona erse de bekleyen tik uyku sırasında ve uygulama yeniden açıldığında görünür. Copilot’un tiki bitiş durumuyla birlikte kaybolur.

`ActivityMonitor`, FSEvents ile yerel kayıt değişikliklerini izler. Akış başlatılamazsa üç saniyede bir yeniden tarar. Claude Code, Codex ve Copilot CLI için JSONL dosyasında okuma konumunu saklar. Codex’te `thread_history_1.sqlite` ve `state_5.sqlite` salt okunur açılır. Masaüstü ve terminal turları oturum dosyasının yoluna göre eşleştirilir. Alt ajanlar atlanır. Etkin turun dosya konumu biliniyorsa bekleyen soruları geri yüklemek için o noktadan itibaren 512 KiB parçalar halinde okuma yapılır. Bitiş kaydı aynı oturumdaki açık soruyu kapatır. Eski sorunun yeniden görünmesini önlemek için sorgu son 30 dakikadaki bitiş kayıtlarını kapsar. Codex çalışırken veya yanıt beklerken kaçırılan dosya bildirimlerini yakalamak için iki saniyede bir durum ve etkin günlüklerin yeni satırları kontrol edilir. Boşta, uyku ve tamamlanma sırasında üç saniyede bir iki yerel veritabanının ve WAL dosyalarının değişim zamanları kontrol edilir. Değişiklik varsa tur durumu yeniden okunur. Devam ettirilen bir sohbette tur başlangıç zamanı, henüz güncellenmemiş sohbet zamanına göre önceliklidir. Aynı turun bitiş kaydı, veritabanındaki eski çalışma durumuna göre önceliklidir. Bitiş animasyonundan sonra da bu öncelik korunur. Yeni tur, başlangıç zamanı ve günlükteki konumuyla ayırt edilir. Veritabanı yoksa günlük izleme sürer. Antigravity günlükleri yeniden yazılabildiğinden son 512 KiB tekrar okunur. Yanıtların `created_at` alanı tur başlangıcını gösterdiğinde bitiş zamanı için dosyanın değişim saati kullanılır.

`DesktopActivity` Claude Desktop’ın `IndexedDB/https_claude.ai_0.indexeddb.blob` dizininde değişen dosyaların en fazla ilk 16 KiB’ını okur. Chromium Snappy verisinin en çok 8 KiB’ını bellekte açarak konuşma listesindeki durum ve zaman alanlarını çıkarır. Antigravity için `antigravity`, `antigravity-cli` ve `antigravity-ide` dizinlerindeki `conversation_summaries.db` dosyalarından salt okunur sorguyla durum alanlarını alır. Bu özel biçimler değişebilir. Çalışma sırasında yerel kayıt oluşmazsa hareket ancak durum kaydedildiğinde başlayabilir. Durum izleyicisi ileti içeriğini kaydetmez ve ağa göndermez.

## Yerel token geçmişi

`TokenHistory.swift` bugün dahil son 7 takvim gününün sayaçlarını yerel JSONL dosyalarından akış halinde okur. Gemini için agy adımları, Copilot için ise salt okunur SQLite tablosundaki kullanım olayları sayılır. Codex’te ardışık kümülatif sayaç farkları, Claude’da mesaj kimliğine göre birleştirilen sayaçlar kullanılır. Aynı Codex olayının fork / arşiv kopyaları ve Claude’un tekrarlanan çıktı parçaları tek sayılır. Guardian güvenlik oturumları ve sentetik mesajlar hariçtir. `UsageStore` bu okuma işini arka planda, açık sağlayıcılar için yenilemeyle birlikte çalıştırır; kapatılıp açılmadan önce başlamış sonuçlar uygulanmaz. Oturum metinleri saklanmaz, günlüğe yazılmaz veya ağa gönderilmez. Copilot’ta bildirilen AI kredileri, diğer sağlayıcılarda standart API fiyatları kullanılır. Ayrıntılar `TOKEN_USAGE.md` içindedir.

Haftalık token ve USD toplamları aynı günlük kovaların toplamıdır. `DailyTokenUsage` gün başlangıcı, token, USD ve fiyatı bilinmeyen token sayılarını tutar. Takvim sınırı `Calendar.startOfDay` ve takvim günü ekleme ile hesaplanır; sabit saat hesabı yapılmaz. Günlük grafik ve tablo boş günleri de içerir.
