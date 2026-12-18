# Claude & Codex Limits

macOS menü çubuğunda Codex, Claude, Gemini (Antigravity) ve GitHub Copilot CLI için kalan limitleri gösteren, Swift / SwiftUI / AppKit ile yazılmış bağımsız uygulama. macOS 13 veya üzeri gerekir. DMG hem Apple Silicon hem Intel mimarilerini içerir. Arayüz Türkçe, İngilizce, İspanyolca, Japonca, basitleştirilmiş Çince, Almanca ve Fransızca destekler. Üç nokta menüsündeki dil seçimi kaydedilir.

## GNOME top bar version

A separate Linux GNOME Shell extension is available in [`gnome/`](gnome/README.md), with the same provider logos, dark cards, expandable details, weekly token charts and saved settings. Build/install instructions and current verification limits are documented there. Download the [GNOME 1.0.0-alpha.1 pre-release](https://github.com/Mermalat/AI-limitshower-for-mac/releases/tag/gnome-v1.0.0-alpha.1). This is an installable development port; live GNOME rendering has not yet been verified.

## Latest macOS release · [v1.5.0](https://github.com/Mermalat/AI-limitshower-for-mac/releases/tag/v1.5.0)

Track **Codex, Claude, Gemini (Antigravity) and GitHub Copilot CLI** from the menu bar. Use **Hide menu bar limits** in the three-dot menu to keep only the mascots and status indicators visible. Codex, Claude and Gemini keep their completion checks until you click the provider or start a new task with it.

Each provider card includes seven days of local token history and estimated USD costs. See the [release notes](docs/RELEASE_1.5.0.md) and [token counting guide](docs/TOKEN_USAGE.md).

[Download the universal DMG for Apple Silicon and Intel](https://github.com/Mermalat/AI-limitshower-for-mac/releases/download/v1.5.0/TopBarClaudeCodexLimits-1.5.0-universal.dmg) · macOS 13 or later

### Mascots in action

<p align="center">
  <img src="docs/images/mascot-activity.gif" width="370" alt="Codex, Claude, Gemini and Copilot mascots working, asking for input, finishing tasks, resting and sleeping in the macOS panel" />
</p>

*AIlimitshower v1.4.0 with sample data. This demo shows the earlier completion behavior and shortens the sleep delay.* [View the expanded token chart](#token-kullanımı).

## DMG ile kurulum

[Releases](https://github.com/Mermalat/AI-limitshower-for-mac/releases) bölümünden `TopBarClaudeCodexLimits-1.5.0-universal.dmg` dosyasını indir, aç ve uygulamayı **Applications / Uygulamalar** klasörüne sürükle. Uygulamayı bu klasörden aç; Dock simgesi bulunmaz, menü çubuğunda seçtiğin sağlayıcılar görünür.

Bu sürüm yerel olarak imzalanmıştır; Developer ID imzası ve Apple noter onayı içermez. Başka bir Mac’te ilk açılışta Gatekeeper uyarısı çıkabilir. Ayrıntılar ve Apple’ın resmî yönergesi [kurulum rehberinde](docs/INSTALL.md) bulunur. Codex CLI / Claude Code pakete dahil değildir; mevcut oturumların gerekir.

## Dokümantasyon

- [Kurulum, hesap bağlantıları ve sorun giderme](docs/INSTALL.md)
- [Kod yapısı, veri akışı ve sınırlamalar](docs/ARCHITECTURE.md)
- [Geliştirme, test ve DMG üretimi](docs/DEVELOPMENT.md)
- [Sürüm notları](CHANGELOG.md)
- [GPL-3.0 lisansı](LICENSE) ve [üçüncü taraf görselleri](THIRD_PARTY_NOTICES.md)

## Çalıştırma

Hazır uygulama: `build/AIlimitshower.app`. Roket simgeli `AIlimitshower.app` paketini Uygulamalar klasörüne taşıyıp Finder’dan veya Raycast’te `AIlimitshower` aratarak açabilirsin; bu klasörde `./run.sh` de kullanılabilir. Dock simgesi yoktur; menü çubuğundaki göstergeyi tıklayarak paneli aç.

Kaynaklardan tekrar derlemek: `./build.sh`. Apple Command Line Tools (`xcode-select --install`) veya Xcode gerekir. Uygulama bu Mac’in mimarisi için derlenir ve yerel olarak imzalanır; başka Mac’lere dağıtım için noter onayı içermez.

## Gösterge

- Menü çubuğundaki Codex, Claude, Gemini veya Copilot göstergesine tıklayarak paneli açabilirsin. Menü çubuğunda ve panelde sağlayıcı maskotları görünür. Yüzdeler **kalan** kotadır. Codex, Claude, Gemini ve Copilot simgelerinin şeffaf SVG kaynakları ve PNG karşılıkları `Assets/` içinde saklanır.
- Copilot, kurulu GitHub Copilot CLI oturumundan kalan plan yüzdesini, varsa kredi veya premium istek miktarını ve yenilenme tarihini okur. Oturum açmak için `copilot login` kullanabilirsin.
- Codex, Claude ve Gemini için menü çubuğunda kısa dönem ve haftalık genel limitlerden **en düşük kalan yüzde** görünür. İkisinden herhangi biri tükenirse o sağlayıcı için gösterge %0 olur.
- Gemini, kurulu Antigravity CLI üzerinden `agy -p /usage` ile 5 saatlik ve haftalık kotaları okur. Üç nokta menüsünden açıp kapatabilirsin.
- Claude sunucusuna erişilemediğinde son Claude Desktop ölçümü kullanılır. Beş saatten eski bir ölçümde `!` görünür. Karttaki **Claude Desktop’ı aç ve yenile** düğmesiyle son ölçümü tekrar kontrol edebilirsin.
- Panelde her pencere ayrı görünür. Claude verisinde varsa Sonnet ve Opus haftalık limitleri de listelenir.
- Yeşil / bakır normal, turuncu %30 ve altı, kırmızı %10 ve altı kalan kotadır.
- `—`: veri henüz okunmadı veya bağlantı kurulmadı. Eksik veri %0 kabul edilmez.
- `!`: son başarılı okuma gösteriliyor; yeni sorgu başarısız oldu. Panelde “Eski veri” ve son başarılı güncelleme saati bulunur.
- Yenilenme saatleri Mac’in yerel saat dilimindedir. Yenilenme zamanı geçince uygulama yeni veri gelmeden kotayı kendiliğinden %100 yapmaz.

Uygulama açıldığında ve ardından seçtiğin aralıkta limitleri sorgular. Panelin altındaki güncelleme yazısını tıklayarak 1–10 dakika arasında seçim yapabilirsin; varsayılan 5 dakikadır. Seçim yeniden açılışta korunur; değiştirince yeni süre o andan itibaren başlar. Yenile düğmesi en sık 30 saniyede bir çalışır. Claude HTTP 429 döndürürse `Retry-After` süresi boyunca sunucu sorguları bekletilir. Sonuçlar yalnızca bellekte saklanır.

Panelin yüksekliği görünen içeriğe göre ayarlanır: tek sağlayıcıda küçülür, ikinci sağlayıcı açıldığında büyür. Dil değişimindeki satır kaydırmaları da hesaba katılır. Ekrana sığmayan içerik kaydırılabilir; panel ekran sınırları içinde kalır.

## Maskotlar

Menü çubuğunda ve kartlarda Codex, Claude Code, Gemini (agy) ve Copilot CLI için ayrı maskotlar görünür. Üç nokta menüsünden **Menü çubuğundaki limitleri gizle** seçeneğiyle tüm maskotların yanındaki yüzdeleri kaldırabilirsin. Durum işaretleri ve paneldeki limitler görünür kalır. Tercihin kaydedilir. Yüzdeleri geri getirmek için aynı menüden **Menü çubuğundaki limitleri göster** seçeneğini kullan.

- **Boşta** maskot son kullanımdan itibaren 30 dakika boyunca normal pozunda sabit durur. Her sağlayıcının süresi ayrıdır.
- **Uyuyor** durumuna 30 dakika etkinlik olmadığında geçer. Z harfleri nefes hareketiyle birlikte yavaşça yükselip alçalır. macOS’ta Hareketi Azalt açıksa uyku pozu sabit kalır.
- **Çalışıyor** durumunda hareket eder. macOS’ta Hareketi Azalt açıksa çalışma karesi sabit kalır.
- **Yanıt bekliyor** durumunda maskotun üzerinde turuncu bir soru işareti görünür.
- **Tamamlandı** durumunda kısa bir bitiş hareketi oynar. Claude damalı bayrak kaldırır. Codex, Claude ve Gemini’de maskotun sağındaki ✓, o sağlayıcının menü çubuğu simgesine, paneldeki maskotuna veya açma okuna tıklayana kadar kalır. Aynı sağlayıcıda yeni bir iş başlatmak da tiki kaldırır. Uyku ve uygulamayı yeniden açma, bekleyen tikleri silmez. Copilot’ta ✓ 20 saniye görünür.

ChatGPT masaüstündeki Codex oturumları ve terminaldeki Codex CLI aynı mavi maskotu kullanır. Uygulama yerel Codex günlüklerini ve varsa salt okunur tur veritabanını izler. Bir oturum bitip diğeri çalışmaya devam ettiğinde menüde animasyonla birlikte ✓ görünür. Açık bir soru veya onay istemi önceliklidir. Codex kaydı üretmeyen standart bulut sohbetleri bu takibe dahil değildir.

Claude Desktop Sohbet için uygulama yerel konuşma listesindeki çalışma, yanıt bekleme ve tamamlanma zamanlarını izler. Claude Code oturum günlükleri de izlenir. Gemini için Antigravity masaüstü, IDE ve CLI oturumlarının durum özetleri ve günlükleri kullanılır. Durum takibi kota yenilemesini beklemez. Masaüstü uygulaması yalnızca son durumu diske yazarsa kısa yanıtlarda doğrudan tamamlanma göstergesi görünebilir.

Durum, bu Mac’teki yerel oturum kayıtlarına dayanır. Codex’te görev bittiğinde o görevin soru işareti kalkar. Diğer sağlayıcılarda oturum günlüğünde soru işaretiyle biten bir yanıt 20 saniyeliğine soru olarak gösterilir. Bu tahmin, devam eden başka bir işi gizlemez. Günlüğe yazılmayan sorular ve izin pencereleri algılanamayabilir. Tamamlanma, bir yanıt turunun sona erdiğini belirtir. Aynı sağlayıcıdaki açık oturumlardan biri yanıt beklerken soru işareti önceliklidir.

## Token kullanımı

<p align="center">
  <img src="docs/images/usage-panel.png" width="370" alt="AIlimitshower v1.4.0 koyu temada. Açık Codex kartında kalan kotalar, yedi günlük token grafiği ve tahmini USD tutarları, altında Claude, Gemini ve Copilot maskotları görünüyor." />
</p>

*Örnek verilerle hazırlanmış v1.4.0 ekran görüntüsü.*

Dört sağlayıcının kartlarında **Son 7 gün · token kullanımı** bölümü vardır. Üç nokta menüsündeki **Token bölümünü kapat / aç** seçeneği açık sağlayıcıların token toplamını, grafiğini ve günlük tablosunu birlikte gizler veya gösterir. Seçim kaydedilir; kapalıyken token geçmişi taranmaz. Bugün dahil son 7 takvim gününün token toplamı bu Mac’teki yerel oturum kayıtlarından okunur. Copilot için bildirilen AI kredilerinin dolar karşılığı, diğerlerinde standart API fiyatlarına göre tahmini tutar gösterilir. Her sağlayıcı için günlük sütun grafiği ve altında tarih, tam token sayısı ve USD karşılığı bulunur. Günler Mac’in yerel saatine göre ayrılır; kullanım olmayan günler sıfır gösterilir. Girdi, çıktı, önbellekten okuma ve yazma ayrı hesaplanır. Kullanım kayıtları dışarı gönderilmez. Bulunamayan kayıtlar ve fiyatı bilinmeyen modeller ayrıca belirtilir. Fiyatlar ve kapsam [token hesabı belgesinde](docs/TOKEN_USAGE.md).

## Hesap bağlantıları

**Codex:** kurulu `codex` üzerinden `app-server` başlatılır, `initialize` / `initialized` sonrasında yalnızca `account/rateLimits/read` çağrılır. Her okumadan sonra alt süreç kapatılır; konuşma, model isteği veya limit sıfırlama işlemi başlatılmaz. Önceden Codex’e ChatGPT hesabınla giriş yapmış olmalısın. API anahtarıyla çalışan hesapların abonelik limitleri bulunmayabilir.

**Claude:** ilk açılışta bağlantı kapalıdır. Panelde **Claude bağlantısını etkinleştir** düğmesini kullanarak mevcut Claude Code oturum token’ının Anthropic’in kullanım servisine gönderilmesine izin verirsin. Bu tercih macOS uygulama tercihlerine kaydedilir.

Claude bağlantısı etkin olduğunda `~/.claude/.credentials.json` (varsa `CLAUDE_CONFIG_DIR` altı) veya macOS Anahtar Zinciri’ndeki `Claude Code-credentials` öğesi yalnızca okunur. Sadece `claudeAiOauth.accessToken` kullanılır; MCP sunucularının token’ları kullanılmaz. Token yalnızca `https://api.anthropic.com/api/oauth/usage` adresine gönderilir; HTTP yönlendirmeleri takip edilmez. Token dosyaya, uygulama tercihlerine veya günlüğe yazılmaz. Yeni kimlik bilgisi oluşturulmaz; Claude’un mevcut kimlik bilgileri değiştirilmez. Gerektiğinde macOS Anahtar Zinciri erişim istemi çıkabilir.

Claude oturumu süresi dolduğunda Claude Code’u açıp oturumunu yenile; gerekirse `/login` çalıştır. Bu sürüm Claude refresh token’ını kullanmaz veya oturumu otomatik yenilemez. GUI uygulamalarının Terminal’deki ortam değişkenlerini otomatik miras almadığını unutma.

Claude kullanım uç noktası resmî olarak belgelenmiş bir genel API değildir; ileride değişebilir. HTTP 401/403, 429 ve bağlantı hataları panelde açıklanır.

## Kontroller

`./test.sh` ağ bağlantısı kullanmadan yüzde hesaplarını, Codex çoklu/tekil limit yanıtlarını, Claude zaman damgalarını, eksik/bozuk veriyi, kimlik bilgisi seçimini, süresi dolmuş oturumları ve alt süreç yanıtlarını doğrular.

`./test.sh --live-codex` ayrıca mevcut Codex hesabından canlı limitleri okur. Test çıktısında kimlik bilgileri bulunmaz.

Bu Mac’te eski `local.TopBarClaudeCodexLimits` kimliğiyle menü öğeleri görünmüyordu: aynı minimal test, farklı kimlikle ekrana yerleşirken eski kimlikle ekran dışına düşüyordu. Uygulamanın kalıcı kimliği `com.mermalat.TopBarClaudeCodexLimits` olarak düzeltildi ve her iki göstergenin ekran içindeki konumu canlı olarak doğrulandı. Bu macOS kayıt sorunu ağsız birim testleriyle yakalanamaz; arayüzde ayrıca kontrol edilmelidir.

## Kart ayrıntıları

Sağlayıcı kartları başlangıçta kompakt görünür. Kart başlığındaki aşağı oka basınca limitler ve açıksa token toplamı, grafik ve günlük tablo açılır. Metin ve grafiklerin üst üste binmemesi için içerik ve pencere boyutu doğrudan güncellenir; yalnızca ok yaklaşık 0,25 saniyede yumuşakça döner. Aynı ok ayrıntıları kapatır; iki kart birbirinden bağımsızdır. Kapalı kartta kalan yüzde görünür. macOS’ta Hareketi Azalt ayarı açıksa animasyon uygulanmaz.

## Sağlayıcı seçimi

Panelin sağ altındaki üç nokta menüsünden her sağlayıcıyı ayrı ayrı açıp kapatabilirsin. Kapalı sağlayıcının menü çubuğu göstergesi ve kartı gizlenir, yeni sorguları durur. En az bir sağlayıcı açık kalır; son açık sağlayıcının kapatma seçeneği pasiftir. Seçimler yeniden açılışta korunur. Claude göstergesini açmak bağlantı izni vermez; ilk bağlantı için paneldeki etkinleştirme düğmesini kullanmalısın. Önceden verilmiş bağlantı izni korunur.

## Başlangıç ve çıkış

Mac açıldığında otomatik başlatmak istersen Sistem Ayarları → Genel → Giriş Öğeleri ve Uzantılar → Girişte Aç bölümüne kurduğun `.app` dosyasını ekle. Çıkış için panelin sağ altındaki üç nokta menüsünü kullan. Uygulamayı kaldırmak için kurduğun `.app` dosyasını silebilirsin; hesap oturumlarına dokunmaz.

## Kaynaklar

- [OpenAI: Codex App Server — rate limits](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt)
- [Anthropic deposunda OAuth kullanım sorgusu örneği ve 429 raporu](https://github.com/anthropics/claude-code/issues/31021)

v1.0.0 için Codex ve menü çubuğu Apple Silicon Mac’te canlı doğrulandı. Claude canlı bağlantısı ve Intel Mac üzerinde çalıştırma doğrulanmadı; Claude testleri örnek yanıtları kullanır.

## Lisans

Copyright © 2026 Mermalat. Projenin özgün kaynak kodu **GNU General Public License v3.0 only (`GPL-3.0-only`)** ile lisanslanmıştır. Tam metin [LICENSE](LICENSE) dosyasındadır. Yazılım garanti verilmeden sağlanır. Marka simgeleri bu lisans kapsamında değildir; ayrıntılar [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) içindedir.

Her DMG ile birlikte aynı sürümün eksiksiz kaynakları `TopBarClaudeCodexLimits-<sürüm>-source.tar.gz` olarak dağıtılır. Arşiv, derleme ve paketleme betiklerini de içerir.
