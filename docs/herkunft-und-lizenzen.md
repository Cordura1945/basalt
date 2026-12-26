# Herkunft und Lizenzen

Alle Quellen sind auf Commits festgelegt: AOSP und GrapheneOS durch das signierte Manifest `2026121600`, der Rest in
[`manifests/basalt.xml`](../manifests/basalt.xml). Dieses Repository enthält keine Schlüssel, Passwörter oder ausführbaren Binärdateien.
Die einzige Binärdatei ist die selbst gezeichnete Startanimation.

| Teil | Herkunft | Lizenz | Anmerkung |
|---|---|---|---|
| Android | AOSP `android-17.0.0_r2` | überwiegend Apache 2.0 | |
| GrapheneOS-Änderungen und Apps | github.com/GrapheneOS | überwiegend MIT oder die Lizenz des Projekts | Im Lizenztext geprüft: hardened_malloc, AppStore, Auditor, Camera, PdfViewer, GmsCompat, SetupWizard2, Info, script |
| Vanadium | gitlab.com/grapheneos | Patches GPL 2.0, Chromium BSD und andere | Fertiges APK von GrapheneOS, kein eigener Build |
| Seedvault | GrapheneOS-Fork | Apache 2.0 | Nicht erneut geprüft |
| Gerätebaum, Qualcomm-HALs | github.com/LineageOS | Apache 2.0, BSD | |
| Kernel 4.14 | LineageOS, Xiaomi, Qualcomm, OpenELA | GPL 2.0 | Wer Images weitergibt, muss den Kernel-Quelltext mitliefern |
| Kernel-Patches 0001 bis 0049 | GrapheneOS (sm8150), AOSP (`dm-user`), eigene | GPL 2.0 | Autor und Herkunft stehen in jedem Patch |
| Kernel-Patches 0050 bis 0347 | kernel.org 4.19 und 5.10, OpenELA 5.4, Qualcomm direkt und über den LineageOS-Kernel für den SM8250 | GPL 2.0 | Zeile `Origin:` mit Commit in jedem Patch, [Liste](kernel-sicherheitskorrekturen.md) |
| Vendor-Dateien | github.com/TheMuppets | **proprietär**, Xiaomi und Qualcomm | siehe unten |
| Compiler für den Kernel | AOSP clang-r416183b (Spiegel bei LineageOS) | Apache 2.0 mit LLVM-Ausnahme | Fertige Binärdatei von Google |
| Skripte, Tests, Produktdefinition | Basalt | Apache 2.0 | |

## Proprietäre Dateien

Ohne sie laufen weder Grafik noch Kamera, WLAN, Ton oder Verschlüsselung. Es gibt keine quelloffenen Ersatzteile für Android auf diesem Gerät.

- Quelle ist laut `proprietary-files.txt` überwiegend die originale Firmware `V816.0.6.0.TKXMIXM` (HyperOS 1.0.6.0, global). Einzelne
  Dateien stammen aus Firmware anderer Geräte mit gleichem Chip oder Bauteil: marvel, vayu, sweet_k6a, nubia NX627J.
- TheMuppets ist eine Sammlung von Freiwilligen, nicht der Hersteller. **Mit der Originalfirmware verglichen habe ich die Dateien hier nicht.**
  Dafür ist `tools/verify_blobs.py` da: Es vergleicht sie mit einer selbst entpackten Xiaomi-Firmware. Das sollte vor dem ersten Build
  geschehen. Dateien, die LineageOS absichtlich ändert (`extract-files.py`), erscheinen dabei als abweichend.
- 306 Dateien, die ein WLAN-Tablet nicht braucht, entfernt `tools/trim_vendor.py`.
- Eine Weitergabe der fertigen ROM verbreitet diese Dateien mit. Dafür liegt **keine Erlaubnis** von Xiaomi oder Qualcomm vor. Für den eigenen
  Gebrauch bauen ist der sicherere Weg.

## Name

„GrapheneOS“ und sein Logo gehören dem GrapheneOS-Projekt. Name und Symbol sind im Einrichtungsassistenten, in der Startanimation und beim
Notfall-Passwort ersetzt, und der Assistent nennt Basalt ausdrücklich einen inoffiziellen Port. Der Name bleibt, wo er eine Tatsache beschreibt,
etwa bei „GrapheneOS server“ in den Netzwerkeinstellungen und in Paketnamen.
