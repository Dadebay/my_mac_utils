# GlassDo Sunucular

## Yerel işlevler

GlassDo ana penceresindeki **Sunucular** sayfası sunucu kayıtlarını arar, ekler,
düzenler ve siler. Aynı pencerede birden fazla SSH veya etkileşimli SFTP oturumu
açılabilir. Bağlantılar macOS'un `/usr/bin/ssh` ve `/usr/bin/sftp` araçlarıyla,
terminal görünümü SwiftTerm ile çalışır. SSH agent yönlendirme ve yerel, uzak,
dinamik port yönlendirme ayarları bağlantı argümanlarına eklenir.

Sunucu parolaları, özel anahtarlar ve anahtar parolaları macOS Keychain'de saklanır. Kullanıcı
SSH/SFTP parola istemini gördüğünde sunucu menüsünden ilgili parolayı açık oturuma
gönderebilir; parola panoya konmaz. İçe aktarılan özel anahtar, SSH başlarken `0600` izinli geçici
dosyaya yazılır ve oturum kapanınca silinir. Açılışta önceki çökmelerden kalan
geçici anahtar dosyaları temizlenir. Bilinen sunucu anahtarları ayrı
`known_hosts` dosyasında tutulur; SSH sunucu anahtarı doğrulaması kapatılmaz.

Komut parçacıkları kaydedilebilir ve kullanıcının seçtiği açık oturuma
gönderilebilir. Termius'tan gelen komut geçmişi ve ham oturum günlükleri
CryptoKit AES-GCM ile şifrelenerek saklanır; geçmiş uygulamada aranabilir.

## Termius aktarımı

`scripts/prepare_termius_import.py` Termius'un yerel IndexedDB verisini
okur; kaynağı değiştirmez. `termius-export` kütüphanesinin şifre çözme ve veri
normalleştirme kodunu kullanır. Bu bağımlılığın kaynak kodu ve sürümü
dağıtım öncesi gözden geçirilmelidir. Betik sunucuları, parolaları, özel
anahtarları, bilinen sunucu anahtarlarını, komut geçmişini ve oturum günlüklerini
GlassDo'nun tek seferlik aktarım dosyasına hazırlar.

Aktarım dosyası `~/Library/Application Support/GlassDo/Remote/pending-import.json`
yolunda `0600` izinli tutulur. GlassDo'da Sunucular sayfası açılınca parolalar ve
özel anahtarlar Keychain'e, geçmiş ve günlükler şifreli arşive alınır; başarılı
aktarımdan hemen sonra geçici dosya silinir. Termius verileri yerinde kalır.

## Şu anki sınırlar

Bu sürüm Termius'un tüm ürün özellikleriyle eşdeğer değildir. SFTP etkileşimli
komut satırıdır; grafik dosya tarayıcısı yoktur. Kayıtlı parola SSH girişine
otomatik yazılmaz; kullanıcı istemi gördüğünde göndermeyi onaylar. Kişisel bulut senkronizasyonu, ekip kasaları, Telnet, Mosh,
seri bağlantı, terminal paylaşımı, otomatik tamamlama ve çalışma alanı geri
yükleme henüz yoktur. Termius'a özgü uygulama ayarları aktarılmaz. Ham oturum
günlükleri kayıpsız saklanır ancak henüz uygulamada oynatılamaz.
