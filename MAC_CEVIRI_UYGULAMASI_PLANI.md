# macOS çeviri uygulaması — ürün ve geliştirme planı

Hazırlanma: 2 Kasım 2026. Bu belge uygulama geliştirmeye başlanmadan önce hazırlanmış öneri plandır. Süreler tek deneyimli macOS geliştiricisi için tahmindir; ölçülmüş sonuç veya teslim taahhüdü değildir.

## 1. Ürün hedefi ve başlangıç kararları

Kullanıcı başka bir uygulamada metni seçer, kısayola basar veya desteklenen sağ tık menüsünden çeviriyi açar. Sonuç çalışma akışını kesmeyen küçük bir pencerede gösterilir. Başlangıç odağı İngilizce → Türkçe; kaynak dil otomatik algılanabilir ve iki yönlü kullanım desteklenir.

Önerilen yapı: Swift + SwiftUI, sistem entegrasyonları ve kayan pencere için AppKit. Menü çubuğunda çalışan, ana penceresi isteğe bağlı açılan yerel bir Mac uygulaması. İlk hedef macOS 15 ve üzeri; kesin minimum sürüm, SDK ve seçilen sağlayıcılarla teknik keşifte doğrulanır. Apple Silicon öncelikli; Intel desteği ayrı uyumluluk kararıdır.

İlk ürünün omurgası: seç → kısayol → çevir → popup → kopyala. Hesap, abonelik, eşitleme ve eğitim sistemi ilk sürüm için gerekli değildir.

## 2. Tetikleme yöntemleri ve sınırları

1. **Genel kısayol:** Öneri ⌥Space; kullanıcı değiştirebilir. Çakışma tespiti yapılır. Önce aktif uygulamanın seçili metni Accessibility üzerinden alınır. Başka bir uygulamaya odak geçmeden kaynak uygulama ve seçim bilgisi yakalanır.
2. **Sağ tık / Servisler:** NSServices ile “Seçili Metni Çevir” sunulur. Destekleyen uygulamalarda Servisler menüsü üzerinden kullanılabilir. Her uygulamanın sağ tık menüsünde aynı konumda görünmesi garanti edilmez. Tarayıcıda doğrudan bir menü maddesi istenirse sonraki aşamada ayrı tarayıcı uzantısı geliştirilir.
3. **Manuel giriş:** Menü çubuğundan açılan panele metin yapıştırılır. İzin verilmediğinde de temel çeviri çalışır.
4. **Panodan çevir:** Kullanıcının açık eylemiyle mevcut metin alınır. Sürekli pano izleme varsayılan olarak kapalıdır.
5. **Alan seçerek OCR:** Ayrı kısayolla ekran alanı seçilir, görüntüden yazı çıkarılır ve çevrilir. Ekran erişimi yalnızca bu özellik kullanılırken istenir. Görüntü varsayılan olarak kaydedilmez veya sunucuya gönderilmez; OCR metninin hangi sağlayıcıya gideceği görünür olur.
6. **Seçim sonrası mini düğme:** İsteğe bağlı gelişmiş özellik. Seçim değişiklikleri ve konum her uygulamada güvenilir değildir. Uygulama bazında etkinleştirilir; varsayılan kapalıdır. Seçim algılandı diye buluta otomatik gönderim yapılmaz.

Metin alınamadığında boş istek gönderilmez. “Metin alınamadı; kopyalayıp tekrar deneyin veya alan seçin” eylemleri gösterilir. Sentetik Cmd+C son çare ve açıkça etkinleştirilen uyumluluk seçeneğidir; pano biçimleri korunur, kullanıcı arada panoyu değiştirdiyse eski içerik geri yazılmaz. Kopyalama kilitli alanlarda zorlanmaz.

## 3. Ana kullanıcı akışı

```mermaid
flowchart TD
 A[Metni seç] --> B{Tetikleme}
 B --> C[Klavye kısayolu]
 B --> D[Servisler: Çevir]
 B --> E[Manuel giriş / pano]
 C --> F[Seçili metni al]
 D --> G[Servis metnini al]
 E --> H[Metni doğrula]
 F --> H
 G --> H
 H --> I{Metin var mı?}
 I -- Hayır --> J[Kopyala-yapıştır veya OCR öner]
 I -- Evet --> K[Uygulama profili + dil + gizlilik kontrolü]
 K --> L{Yerel önbellekte var mı?}
 L -- Evet --> P[Popup sonucu]
 L -- Hayır --> M[Seçilen çeviri sağlayıcısı]
 M --> N{Başarılı mı?}
 N -- Evet --> P
 N -- Hayır --> O[Yeniden dene / sağlayıcıyı elle değiştir]
 P --> Q[Kopyala / seslendir / favori / sabitle]
```

Aynı anda yeni seçim gelirse eski istek iptal edilir veya sonucu yok sayılır. A metninin geç gelen cevabı B metninin penceresini değiştiremez. Sağlayıcı değişimiyle metnin başka bir servise gönderileceği açıkça belirtilir; gizli otomatik geçiş yapılmaz.

## 4. Popup tasarımı

Önerilen başlangıç boyutu 420 × 300 pt; içerikle büyür, ekran sınırını aşmadan kaydırma gösterir. Küçük mod tek sonuç, geniş mod kaynak ve çeviriyi birlikte gösterir. Bu ölçüler prototipte denenir.

```text
┌──────────────────────────────────────────────┐
│ Otomatik → Türkçe      Sağlayıcı  Sabitle  × │
├──────────────────────────────────────────────┤
│ Kaynak metin                        Daralt   │
│ “Could you give me a hand?”                   │
│                                              │
│ Çeviri                                       │
│ Bana yardım eder misin?                       │
│                                              │
│ Kopyala    Seslendir    Favori    Genişlet     │
├──────────────────────────────────────────────┤
│ Genel çeviri · İstek durumu / yerel-bulut    │
└──────────────────────────────────────────────┘
```

- Konum: seçim dikdörtgeni alınabiliyorsa yakınında; alınamıyorsa imleç yakınında; tercih edilirse sabit ekran köşesinde.
- Ekran kenarında yön değiştirir. Çoklu monitör, farklı ölçek, tam ekran ve Spaces davranışı test edilir.
- Hızlı görüntüleme kaynak uygulamanın odağını gereksiz yere almaz. Metin düzenleme gibi etkileşim gerektiğinde panel klavye odağı alabilir.
- Esc kapatır. Dışarı tıklama varsayılan olarak kapatır; sabitlenen panel açık kalır. Kısayol tekrarı davranışı ayarlanabilir.
- Durumlar: açılıyor, çeviriliyor, sonuç, dil paketi gerekli, çevrimdışı, yetkisiz anahtar, kota dolu, zaman aşımı, seçim yok.
- Hatalarda kısa açıklama ve tek anlamlı eylem bulunur. Teknik hata kodları ayrıntılar bölümünde kalır.
- Klavye ile dolaşma, VoiceOver, büyük yazı, yüksek kontrast ve azaltılmış hareket desteği sağlanır.
- Kaynak metni otomatik değiştirme ilk sürümde yoktur. Sonraki sürümde “Seçimin yerine yaz” açık kullanıcı eylemi ve düzenlenebilir alan doğrulamasıyla eklenebilir.

## 5. Özelleştirme paneli

**Genel:** açılışta başlatma tercihi, menü çubuğu simgesi, Dock görünürlüğü, arayüz dili, varsayılan hedef dil.

**Tetikleyiciler:** kısayol kaydetme, çakışma bildirimi, OCR ve pano için ayrı kısayollar, seçim baloncuğu, uygulama engel listesi.

**Görünüm:** açık/koyu/sistem teması, vurgu rengi, yazı boyutu, satır aralığı, panel genişliği ve maksimum yüksekliği, kaynak metni gösterme, kompakt/geniş mod, desteklenirse saydamlık ve hareket tercihleri.

**Davranış:** imleç/seçim/sabit konum, dışarı tıklayınca kapat, otomatik kapanma süresi veya kapalı, sabitleme, sonucu otomatik kopyalama (varsayılan kapalı).

**Çeviri:** kaynak dil, hedef dil, sağlayıcı, desteklenen yerde üslup (doğal/resmî/teknik), kelime açıklaması, terim sözlüğü, korunacak terimler, uzun metin limiti.

**Uygulama profilleri:** Safari için genel, Xcode için teknik, Mail için resmî gibi örnek profiller. Öncelik sırası: kullanıcının o istekteki seçimi → uygulama profili → genel ayar. Desteklemeyen sağlayıcıda üslup seçeneği devre dışı açıklanır.

**Gizlilik:** geçmiş açık/kapalı, saklama süresi, geçmişi silme, uygulama bazında engelleme, yerel mod zorunluluğu, pano uyumluluk seçeneği, tanılama paylaşımı.

**Gelişmiş:** sağlayıcı bağlantı testi, destek bilgisi dışa aktarma (metin ve anahtarlar hariç), ayarları dışa/içe aktarma (API anahtarları hariç), varsayılanları geri yükleme.

## 6. Çeviri motoru stratejisi

Tek bir TranslationProvider arayüzü: desteklenen dil çiftlerini sorgulama, çeviri, iptal, yetenekler, hata eşleme. Motor özellikleri arayüze bildirilir; her motorun sözlük, streaming veya üslup desteklediği varsayılmaz.

- **Apple Translation:** yerel çeviri adayı. İngilizce–Türkçe desteği, hedef OS, paket indirme ve çevrimdışı çalışma gerçek cihazda doğrulanır. Desteklenmeyen dil çifti için “çevrimdışı çalışır” sözü verilmez.
- **Bulut sağlayıcısı:** DeepL veya Google Cloud gibi bir sağlayıcı için önce güncel resmi API koşulları, dil desteği ve maliyet araştırılır; pilot kalite ölçümüyle biri seçilir. Burada fiyat veya kalite sıralaması varsayılmamıştır.
- **LLM sağlayıcısı:** sonraki aşamada bağlam, alternatif ifade ve açıklama için. Basit çeviride gereksiz uzun sonuç ve gecikme engellenir. Kaynak metin talimat olarak uygulanmaz; yalnızca çevrilecek veri olarak işlenir.

İlk sürüm: bir çalışan sağlayıcı + değiştirilebilir mimari. Apple motoru uygun çıkarsa yerel seçenek; çıkmazsa kullanıcı anahtarıyla bir bulut motoru. Kişisel kullanımda anahtar Keychain'de tutulur. Ticari dağıtımda geliştiricinin gizli API anahtarı uygulamaya gömülmez; gerekiyorsa kimlik doğrulamalı arka uç, kota ve ücretlendirme ayrı iş paketidir.

Önbellek anahtarı: metin + dil çifti + sağlayıcı/model + üslup + sözlük sürümü. Gizli modda disk önbelleği ve geçmiş kullanılmaz. API maliyeti gerçek sağlayıcının karakter/token tarifesine göre hesaplanır; kullanıcıya tahmin ve gerçek kullanım ayrımı gösterilir.

## 7. Teknik mimari

```mermaid
flowchart TB
 A[SwiftUI: Ayarlar / Geçmiş / Ana pencere] --> B[TranslationCoordinator]
 C[AppKit: Menü çubuğu / NSPanel] --> B
 D[Hotkey / NSServices / AX / OCR] --> E[CaptureCoordinator]
 E --> B
 B --> F[Politika + Uygulama profili + Dil algılama]
 F --> G[ProviderRouter]
 G --> H[Apple / Bulut / LLM adaptörleri]
 B --> I[Önbellek + Yerel geçmiş]
 H --> J[Keychain / İsteğe bağlı arka uç]
```

Modüller: AppShell, Capture, Translation, Popup, Settings, History, Security ve Diagnostics. Swift concurrency ile UI işlemleri ana aktörde; ağ ve OCR işleri UI'yi bloklamadan yürütülür. İstek kimlikleriyle yarış durumları engellenir. Doğrusal metin temizliği satır sonlarını korur; kaynak metin kullanıcıya değiştirilmeden de gösterilebilir.

Ayarlar UserDefaults; geçmiş/favoriler SwiftData veya SQLite; sırlar Keychain. Geçmişte tarih, kaynak/hedef dil, kaynak/sonuç, sağlayıcı, favori bilgisi tutulur. Veritabanı geçişleri sürümlenir. Loglarda metin, ekran görüntüsü ve anahtar tutulmaz. Geçmişin yerel olması tek başına veritabanının ayrıca şifrelendiği anlamına gelmez; hassas kullanımda ayrı şifreleme değerlendirilir.

## 8. İlk kurulum ve izinler

1. Hedef dili seç ve örnek metinle çeviriyi dene.
2. Sağlayıcı seç; bulut kullanılacaksa hangi metnin gönderildiğini anlat; gerekiyorsa anahtar ekle ve bağlantıyı test et.
3. Kısayol seç; seçili metni okuma için gereken erişimi kullanım bağlamında iste.
4. Küçük bir test seçimiyle sistem entegrasyonunu doğrula.
5. OCR ilk kez kullanıldığında ekran erişimini iste. İzin reddinde manuel giriş açık kalır.

Kesin izin seti seçilen kısayol/yakalama API'sine bağlıdır. Accessibility, Screen Recording ve Input Monitoring tek bir zorunlu paket gibi istenmez. Parola alanlarında yakalama yapılmaz; engelli uygulamalarda metin alınmaz. Sistem ve uygulama kısıtları aşılmaya çalışılmaz.

## 9. Geliştirme aşamaları ve çıkış ölçütleri

### Aşama 0 — Teknik keşif: 3–5 iş günü
- Boş SwiftUI/AppKit uygulaması, kısayol, AX seçimi, NSServices ve NSPanel denemesi.
- Safari, Chrome, Preview, Notes, Word ve VS Code üzerinde kısa/uzun seçim denemeleri.
- Apple motorunda İngilizce–Türkçe, dil paketi ve çevrimdışı davranış kontrolü.
- Sandbox ve dağıtım seçeneklerinin küçük prototiple doğrulanması.
- Çıkış: hangi uygulamada hangi yakalama yönteminin çalıştığını gösteren gerçek test kaydı; sağlayıcı ve minimum OS kararı.

### Aşama 1 — Kullanılabilir çekirdek: 2–3 hafta
- Menü çubuğu, kısayol, seçili metin yakalama, tek motor, popup, kopyalama.
- Manuel giriş, dil yönü, temel görünüm, hata ve iptal akışları.
- Çıkış: hedef uygulamalarda seç → çevir → kopyala akışının tekrarlanabilir çalışması; eski sonuç yarış hatası olmaması.

### Aşama 2 — Günlük kullanım: 1–2 hafta
- Servisler entegrasyonu, gelişmiş popup, Keychain, izin rehberi.
- Geçmişi kapatma/silme, favoriler, kısayol düzenleme, uygulama engelleme.
- Çıkış: yeniden başlatma sonrası tercihler korunur; izin reddi uygulamayı kullanılmaz hâle getirmez.

### Aşama 3 — Gelişmiş özellikler: 2–3 hafta
- OCR, ikinci sağlayıcı, uygulama profilleri, terim sözlüğü ve seslendirme.
- Çıkış: seçilemeyen alandan çeviri, desteklenmeyen dil ve bağlantı hatası akışları açık ve doğrulanmış.

### Aşama 4 — Beta ve dağıtım: 1–2 hafta
- Çoklu ekran/Spaces, erişilebilirlik, performans, kurulum ve güncelleme testleri.
- Developer ID imzalama ve notarization ile doğrudan dağıtım adayı. App Store hedeflenirse sandbox ve inceleme gereksinimleri ayrı doğrulanır; kabul garanti edilmez.
- Çıkış: temiz cihazda kurulum, izin verme/geri alma, güncelleme ve veri taşıma testleri geçer.

Toplam planlama aralığı yaklaşık 7–11 hafta. Sağlayıcı araştırması ve uyumluluk sorunları bu aralığı değiştirebilir. Hesap, abonelik ve yönetilen sunucu bu tahmine dahil değildir.

## 10. Test planı ve başarı ölçütleri

- Yakalama matrisi: altı hedef uygulama × kısa/uzun metin × izin var/yok. AX ve Services ayrı raporlanır. Destek dışı durumlarda anlaşılır alternatif gerekir.
- Yarış testi: A seçimi sürerken B'yi çevir; ekranda yalnızca B sonucu kalmalı. Kapatılan panel geç cevapla tekrar açılmamalı.
- Pano testi: zengin metin/görsel pano ve kullanıcı araya kopyalama yaptığında veri kaybı olmamalı.
- Pencere testi: Retina/farklı ölçek, ekran kenarı, iki monitör, tam ekran, Esc, sabitleme ve klavye odağı.
- Ağ testi: internet yok, 401/403, 429, 5xx, bozuk yanıt, zaman aşımı ve iptal. Sonsuz yeniden deneme yok.
- Gizlilik testi: engelli uygulama ve parola alanından istek çıkmamalı; loglar ve dışa aktarılan ayarlar sır içermemeli.
- Çeviri kalitesi: gündelik, teknik, deyim ve uzun paragraf içeren yaklaşık 100 İngilizce–Türkçe örnek; anlam doğruluğu, doğallık ve terim tutarlılığı insan değerlendirmesiyle karşılaştırılır.
- Hedefler: panelin ilk görünümü p95 < 150 ms; yerel önbellek sonucu p95 < 100 ms; çevrimiçi kısa metin hedefi p95 < 3 sn. Bunlar başlangıç bütçeleridir; cihaz, metin uzunluğu, ağ ve sağlayıcı bazında ölçülerek revize edilir.
- Enerji: boşta sürekli ekran taraması ve hızlı pano sorgulama yapılmaz; Instruments ile CPU/bellek ve Energy Impact ölçülür.

## 11. Öncelik sırası

**İlk sürümde gerekli:** kısayol, güvenilir metin yakalama, bir sağlayıcı, popup, kopyalama, dil ayarları, izin/hata yönetimi, anahtar güvenliği.

**Günlük kullanım sürümünde:** Servisler, popup özelleştirmesi, geçmiş/favoriler, uygulama engelleme, erişilebilirlik.

**Sonra:** OCR, ikinci motor, profiller, sözlük, açıklama modları, tarayıcı uzantısı, seçim baloncuğu, seçime geri yazma.

**Ayrı ürün genişlemesi:** hesap/eşitleme, abonelik, ekip terim sözlüğü, tam belge çevirisi, kelime öğrenme sistemi. Bunlar çekirdek deneyim doğrulandıktan sonra ele alınır.

## 12. Teknik kaynaklar

- Apple Services uygulaması ve NSServices: https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/SysServices/Articles/providing.html
- Accessibility nesneleri: https://developer.apple.com/documentation/applicationservices/axuielement
- Kayan panel: https://developer.apple.com/documentation/appkit/nspanel
- Apple Translation: https://developer.apple.com/documentation/translation
- Vision OCR: https://developer.apple.com/documentation/vision/recognizing-text-in-images

Bu kaynaklar platform araçlarını destekler; yukarıdaki mimari, süreler ve kapsam önerilen ürün kararlarıdır.
