# Not uygulamaları araştırması ve Fire Check için öneriler

22 Aralık 2026

## Kısa sonuç

- Kullanıcılar yeni özellikten çok **güven** istiyor: notun kaybolmaması, yavaşlamaması ve kendi notunun abonelik arkasına kilitlenmemesi.
- Fire Check'te abonelik ve hesap yok. En büyük risk, uygulama silinince notların da gitmesi. Bu yüzden ilk öneri **otomatik yedek**.
- Diğer uygulamalarda en çok konuşulan ve bizde olmayan özellikler: **katmanlar, tablo, el yazısı güzelleştirme, karalayarak silme, iki sayfa yan yana**.

## Neye bakıldı

| Kaynak | Kapsam |
|---|---|
| App Store yorumları | 22 Eylül - 22 Aralık arası 1.177 tekil yorum; 714'ü son 30 günden. 9 uygulama, ABD, İngiltere ve Türkiye mağazaları |
| Notability yardım merkezi | 68 özellik makalesinin listesi, 40 kadarının içeriği ve 16.13 - 16.16.2 sürüm notları |
| Goodnotes blogu | Nisan-Haziran ve Temmuz-Eylül 2026 sürüm özetleri |
| App Store tanıtımları | Rakip uygulamaların özellik listeleri |
| last30days aracı | 14 sonuç: YouTube, Hacker News, GitHub |

**Eksikler:** Reddit bu ağdan engellendi; TikTok, Instagram ve Polymarket yanıt vermedi, X kapalıydı. Yani bu kaynaklarda ne konuşulduğunu bilmiyorum. Noteful'un yorumları alınamadı. Yorumların çoğu Notability, Goodnotes, CollaNote, Freenotes ve Noteshelf'ten.

## Kullanıcılar neyden şikâyetçi?

1.177 yorumda anahtar kelimeyle kaba sayım; kesin istatistik değil, sıralama fikri verir.

| Konu | Geçtiği yorum | 3 yıldız ve altı |
|---|---|---|
| Ücret, abonelik | 128 | 86 |
| Çökme, yavaşlama, takılma | 73 | 54 |
| Eşitleme ve yedek | 58 | 42 |
| Kaybolan ya da silinen not | 20 | 19 |

## Öneriler

*Not: 2.1 sürümünde 1, 2, 3, 5, 10, 11, 13, 14 yapıldı, 37 ölçüldü. 16 kısmen var: hesap yazıyı kementle seçince yapılıyor (yazarken kendiliğinden değil).*

Notability'de olup şu an eklenen özellikler bu listede yok; onlar için [README](../README.md). **İş:** küçük = birkaç saatlik değişiklik kadar, orta = ayrı bir sürüm konusu, büyük = zor ya da sonucu belirsiz.

### Önce bunlar

| # | Öneri | Ne kazandırır | Nereden | İş |
|---|---|---|---|---|
| 1 | **Otomatik yedek:** bir kez klasör seç (iCloud Drive, Dosyalar), her gün kendisi kopyalasın | Uygulama silinse de notlar kalır | [Noteshelf][ns] ve [CollaNote][cn] yorumları | Orta |
| 2 | **Uygulama içinden yedeği geri yükleme** | Klasörleri elle kopyalamak gerekmez | Bizim eksiğimiz | Orta |
| 3 | **Karalayarak silme:** yazının üstünü karala, silinsin | Silgiye geçmeden düzeltme | [Goodnotes][g2], [yorumlar][gn] | Orta |
| 4 | **Tablo ekleme** | Ders ve laboratuvar verisi | [Notability][nb] ve [Goodnotes][gn] yorumları | Orta |
| 5 | **PDF kenarını genişletme:** slaytın yanına yazı alanı aç | Dar slaytlara not sığar | [Goodnotes yorumu][gn], [MarginNote][mn] | Küçük |
| 6 | **İki sayfa yan yana görünüm** | Kitap ve planlayıcı okuma | [Goodnotes yorumu][gn], [Flexcil][fx] | Orta |

### Yazma ve çizim

| # | Öneri | Ne kazandırır | Nereden | İş |
|---|---|---|---|---|
| 7 | **Katmanlar:** çözümü ayrı katmana yaz, gizle, yalnızca istediğini paylaş | Goodnotes'un en uzun süredir istenen özelliği | [Goodnotes][g3] | Büyük |
| 8 | **El yazısını güzelleştirme:** kendi yazından düzgün hâli | Hızlı yazılan not okunur olur | [Goodnotes Restyle][g3], [CollaNote yorumları][cn] | Büyük |
| 9 | **Yazarken metne çevirme** | Ayrıca çevirmek gerekmez | [CollaNote yorumu (TR)][cn] | Büyük |
| 10 | **Satır arası boşluk açma:** sayfayı aşağı it, araya yaz | Unutulan şeyi doğru yere ekleme | [Goodnotes][g2] | Küçük |
| 11 | **Kalem setleri:** "Termo", "Matematik" gibi renk-kalem takımları | Her derste aynı renkler | [CollaNote yorumu][cn] | Küçük |
| 12 | **Pencil Pro sıkma menüsü:** ne yapacağını sen seç | Kalemi kaldırmadan araç değiştirme | [CollaNote yorumu][cn], [Notability][sq] | Orta |
| 13 | **Şekil bekleme süresi ayarı** | Hızlı çizenler beklemez | [CollaNote yorumu][cn] | Küçük |
| 14 | **Hizalama kılavuzları:** taşırken kenara ve ızgaraya yapışma | Düzgün şema | [Goodnotes][g3] | Küçük |
| 15 | **Bağlı şemalar:** kutuyu taşıyınca ok da gelir | Akış şeması, serbest cisim diyagramı | [Goodnotes][g3] | Orta |
| 16 | **El yazısıyla hesap:** `12×4,5=` yaz, sonucu göstersin | Ödevde hesap makinesi açmazsın | [MyScript][ms] | Büyük |
| 17 | **Denklemi LaTeX'e çevirme** | Rapora yapıştırma | [CollaNote yorumu][cn] | Büyük |

### Ders ve tekrar

| # | Öneri | Ne kazandırır | Nereden | İş |
|---|---|---|---|---|
| 18 | **PDF'ten alıntı:** seçtiğin parça nota gelsin, dokununca kaynağına dönsün | Kitaptan özet çıkarma | [LiquidText][lt], [MarginNote][mn] | Orta |
| 19 | **Zihin haritası:** alıntı ve kartları dallara dizme | Konunun bütününü görme | [MarginNote][mn] | Büyük |
| 20 | **Soru bankası:** PDF'i sorulara böl, yanlışları tekrar sor | Sınava hazırlık | [MarginNote][mn] | Büyük |
| 21 | **El yazılı ve resimli kart** | Formül ve şekil sorabilme | [CollaNote][cn] | Orta |
| 22 | **Sınav takvimi:** tarih gir, tekrarları günlere yaysın, bildirim göndersin | Son güne kalmaz | Kendi önerim | Orta |
| 23 | **Video izlerken not:** küçük pencerede video, tek dokunuşla kare yakalama | Kayıtlı dersler | [Freenotes][fn] | Orta |
| 24 | **Canlı döküm:** kayıt sürerken yazıya dökme | Kaçırdığın cümleyi hemen görme | [Notability][tr] | Orta |
| 25 | **Cihaz içi yapay zekâ özeti ve soru üretme** (isteğe bağlı, varsayılan kapalı) | Ücretsiz, internetsiz özet | [Notability Learn][nl] | Orta |
| 26 | **Sözlük ve çeviri:** seçili metne dokun | Yabancı kaynak okuma | [Flexcil][fx], [CollaNote][cn] | Küçük |
| 27 | **Yazı oynatma seçenekleri:** hepsini göster, soluk göster ya da sırayla çiz | Kaydı rahat takip | [Goodnotes][g2] | Küçük |

### Sayfa ve planlama

| # | Öneri | Ne kazandırır | Nereden | İş |
|---|---|---|---|---|
| 28 | **Canlı kâğıt:** tarihleri kendisi dolduran takvim sayfası | Her ay yeni şablon aranmaz | [Penbook][pb] | Orta |
| 29 | **iPad takvimiyle bağlantı:** derse dokun, notu açılsın | Doğru not hemen açılır | [Goodnotes][g3] | Orta |
| 30 | **Planlayıcı üretici:** yıl seç, sayfaları birbirine bağlı planlayıcı oluştursun | Hazır planlayıcı satın almazsın | [2027 planlayıcı videosu][yt] | Orta |
| 31 | **PDF'te karanlık görünüm** | Gece göz yormaz | [Notability 16.16.2][nr] | Küçük |
| 32 | **PowerPoint ve Word açma** | Hocanın dosyasını çevirmeden açma | [CollaNote][cn] | Orta |

### Düzen ve hız

| # | Öneri | Ne kazandırır | Nereden | İş |
|---|---|---|---|---|
| 33 | **Sekmeler:** açık notlar arasında yerini kaybetmeden geçiş | Kitap, defter ve ödev bir arada | [Goodnotes][g2] | Orta |
| 34 | **Bilgisayarla yerel eşitleme:** aynı Wi-Fi'da notları PC'ye PDF olarak kopyalama | Bulut hesabı gerekmez | Eşitleme şikâyetleri | Orta |
| 35 | **Etiketler:** bir not hem "Vize" hem "Termo" olabilsin | Klasöre sığmayan düzen | Kendi önerim | Küçük |
| 36 | **Klasöre istediğin rengi verme** | Renk karışmaz | [Goodnotes][g3] | Küçük |
| 37 | **Uzun not hız testi:** 500 sayfalık PDF ve binlerce çizgiyle ölçüm | Rakiplerin en sık ikinci şikâyeti | [Yorumlar][nb] | Orta |

### 37'nin sonucu

500 sayfalık notta, bir Mac'teki simülatörde ölçüldü; iPad'deki süreler farklı olabilir.

| İşlem | 500 çizgi | 5.000 çizgi |
|---|---|---|
| Bir çizgi eklemek | 1,3 ms | 12 ms |
| Kementle seçmek | 5 ms | 93 ms |
| Çizimi sayfalara bölmek | 20 ms | 189 ms |

Süre notun toplam içeriğiyle büyüyor. Testte öğe sayısı da 50'den 500'e çıkıyor; kementteki artışın önemli bir kısmı çizgiden değil, her öğe için bütün sayfa konumlarının yeniden hesaplanmasından gelebilir (ayrı ölçülmedi). 2.2'de kement ve sayfalara bölme hızlandı; güncel süreler [yol haritasında](rota2-yol-haritasi.md). On binlerce çizgili notlarda takılma olabilir; öyle bir not oluşursa ilk iyileştirilecek yer burası.

## Önerdiğim sıra

1. ~~**Güven:** 1, 2, 37~~ (2.1'de)
2. ~~**Her gün kullanılanlar:** 3, 5, 10, 11, 13, 14~~ (2.1'de)
3. **Ders:** 4, 18, 21, 22
4. **Zor olanlar:** 7 ve 8, ancak öncekiler oturduktan sonra

[nb]: https://apps.apple.com/us/app/notability-ai-notes-study/id360593530
[gn]: https://apps.apple.com/us/app/goodnotes-ai-notes-docs-pdf/id1444383602
[cn]: https://apps.apple.com/us/app/collanote-notes-pdf-markup/id1540956268
[ns]: https://apps.apple.com/us/app/noteshelf-3-ai-note-taking/id6458735203
[ms]: https://apps.apple.com/us/app/myscript-notes-ai-handwriting/id1119601770
[fn]: https://apps.apple.com/us/app/freenotes-ai-notes-taking/id6464237904
[fx]: https://apps.apple.com/us/app/flexcil-note-good-pdf-reader/id1531466462
[mn]: https://apps.apple.com/us/app/marginnote-5-pdf-ai-notes/id1531657269
[lt]: https://apps.apple.com/us/app/liquidtext/id922765270
[pb]: https://apps.apple.com/us/app/penbook-paper-planner-notes/id1473064295
[g2]: https://www.goodnotes.com/blog/whats-new-in-goodnotes-april-june-2026
[g3]: https://www.goodnotes.com/blog/whats-new-in-goodnotes-july-september-2026
[nr]: https://support.gingerlabs.com/en-us/articles/16300041-latest-ios-app-updates
[nl]: https://support.gingerlabs.com/en-us/articles/16300046-notability-learn
[tr]: https://support.gingerlabs.com/en-us/articles/16300039-live-transcripts-pro
[sq]: https://support.gingerlabs.com/en-us/articles/16300052-squeeze-gestures-with-apple-pencil-pro
[yt]: https://www.youtube.com/watch?v=1nsK6ayAyLk
