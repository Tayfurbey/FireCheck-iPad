# Fire Check

Kişisel iPad not uygulaması (Notability benzeri). iPadOS 16+, Swift 5, SwiftUI kabuk + UIKit/PencilKit tuval. Arayüz ve cevaplar Türkçe. Yerleşimde Notability örnek alınır.

## Ortam
- Windows'ta Swift derlenmez. Derleme ve test yalnızca GitHub Actions'ta olur. Çalıştırılmamış koda "çalışıyor" deme; "derlenmedi" de.
- Test: `bash tools/ci_test.sh` hepsini 5 makinede aynı anda çalıştırır. Yalnızca ilgili test: `bash tools/ci_test.sh "unit|testDaily"` (`|` ayrı makine, boşluk aynı makinede sırayla).
- `main`'e `FireCheck/**` ya da `project.yml` gönderilince "Derle" kendiliğinden başlar. "Test" elle başlar.
- Türkçe basan Python'da `PYTHONIOENCODING=utf8` kullan.

## Kod
- Katmanlar alttan üste: kâğıt/PDF → öğeler → PencilKit mürekkebi → seçim ve araç katmanı. Bütün sayfalar tek PKCanvasView'da; sayfa genişliği 800 birim.
- Eski notlar her sürümde açılmalı: modele eklenen alan Optional olur; `ToolSettings`'e yeni ayar yalnızca üst düzey anahtar olarak eklenir. Biçim değişirse `testOldFilesStillOpen` genişletilir.
- Mürekkep `sayfalar/<sayfa>.drawing` dosyalarında; eski notlarda tek `ink.drawing`. Eski dosya varsa o okunur, bu yüzden taşıma bitince silinmesi şart. Çizimi değiştiren kod değişen sayfaları `dirty` ile bildirir ve `checkpoint(ink: true)` çağırır.
- Nottaki her değişiklik tek geri alma geçmişinden geçer.
- iPadOS 16'dan yeni API'yi `if #available` ile kullan, eskisinde ne olacağını yaz.
- Dış kütüphane ekleme. Çevredeki kodun biçimine uy.

## Sınırlar
- Repo **herkese açık**. Kullanıcının kişisel bilgisi, notu ya da ekran görüntüsü repoya girmez; commit e-postası GitHub `noreply` adresidir. Eski geçmiş `eski` uzak deposunda (private); `eski-main` ve eski dallar `origin`'e gönderilmez.
- `../iPad-Tablet` klasörüne dokunma (betikler oradaki Python'u yalnızca kullanır).
- `ipa/` içindeki eski sürümleri ve kullanıcının dosyalarını silme.
- Commit, push, test başlatma ve sürüm çıkarma yalnızca kullanıcının isteği bunu kapsıyorsa yapılır.

## Agent'lar
`.claude/agents/`: `fire-check` işi böler, `fc-*` agent'ları yapar. Birden çok alana değen işi `fire-check`'e ver.
