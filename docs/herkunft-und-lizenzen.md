# Herkunft und Lizenzen

Alle Quellen sind auf Commits festgelegt: AOSP und GrapheneOS durch das signierte Manifest `2026121600`, der Rest in
[`manifests/basalt.xml`](../manifests/basalt.xml). Dieses Repository enthält keine Schlüssel, Passwörter oder ausführbaren Binärdateien.
Binärdateien sind nur Bilder, zwei Schriftarten und die Startanimation:

- Logo und Startanimation in `device/basalt/nabu/media` stammen vom Projektinhaber.
- Hintergrundbild und App-Symbole in `device/basalt/look` sind für BasaltOS neu gezeichnet. `tools/look/wallpaper.py`
  berechnet die beiden Farbverläufe des Hintergrunds nach einer Vorlage des Projektinhabers, die Symbole sind Vektorgrafiken als Text, auch die für F-Droid, Mullvad VPN, SimpleX und Tuta. Es sind keine Bilder, Symbole oder Schriften von Apple oder GrapheneOS darin.
- Die Schriftart Hanken Grotesk in `device/basalt/look/fonts` ist unverändert aus github.com/google/fonts, Commit
  `d50d12f162efc7bde4ce60f64b03949c56c9f317`, Ordner `ofl/hankengrotesk`. SHA-256:
  `813b3f8fa0965405669a89b38e51bbefd95eef6b8e20d1cb2d8c10cce062662f` (`HankenGrotesk.ttf`),
  `ae5731726ff75301a3cb63f2e98d1babc77d55ab09fb8e229ca75f5bd46fbe32` (`HankenGrotesk-Italic.ttf`).
- Die Schriftart Fredoka für die großen Uhren ist unverändert aus demselben Commit, Ordner `ofl/fredoka`. SHA-256:
  `2ba02e68b152868aef9ba28e24b3648c7d457fe6f25c761f2c2c53fb61a73fc8` (`Fredoka.ttf`).

`tools/make_bootanimation.py` macht die Animation aus dem Video (SHA-256 `fb77aa752ec4511221af542f01bff2d051b5e0f6c8662bf76641c714535ca196`,
nicht im Repository), mit dessen Bildern und Ton. Nur was oben und unten über das Video hinausragt, ist ergänzt.

| Teil | Herkunft | Lizenz | Anmerkung |
|---|---|---|---|
| Android | AOSP `android-17.0.0_r2` | überwiegend Apache 2.0 | |
| GrapheneOS-Änderungen und Apps | github.com/GrapheneOS | überwiegend MIT oder die Lizenz des Projekts | Im Lizenztext geprüft: hardened_malloc, AppStore, Auditor, Camera, PdfViewer, GmsCompat, SetupWizard2, Info, script |
| Vanadium | gitlab.com/grapheneos | Patches GPL 2.0, Chromium BSD und andere | Fertiges APK von GrapheneOS, kein eigener Build |
| F-Droid, Mullvad VPN, SimpleX Chat, Tuta | f-droid.org, dort aus dem Quellcode gebaut und signiert | GPL 3.0, SimpleX Chat AGPL 3.0 | Fertige APKs, nicht im Repository. `scripts/fetch-apps.sh` lädt sie und prüft die Prüfsummen in `device/basalt/apps/apps.lock` |
| Einmal-Nachricht | Eigener Code in `device/basalt/note` | wie dieses Projekt | Spricht das Format von [Cryptgeon](https://github.com/cupcakearmy/cryptgeon) (MIT), enthält aber keinen Code daraus. Serveradresse: `server` in `res/values/strings.xml` |
| Seedvault | GrapheneOS-Fork | Apache 2.0 | Nicht erneut geprüft |
| Gerätebaum, Qualcomm-HALs | github.com/LineageOS | Apache 2.0, BSD | |
| Änderungen an `tinycompress`, `libhardware`, Recovery | LineageOS, Qualcomm, AOSPA | wie das jeweilige Projekt (BSD, Apache 2.0) | Autor steht in jedem Patch |
| TinyXML | AOSP, letzter Stand bei github.com/LineageOS | zlib | Nicht mehr gepflegt. Nur für `libdpps.so` von Qualcomm, die damit Display-Einstellungen aus der geprüften Vendor-Partition liest |
| Kernel 4.14 | LineageOS, Xiaomi, Qualcomm, OpenELA | GPL 2.0 | Wer Images weitergibt, muss den Kernel-Quelltext mitliefern |
| Kernel-Patches 0001 bis 0049 | GrapheneOS (sm8150), AOSP (`dm-user`), eigene | GPL 2.0 | Autor und Herkunft stehen in jedem Patch |
| Kernel-Patches 0050 bis 0347 | kernel.org 4.19 und 5.10, OpenELA 5.4, Qualcomm direkt und über den LineageOS-Kernel für den SM8250 | GPL 2.0 | Zeile `Origin:` mit Commit in jedem Patch, [Liste](kernel-sicherheitskorrekturen.md) |
| Vendor-Dateien | github.com/TheMuppets | **proprietär**, Xiaomi und Qualcomm | siehe unten |
| Compiler für den Kernel | AOSP clang-r416183b (Spiegel bei LineageOS) | Apache 2.0 mit LLVM-Ausnahme | Fertige Binärdatei von Google |
| Schriftarten Hanken Grotesk und Fredoka | github.com/google/fonts | SIL Open Font License 1.1 | Lizenztexte in `device/basalt/look/fonts/OFL.txt` und `OFL-Fredoka.txt` |
| Wetter | Eigener Code in `device/basalt/weather` | wie dieses Projekt | Daten von [Open-Meteo](https://open-meteo.com/) (CC BY 4.0, Quelle steht im Fenster der App). Der kostenlose Zugang gilt nur für nicht kommerzielle Nutzung. Vor einer Veröffentlichung von BasaltOS neu prüfen |
| Aussehen (`device/basalt/look`), Skripte, Tests, Produktdefinition | BasaltOS | Apache 2.0 | |
| BasaltRecovery | ChatGPT, Paket „Basalt-Labor 03“, Touch angelehnt an LineageOS, Korrekturen und Meldungsseite von Claude; Beschriftung mit Inter gezeichnet | Apache 2.0, Inter: SIL OFL 1.1 (`recovery_ui/basalt/Inter-OFL.txt`) | `tools/recovery/labels.cjs` erzeugt `assets.inc`, die Schrift selbst liegt nicht im Repository |
| Bild und Zeichenroutine des Startmenüs | ChatGPT, Paket „Basalt-Labor 02“; Schriftzug „Windows 11“ gezeichnet mit Inter | Apache 2.0, Inter: SIL OFL 1.1 | `bootmenu/artwork/pack.cjs` erzeugt `br_frames.h`. Name und Logo von Windows gehören Microsoft, vor einer Veröffentlichung der ROM klären |

## Proprietäre Dateien

Ohne sie laufen weder Grafik noch Kamera, WLAN, Ton oder Verschlüsselung. Es gibt keine quelloffenen Ersatzteile für Android auf diesem Gerät.

- Quelle ist laut `proprietary-files.txt` überwiegend die originale Firmware `V816.0.6.0.TKXMIXM` (HyperOS 1.0.6.0, global). Einzelne
  Dateien stammen aus Firmware anderer Geräte mit gleichem Chip oder Bauteil: marvel, vayu, sweet_k6a, nubia NX627J.
- TheMuppets ist eine Sammlung von Freiwilligen, nicht der Hersteller. Am 29.12.2026 habe ich die Dateien
  mit `tools/verify_blobs.py` gegen Xiaomis Fastboot-Pakete `OS1.0.6.0` für Europa (TKXEUXM) und global (TKXMIXM) geprüft:
  - 920 von 1018 sind byteweise gleich mit einem der beiden Pakete.
  - 79 stammen laut Liste aus Firmware anderer Geräte: WLAN-Display (60), GNSS (13), UKW-Radio (3), Bluetooth (2), Display (1).
    **Mit deren Firmware sind sie nicht verglichen.**
  - 19 ändert LineageOS absichtlich (`extract-files.py`, `FIX_XML`, `FIX_SONAME`), etwa Startdateien, Widevine und Teile der Kamera.
- 297 Dateien, die ein WLAN-Tablet nicht braucht, entfernt `tools/trim_vendor.py`.
- Eine Weitergabe der fertigen ROM verbreitet diese Dateien mit. Dafür liegt **keine Erlaubnis** von Xiaomi oder Qualcomm vor. Für den eigenen
  Gebrauch bauen ist der sicherere Weg.

## Name

„GrapheneOS“ und sein Logo gehören dem GrapheneOS-Projekt. Name und Symbol sind im Einrichtungsassistenten, in der Startanimation und beim
Notfall-Passwort ersetzt, und der Assistent nennt BasaltOS ausdrücklich einen inoffiziellen Port. Der Name bleibt, wo er eine Tatsache beschreibt,
etwa bei „GrapheneOS server“ in den Netzwerkeinstellungen und in Paketnamen.
