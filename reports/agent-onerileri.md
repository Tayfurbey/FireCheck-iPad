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

## Önce yapılması önerilenler
| Öneri | Neden | Efor |
|---|---|---|
| Ses kaydını kayıt sürerken nota yazmak, açılışta yarım kaydı kurtarmak | Uygulama kapanırsa kayıt listede görünmüyor | O |
| Kapanışta yazılamayan notu yeniden denemek | Disk doluyken not kapanırsa son yazılar kayboluyor | O |
| Yarıda kesilen dökümün tam dökümü ezmemesi | "Yeniden dök" durdurulunca eskisi gidiyor | K |
| Kartlar: "Kolay"dan sonra "İyi" aralığı kısaltıyor; deste onaysız siliniyor | Tekrar düzeni ve veri kaybı | K |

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
