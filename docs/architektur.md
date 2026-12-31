# Entscheidung zur Basis

**Entschieden:** GrapheneOS-Quellbaum als Basis, dazu der LineageOS-Gerätebaum für nabu und wenige Patches für ältere Hardware.

## Vergleich

| | GrapheneOS-Baum + nabu | LineageOS nabu + GrapheneOS-Patches |
|---|---|---|
| Umfang der Übertragung | 33 Patches außerhalb des Kernels, 49 im Kernel, dazu 298 übernommene Sicherheitskorrekturen | Allein `frameworks/base` hat bei GrapheneOS 552 eigene Commits, die auf 426 eigene von LineageOS treffen. Über alle Projekte mehr als 800 |
| Monatliche Updates | GrapheneOS-Tag wechseln, Patches erneut anwenden | Jede Sicherheitsfunktion bei jedem Update neu zusammenführen |
| Fehlerfolgen | Fällt als Gerätefehler auf | Fällt eventuell nicht auf: Eine Schutzfunktion fehlt still |
| Risiko | LineageOS testet nabu auf `android-17.0.0_r1`, dieser Port nutzt `r2` (QPR2) | Hardware sofort erprobt |

Ausschlaggebend ist die dritte Zeile. Fehler an der Hardware sieht man beim Testen, eine verlorene Schutzfunktion nicht. Version `2026121600` ist
gewählt, weil GrapheneOS nur seinen neuesten Zweig mit Sicherheitsupdates versorgt.

## Was angepasst wurde

| Bereich | Änderung | Grund |
|---|---|---|
| Kernel | 49 Patches: Härtung aus dem früheren GrapheneOS-Kernel für denselben Chip (Pixel 4), SELinux-Erweiterungen, USB-Sperre, `dm-user`, `MADV_DONTNEED_LOCKED`, 48-Bit-Adressraum. Dazu 298 [Sicherheitskorrekturen](kernel-sicherheitskorrekturen.md) aus neueren Kerneln | GrapheneOS setzt diese Schnittstellen voraus |
| `system/core` | `schedtune` wieder aufgenommen | Kernel 4.14 kennt `uclamp` nicht |
| `system/bpf`, `Connectivity` | Kernelversion für BPF-Programme einstellbar | Android 17 verlangt neuere Kernel |
| `system/vold`, `system/security`, `hardware/interfaces` | Hardwaregebundene Schlüssel für Keymaster 4.0 | sonst keine Verschlüsselung |
| `libion`, `libdmabufheap` | ION-Speicher | alte Qualcomm-HALs |
| `dng_sdk`, `libjxl`, `google-highway`, `skia`, `XMP-Toolkit-SDK` | Bibliotheken auch für die Vendor-Partition | eine Kameradatei von Xiaomi braucht `libdng_sdk` |
| `bootable/recovery` | Qualcomm-Displaytreiber | sonst bleibt die Recovery dunkel |
| `bootable/recovery` | Oberfläche BasaltRecovery (`recovery_ui/basalt`) mit Touch, ein Rechenfehler im Querformat behoben | Bedienung auf Deutsch. Paketprüfung, ADB, Installation, Löschen und alle Rückfragen sind unverändert. Lässt sich die Oberfläche nicht zeichnen, erscheint das Originalmenü |
| `frameworks/base` | USB-Sperre auch für HIDL-USB-HAL | Das Original wirft hier einen Fehler im Systemdienst |
| `build/make` | Namespaces im BoardConfig, Info-App entfernt | Qualcomm-Baum, eigener Name |
| `build/soong` | Pfade in `PRODUCT_COPY_FILES` werden genau verglichen | sonst bricht der Build bei `vendor/firmware_mnt` ab |
| `SetupWizard2`, `Settings` | Eigener Name, keine Aufforderung zum Sperren | Eigenes Projekt, Schutz vor einem unbrauchbaren Tablet |
| Gerätebaum | Verified Boot eingeschaltet, Telefonfunktionen und LineageOS-Apps entfernt, Rechte verschärft, Updates über `dm-user` | Sicherheitsmodell von GrapheneOS |

Das Produkt heißt im Build `nabu`, weil die Release-Skripte von GrapheneOS gleiche Namen für Produkt und Gerät verlangen.

## Wiederholbarkeit

Alle Quellen sind Commits, die Patches werden mit festen Metadaten angewendet, damit überall dieselben Commit-IDs entstehen.
Zeitstempel, Benutzer- und Rechnername sind fest. Das Kernel-Image hängt zusätzlich nur vom Modulschlüssel ab. Ob zwei Builds
bitgleich werden, ist weder für den Kernel noch für die ROM durch einen zweiten Durchlauf bestätigt.
