# Sürüm notları

## 1.5.0 — 2026-12-18

- Added a persistent option to hide quota percentages for all menu bar mascots. The panel still shows the full limits.
- Moved completion checks to the right of each mascot. Codex, Claude and Gemini keep their checks until you click the provider or start another task with it. Copilot keeps its 20-second indicator.
- Fixed missed Codex activity when a desktop or CLI session resumes after inactivity or a missed file notification.

## 1.4.0 — 2026-12-17

- Added quotas and seven-day token charts for Gemini through Antigravity and GitHub Copilot CLI. Copilot cost estimates use reported AI credits.
- Added animated menu bar and panel mascots for all four providers, including input prompts, completion indicators and independent sleep after 30 minutes of inactivity. The animations respect Reduce Motion.
- Fixed stale Codex questions and working indicators after completion. Concurrent desktop and terminal tasks share the same mascot.
- Added Claude Code sign-in recovery from the panel and a fallback to local Claude Desktop quota readings.
- Excluded inherited Codex counters from new usage. Missing local token history now has an empty state. The panel shows the time of the last counted usage.

## 1.3.0 — 2026-10-15

- Fixed excessive memory growth during weekly token history scans by draining temporary Foundation objects after each 64 KiB chunk. Added a memory regression test alongside existing token-accounting tests.

- Renamed the macOS app bundle and display name to **AIlimitshower**, added a rocket app icon for Finder/Raycast, and open the usage panel on launch. The bundle identifier and saved preferences remain unchanged.

- Added per-provider token totals and estimated USD API equivalents for today and the previous six local calendar days.
- Added daily bar charts and tables showing each date, exact token count, and estimated USD value. Days without usage remain visible with zero values.
- Added a persistent **Show / Hide token section** menu option. It controls totals, charts, and daily tables together; new local history scans stop while the section is hidden.
- Provider cards now open and close independently with header arrows. Collapsed cards keep the remaining quota visible.
- Fixed overlapping text and charts during resizing by updating content and window dimensions immediately. Only the chevron rotation remains animated, with support for Reduce Motion.
- Deduplicated repeated, forked, and streamed token records; accounted for cache read/write rates; added notices for incomplete history and unknown model prices.
- Added regression coverage for local day boundaries, daily totals, rapid card toggling, saved token visibility, and layout in all seven languages.

## GNOME 1.0.0-alpha.1 — 2026-10-13

- Added an independent GNOME Shell top bar port in `gnome/`, including provider indicators, dark expandable cards, weekly token/cost charts, seven languages and persistent preferences. Includes a user installer, extension ZIP builder, documentation and automated backend/lifecycle tests. This is a development build; real GNOME session testing remains pending.

## 1.2.0 — 2026-10-12

- Codex ve Claude ayrı ayrı açılıp kapatılabilir; son açık sağlayıcı kapatılamaz.
- Kapalı sağlayıcının menü çubuğu göstergesi ve kartı gizlenir, yeni sorguları durur; seçimler yeniden açılışta korunur.
- Panel tek sağlayıcıda küçülür, ikinci sağlayıcı açıldığında büyür. Eski yüksekliğin korunması hatası doğrudan AppKit boyutlandırmasıyla düzeltildi; uzun içerik ekran sınırında kaydırılır.
- Türkçe, İngilizce, İspanyolca, Japonca, basitleştirilmiş Çince, Almanca ve Fransızca dil seçimi eklendi. Metinler, hata mesajları ve tarihler seçilen dile uyarlanır; dil tercihi kaydedilir.
- Gerçek pencere küçülme/büyüme, ekran yüksekliği sınırı, sağlayıcı koruması ve yedi dil için testler eklendi.

## 1.1.0 — 2026-10-10

- Codex ve Claude Code simgeleri sağlanan SVG logolarıyla değiştirildi.
- Uygulama menüsünden Claude bağlantısını kapatma seçeneği kaldırıldı.
- Otomatik güncelleme aralığı panelden 1–10 dakika arasında seçilebilir ve yeniden açılışta korunur.

## 1.0.0 — 2026-10-10

İlk yayın.

- Codex ve Claude için ayrı menü çubuğu simgeleri ve kalan kota yüzdeleri.
- Kısa dönem, haftalık ve mevcutsa Claude model kotaları; yerel yenilenme saatleri.
- Beş dakikalık otomatik yenileme, sınırlı manuel yenileme ve eski veri göstergesi.
- Kullanıcının etkinleştirdiği Claude bağlantısı; token yalnızca Anthropic kullanım hizmetine gönderilir.
- Ekran içine yerleşen kaydırılabilir panel ve tek uygulama kopyası kontrolü.
- Apple Silicon ve Intel dilimlerini içeren macOS 13+ universal DMG.
- Türkçe kurulum ve geliştirme belgeleri, GPL-3.0-only kaynak lisansı, tam kaynak arşivi ve SHA-256 toplamları.

Developer ID imzası ve Apple noter onayı yoktur. Claude canlı sorgusu ve Intel donanımında çalıştırma bu sürümde doğrulanmadı. Resmî Codex/Claude marka simgeleri projenin GPL lisansına dahil değildir.
