# Sicherheitsbewertung

**Kurz:** BasaltOS ist nach dem Quellcode deutlich besser gegen bösartige Apps und Webseiten geschützt als HyperOS auf diesem
Tablet. Es erreicht aber **nicht** die Sicherheit von GrapheneOS auf einem Pixel. Bei Verlust, Diebstahl
oder Beschlagnahme schützt vor allem eine lange Passphrase, nicht die Hardware.

Kein Teil davon ist auf dem Tablet geprüft, und niemand außerhalb des Projekts hat den Code durchgesehen.

## Womit die fehlende Hardware ausgeglichen wird

**Vollwertiger Ersatz.** Diese Funktionen brauchen keine besondere Hardware oder funktionieren hier gleich:

- hardened_malloc in voller Konfiguration (ohne Speichermarkierung), Berechtigungen für Netzwerk und Sensoren, Scopes,
  Sandbox für Google Play, Profile, Verbot von dynamischem Code, automatischer Neustart.

**Teilweise Risikoreduktion.** Hilft, ersetzt das Original aber nicht:

| Fehlt | Ersatz | Was offen bleibt |
|---|---|---|
| Secure Element mit PIN-Bremse | TrustZone-Gatekeeper und lange Passphrase | Eine kurze PIN lässt sich nach einem Einbruch in die TrustZone durchprobieren. Sechs bis acht zufällige Wörter dagegen nicht |
| BTI und PAC | Im Kernel Software-CFI und Shadow Call Stack | Im Userspace fehlt ein gleichwertiger Ersatz |
| Gesperrter Bootloader | Signaturprüfung und `dm-verity` mit eigenem Schlüssel | Erkennt Defekte und Veränderungen im laufenden System. Wer das Tablet in der Hand hat, kann alles austauschen |
| USB-Abschaltung im Pixel-Controller | Eigener Patch für den Qualcomm-Controller | Wirkung am Kabel ungeprüft; gilt nicht in Fastboot, Recovery und EDL |

**Technisch nicht ersetzbar:**

- Speichermarkierung (MTE), StrongBox, Insider-Schutz des Secure Elements, Hardware-Attestierung des Systems.
- Verified Boot gegen einen Angreifer mit Gerätezugriff und wirksamer Rollback-Schutz, solange der Bootloader offen ist.
- **Firmware-Updates.** Bootloader, TrustZone, WLAN-, Bluetooth-, GPU- und DSP-Firmware bleiben auf dem Stand der letzten
  Xiaomi-Version (Oktober 2024). Lücken darin kann niemand außer Xiaomi und Qualcomm schließen.

## Größte Risiken

1. **Kernel 4.14.** Google und kernel.org pflegen ihn nicht mehr. Der Baum enthält die Fortführung von OpenELA (4.14.357),
   Rückportierungen von LineageOS und 298 weitere aus neueren Kerneln. Trotzdem bleiben 1.286 CVEs in gebauten Dateien offen, siehe
   [Sicherheitskorrekturen](kernel-sicherheitskorrekturen.md). Neue Lücken in Qualcomm-Treibern werden nur geschlossen, wenn jemand daran arbeitet.
2. **Alte Firmware und Hersteller-Bibliotheken.** Etwa 500 proprietäre Dateien, deren Inhalt niemand prüfen kann.
   Android meldet deshalb für „Vendor“ ehrlich den Stand 2024-10-01.
3. **Offener Bootloader.** Jemand mit kurzem Zugriff kann ein manipuliertes System aufspielen, das beim nächsten Entsperren die
   Passphrase mitliest. Nach Verlust und Wiederfinden: nicht entsperren, sondern neu installieren.
4. **Eigene Anpassungen.** 49 Kernel-Patches und 35 weitere sind neu kombiniert. Die Zusammenstellung aus GrapheneOS auf Android 17 QPR2 und
   Gerätebaum für die Version davor hat außer diesem Projekt niemand erprobt.
5. **Ein einzelner Betreuer.** Sicherheitsupdates kommen nur, wenn jemand sie baut.

## Was die Notfall-PIN löscht

Ohne den Metadatenschlüssel ist der ganze Datenbereich unlesbar. `vold` legt ihn in
`/metadata/vold/metadata_encryption/key` ab, verteilt auf drei Dateien:

| Datei | Inhalt | Beim Auslösen |
|---|---|---|
| `encrypted_key` | der Schlüssel, vom Keymaster verschlüsselt | **zuerst überschrieben**, später gelöscht |
| `secdiscardable` | 16 KiB Zufall, ohne dessen Hash das Keymaster nichts entschlüsselt | **zuerst überschrieben**, später gelöscht |
| `keymaster_key_blob` | der Schlüssel des Keymasters, an die TrustZone gebunden | über das Keymaster, danach überschrieben und gelöscht |

Eine der beiden ersten Dateien zu verlieren genügt. GrapheneOS löscht sie auch im Original, aber erst nach mehreren Aufrufen des
Keymasters und ohne Fehler beim Überschreiben zu melden. Basalt überschreibt sie vorher und wartet, bis der Speicher das Schreiben bestätigt.

**Nicht garantiert:**

- **Alte Kopien im UFS-Speicher.** Der Speicher schreibt an eine neue Stelle und räumt die alte irgendwann selbst auf. Wer die Chips
  oder deren Firmware direkt ausliest, kann bis dahin Reste finden. Gezieltes sicheres Löschen (`BLKSECDISCARD`) bietet der
  UFS-Treiber in Kernel 4.14 nicht an, deshalb werden Nullen geschrieben. Der UFS-Befehl „Purge“ wäre dafür gedacht. Der Treiber
  kann ihn nur abfragen, nicht auslösen.
- **Vorher kopierte Daten.** Bei offenem Bootloader kann jemand mit Zugriff den Speicher kopieren, bevor die PIN eingegeben wird.
  Gegen eine solche Kopie hilft nur ein Keymaster, das den Schlüssel wirklich verwirft. Laut Spezifikation muss es das nur bei Schlüsseln
  mit `ROLLBACK_RESISTANCE`. Ob Xiaomis Keymaster 4.0 solche anlegt und `deleteAllKeys` ausführt, ist unbekannt.
- **Unterbrechung.** Geht das Tablet in den ersten Augenblicken aus, bevor überschrieben wurde, bleibt der Schlüssel erhalten.
- **Arbeitsspeicher.** Bis zum Abschalten liegen Schlüssel noch im Speicher.

In den ersten beiden Fällen sind die Dateien der Benutzer weiterhin durch deren Passphrase geschützt. Eine lange Passphrase bleibt wichtig.

## Was absichtlich nicht abgeschwächt wurde

- SELinux ist im Enforcing-Modus, alle `neverallow`-Verbote bleiben aktiv. Keine Domäne ist auf „permissive“ gesetzt.
- Verified Boot ist an. Der LineageOS-Baum schaltet die Prüfung ab, BasaltOS hat das zurückgenommen.
- Release-Builds mit dem öffentlichen Testschlüssel lehnt `release.sh` ab.
- Für alle Benutzer beschreibbare Geräte- und Systemdateien aus dem Gerätebaum sind entfernt.

Ausnahmen, die aus dem Gerätebaum übernommen wurden: `fsync_mode=nobarrier` für `userdata` (bei einem Absturz können die letzten
Sekunden fehlen) und die gemeldete Kernelversion 5.10 für BPF-Programme (sonst startet das Netzwerk von Android 17 nicht).

## Verbindungen ohne Zutun

BasaltOS fügt keine Telemetrie hinzu. Wie im Original verbindet sich das System mit Servern von GrapheneOS für Verbindungsprüfung,
Uhrzeit, App Store und, falls genutzt, für Schlüssel- und Widevine-Bereitstellung sowie Standorthilfe. Die meisten lassen sich in den
Einstellungen umstellen oder abschalten.

**Offene Entscheidung:** Diese Server gehören dem GrapheneOS-Projekt und sind für seine Nutzer gedacht. Für ein Tablet fällt die Last nicht ins
Gewicht, vor einer Weitergabe an andere sollte das Projekt aber gefragt oder ein eigener Server eingerichtet werden.

## Den Bootloader sperren?

Derzeit nein. Voraussetzung wäre der Nachweis, dass dieser Bootloader einen eigenen AVB-Schlüssel annimmt (Zustand „gelb“).
Ein `fastboot`-Befehl dafür ist für nabu nicht belegt. Ein Fehlversuch kann das Tablet dauerhaft unbrauchbar machen.

## Empfehlungen für den Alltag

- Passphrase aus sechs oder mehr zufälligen Wörtern, keine kurze PIN.
- USB-Einstellung auf „Nur Laden“ oder strenger lassen, sobald sie getestet ist.
- Unbeaufsichtigt ausschalten. Vor dem ersten Entsperren sind die Daten am besten geschützt.
- Für wirklich gefährdete Personen oder Daten: ein von GrapheneOS unterstütztes Gerät.
