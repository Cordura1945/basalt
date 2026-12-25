# Testbericht

Stand 25. Dezember 2026. Umgebung: Cloud-Container mit 4 Kernen, 15 GB RAM und rund 36 GB freiem Platz. Das reicht nicht für die
ganze ROM.

## Zusammenfassung

| Bereich | Ergebnis |
|---|---|
| Kernel für das Tablet | baut vollständig mit dem ausgelieferten Skript |
| Kernel in der virtuellen Maschine | startet, 28 von 28 Prüfungen bestanden |
| SELinux-Regeln | kompilieren für `user` und `userdebug` ohne verletztes Verbot |
| Produktkonfiguration | wird fehlerfrei ausgewertet |
| Notfall-PIN | geänderter Code auf dem Computer geprüft, **auf dem Tablet ungetestet** |
| Android selbst (Userspace, Apps, HALs) | **nicht gebaut** |
| Fertige ROM, Signieren echter Images | **nicht vorhanden, nicht getestet** |
| Alles auf dem Tablet | **nicht getestet** |

## Kernel

- Gebaut mit clang r416183b, LTO, CFI und Shadow Call Stack. Quelle ist LineageOS `2f6fa004a57d` mit 49 Patches.
- 318 geforderte Optionen geprüft, keine Abweichung (Android-Vorgaben für 4.14 und eigene Härtung).
- Das nabu-Overlay lässt sich auf alle vier Gerätebeschreibungen des SM8150 anwenden.
- `Image`, SHA-256 `753cd558294debf375bb042943a0a5f5e4cfc92f26291cfe5650d4b26a3585b7` (mit dem Modulschlüssel dieses Test-Builds).
- `dtbo.img`, SHA-256 `1ce42b442eb9d5e53262c7bf2fdbeb69a73bbdaf5880c70ef334ac13e2615e08`. Sie und die vier `dtb`-Dateien waren in zwei Builds aus
  verschiedenen Verzeichnissen identisch.

### In QEMU ausgeführt

Der Test-Kernel hat denselben Quellcode und dieselben Härtungsoptionen, aber andere Treiber sowie weder LTO noch CFI. Er sagt nichts
über Display, WLAN oder andere Teile des Tablets.

| Prüfung | Ergebnis |
|---|---|
| Fünf `sysctl`-Werte (Speicher-Zufall, BPF-Härtung, Terminal-Treiber, USB) | bestanden |
| 48-Bit-Adressraum, 64 TiB reservierbar | bestanden |
| `MADV_DONTNEED_LOCKED`, auch bei gesperrten Seiten | bestanden, nach Korrektur |
| hardened_malloc mit GrapheneOS-Einstellungen: normaler Betrieb | bestanden, nach Korrektur |
| hardened_malloc bricht ab bei doppelter Freigabe, Schreiben nach Freigabe, Überlauf | bestanden |
| `dm-user`: 1 MiB vom Userspace bereitgestellt und richtig gelesen | bestanden |
| `deny_new_usb2`: neue USB-Tastatur wird abgelehnt und danach wieder angenommen | bestanden |
| Vollständige Basalt-Policy lädt, Enforcing-Modus | bestanden |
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

Nur gelesen, nicht kompiliert: die Änderungen in `MetadataCrypt.cpp`, `VoldNativeService.cpp`, `IVold.aidl` und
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
| Notfall-PIN rief das Keymaster vor dem Löschen der Schlüsseldateien auf | Bei einem hängenden Keymaster wäre nichts gelöscht worden und das Tablet angeblieben | Patches in `system/vold` und `frameworks/base` |
| `git am` scheitert an Dateien mit Windows-Zeilenenden | Patches nicht anwendbar | `--keep-cr` |

## Weitere Prüfungen

- **SELinux:** GrapheneOS-, Qualcomm-, Xiaomi- und Basalt-Regeln zusammen kompiliert, mit allen `neverallow`-Regeln. Gegenprobe: Eine absichtlich
  falsche Regel wurde abgelehnt. Nicht abgedeckt: die Aufteilung in System- und Vendor-Policy und die Dateizuordnung.
- **Produktkonfiguration:** Mit dem echten Auswerter (`ckati`) für beide Varianten. Android 17, Sicherheitspatch 2026-12-05, Verified Boot an.
- **Patches:** Alle passen auf die festgelegten Commits und ergeben dieselben Dateien wie die Arbeitskopie.
- **Vendor-Dateien:** Nach dem Entfernen von 306 Dateien fehlt keiner der rund 500 übrigen Bibliotheken eine Abhängigkeit.
- **Prüfer für signierte Images:** 6 von 6 Fällen richtig. Er lehnt Testschlüssel, abgeschaltete Prüfung, fehlende oder veränderte Partitionen und einen
  fehlenden Rollback-Index ab. Verwendet wurden selbst erzeugte kleine Images.
- **Sicherungsskript:** Gegen ein nachgebildetes Gerät getestet, die Kopien waren identisch.
- **Einrichtungsassistent:** Nur Verweise und XML geprüft, nicht kompiliert.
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
