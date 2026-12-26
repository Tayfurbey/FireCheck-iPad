# Fire Check

iPad ve Apple Pencil için kişisel not uygulaması (Swift, PencilKit). iPadOS 16 ve üstü.

## iPad'e kurulum

1. iPad'i USB ile bilgisayara bağla, **Sideloadly**'yi aç.
2. `ipa\FireCheck.ipa` dosyasını Sideloadly'ye sürükle, Apple ID'ni yaz, **Start**'a bas.
3. İlk kurulumda iPad'de: *Ayarlar → Genel → VPN ve Aygıt Yönetimi* → hesabına güven.
   Geliştirici Modu kapalıysa: *Ayarlar → Gizlilik ve Güvenlik → Geliştirici Modu*.

Ücretsiz Apple ID imzası **7 günde** biter; bitiş tarihi uygulamada Ayarlar (dişli) → Hakkında'da yazar.
Aynı IPA'yı aynı Apple ID ile **üzerine** yükle; notlar kalır.
**Uygulamayı iPad'den silme: notlar da silinir.** Önce Ayarlar → *Yedek ve geri yükleme* sayfasından yedek al.

## Özellikler (2.8)

**Sıfır kasma motoru.** Mürekkep sayfa bazlı (`sayfalar/<pageID>.drawing`) artımlı olarak saklanır; eski tek `ink.drawing` notlarıyla geriye dönük tam uyumludur. İkili arama, artımlı çizgi indeksi, yalnızca değişen sayfanın önizlemesini yenileme, belge başına PDF önbellek kilidi ve hafif geri alma kopyaları uzun PDF ve ders notlarını hızlı tutar.

**PDF okuma ve araştırma.** `⋯` menüsünden **PDF görünümü** (Özgün / Karanlık / Sepya): karanlık mod renk tonlarını koruyarak beyaz zemini koyu griye, siyah yazıyı açık griye çevirir; dışa aktarılan PDF'ler varsayılan olarak baskıya uygun özgün hâlinde kalır. PDF metnine uzun basarak ya da kement/metin menüsünden **Sözlük ve çeviri** açılabilir (çevrimdışı sistem sözlüğü, iOS 17.4+ Apple Çeviri, kopyalama ve yapışkan not ekleme).

**Kalem.** Tükenmez, dolma, pastel, sulu boya, kurşun ve fosforlu; düz, kesikli ve noktalı çizgi; yumuşatma; kayıtlı kalemler.
Seçili renge ya da kalınlığa yeniden dokununca değerini değiştirirsin. Fosforlu kalem PDF metnine oturur ya da düz çizgi çeker.
Çizip kalemi yarım saniye bekletince çizgi, dikdörtgen, üçgen, beşgen, altıgen ve daire düzelir; bekleme süresi Ayarlar'da.
Kalem takımları (kalem menüsünde) renkleri ve kayıtlı kalemleri derse göre saklar.

**Silgi.** Çizgiyi ya da kısmen; istersen yalnızca fosforluyu. *Karalayarak sil* açıkken yazının üstünü zikzakla karalamak da siler (Ayarlar'dan ya da `›` sayfasından aç; kapalı gelir).

**Kement.** Serbest, dikdörtgen ya da tek dokunuşla seç; taşı, büyüt, döndür, renklendir, kalınlaştır, içini doldur, kopyala (notlar arasında da), metne çevir, hesapla, grafiğini çiz, çıkartma yap.
PDF'te kement satırındaki tırnak düğmesiyle bir alanı **alıntıla**, istediğin nota yapıştır; gezinme aracında (el) alıntıya dokununca kaynağındaki sayfa açılır.

**Açılıp kapanan not kâğıdı.** Sayfaya parmakla 2,5 saniye basınca tam oraya bir kâğıt açılır (dolan halka süreyi gösterir). İçine kalemle ya da metin aracıyla yazılır; küçük düğmesine dokununca kapanır, yeniden dokununca açılır. Düğmeyi sürükleyince taşınır, alt köşesinden boyutlanır, `…` ile rengi değişir ya da silinir. Dışa aktarırken kapalı kâğıdın yalnızca düğmesi, açık kâğıdın içi de çıkar.

**`›` sayfası.** Şekil ve ölçüm (uzunluk, alan, ölçek), bant, lazer, araya boşluk açma, cetvel, yakın yazma penceresi, parmakla çizim, yakınlaştırma kilidi, odak modu.

**`+` menüsü.** Fotoğraf (kırp, döndür, saydamlık, arka plan silme), PDF, tarama, grafik, çıkartma, web'den kırpma, yorum, ses dosyası.

**Metin.** Yazı tipi, kalın/italik/altı çizili, hizalama, yapışkan not, kod bloğu, madde ve yapılacaklar listesi, sesli okuma; web, sayfa ya da not bağlantısı.
Bağlantılar, bantlar ve PDF içi bağlantılar gezinme aracında (el) dokununca çalışır.

**Ses.** Kayıt (uygulama kayıt sırasında kapansa da not yeniden açılınca kurtarılır), yazıyla eşli oynatma, ses dosyası ekleme, yazıya dökme (cihaz desteklemiyorsa Apple'a göndermeden önce sorar).

**Sayfalar.** Önizleme, yer imi, PDF içindekiler, yorumlar, not içi arama; toplu çoğaltma, döndürme, silme, paylaşma, başka nota kopyalama; 5 sayfa boyutu ve geniş tahta. Tek sayfa: `⋯` → Görünüm → *Bu sayfayı sağa döndür*. PDF'in sağına yazı alanı açılabilir (`⋯` menüsü).
Kutular ve şekiller taşınırken birbirine, sayfa ortasına ve kareli ya da noktalı kâğıtta ızgaraya hizalanır.

**Kâğıtlar.** 70 kâğıt, önizlemeli galeride: defter, kareli ve teknik, ders, plan, etkinlik (doğum günü, düğün, mezuniyet, bilet…), mektup (uçak postası, kartpostal, mühürlü…) ve süslü. 14 hazır renk, siyah dahil; *Başka renk* ile istediğin renk.
- *Yeni*'ye basınca önce kâğıt sorulur (yanındaki ok: boyut seçerek hızlı not). Açık not: `⋯` → *Kâğıt ve renk*. Sayfalar panelinde *Sayfa ekle*'ye basılı tut → *Şablondan…*. Yeni notların varsayılanı: Ayarlar → Yeni notlar.
- *Bu sayfa*, *Bütün not* ya da *Yeni sayfa* seçilir. Tek sayfanın rengi notla aynı açıklıkta olmalı: mürekkep bütün notta ya açık ya koyu görünümdedir. PDF'li notta koyu kâğıt seçilemez.
- Davet dolunca altına boş sayfa eklenir. "Kâğıt çizgileri" kapalı dışa aktarınca davet ve mektup süsleri kalır, yazı çizgileri çıkmaz.
- 2.5 ve öncesi yeni kâğıtları tanımaz: not açılır ama sade görünür, o sürümde kaydedilirse kâğıt seçimi kaybolur.

**Not.** Tek geri alma geçmişi, sürüm geçmişi, yan yana iki not, sekmeler, PDF/PNG/metin dışa aktarma (sayfa aralığı ve kalite).
`⋯` → Notlar: *Bu notu yanda da aç* aynı PDF'in başka sayfasını salt okunur gösterir; *Yeni sekmede not aç* notlar arasında kaldığın sayfayı kaybetmeden geçirir (en çok 8 sekme).

**Çalışma.** Aralıklı tekrarlı kartlar, çoktan seçmeli test, CSV/Anki metni içe aktarma, nottan kart hazırlama, çalışma sayacı.

**Kitaplık.** İç içe klasör, Face ID kilidi (dosyaları şifrelemez, uygulama içinde gizler), kapak, toplu seçim, Markdown/metin açma, arama, tema, düzenlenebilir araç kutusu, Siri/Kestirmeler "yeni not".

**Hareketler.** İki parmakla dokun: geri al. Üç parmak: ileri al. Dört parmak: odak modu. Kaleme çift dokun: silgi. Pencil Pro'yu sık: geri al.

Olmayanlar ve öneriler: [reports/not-uygulamasi-arastirmasi.md](reports/not-uygulamasi-arastirmasi.md)
Rota 2 + sıfır kasma yol haritası: [reports/rota2-yol-haritasi.md](reports/rota2-yol-haritasi.md)

## Yedek ve geri yükleme

**Günlük yedek.** Ayarlar → Yedek ve geri yükleme → *Günlük yedek için klasör seç*; iCloud Drive'da bir klasör en güvenlisi.
Uygulamayı açtığında, son yedekten yaklaşık bir gün geçmişse yalnızca değişen dosyalar `Fire Check Yedeği` klasörüne kopyalanır. Uygulama kapalıyken yedek alınmaz.
Yedek alınamazsa uygulama günde en çok bir kez uyarır.

**Geri yükleme.** Aynı sayfadan, yedek klasöründen ya da zip'ten. Eksik notlar eklenir, var olanlara dokunulmaz; yedekteki daha yeniyse "(yedekten)" adıyla ayrı eklenir.
Yedekten hiçbir not silinmez; bu yüzden geri yükleme, kalıcı olarak sildiğin notları da geri getirir.

## Geliştirme

- `main`'e gönderilen uygulama değişiklikleri (`FireCheck/**`, `project.yml`) GitHub Actions'ta derlenir ("Derle" → `FireCheck-ipa`).
- `tools/ci_test.sh` testleri iPad simülatörlerinde paralel çalıştırır ve ekran görüntülerini `shots/` altına indirir.
- Test elle başlatılır.
