# Luma — Kullanım Kılavuzu

**Luma**, macOS 15+ için SwiftUI ve AppKit ile geliştirilmiş hafif, düşük pil tüketimli seçili metin çeviri uygulamasıdır.

- Kurulu uygulama yolu: `/Users/macos/Applications/Luma.app`
- Kurulum komutu: `./Scripts/install-app.sh`
- Yerel doğrulama: `swift run Ceviri --self-test`

---

## Başlıca Özellikler

- **Akıllı Seçim Algılama:** Safari (WebKit text-marker API), yerel PDF’ler, TextEdit ve diğer uygulamalarda fareyle metin seçildiğinde sade **Çevir** kutusu görünür.
- **Kompakt Okuma Kartı:** Çevir’e basıldığında tüm çeviri metnini kırpmadan gösteren otomatik boyutlanan küçük okuma kartı açılır; tek tıkla kopyalama, dil yönü değiştirme, sesli okuma ve tam pencereye büyütme sunar.
- **Otomatik Dil Algılama (16 Dil):** `NaturalLanguage` ile kaynak dili otomatik tanır. Metin zaten ana hedef dildeyse (örn. Türkçe) otomatik olarak ikincil hedef dile (varsayılan İngilizce) çevirir.
- **PDF Satır Sonu Temizleyici:** PDF’lerdeki satır sonu tirelemelerini (`aca-\ndemic`) ve bölünmüş satırları çeviri öncesi otomatik birleştirir; paragrafları ve listeleri korur.
- **Uygulama Hariç Tutma Listesi:** Terminal, iTerm2, Warp, Ghostty, VS Code, Cursor, Xcode, JetBrains IDE’ler, Sublime Text, Zed ve Finder’da otomatik kutu açılmaz; genel kısayol yine her yerde çalışır. Ayarlardan çalışan uygulamalar listeye eklenebilir.
- **Yerel Seslendirme ve Sözlük:** Çeviriyi tek tıkla sesli okur (`AVSpeechSynthesizer`) ve 1–2 kelimelik seçimlerde macOS yerleşik sözlük tanımını gösterir.
- **Yalnız RAM’de Oturum Geçmişi:** Son 20 çeviri yalnızca bellekte tutulur, diske yazılmaz; uygulama kapatılınca temizlenir.
- **Çoklu Çeviri Motoru:** Varsayılan olarak ücretsiz ve çevrimdışı **Apple Çeviri** kullanılır. İsterseniz **Ayarlar → Çeviri Motoru** üzerinden **DeepL API**, **OpenAI**, **Google Gemini** (API anahtarları macOS Keychain’de saklanır) veya yerel **Ollama** seçebilirsiniz.
- **Ekrandan Alan Çevir (OCR):** Seçilemeyen görsel veya taranmış PDF alanları için menü çubuğundan ya da panelden alan seçip Apple Vision ile çeviri yapabilirsiniz.

---

## İzinler ve Kalıcı İmzalama

1. **Erişilebilirlik İzni:**
   **Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik** bölümünden `/Users/macos/Applications/Luma.app` dosyasını ekleyin.
2. **Güncellemelerde İznin Sıfırlanmaması İçin (Tek Seferlik):**
   Ad-hoc imzalı derlemelerde macOS izni sıfırlar. Bunu önlemek için:
   ```sh
   ./Scripts/setup-local-cert.sh
   ```
   Ardından Anahtar Zinciri Erişimi → `Luma Local Dev` sertifikasını **Kod İmzalama → Her Zaman Güven** yapıp `./Scripts/install-app.sh` çalıştırın.
3. **Ekran Kaydı İzni:** Yalnızca **Ekrandan alan çevir (OCR)** kullandığınızda istenir.
