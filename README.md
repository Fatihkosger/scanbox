# Scanbox

A native, fast and simple IP scanner for macOS. *macOS için yerel, hızlı ve sade bir IP / ağ tarayıcı.*

![Platform](https://img.shields.io/badge/macOS-14%2B-blue) ![SwiftUI](https://img.shields.io/badge/SwiftUI-native-orange) ![Version](https://img.shields.io/badge/version-0.0.2-green)

**[English](#english) · [Türkçe](#türkçe)**

---

## English

### Features

- **Flexible targets:** `192.168.1.1-254`, `192.168.1.0/24`, `10.0.0.5`, `10.0.0.1-10.0.0.40`, `10.0.1-3.1-254`. Separate several groups with commas to scan them together.
- **Discovery without root:**
  - ICMP echo (unprivileged `SOCK_DGRAM` socket)
  - TCP connect probes (an RST reply also proves the host is up)
  - NetBIOS name queries
  - Kernel ARP table: phones that ignore ping are still found by their MAC address
- **Enrichment:**
  - Bonjour/mDNS services and device model
  - Model and manufacturer via SSDP/UPnP
  - Reverse DNS and mDNS names
  - HTTP page title and `Server` header
  - Manufacturer names from a bundled IEEE OUI database (no internet needed)
  - Private (randomized) MAC detection
- **Device type icons:** computer, laptop, phone, tablet, TV, printer, router, camera, NAS and IoT. The icon's screen is lit when the device is online and dark when it is unreachable.
- **Service links:** open services appear as chips under the IP address. HTTP/HTTPS open in the browser, SSH/Telnet in Terminal, SMB/AFP in Finder, VNC in Screen Sharing, RDP in Windows App. RTSP addresses are copied to the clipboard.
- **Normal scan:** about 200 well-known service ports.
- **Advanced scan:**
  - Custom port list (`22,80,8000-9000`)
  - Full port scan (1–65535)
  - ARP scan
- **Saved scans:** every scan is saved automatically. When you scan the same range again, devices that no longer answer are shown as *offline*.
- **Notes:** add a note to any device. Notes are tied to the device's MAC address and show up in later scans.
- **Excel export:** a real `.xlsx` file with a title row, filters and a frozen header.
- **Languages:** English and Turkish (Settings › Language).

### Installation

1. Download `Scanbox-x.y.z.dmg` from the [Releases](../../releases) page.
2. Open the DMG and drag **Scanbox** into **Applications**.
3. The app is ad-hoc signed (not signed with an Apple Developer ID). If macOS blocks it on first launch, click **System Settings › Privacy & Security › Open Anyway**. Or run this in Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Scanbox.app
   ```
4. On the first scan macOS asks for **Local Network** access. Click **Allow**. You can change this later in System Settings › Privacy & Security › Local Network.

### Development

Requirements: Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen generate          # generates Scanbox.xcodeproj
open Scanbox.xcodeproj
```

Tests and packaging:

```bash
xcodebuild -project Scanbox.xcodeproj -scheme Scanbox test
scripts/build-dmg.sh       # build/Scanbox-<version>.dmg
```

Diagnostic modes:

```bash
Scanbox.app/Contents/MacOS/Scanbox --scan 192.168.1.0/24          # command-line scan
Scanbox.app/Contents/MacOS/Scanbox --scan 192.168.1.0/24 --arp    # ARP only
Scanbox.app/Contents/MacOS/Scanbox --snapshot out.png --target 192.168.1.0/24 [--dark]
Scanbox.app/Contents/MacOS/Scanbox -autoScan YES                  # start a scan at launch
```

Updating the manufacturer database:

```bash
curl -L -o /tmp/oui.csv https://standards-oui.ieee.org/oui/oui.csv
python3 -I scripts/update-oui.py /tmp/oui.csv Scanbox/Resources/oui.tsv
```

### Project layout

| Folder | Contents |
| --- | --- |
| `Scanbox/Scanner` | Target parsing, ICMP/TCP/UDP probes, ARP, Bonjour, UPnP, HTTP, classifier, `ScanEngine` |
| `Scanbox/Model` | Device model and SwiftData records |
| `Scanbox/Views` | SwiftUI interface and device icons |
| `Scanbox/Export` | XLSX and ZIP writers |
| `scripts` | DMG, icon and OUI scripts |

### Releases

- **0.0.2:** Fixed a crash during scans.
- **0.0.1:** First release. Normal and advanced scans, ARP scan, saved scans, notes, Excel export, English/Turkish interface.

---

## Türkçe

### Özellikler

- **Esnek hedef girişi:** `192.168.1.1-254`, `192.168.1.0/24`, `10.0.0.5`, `10.0.0.1-10.0.0.40`, `10.0.1-3.1-254`. Birden fazla grubu virgülle ayırarak aynı anda tarayabilirsin.
- **Root gerektirmeyen keşif:**
  - ICMP echo (yetkisiz `SOCK_DGRAM` soketi)
  - TCP connect yoklaması (RST cevabı da cihazın açık olduğunu gösterir)
  - NetBIOS ad sorgusu
  - Kernel ARP tablosu: ping'e cevap vermeyen telefonlar da MAC adresiyle bulunur
- **Zenginleştirme:**
  - Bonjour/mDNS servisleri ve cihaz modeli
  - SSDP/UPnP ile model ve üretici bilgisi
  - Reverse DNS ve mDNS adları
  - HTTP başlığı ve `Server` bilgisi
  - Gömülü IEEE OUI veritabanından üretici adı (internet gerekmez)
  - Özel (rastgele) MAC tespiti
- **Cihaz türü simgeleri:** PC, laptop, telefon, tablet, TV, yazıcı, router, kamera, NAS ve IoT. Cihaz çevrimiçiyse simgenin ekranı açık, erişilemiyorsa kapalı görünür.
- **Servis bağlantıları:** IP'nin altında açık servisler etiket olarak görünür. HTTP/HTTPS tarayıcıda, SSH/Telnet terminalde, SMB/AFP Finder'da, VNC Ekran Paylaşımı'nda, RDP Windows App'te açılır. RTSP adresi panoya kopyalanır.
- **Normal tarama:** Yaklaşık 200 bilinen servis portu.
- **Gelişmiş tarama:**
  - Özel port listesi (`22,80,8000-9000`)
  - Tam port taraması (1–65535)
  - ARP taraması
- **Kayıtlı taramalar:** Her tarama otomatik kaydedilir. Aynı aralık tekrar tarandığında artık cevap vermeyen cihazlar *çevrimdışı* olarak gösterilir.
- **Notlar:** Her cihaza not yazılabilir. Not, cihazın MAC adresine bağlıdır, sonraki taramalarda da görünür.
- **Excel çıktısı:** Gerçek `.xlsx` dosyası; başlık satırı, filtre ve sabit başlık içerir.
- **Dil:** Türkçe ve İngilizce arayüz (Ayarlar › Dil).

### Kurulum

1. [Releases](../../releases) sayfasından `Scanbox-x.y.z.dmg` dosyasını indir.
2. DMG'yi aç, **Scanbox**'ı **Applications** klasörüne sürükle.
3. Uygulama ad-hoc imzalıdır (Apple Developer ID ile imzalı değil). İlk açılışta macOS uyarı verirse **Sistem Ayarları › Gizlilik ve Güvenlik › Yine de Aç**'a tıkla. Alternatif olarak Terminal'de:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Scanbox.app
   ```
4. İlk taramada macOS **Yerel Ağ** izni ister. **İzin Ver** demen gerekir. Bu izni sonradan Sistem Ayarları › Gizlilik ve Güvenlik › Yerel Ağ bölümünden değiştirebilirsin.

### Geliştirme

Gereksinimler: Xcode 16+ ve [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen generate          # Scanbox.xcodeproj üretir
open Scanbox.xcodeproj
```

Test ve paketleme:

```bash
xcodebuild -project Scanbox.xcodeproj -scheme Scanbox test
scripts/build-dmg.sh       # build/Scanbox-<sürüm>.dmg
```

Tanılama modları:

```bash
Scanbox.app/Contents/MacOS/Scanbox --scan 192.168.1.0/24          # komut satırı taraması
Scanbox.app/Contents/MacOS/Scanbox --scan 192.168.1.0/24 --arp    # sadece ARP
Scanbox.app/Contents/MacOS/Scanbox --snapshot out.png --target 192.168.1.0/24 [--dark]
Scanbox.app/Contents/MacOS/Scanbox -autoScan YES                  # açılışta taramayı başlatır
```

Üretici veritabanını güncellemek için:

```bash
curl -L -o /tmp/oui.csv https://standards-oui.ieee.org/oui/oui.csv
python3 -I scripts/update-oui.py /tmp/oui.csv Scanbox/Resources/oui.tsv
```

### Proje yapısı

| Klasör | İçerik |
| --- | --- |
| `Scanbox/Scanner` | Hedef çözümleme, ICMP/TCP/UDP yoklamaları, ARP, Bonjour, UPnP, HTTP, sınıflandırıcı, `ScanEngine` |
| `Scanbox/Model` | Cihaz modeli ve SwiftData kayıtları |
| `Scanbox/Views` | SwiftUI arayüzü ve cihaz simgeleri |
| `Scanbox/Export` | XLSX ve ZIP yazıcı |
| `scripts` | DMG, ikon ve OUI betikleri |

### Sürümler

- **0.0.2:** Tarama sırasında uygulamanın çökmesi düzeltildi.
- **0.0.1:** İlk sürüm. Normal ve gelişmiş tarama, ARP taraması, kayıtlı taramalar, notlar, Excel çıktısı, Türkçe/İngilizce arayüz.
