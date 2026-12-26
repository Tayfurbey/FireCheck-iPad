# Agent'ların önerileri (26 Aralık 2026)

On agent rolüne kendi alanlarında ne eksik olduğu soruldu. Kod okunarak yazıldı; cihazda denenmedi. Efor: K küçük, O orta, B büyük.

## 2.6'da yapılanlar
- 58 yeni kâğıt, serbest renk, sayfa başına renk, önizlemeli galeri.
- Yandaki salt okunur sayfa kayıtlı aracı "el" yapıyordu.
- "Parmakla çiz" açıkken el aracında tek parmakla kaydırma çalışmıyordu.
- Yanda açık nota sayfa kopyalanınca kopya kaybolabiliyordu; artık o not listede çıkmaz.
- Okunamayan klasör ya da kart listesinin üstüne yazılıyordu; artık dosya kenara alınır.
- Dönmüş kutuda onay kutusu yanlış satırı işaretliyordu.
- Yan not açıkken sekmenin kapatma düğmesi tepkisiz kalabiliyordu.
- PDF karanlık görünümünde siyah metin ekranda görünmüyordu.
- Yakın yazmada satır başı kâğıdın satır aralığına uymuyordu.

## 2.8'de yapılanlar (kullanıcının iPad denemesinden)

- "Yeni" önce kâğıdı soruyor; boş nottaki alt şerit kalktı, yerine sağ altta soluk bir dışa aktarma düğmesi geldi.
- Tam ekran: durum çubuğu gizli, üstteki üç kutu onun yerine çıktı.
- Yakınlaştırılmış sayfa iki yana ekranın üçte biri kadar daha kayıyor.
- Parmakla 2,5 saniye basınca açılıp kapanan not kâğıdı.

## 2.7'de yapılanlar
- Ses kaydı kayıt başlar başlamaz nota yazılıyor; uygulama kapanırsa not açılınca kurtarılıyor.
- Diske yazılamayan not bellekte tutulup 15 saniyede bir yeniden deneniyor; uyarı not açıkken de görünüyor. Uygulama tamamen kapanırsa yazılamayan kısım yine kaybolur.
- Yarıda kesilen döküm, var olan dökümün yerine geçmiyor.
- "Kolay"dan sonra "İyi" aralığı kısaltmıyor; deste silmeden önce soruluyor.

## Özellikler
| Öneri | Alan | Efor |
|---|---|---|
| Sayfa ızgarası: çok sütunlu geniş görünüm | Arayüz | O |
| Kapak ve klasör rengini görerek seçme | Arayüz | K |
| PDF çıktısında tıklanabilir bağlantılar | PDF | O |
| Dışa aktarmada ilerleme ve iptal | PDF | O |
| Soru-cevap ve Yanlış defteri sayfasından kart çıkarma | Ders | O |
| Sınav tarihi, geri sayım ve hatırlatma | Ders | O |
| Kitap görünümü (iki sayfa yan yana) | Çizim | B |
| Mürekkep katmanları | Çizim | B |
| Ayarlanabilir satır aralığı | Kâğıt | K |

## Test ve derleme
- Simülatör, derleme sürerken açılsın (tahmini 1-2 dk kazanç).
- `ci_test.sh` ve `ci_build.sh`, dal gönderilmemişse eski sonucu gösterebiliyor; commit denetimi eklenmeli.
- `testAudio` sesin dokunulan çizgiye döndüğünü doğrulamıyor.
