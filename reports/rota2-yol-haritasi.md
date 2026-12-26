# Fire Check — Rota 2 (Ağır PDF & Sınav Makinesi) + Sıfır Kasma Yol Haritası

24 Aralık 2026

## Araştırma özeti ve kaynaklar

Mevcut [not-uygulamasi-arastirmasi.md](not-uygulamasi-arastirmasi.md) ve v2.1 sürümü temel alınarak aşağıdaki kaynaklar yeniden tarandı ve Fire Check'in kod yapısıyla çapraz kontrol edildi:

- **App Store:** Goodnotes 6, Notability, Noteful, Apple Notes, CollaNote, Noteshelf 3, MarginNote, LiquidText, Nebo, ZoomNotes
- **Google Play Store:** Samsung Notes, Flexcil, Notein, Notewise, JNotes, Kilonotes, Touchnotes, Freenotes
- **YouTube ve topluluk yorumları:** Küresel ve Türkiye (YKS / üniversite) incelemeleri, Reddit (`r/ipad`, `r/noteapps`, `r/GoodNotes`, `r/notefulapp`, `r/notabilityapp`, `r/samsungnotes`), resmi geri bildirim panoları

## Karar kriterleri

1. **Sadelik ve aboneliksizlik:** Rakiplerde 1 numaralı şikâyet abonelik, 2 numaralı şikâyet şişkinlik/kasma, 3 numaralı şikâyet veri kaybı.
2. **Sideloadly (7 günlük ücretsiz imza) kısıtı:** Native CloudKit / iCloud Container ve uzaktan Push yok; yedek/aktarım dosya veya yerel Wi-Fi tabanlı kalmalı.
3. **Kod tabanındaki 4 hız darboğazı (v2.1):**
   - Tüm sayfaların mürekkebinin tek `ink.drawing` dosyasında tutulması (1 çizgi eklense bile tüm notun diske yeniden yazılması).
   - `InkPages.split()` ve `pageIndex()` içinde doğrusal `O(S × P)` tarama.
   - `PageThumb` bileşeninin `model.drawing.strokes.count` değişiminde tüm sayfa önizlemelerini baştan çizmesi.
   - Tek `PDFCache.lock` ve her geri alma adımında tam `PKDrawing` kopyalanması.

## Katman listesi (önem sırası)

### Katman S — Temel güven ve eksik çekirdek
| Sıra | Özellik | Kaynak | Efor | Durum |
|---|---|---|---|---|
| S1 | Sayfa bazlı mürekkep depolama, artımlı indeks, ikili arama, hafif undo | Goodnotes/Apple Notes kasma şikâyetleri, `#37` | Büyük | **v2.2** |
| S2 | Sekmeli çoklu not + aynı PDF'te iki farklı sayfayı yan yana açma | Goodnotes, Samsung Notes, Reddit/YKS | Orta | **v2.4** |
| S3 | İki sayfa yan yana (kitap görünümü) + tek sayfa döndürme | Goodnotes, Flexcil, Notein, Notability | Orta | Döndürme **v2.5**; kitap görünümü yok |
| S4 | PDF karanlık / sepya okuma modu (ton koruyan ters çevirme) | Notability 16.16.2, Samsung Notes, YouTube | Küçük | **v2.2** |
| S5 | Yerel tablo oluşturma | Goodnotes, Notability en üst istek | Orta | Plan dışı / sonra |

### Katman A — Sınıf atlatan ve öne geçirenler
| Sıra | Özellik | Kaynak | Efor | Durum |
|---|---|---|---|---|
| A1 | Katmanlar (gizle / kilitle / seçili katmanı paylaş) | Noteful, Goodnotes 6, ZoomNotes | Büyük | Sonra |
| A2 | PDF'ten çift yönlü alıntı (kaynağa zıplama) | Flexcil, LiquidText, MarginNote | Orta | **v2.3** (kaynağa zıplama) |
| A3 | Özelleştirilebilir Apple Pencil Pro sıkma paleti | Notability, CollaNote | Orta | Sonra |
| A4 | Çoklu etiket, akıllı klasör, kendi içindekiler ağacı | Noteful, Apple Notes, Samsung Notes | Küçük-Orta | Sonra |
| A5 | El yazılı / resimli flashcard + yanlış soru defteri akışı | MarginNote, CollaNote, TR YKS yorumları | Orta | Sonra |
| A6 | Bağlı şemalar ve akıllı oklar | Goodnotes 6, Freeform | Orta | Sonra |
| A7 | Seçili metinde yerleşik sözlük ve çeviri | Flexcil, Noteful | Küçük | **v2.2** |
| A8 | Katlanabilir bölümler + blok hizalama | Apple Notes iPadOS 18, Flexcil | Orta | Sonra |

### Katman B — Uzman / isteğe bağlı ekstralar
- B1: Yerel Wi-Fi üzerinden PC'ye PDF aktarımı
- B2: Video izlerken not (küçük pencere + kare/zaman damgası yakalama)
- B3: Canlı ses dökümü ve oynatma stilleri
- B4: PPTX / DOCX içe aktarma (otomatik PDF dönüşümü)
- B5: Sınav takvimi ve bağlantılı planlayıcı üretici
- B6: Anlık el yazısı hesap ve LaTeX çevirisi
- B7: Gerçek sonsuz tuval ve zihin haritası modu
- B8: İsteğe bağlı cihaz içi AI özet / soru üretme

### Katman C — Bilinçli olarak yapılmayacaklar
1. Kendi el yazısı güzelleştirme (Smart Script / Restyle) motoru — yüksek AR-GE, düşük getiri (çizgi yumuşatma ve yakın yazma penceresi yeterli).
2. Gerçek zamanlı çok kullanıcılı iş birliği — sunucu/hesap/CRDT gerektirir.
3. Tescilli bulut senkronu / CloudKit — Sideloadly kısıtı ve veri kaybı riski.
4. Uygulama içi şablon/çıkartma mağazası ve sosyal akış — şişkinlik kaynağı.
5. Zorunlu / bulut API'li AI sohbet botu — hız, gizlilik ve maliyet karşıtı.
6. Sıfırdan özel Metal çizim motoru — PencilKit odağından sapma.
7. Android / Windows / Web portları — Swift kod tabanını korumak için port yerine gerekirse B1 (Wi-Fi PDF).

## Seçilen rota: Rota 2 + Sıfır Kasma

### Faz 1 — v2.2
- **S1:** `sayfalar/<pageID>.drawing` artımlı disk kaydı (eski `ink.drawing` ile geriye dönük tam uyumlu), ikili arama (`InkPages.pageIndex` / `pageRange`), artımlı `StrokeIndex`, yalnızca değişen sayfanın küçük resmini yenileyen `pageInkVersion`, `PDFCache` belge başına kilit, hafif undo snapshot'ları.
- **S4:** `PDFTheme` (`.original`, `.dark`, `.sepia`) — renk tonlarını koruyan akıllı karanlık mod (`CIColorInvert` + `CIHueAdjust(π)` + `CIColorClamp`) ve sepya çarpım katmanı.
- **A7:** PDF'te uzun basarak veya kement/metin seçiminden çevrimdışı sistem sözlüğü (`UIReferenceLibraryViewController`), iOS 17.4+ Apple `Translation`, kopyalama ve yapışkan not ekleme (`LookupSheet`).

### Faz 2 — v2.3
- **S2:** Aynı PDF'in iki farklı sayfasını yan yana açma + sekmeli üst çubuk — **v2.4'te yapıldı**, yan sayfa salt okunur.
- **S3:** Tek sayfa 90° döndürme — **v2.5'te yapıldı**. İki sayfa yan yana (kitap görünümü) henüz yok.
- **A2:** PDF'ten alıntı ve kaynağa zıplama — **v2.3'te yapıldı**. Kaynak sayfadan alıntılara geri gitme henüz yok.

### v2.6 — Kâğıtlar
- 58 yeni kâğıt, serbest renk ve şablon galerisi. Sıradaki öneriler: [agent-onerileri.md](agent-onerileri.md)

### Faz 3 — sırada
- **A1:** Sayfa başına mürekkep katmanları (gizle / kilitle / seçili katmanlarla dışa aktar).
- **A5:** El yazılı ve resimli flashcard + yanlış soru defteri akışı.

## v2.2 Hız Ölçümü Sonuçları (500 sayfa, 500 → 5.000 çizgi)

GitHub Actions iPad Air 11-inch (M2) simülatöründe ölçüldü:

| İşlem | v2.1 (5.000 çizgi) | v2.2 (500 → 5.000 çizgi) | Kazanç |
|---|---|---|---|
| Kementle seçmek | 93 ms | **0,1 → 1,0 ms** | **~93×** |
| Çizimi sayfalara bölmek | 189 ms | **4,1 → 26,9 ms** | **~7×** |
| Yazma (tek sayfa vs tüm not) | — | **0,1 → 0,3 ms** | Sabit `O(1)` |
| Önizleme (`localInk`) | — | **11,1 → 13,2 ms** | Neredeyse sabit |
| Bir çizgi eklemek | 12 ms | **1,1 → 12,5 ms** | Aynı *(test döngüsü `m.drawing.strokes + [...]` köprülemesi yapıyor)* |
