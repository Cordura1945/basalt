# Herkunft und Lizenzen

Alle Quellen sind auf Commits festgelegt: AOSP und GrapheneOS durch das signierte Manifest `2026121600`, der Rest in
[`manifests/basalt.xml`](../manifests/basalt.xml). Dieses Repository enthält keine Schlüssel, Passwörter oder ausführbaren Binärdateien.
Die einzigen Binärdateien sind das Logo und die Startanimation in `device/basalt/nabu/media`. Beide stammen vom Projektinhaber.
`tools/make_bootanimation.py` macht die Animation aus dem Video (SHA-256 `fb77aa752ec4511221af542f01bff2d051b5e0f6c8662bf76641c714535ca196`,
nicht im Repository), mit dessen Bildern und Ton. Nur was oben und unten über das Video hinausragt, ist ergänzt.

| Teil | Herkunft | Lizenz | Anmerkung |
|---|---|---|---|
| Android | AOSP `android-17.0.0_r2` | überwiegend Apache 2.0 | |
| GrapheneOS-Änderungen und Apps | github.com/GrapheneOS | überwiegend MIT oder die Lizenz des Projekts | Im Lizenztext geprüft: hardened_malloc, AppStore, Auditor, Camera, PdfViewer, GmsCompat, SetupWizard2, Info, script |
| Vanadium | gitlab.com/grapheneos | Patches GPL 2.0, Chromium BSD und andere | Fertiges APK von GrapheneOS, kein eigener Build |
| Seedvault | GrapheneOS-Fork | Apache 2.0 | Nicht erneut geprüft |
| Gerätebaum, Qualcomm-HALs | github.com/LineageOS | Apache 2.0, BSD | |
| Änderungen an `tinycompress`, `libhardware`, Recovery | LineageOS, Qualcomm, AOSPA | wie das jeweilige Projekt (BSD, Apache 2.0) | Autor steht in jedem Patch |
| TinyXML | AOSP, letzter Stand bei github.com/LineageOS | zlib | Nicht mehr gepflegt. Nur für `libdpps.so` von Qualcomm, die damit Display-Einstellungen aus der geprüften Vendor-Partition liest |
| Kernel 4.14 | LineageOS, Xiaomi, Qualcomm, OpenELA | GPL 2.0 | Wer Images weitergibt, muss den Kernel-Quelltext mitliefern |
| Kernel-Patches | GrapheneOS (sm8150), AOSP (`dm-user`), eigene | GPL 2.0 | Autor und Herkunft stehen in jedem Patch |
| Vendor-Dateien | github.com/TheMuppets | **proprietär**, Xiaomi und Qualcomm | siehe unten |
| Compiler für den Kernel | AOSP clang-r416183b (Spiegel bei LineageOS) | Apache 2.0 mit LLVM-Ausnahme | Fertige Binärdatei von Google |
| Skripte, Tests, Produktdefinition | BasaltOS | Apache 2.0 | |

## Proprietäre Dateien

Ohne sie laufen weder Grafik noch Kamera, WLAN, Ton oder Verschlüsselung. Es gibt keine quelloffenen Ersatzteile für Android auf diesem Gerät.

- Quelle ist laut `proprietary-files.txt` überwiegend die originale Firmware `V816.0.6.0.TKXMIXM` (HyperOS 1.0.6.0, global). Einzelne
  Dateien stammen aus Firmware anderer Geräte mit gleichem Chip oder Bauteil: marvel, vayu, sweet_k6a, nubia NX627J.
- TheMuppets ist eine Sammlung von Freiwilligen, nicht der Hersteller. Am 29.12.2026 habe ich die Dateien
  mit `tools/verify_blobs.py` gegen Xiaomis Fastboot-Paket `OS1.0.6.0.TKXEUXM` (EEA) geprüft: 895 von 1018 sind byteweise gleich.
  Zu den übrigen 123:
  - 79 stammen laut Liste aus Firmware anderer Geräte: WLAN-Display (60), GNSS (13), UKW-Radio (3), Bluetooth (2), Display (1).
  - 16 ändert LineageOS absichtlich (`extract-files.py`), 2 heißen nur anders, 3 liegen in `product`, das nicht entpackt war.
  - 23 weichen ohne diese Gründe ab: Bausteine und Abstimmung der Kamera (12), Firmware für Grafik und IPA (9, Unterschied nur rund
    780 Bytes am Anfang) und 2 Konfigurationsdateien. Vermutlich kommen sie aus dem globalen Paket `TKXMIXM`, das die Liste als
    Quelle nennt. **Das ist noch nicht nachgeprüft.**
- 297 Dateien, die ein WLAN-Tablet nicht braucht, entfernt `tools/trim_vendor.py`.
- Eine Weitergabe der fertigen ROM verbreitet diese Dateien mit. Dafür liegt **keine Erlaubnis** von Xiaomi oder Qualcomm vor. Für den eigenen
  Gebrauch bauen ist der sicherere Weg.

## Name

„GrapheneOS“ und sein Logo gehören dem GrapheneOS-Projekt. Name und Symbol sind im Einrichtungsassistenten, in der Startanimation und beim
Notfall-Passwort ersetzt, und der Assistent nennt BasaltOS ausdrücklich einen inoffiziellen Port. Der Name bleibt, wo er eine Tatsache beschreibt,
etwa bei „GrapheneOS server“ in den Netzwerkeinstellungen und in Paketnamen.
