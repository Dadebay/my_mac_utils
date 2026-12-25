# GlassDo

macOS için sakin bir kontrol merkezi: görevler, notlar, ekran kenarında
duran Edge Rail paneli ve sistem izleme. Her şey cihazda kalıyor.

## Kolay açılış

Bu klasörde **GlassDo.command** dosyasına çift tıkla. Önce `/Applications/GlassDo.app`,
yoksa mevcut Release veya Debug derlemesi açılır. Her açılışta yeniden derlemez;
açık uygulamayı zorla kapatmaz. Yeni kaynak değişikliklerini kullanmak için önce
derleme ve güncelleme gerekir. SSH/SFTP oturumun varsa güncellemeden önce tamamla.

Panel simgelerinin üzerine gelerek açıklamalarını görebilirsin. **Hızlı ekle (+)**,
görevler açık olsa da paneli kapatmadan doğrudan yazma alanını açar.
Ana pencerenin solundaki **Sayfa ara** ile araçları bulabilir, **⌘,** ile ayarlara gidebilirsin.
**Ayarlar → Genel → Masaüstü widget'ları** bölümünde yedi kartı ayrı ayrı açıp kapatabilir,
aynı yerden macOS widget önizlemeleri ve kurulum açıklamasına ulaşabilirsin.
Pencere önizlemeleri için **Ayarlar → Pencere Değiştirici → Ekran Kaydı** izni gerekir.
⌘Q uygulamayı arka plana alır; tamamen kapatmak için menü çubuğundaki **Çık** kullanılır.

Ekran bazında test sonuçları ve kalan kontroller: [29 Kasım işlev kontrolü](app/docs/qa-2026-11-29.md).

## Geliştirici için çalıştırma

Kaynak bu deponun `app/` klasöründe. Xcode projesi sürüm denetiminde durmuyor,
`project.yml`den üretiliyor:

```bash
cd app && xcodegen generate && open GlassDo.xcodeproj
```

Xcode açmadan derleyip çalıştırmak:

```bash
cd app && scripts/run.sh
```

Betik gerekirse projeyi yeniden üretiyor, Debug derliyor, çalışan eski
kopyayı kapatıyor (⌘Q uygulamayı kapatmıyor, arka plana alıyor) ve yenisini
açıyor. `--log` çıktıyı terminale basar, `--build` yalnızca derler.

Yalın hâli:

```bash
cd app && xcodebuild -project GlassDo.xcodeproj -scheme GlassDo-macOS -configuration Debug build
```

`main`'e her push'ta GitHub Actions imzasız bir Release derleyip
Releases'e ekliyor (bkz. `.github/workflows/release.yml`). CI runner'ında
sertifika olmadığı için bu derleme ad-hoc imzalı; App Group'a bağlı
widget senkronizasyonu o build'de çalışmaz.

## Diğer depolar

Proje üç ayrı depoya bölündü. Bu depo yalnızca macOS uygulamasını taşıyor.

| Depo | Ne |
| --- | --- |
| [mac_utils_website](https://github.com/Dadebay/mac_utils_website) | Tanıtım sitesi — Astro, mac-utils.web.app |
| [mac_utils_admin_panel](https://github.com/Dadebay/mac_utils_admin_panel) | Yönetim paneli ve Cloud Functions — mac-utils-admin.web.app |

Firebase yapılandırması (hosting, functions, Firestore kuralları) o iki
depoda; burada yok.
