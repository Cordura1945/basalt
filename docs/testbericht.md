# Testbericht

Stand 1. Januar 2027. Kernel, Regeln und Skripte sind in einem Cloud-Container geprüft, die ganze ROM hat ein Mietserver mit 4 Kernen
und 32 GB RAM gebaut.

## Zusammenfassung

| Bereich | Ergebnis |
|---|---|
| Kernel für das Tablet | baut vollständig mit dem ausgelieferten Skript |
| Kernel in der virtuellen Maschine | startet, 28 von 28 Prüfungen bestanden. 17 neue Prüfungen vom 1. Januar 2027 sind mit dem Kernel der ROM ebenfalls bestanden |
| SELinux-Regeln | kompilieren für `user` und `userdebug` ohne verletztes Verbot |
| Produktkonfiguration | wird fehlerfrei ausgewertet |
| Android selbst (Userspace, Apps, HALs) | baut vollständig als `userdebug` und als `user` |
| Signieren, Update-Paket, Verified Boot | mit Wegwerf-Schlüsseln durchgespielt, 8 Partitionen geprüft |
| Notfall-PIN | geänderter Code auf dem Computer geprüft, **auf dem Tablet ungetestet** |
| Alles auf dem Tablet | **noch nicht gelaufen**, der erste Startversuch am 1. Januar 2027 endete in FASTBOOT, siehe [unten](#gefundene-und-behobene-fehler) |

## Vollständige Builds

| Build | Commit | Variante | Zweck |
|---|---|---|---|
| 2026122901 | `2ea6c0d` | `userdebug` | Sicherung der Partitionen und erster Start |
| 2026122902 | `ebe5285` | `user` | abgelöst von 2027010100 |
| 2026123100 | `3a69091` | `user` | abgelöst von 2027010100, mit neuem Aussehen, Apps, 298 Kernel-Korrekturen und korrigierter Notfall-PIN |
| 2027010100 | `ddb24f4` | `user` | Alltag, wie 2026123100, dazu Korrekturen am Aussehen aus dem Emulator-Test |

Die Builds 2026123100 und 2027010100 liefen ohne Fehler durch. Signiert mit Einmal-Schlüsseln, die danach gelöscht wurden: 8 Partitionen mit `verify_release.py` und getrennt
mit `avbtool` geprüft, die Images stimmen byteweise mit dem Update-Paket überein, und dessen Signatur passt zum Zertifikat in der Recovery. Die Apps aus
F-Droid behalten ihre ursprüngliche Signatur und sind byteweise gleich mit `apps.lock`. Auch 2026122901 ist so signiert.

Alle vier Builds passen so, wie sie gebaut wurden, **nicht in den Speicher von Xiaomis Bootloader** und starten nicht. 2026122901 und 2027010100
werden deshalb mit `gzip` statt LZ4 für die Ramdisk neu signiert, der übrige Inhalt bleibt gleich. Neue Builds verwenden es von selbst.

Die ersten beiden Builds haben außerdem die folgenden Prüfungen bestanden. Der Build 2026122900 davor hat noch Fehler und darf **nicht installiert
werden**: Ihm fehlen Programme für WLAN und Sensoren, siehe [unten](#gefundene-und-behobene-fehler). Geprüft an den fertigen Dateien:

| Prüfung | Ergebnis |
|---|---|
| Schnittstellen zwischen System und Vendor (`check_target_files_vintf`) | passen |
| 1043 Programme und Bibliotheken in `vendor` und `odm`: benötigte Bibliotheken und Symbole | vollständig, offen sind nur vier Dateien für den Signalprozessor, die er selbst auflöst |
| Programme hinter den Diensten in den Startdateien (217 in `userdebug`, 215 in `user`) | alle benötigten sind da, im Build davor fehlten vier |
| Buildnummer | in allen Partitionen und in `vbmeta` gleich |
| Archiv gehört zum Build: Nummer, Variante und Prozessorprogramme (`tools/check_target_files.py`) | stimmt |
| Nur `user`: `ro.debuggable=0`, `ro.force.debuggable=0`, `ro.secure=1`, `ro.adb.secure=1` | in allen Partitionen, die sie setzen |
| Nur `user`: weggefallene Dateien gegenüber `userdebug` | 75 Einträge, fast nur Werkzeuge und Test-Apps für Entwickler, darunter `su`. Kein Dienst verweist auf eine davon |
| SELinux-Regeln aus allen Partitionen zusammen | kompilieren, Prüfsummen der vorkompilierten Fassung stimmen |
| `release.sh` mit Wegwerf-Schlüsseln (mit Build 2026122900) | läuft in 22 Minuten mit 4 Kernen durch, Verified Boot über 8 Partitionen bestätigt |

## Kernel

- Gebaut mit clang r416183b, LTO, CFI und Shadow Call Stack. Quelle ist LineageOS `2f6fa004a57d` mit 347 Patches: 49 für die
  Basalt-Funktionen und 298 [Sicherheitskorrekturen](kernel-sicherheitskorrekturen.md).
- 318 geforderte Optionen geprüft, keine Abweichung (Android-Vorgaben für 4.14 und eigene Härtung).
- Das nabu-Overlay lässt sich auf alle vier Gerätebeschreibungen des SM8150 anwenden.
- `Image`, SHA-256 `8fceeea6bce35726a31c368507dc530f06768fe0a8f7de3cd281ddd508ed2c47` (mit dem Modulschlüssel dieses Test-Builds).
- `dtbo.img`, SHA-256 `1ce42b442eb9d5e53262c7bf2fdbeb69a73bbdaf5880c70ef334ac13e2615e08`. Sie und die vier `dtb`-Dateien waren in zwei Builds aus
  verschiedenen Verzeichnissen identisch.

### In QEMU ausgeführt

Der Test-Kernel hat denselben Quellcode und dieselben Härtungsoptionen, aber andere Treiber sowie weder LTO noch CFI. Er sagt nichts
über Display, WLAN oder andere Teile des Tablets. Die 28 Prüfungen wurden mit den Sicherheitskorrekturen wiederholt. Sie prüfen nicht jede einzelne
Korrektur.

| Prüfung | Ergebnis |
|---|---|
| Fünf `sysctl`-Werte (Speicher-Zufall, BPF-Härtung, Terminal-Treiber, USB) | bestanden |
| 48-Bit-Adressraum, 64 TiB reservierbar | bestanden |
| `MADV_DONTNEED_LOCKED`, auch bei gesperrten Seiten | bestanden, nach Korrektur |
| hardened_malloc mit GrapheneOS-Einstellungen: normaler Betrieb | bestanden, nach Korrektur |
| hardened_malloc bricht ab bei doppelter Freigabe, Schreiben nach Freigabe, Überlauf | bestanden |
| `dm-user`: 1 MiB vom Userspace bereitgestellt und richtig gelesen | bestanden |
| `deny_new_usb2`: neue USB-Tastatur wird abgelehnt und danach wieder angenommen | bestanden |
| Vollständige BasaltOS-Policy lädt, Enforcing-Modus | bestanden |
| Verbot von dynamischem Code und von `ptrace` pro App, App kann ihr Verbot nicht aufheben, unbekannte Flags abgelehnt | bestanden |

## Notfall-PIN

**Nichts davon lief auf dem Tablet oder in einem vollständigen Android.** Keymaster und Android-Dienste sind nachgebildet.

| Prüfung | Ergebnis |
|---|---|
| `KeyStorage.cpp` und `secdiscard.cpp` aus `vold` auf einem ext4-Abbild: Nach dem Überschreiben sind beide Schlüsseldateien auf dem Blockgerät nicht mehr zu finden (Gegenprobe davor: vorhanden) | bestanden |
| Schlüssel danach unlesbar, obwohl das nachgebildete Keymaster jeden Löschauftrag ignoriert. Eine der beiden Dateien wiederherzustellen reicht nicht | bestanden |
| Überschreiben kommt ohne Keymaster aus, auch wenn `secdiscard` ausfällt. Eine fehlende Datei wird als Fehler gemeldet | bestanden |
| Das ursprüngliche Löschen (`destroyKey`) funktioniert danach unverändert | bestanden |
| `DuressWipe` und `ExtendedWipeWithoutReboot`, 6 Abläufe: normal, Überschreiben scheitert oder hängt, Keymaster meldet Fehler oder hängt | bestanden |
| Bekannte Grenze, im Test festgehalten: Eine vorher gezogene Kopie beider Dateien funktioniert mit so einem Keymaster weiter | wie erwartet |

Beim ersten Lauf der Java-Abläufe scheiterten 3 von 6. Ursache war der Test: Alle Abläufe teilten sich einen Prozess, und Abschalt-Timer
früherer Abläufe störten spätere. Seitdem läuft jeder in einem eigenen Prozess.

Im Build 2026123100 übersetzt, aber nie ausgeführt: die Änderungen in `MetadataCrypt.cpp`, `VoldNativeService.cpp`, `IVold.aidl` und
`RecoverySystemService.java`. Die SELinux-Regeln wurden dafür nicht geändert: `vold` darf diese Dateien und das Blockgerät schon beschreiben.

## Gefundene und behobene Fehler

| Fehler | Folge | Behebung |
|---|---|---|
| hardened_malloc ruft `MADV_DONTNEED_LOCKED` auf, das es erst ab Kernel 5.18 gibt | **Jeder Prozess wäre kurz nach dem Start abgestürzt, das Tablet hätte nie gebootet** | Funktion in Kernel 4.14 ergänzt, Test hinzugefügt |
| USB-Sperre warf bei älteren USB-HALs einen Fehler in `system_server` | Absturz des Systems beim Sperren | Patch in `frameworks/base` |
| Einrichtungsassistent forderte zum Sperren des Bootloaders auf | Tablet möglicherweise unbrauchbar | Seite ersetzt |
| `PRODUCT_SOONG_NAMESPACES` im Qualcomm-Baum schreibgeschützt | Build bricht ab | Patch in `build/make` |
| Zufälliger Modulschlüssel und absolute Pfade im Kernel | Image nicht wiederholbar | Fester Schlüssel, Pfade entfernt |
| `generate-keys.sh` verschlüsselte die Signaturschlüssel mit leerer statt mit der eingegebenen Passphrase | **Wer die Dateien hat, hätte Updates signieren können** | Reihenfolge der Zuweisungen korrigiert, Test hinzugefügt |
| `build.sh`, `generate-keys.sh`, `google-start.sh` und `release.sh` nicht als ausführbar gespeichert | Befehle aus der Anleitung und der Build auf dem Mietserver brechen ab | Dateirechte gesetzt, wird geprüft |
| Verweise auf Bausteine, die nur LineageOS hat (`external/nos`, `libtinyxml`, `libqspa`, `libgui_vendor`), und ein doppelt vergebener Modulname | Build bricht nach dem Download ab | Unbenutzte Teile entfernt, `libtinyxml` ergänzt |
| Eigenheiten des LineageOS-Buildsystems (Modultyp `mkdir`, Eigenschaft `export_cflags`, für alle sichtbare Namespaces), doppelte Protobuf-Namen, Bibliotheken ohne Vendor-Variante | Build bricht beim Auswerten der Bauanleitungen ab (auf dem Mietserver gefunden) | Umgebaut, unbenutzte Teile von `hardware/lineage/compat` entfernt |
| `trim_vendor.py` hielt die gleichnamige Bibliothek in `system_ext` für die in `vendor` | **Der Bluetooth-Dienst hätte nie gestartet** | Prüfung trennt die beiden Seiten, `vendor.qti.hardware.fm@1.0.so` bleibt erhalten |
| Ein Abbruch mitten in `repo sync` hinterließ Sperrdateien und fehlende Dateien | Neuer Anlauf bricht ab oder baut mit unvollständigen Quellen | `sync.sh` räumt vorher auf, mit harten Abbrüchen getestet |
| `check-host.sh` verlangte auch bei schon geladenen Quellen 400 GB freien Platz | Jeder neue Anlauf mit geändertem Quellcode wäre abgebrochen | Grenze hängt jetzt davon ab, ob die Quellen da sind |
| `backup-partitions.sh` hielt leere und abgeschnittene Kopien für gut und übersah einen Verbindungsabbruch | **Installation ohne brauchbare Sicherung von `persist`** | Größe jeder Kopie wird geprüft, zwei Partitionslisten werden verglichen, `COMPLETE` nur bei vollständiger Sicherung |
| `release.sh` löschte den alten `publish`-Ordner, bevor die neuen Images geprüft waren | Abgelehnte Images lagen im Ausgabeordner | Ordner wird erst nach bestandener Prüfung ersetzt und bei einem Fehler beim Umbenennen wiederhergestellt |
| `build.sh` gab zwei Builds eines Tages dieselbe Nummer | `user` überschreibt `userdebug` | Nächste freie Nummer, vorhandene werden nie überschrieben, nur ein Build gleichzeitig pro Quellbaum |
| `azure-start.sh` meldete einen fertigen Build als abgebrochen | Unnötige Fehlersuche und neue Anläufe | Meldung über die Kosten wird übergangen, fertiger Build erkannt |
| `azure-start.sh` verweigerte ohne Ausgabenlimit auch `pause` und `delete` | Server lässt sich gerade dann nicht anhalten, wenn er echtes Geld kostet | Limit wird nur vor dem Starten geprüft |
| Android 17 spielt den Ton der Startanimation nie: `bootanimation` startet vor dem Audiodienst, darf ihn laut SELinux nicht suchen, und `audioserver` lehnt Programme ohne App-Paket ab | Startanimation bliebe stumm | Warten auf den Audiodienst, eine Regel zum Suchen des Dienstes, fester Name für die Kennung `graphics` |
| Kernel-Header unverändert an Android übergeben | Rund 200 Dateien aus Display, Audio und Bootsteuerung ließen sich nicht übersetzen | `build-kernel.sh` bereinigt die Namen, die mit der C-Bibliothek von Android kollidieren, und prüft das Ergebnis |
| WLAN-Teil von Qualcomm passt nicht zu `wpa_supplicant` aus Android 17 QPR2 | `hostapd` und `wpa_supplicant` lassen sich nicht bauen | Aufrufe wie im AOSP-Gegenstück für neuere Chips angepasst |
| Angepasste Teile von `tinycompress`, `libhardware` und der Recovery fehlten | Audio-HAL und Recovery lassen sich nicht bauen | Änderungen von LineageOS übernommen |
| `file_contexts` nannte einen SELinux-Typ für Infrarot, den es im Baum nicht gibt | Build bricht ab | Einträge entfernt, das Pad 5 WiFi nutzt sie nicht |
| Audio-HAL von Qualcomm legte in jeder Datei eine eigene, leere Tabelle `use_case_table` an | Bibliothek lässt sich nicht verlinken | Nur noch in der Kopfdatei angekündigt, hier probeweise verlinkt |
| `trim_vendor.py` entfernte mit den Mobilfunk-Programmen auch `qrtr-ns`, `pd-mapper`, `rmt_storage` und `tftp_server`. Das WLAN läuft auf dem Modem-Prozessor, und alle Zusatzprozessoren werden darüber angesprochen | **WLAN und Sensoren hätten nie funktioniert, Ton und Bluetooth wahrscheinlich auch nicht.** Der Build 2026122900 enthält diesen Fehler noch | Programme bleiben erhalten. Neue Prüfung: Kein entferntes Programm darf noch in einer Startdatei stehen, außer es ist als unnötig eingetragen |
| Android baut Versionsdateien nicht neu, wenn sich nur die Buildnummer ändert | `vendor` trug die Nummer und den Fingerabdruck vom Vortag | `build.sh` entfernt alte Versionsdateien und `check_target_files.py` prüft am Ende Nummer und Fingerabdruck jeder Partition |
| Der erste Vergleich der Buildnummern in `build.sh` übersah fehlende und beschädigte Versionsdateien und einen alten Fingerabdruck | Ein vermischter Build hätte als fertig gegolten | Eigene Prüfung `tools/check_target_files.py`, auch vor dem Signieren |
| `trim_vendor.py` las nur die Startdateien des Gerätebaums und überging Lesefehler von `readelf` | `rmt_storage` und `tftp_server` hätten wieder unbemerkt verschwinden können | Auch Startdateien aus den Vendor-Dateien zählen, Lesefehler brechen ab. Die vier Programme müssen außerdem im fertigen Build stehen |
| Der Server lud den Build mit der höchsten Nummer hoch, auch wenn er unvollständig war | Falscher oder unbrauchbarer Build im Speicher | `build.sh` hinterlässt die Nummer des neuen Builds, vor dem Hochladen werden Dateien und Archive geprüft |
| Der Startton-Thread lief weiter, wenn der Ton während des Wartens abgeschaltet wurde, und ein halb eingerichteter Player blieb stehen | Zugriff auf freigegebenen Speicher, Absturz der Startanimation möglich | Thread wird vor dem Aufräumen immer beendet, nach einem Fehler wird aufgeräumt |
| Ein `userdebug`-Build konnte als `user` durchgehen, leere Programme und eine fehlende Partitionsliste fielen nicht auf | Build mit offenen Debug-Einstellungen im Alltag, WLAN ohne Funktion | `check_target_files.py` vergleicht die Variante jeder Partition, die Debug-Einstellungen, die Partitionsliste und den Aufbau der vier Programme |
| Vor dem Hochladen wurde nicht geprüft, ob das Archiv zum Build gehört. Eine schon benutzte Nummer im Speicher wurde überschrieben, eine leere Adresse galt als Erfolg | Vertauschte oder vermischte Dateien im Speicher | Prüfung direkt vor dem Hochladen, eigener Ordner für jeden Build, eine leere Adresse ist ein Fehler |
| Notfall-PIN rief das Keymaster vor dem Löschen der Schlüsseldateien auf | Bei einem hängenden Keymaster wäre nichts gelöscht worden und das Tablet angeblieben | Patches in `system/vold` und `frameworks/base` |
| Kernel und Ramdisk waren zusammen 1,7 MB zu groß für den Bereich, den Xiaomis Bootloader dafür hat. Er vergleicht `image_size` des Kernels mit dem Platz bis zur Gerätebeschreibung (gelesen im Programmcode von `abl.elf` 1.0.6.0) | **Auf dem Tablet erschien nur FASTBOOT**, Recovery und System starteten nicht | Ramdisk mit `gzip` statt LZ4. `tools/check_boot_space.py` rechnet die Grenze nach, am Ende des Builds und nach dem Signieren |
| `libprocessgroup` in Android 17 QPR2 hängt cgroup2 mit der Option `memory_recursiveprot` (Linux 5.7) ein, ohne Ersatzweg. Linux 4.14 lehnte sie ab, damit fehlte `/sys/fs/cgroup/system`, und `init` konnte `ueventd` nicht starten | **Recovery und System blieben auf dem Tablet beim Logo hängen.** Kernel, Anzeige, Akku und USB-C hatten laut Protokoll schon gestartet | Der Kernel nimmt die Option an und übergeht sie (Patch 0348), Test hinzugefügt |
| Die Netzwerkfilter von Android 17 QPR2 verlangen Kernel 5.15, gemeldet war 5.10. Mit 5.15 fehlten dem Kernel `bpf_get_netns_cookie` in zwei Programmarten und der Rückgabewert 3 beim Binden von Ports | **Das System wäre beim Start immer wieder neu gestartet** (in der virtuellen Maschine gefunden) | Funktionen aus Linux 5.12 und 5.15 übernommen (Patches 0349 und 0350), gemeldete Version 5.15.196, Tests hinzugefügt, `check_target_files.py` prüft die Version |
| Der Kameradienst von Android 17 QPR2 meldet sich bei Binder für Einfrier-Meldungen an (`BINDER_FREEZE_NOTIFICATION`, Linux 6.12), und `system_server` bricht ab, wenn das fehlschlägt | **Das System wäre beim Start immer wieder abgestürzt** (in der virtuellen Maschine gefunden). Der Sensordienst hätte Apps abgewiesen | Funktion aus Linux 6.12 übernommen (Patch 0351), 9 Prüfungen hinzugefügt |
| `git am` scheitert an Dateien mit Windows-Zeilenenden | Patches nicht anwendbar | `--keep-cr` |

## Sicherheitskorrekturen im Kernel

- OpenELA 4.14.357 ist im LineageOS-Kernel vollständig enthalten. 298 Korrekturen kommen aus neueren Kerneln und von Qualcomm, 240 davon mit CVE.
- Beim Übernehmen gefunden: Mehrere Korrekturen hatten selbst Fehler, die spätere Commits beheben, etwa bei HID, Ton und TCP Fast Open. Diese sind enthalten.
  Eine Qualcomm-Korrektur im DSP-Treiber las einen Zeiger, bevor er gesetzt war. Die Reihenfolge ist im Patch berichtigt.
- **Offen:** 1.286 CVEs in Dateien, die nabu baut, davon 589 ohne Rückportierung auf 5.10 oder älter. Einzelheiten und die bekannten Lücken in Kamera, USB und Netz
  stehen in [Sicherheitskorrekturen](kernel-sicherheitskorrekturen.md).
- **Nicht auf Hardware getestet.** Betroffen sind auch GPU, DSP, Kamera, USB, Ton und die Schnittstelle zur TrustZone. Diese Teile zuerst prüfen.

## Im Android-Emulator

Eine Fassung für den Emulator (`sdk_tablet_x86_64`) aus demselben Quellcode wie 2027010100, am 1. Januar 2027 gebaut und mit
`scripts/test-emulator.sh` ausgeführt. Kernel, Treiber, Recovery und Installation des Tablets sind nicht dabei, die Apps mit reinen
ARM-Bibliotheken auch nicht. Der Lauf sagt also etwas über das System und das Aussehen, nichts über die Hardware.

- Start, SELinux, Verschlüsselung, Startanimation, Einrichtungsassistent, Neustart und erhaltene Daten: in Ordnung.
- Startbildschirm mit Uhr, Wetter, Einmal-Nachricht und Suche, App-Übersicht und Schnelleinstellungen: hell und dunkel angesehen. Im Hochformat
  sind Datum und einzelne Texte gekürzt. Die Anzeige des Tablets ist breiter (1138 statt 960 dp im Querformat).
- Eine Meldung bleibt: `bootanimation` bricht beim Beenden nach der Animation ab, ohne sichtbare Folge.
- Nicht geprüft: der Sperrbildschirm (die Bilder zeigen den Startbildschirm) und der Ton beim Start.

## Ganzes System in der virtuellen Maschine

Am 1. Januar 2027 lief zuerst das System der Testversion 2026122901 mit dem korrigierten Kernel in QEMU (aarch64, ohne Tablet).
Der Android-Emulator hatte die drei Startfehler nicht zeigen können, weil er einen neueren Kernel benutzt.

- Ergebnis: `boot_completed` nach rund 8 Minuten, danach liefen Einrichtungsassistent, Startbildschirm und Einstellungen.
- Die Version 2027010100 (`user`) startete am selben Tag ebenso bis zum Startbildschirm mit Uhr, Wetter, Suche und Dock. Für diesen Lauf war in `init` das Erzwingen von SELinux abgeschaltet, weil `user` kein `permissive` zulässt. Beim ersten Start übersetzt Android 30 Pakete, das dauert auch auf dem Tablet einige Minuten.
- Vanadium brach nach einer Zeitüberschreitung der Grafik ab (`Timed out waiting for GPU channel`). Ursache ist vermutlich die langsame Software-Grafik, auf dem Tablet ist es zu prüfen.
- Die Recovery aus den signierten Startdateien startete mit `SELinux enforcing` bis zum Menü und zu `adbd`.
- Der Kernel enthielt zusätzlich die Treiber für QEMU. Für das Bild war der Schutz `TSEC_FLAG_DENY_EXECMEM` in einem eigenen Test-Kernel abgeschaltet, weil die Software-Grafik dort Code im Speicher erzeugt. Der Kernel der ROM enthält diesen Schutz unverändert.
- Die Dienste für Grafik, Ton, Schlüssel und Sensoren kamen aus dem Image `redroid/redroid:16.0.0-latest`. Diese Dateien gibt es nur in der virtuellen Maschine, nicht in der ROM.
- SELinux stand auf `permissive`. Gemeldet wurden nur Zugriffe der Ersatzdienste und der virtuellen Geräte, keine des Systems selbst. Die Prüfung auf Mapper 4 war für die Ersatzgrafik abgeschaltet.
- Nicht geprüft sind damit alle Treiber und Dienste des Tablets: Anzeige, Berührung, Grafik, WLAN, Ton, Kamera, Keymaster und die SELinux-Regeln im Betrieb.

## Weitere Prüfungen

- **Startanimation:** Alle Bilder wie im Programm `bootanimation` aus der Datei gelesen und in Stichproben angesehen. Das Warten auf den
  Audiodienst mit nachgebildeten Diensten durchgespielt (`tests/test_boot_sound.py`), auch ohne Ton, mit zu spätem Audiodienst und mit
  gescheiterter Einrichtung. Die Patches sind mit ihren Korrekturen im Build 2026122902 übersetzt, Bilder und Ton darin entsprechen den
  Dateien im Repository. Auf dem Tablet lief die Animation noch nie.
- **Aussehen (`device/basalt/look`), Suche und Wetter:** Alle Overlays und die Apps `BasaltHome`, `BasaltNote` und `BasaltWeather` sind mit `aapt2` gegen
  Android 17 übersetzt, der Java-Code mit `javac`. Hintergrund, Widgets, Symbole, Leiste und Fenster sind mit dem Zeichencode von Android 17 auf dem PC
  gezeichnet (Robolectric), hell und dunkel, und angesehen. Die Positionen darin sind aus dem Launcher-Code berechnet, der Launcher selbst lief nicht.
  `tests/test_look.py` prüft, ob die Teile zusammenpassen. Die Patches für Launcher, Kalender, Einstellungen und SystemUI passen auf den Tag, sind im
  Build 2026123100 übersetzt. Ortssuche und Auswertung des Wetters sind auf dem PC mit echten Antworten von Open-Meteo geprüft, der stündliche
  Abruf auf dem Gerät nicht. Open-Meteo zählt Abfragen je IP-Adresse: Über eine geteilte Adresse, etwa ein VPN, kann das Tageslimit schon
  verbraucht sein (Status 429). Dann steht im Widget nach drei Stunden „Keine aktuellen Daten“. Ob DuckDuckGo die Frage unter `ia=chat` direkt an die KI gibt, ist ungeprüft. Die Einstellung der Uhr (Schrift, Farben, Größe, Anordnung, Datum, Wecker) ist mit Android-17-Code auf dem PC bedient und gezeichnet; der Weg dorthin über den Launcher und die Uhr des Sperrbildschirms sind es nicht. Auf dem Tablet war das Aussehen noch nie.
- **SELinux:** GrapheneOS-, Qualcomm-, Xiaomi- und BasaltOS-Regeln zusammen kompiliert, mit allen `neverallow`-Regeln. Gegenprobe: Eine absichtlich
  falsche Regel wurde abgelehnt. Nicht abgedeckt: die Aufteilung in System- und Vendor-Policy und die Dateizuordnung.
- **Produktkonfiguration:** Mit dem echten Auswerter (`ckati`) für beide Varianten. Android 17, Sicherheitspatch 2026-12-05, Verified Boot an.
- **Patches:** Alle passen auf die festgelegten Commits und ergeben dieselben Dateien wie die Arbeitskopie.
- **Verweise in den Bauanleitungen:** Alle Namen, auf die Geräte-, Qualcomm- und Vendor-Teile verweisen, gegen die Quellen geprüft, soweit sie
  hier erreichbar waren. Rund 90 Namen aus reinen AOSP-Projekten sind nur nach der Projektliste geprüft.
- **Hardware-Dienste (VINTF):** Alle Dienste des Tablets stehen in den Listen, die Android zulässt. Eigene Prüfung, nicht das Werkzeug von AOSP.
- **Vendor-Dateien:** Nach dem Entfernen von 304 Dateien fehlt keiner der rund 500 übrigen Bibliotheken eine Abhängigkeit.
- **Prüfer für signierte Images:** 7 von 7 Fällen richtig. Er lehnt Testschlüssel, abgeschaltete Prüfung, fehlende oder veränderte Partitionen und einen
  fehlenden Rollback-Index ab. Verwendet wurden selbst erzeugte kleine Images.
- **Sicherung, Buildnummer, Veröffentlichung, Hochladen und Azure-Steuerung:** `tests/test_scripts.py` mit nachgebildeten Programmen, auch mit
  leeren, abgeschnittenen und beschädigten Dateien. Mit echter Recovery und echtem Azure ungetestet. Die Fehler dieser Skripte in der Tabelle oben fand
  eine Prüfung durch ChatGPT.
- **Einrichtungsassistent:** In allen Builds übersetzt. Das neue Symbol ist einzeln mit `aapt2` übersetzt.
- **Schlüsselerzeugung:** Alle zehn Schlüssel lassen sich nur mit der eingegebenen Passphrase öffnen. Getestet mit den Skripten von
  GrapheneOS, aber mit nachgebildetem `make_key` und dem OpenSSL des Computers.
- `sync.sh`, `build.sh` und `release.sh` wurden noch nicht vollständig ausgeführt, weil sie den ganzen Quellbaum brauchen.

## Noch offen: Tests auf dem Tablet

In dieser Reihenfolge, zuerst mit dem `userdebug`-Build. Protokolle mit `adb logcat` und `adb shell dmesg` sichern.

**Zuerst, sonst nicht weitermachen**

- [ ] Recovery startet, Bild und Tasten gehen, Sicherung der Partitionen gelingt
- [ ] System startet, `adb shell getenforce` meldet `Enforcing`
- [ ] `adb shell getprop ro.boot.verifiedbootstate` meldet `orange`, `ro.boot.veritymode` meldet `enforcing`
- [ ] Laden mit und ohne Bildschirmsperre
- [ ] Neustart, danach lassen sich Daten mit Passphrase entsperren

**Hardware**

- [ ] Touch, 120 Hz, Helligkeit, Drehung, Hülle schaltet das Display ab
- [ ] WLAN 2,4 und 5 GHz, Bluetooth-Ton, Lautsprecher (alle vier), Mikrofon
- [ ] Kamera vorne und hinten, Foto, Video, Blitz
- [ ] USB-Stick, Tastatur, MTP, Stift
- [ ] Akkuverbrauch über Nacht unter etwa 3 %
- [ ] Video mit Widevine; GNSS, falls vorhanden

**Aussehen**

- [ ] Hintergrund hell und dunkel, auch nach dem Umschalten und nach einem Neustart; Sperrbildschirm lesbar
- [ ] Uhr gestalten: lange auf die Uhr tippen, dann „Einstellungen“ oder den Stift antippen; Auswahl bleibt nach Neustart erhalten
- [ ] Uhr des Sperrbildschirms unter „Hintergrund und Stil“: Schräge und Farbe lassen sich ändern
- [ ] Startbildschirm nach der Einrichtung vollständig, auch im Hochformat; Uhr, Kalender und Datumswechsel um Mitternacht stimmen
- [ ] Leiste unten: Form, Abstand, „Alle Apps“; ob das Symbol in der Leiste innerhalb von Apps doppelt erscheint
- [ ] Schriftart in Einstellungen und Benachrichtigungen, auch fett und kursiv

**Sicherheit**

- [ ] USB: „Nur Laden, wenn gesperrt“ einstellen, sperren, Stick anstecken. Er darf nicht erscheinen, und ein Computer darf das Tablet nicht sehen
- [ ] Notfall-PIN auf einem Tablet **ohne eigene Daten**, mit `userdebug`-Build:
  - Vorher `adb logcat -d | grep -i rollback-resistant` nach dem ersten Start. Steht dort „Failed to generate rollback-resistant key“, muss
    das Keymaster den Schlüssel laut Spezifikation nicht verwerfen
  - Schlüsselordner `/metadata/vold/metadata_encryption` und `userdata` sichern, dann mit laufendem `adb logcat` auslösen.
    `overwriteMetadataKey returned` muss vor `deleteAllKeys` erscheinen
  - Danach darf sich der Speicher mit der alten Passphrase nicht mehr öffnen
  - Ordner zurückspielen und neu starten: Öffnet sich der Speicher wieder, ignoriert das Keymaster den Löschauftrag
- [ ] Automatischer Neustart mit kurzer Einstellung
- [ ] Netzwerk- und Sensorberechtigung, Storage Scopes und Contact Scopes mit einer Test-App
- [ ] Zufällige MAC-Adresse im Router prüfen
- [ ] Sandboxed Google Play installieren
- [ ] `adb shell dmesg | grep avc` auf Regelverstöße der Hardware-Dienste durchsehen

**Updates**

- [ ] OTA per Sideload, danach startet der andere Slot und die Daten sind noch da
- [ ] Absichtlich veränderte OTA-Datei wird abgelehnt
