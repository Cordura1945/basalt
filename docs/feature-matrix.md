# Feature-Matrix

Grundlage: [GrapheneOS-Funktionen](https://grapheneos.org/features) und der Quellcode von GrapheneOS `2026121600`.

**Unterstützung auf nabu:** voll = wie im Original vorgesehen, teilweise = schwächer als auf einem Pixel, nein = nicht möglich.
Die Angabe beschreibt, was der Code vorsieht. **Auf dem Tablet ist noch nichts davon getestet.**

**Test:** K = Kernel gebaut und Konfiguration geprüft, Q = Kernelfunktion in QEMU ausgeführt, S = SELinux-Regeln kompiliert,
P = Produktkonfiguration ausgewertet, H = geänderter Code auf dem Computer mit nachgebildeten Android-Diensten ausgeführt,
C = nur Quellcode gelesen. Einzelheiten im [Testbericht](testbericht.md).

## Schutz vor Exploits

| Originalfunktion | Voraussetzungen | nabu | Umsetzung in BasaltOS | Test | Verbleibendes Risiko |
|---|---|---|---|---|---|
| hardened_malloc | 64 Bit, für die volle Konfiguration 48-Bit-Adressraum | voll, ohne Speichermarkierung | Kernel auf `ARM64_VA_BITS_48` umgestellt, dazu das Kompatibilitäts-Flag für 39 Bit; `MADV_DONTNEED_LOCKED` ergänzt | K, Q | Manche alten Hersteller-Bibliotheken könnten Fehler enthalten, die jetzt zum Absturz führen |
| Hardware-Speichermarkierung (MTE) | ARMv8.5, Pixel 8 oder neuer | nein | Kein Ersatz | C | Speicherfehler werden nur nach Wahrscheinlichkeit entdeckt |
| Sprungschutz in Hardware (BTI, PAC) | ARMv8.3 bis 8.5 | nein | Im Kernel ersetzt durch Software-CFI und Shadow Call Stack, siehe unten | K | Im Userspace gibt es keinen gleichwertigen Ersatz |
| Versiegeln von Programmspeicher (`mseal`) | Kernel 6.10 | nein | Kein Ersatz, Android überspringt es ohne Fehler | C | Schreibschutz einzelner Speicherbereiche ließe sich nach einem Einbruch in eine App wieder aufheben |
| Kernel-CFI, LTO, Shadow Call Stack | Clang | voll | In der LineageOS-Konfiguration aktiv, bleibt aktiv | K | Alter Kernel 4.14, siehe Sicherheitsbewertung |
| Kernel-Heap-Härtung | nur Software | voll | `SLAB_HARDENED`, Löschen und Prüfen freigegebener Seiten und Objekte, Speicher und Stack mit Null vorbelegt | K | Etwas langsamer |
| `FORTIFY_SOURCE` im Kernel | passender Compiler | nein | Der Kernelbaum schaltet es für Clang wegen Compilerfehlern ab, dabei bleibt es | K | Pufferüberläufe in Kernel-Kopierfunktionen werden nicht abgefangen |
| Verbot von dynamischem Code pro App (JIT, Speicher, Dateien) | SELinux-Erweiterung im Kernel | voll | GrapheneOS-Patches auf Kernel 4.14 übertragen (`grapheneos_flags`) | K, Q, S | Übertragung ist eigener Code |
| Verbot von `ptrace` pro App | wie oben | voll | wie oben | K, Q, S | wie oben |
| Sicheres Starten von Apps (exec statt fork) | nur Software | voll | unverändert | C | Apps starten etwas langsamer |
| USB-C-Steuerung in Android | USB-HAL | voll in Software | Kernel lehnt neue USB-Geräte ab (`deny_new_usb2`) | K, Q | – |
| USB-C-Steuerung in Hardware | Controller, der Datenleitungen abschaltet | teilweise | Eigener Patch für den Qualcomm-Controller (`dwc3-msm`) und für das ältere HIDL-USB-HAL | K, S | Ob die Datenleitungen wirklich tot sind, muss am Tablet gemessen werden. Fastboot und EDL sind davon nicht erfasst |
| Automatischer Neustart (18 Stunden) | nur Software | voll | unverändert in `init` und im Sperrbildschirm | C | Der Neustart bringt Daten zurück in den verschlüsselten Zustand. Bei entsperrtem Bootloader kann ein Angreifer davor ein verändertes System aufspielen |
| Löschen des Speichers beim Freigeben | nur Software | voll | siehe Kernel-Heap-Härtung | K | – |
| Kleinere Angriffsfläche | – | erweitert | Keine Kernelmodule, kein SCTP, kein `binfmt_misc`; 306 Vendor-Dateien entfernt (Modem, Bezahldienste, Miracast) | K, P | – |

## Verschlüsselung und Anmeldung

| Originalfunktion | Voraussetzungen | nabu | Umsetzung in BasaltOS | Test | Verbleibendes Risiko |
|---|---|---|---|---|---|
| Dateiverschlüsselung mit Schlüssel pro Profil | Inline-Crypto | voll | AES-256-XTS mit hardwaregebundenen Schlüsseln (`wrappedkey_v0`) und Metadatenverschlüsselung | C | Schlüssel hängen an der alten TrustZone |
| Bremse gegen Durchprobieren der PIN | Secure Element (Titan M, Weaver) | teilweise | Gatekeeper in der TrustZone | C | Mit einem Exploit gegen die alte TrustZone entfällt die Bremse. **Lange Passphrase statt PIN verwenden** |
| Lange Passwörter (bis 128 Zeichen) | nur Software | voll | unverändert | C | Wichtigster Ausgleich für das fehlende Secure Element |
| Zufällige PIN-Anordnung | nur Software | voll | unverändert | C | – |
| Fingerabdruck plus PIN | Fingerabdrucksensor | nein | Das Pad 5 hat keinen Sensor | C | – |
| Notfall-PIN (Duress) | Speicher, der alte Daten wirklich löscht, oder ein Keymaster, das `deleteAllKeys` ausführt | teilweise | Eigener Patch: Zuerst werden die Schlüsseldateien in `/metadata` überschrieben, ohne das Keymaster zu brauchen. Danach laufen alle Schritte des Originals. Hängt das Keymaster, schaltet das Tablet nach spätestens 60 Sekunden ab | H | Alte Kopien im Flash-Speicher und vorher gezogene Abbilder, siehe [Sicherheitsbewertung](sicherheitsbewertung.md#was-die-notfall-pin-löscht). Bis zum Test auf dem Tablet **nicht darauf verlassen** |
| StrongBox | Secure Element | nein | Kein Ersatz | C | Apps fallen auf die TrustZone zurück |
| Zufallszahlen | CPU oder TrustZone | voll | Kernel-CSPRNG, unverändert | K | – |
| Verified Boot mit eigenem Schlüssel | Bootloader, der eigene Schlüssel bei gesperrtem Zustand annimmt | teilweise | AVB 2.0 mit eigenem RSA-4096-Schlüssel, `dm-verity` für alle Systempartitionen, keine Abschalt-Flags | P | Bootloader bleibt offen. Erkennt Defekte, hält keinen Angreifer mit Zugriff auf das Gerät auf |
| Rollback-Schutz | wie oben | nein | Index wird gesetzt, der offene Bootloader erzwingt ihn nicht. Der Updater lehnt ältere Pakete ab | P | Alte Versionen lassen sich per Fastboot einspielen |
| Auditor und Attestierung | gesperrter Bootloader, Hardware-Schlüssel | nein | App bleibt enthalten und kann andere Geräte prüfen | C | Das Tablet selbst kann nicht bestätigt werden |

## Privatsphäre

| Originalfunktion | Voraussetzungen | nabu | Umsetzung in BasaltOS | Test | Verbleibendes Risiko |
|---|---|---|---|---|---|
| Netzwerk-Berechtigung | nur Software | voll | unverändert | C | – |
| Sensor-Berechtigung | nur Software | voll | unverändert | C | Sensor-HAL stammt von Xiaomi |
| Storage Scopes | nur Software | voll | unverändert | C | – |
| Contact Scopes | nur Software | voll | unverändert | C | – |
| Schutz der Zwischenablage, private Bildschirmfotos | nur Software | voll | unverändert | C | – |
| Anzeige für Kamera, Mikrofon und Standort | nur Software | voll | unverändert | C | – |
| Zufällige WLAN-Adresse pro Verbindung | WLAN-Treiber | voll laut Treiberfunktion | qcacld-3.0, unverändert | C | Muss am Tablet mit einem Mitschnitt geprüft werden |
| Schutz vor VPN-Lecks | nur Software | voll | unverändert; `bpf`-Versionsprüfung für Kernel 4.14 angepasst | C | Der Kernel meldet 5.10 für Netzfilterprogramme, nötig sind die Rückportierungen von LineageOS |
| Netzwerkstandort | nur Software | voll, standardmäßig aus | unverändert | C | Nutzt nach dem Einschalten Server von GrapheneOS oder Apple |
| Datensparsame Verbindungsprüfung, Zeit, Attestierungsproxy | Server | voll | unverändert, Server von GrapheneOS | C | Offene Frage, siehe [Sicherheitsbewertung](sicherheitsbewertung.md#verbindungen-ohne-zutun) |
| LTE-Modus, SIM-Funktionen | Mobilfunk | entfällt | Mobilfunk ist im Overlay abgeschaltet, Modem-Dienste sind entfernt | P | – |

## Apps und Bedienung

| Originalfunktion | Voraussetzungen | nabu | Umsetzung in BasaltOS | Test | Verbleibendes Risiko |
|---|---|---|---|---|---|
| Vanadium (Browser und WebView) | arm64 | voll, ohne MTE, BTI und PAC | Fertiges, von GrapheneOS signiertes Paket | P | Aktualisiert sich über den App Store unabhängig vom System |
| Sandboxed Google Play | nur Software | voll | unverändert, nicht vorinstalliert | C | Play Integrity meldet kein geprüftes Gerät. Manche Bank-Apps laufen nicht |
| App Store, Camera, PDF Viewer | nur Software | voll | Fertige, von GrapheneOS signierte Pakete | P | Qualität der Kamera hängt vom Xiaomi-HAL ab |
| F-Droid (nicht in GrapheneOS) | – | zusätzlich | App-Store für quelloffene Apps ohne Konto, dazu die Quelle des Guardian Project für Tor Browser und Orbot. Ohne Sonderrechte, fragt vor der ersten Installation um Erlaubnis | C | Man vertraut zusätzlich F-Droid, das die Apps selbst baut und signiert |
| Mullvad VPN, Tuta (nicht in GrapheneOS) | Mullvad kostet Geld, Tuta braucht ein Konto | zusätzlich | Unveränderte APKs von F-Droid, vorinstalliert ohne Sonderrechte, lassen sich deaktivieren, aber nicht löschen | C | Keine dieser Apps macht anonym. Bei Mullvad sieht statt des Internetanbieters Mullvad die Verbindungen |
| SimpleX Chat (nicht in GrapheneOS) | Kontakte brauchen die App auch | zusätzlich | Messenger ohne Telefonnummer und Konto. Unverändertes APK von F-Droid, vorinstalliert ohne Sonderrechte, lässt sich deaktivieren, aber nicht löschen | C | Die Server sehen ohne VPN oder Tor die IP-Adresse. Wer das Gerät verliert und keine Sicherung hat, verliert auch Profil und Kontakte. Belegt rund 310 MB vor der Komprimierung des Dateisystems |
| Einmal-Nachricht (nicht in GrapheneOS) | – | zusätzlich | Eigene kleine App mit Widget: verschlüsselt einen Text auf dem Gerät und legt ihn auf einem Cryptgeon-Server ab, der ihn nach dem ersten Abruf löscht. Einziges Recht: Netzwerk | C | Voreingestellt ist cryptgeon.org, betrieben von Dritten hinter Cloudflare; dort sind IP-Adresse und Zeitpunkt sichtbar, der Text nicht. Dass der Server wirklich löscht, lässt sich vom Gerät aus nicht prüfen. Wer den ganzen Link hat, kann lesen |
| Suche auf dem Startbildschirm (nicht in GrapheneOS) | – | zusätzlich | Fenster für eine Frage, die der Browser bei DuckDuckGo oder dessen KI öffnet. Die App selbst hat kein Recht auf Netzwerk | C | Was eingegeben wird, geht an DuckDuckGo, bei der KI auch an deren Anbieter |
| Wetter (nicht in GrapheneOS) | – | zusätzlich | Eigene kleine App mit Widget, aus bis ein Ort eingetragen ist. Rechte: Netzwerk und Netzwerkstatus, kein Standort | C | Open-Meteo sieht IP-Adresse, Zeitpunkt und den Ort, bei der Abfrage auf eine Nachkommastelle gerundet |
| Seedvault-Sicherung | nur Software | voll | unverändert | P | – |
| Bis zu 32 Profile, Profil beenden | Speicher | voll | unverändert | C | 6 GB RAM begrenzen gleichzeitig laufende Profile |
| Einrichtungsassistent | – | angepasst | Eigener Name; die Aufforderung, den Bootloader zu sperren, ist entfernt | C | – |
| Startanimation, App „Info“ | – | ersetzt, entfernt | Eigene Animation mit Startton, dafür Patches in `frameworks/base`, `frameworks/av` und `system/sepolicy`. „Info“ zeigt Neuigkeiten des offiziellen GrapheneOS | P | Startton und Dauer der Animation sind auf dem Tablet zu prüfen |
| Automatische Updates (Updater) | eigener Server | noch nein | Nicht enthalten, damit nichts vom offiziellen Server geladen wird. Updates per Sideload | P | Siehe [Wartung](wartung-und-updates.md) |

## Tablet-Funktionen

Die Treiber und HALs kommen vom gepflegten LineageOS-24.0-Zweig für nabu, dessen Betreuer sie auf Android 17 nutzen.
BasaltOS ändert an diesen Teilen nichts Funktionales. Trotzdem ist jede Zeile auf dem Tablet zu testen.

| Funktion | Grundlage | Besonderes Risiko |
|---|---|---|
| Touch, 120-Hz-Display | Kerneltreiber, `hardware/qcom-caf/sm8150/display` | 48-Bit-Adressraum ist neu gegenüber LineageOS |
| WLAN, Bluetooth | qcacld-3.0, Qualcomm-Firmware | gering |
| Ton, Mikrofone | `hardware/qcom-caf/sm8150/audio` | gering |
| Kamera | Xiaomi-Kamera-HAL (proprietär) | hardened_malloc könnte Fehler im HAL aufdecken |
| Lage, Kompass, Licht, Hülle | Qualcomm-Sensor-HAL | gering |
| USB, Laden | `dwc3-msm`, eigener Patch | **Zuerst testen:** Laden bei gesperrtem Bildschirm und USB-Sperre |
| Standort per Satellit | GNSS-HAL im gemeinsamen Baum | Unklar, ob das WLAN-Modell überhaupt einen Empfänger hat |
| Drehung, Taskleiste, Tablet-Ansicht | `large_screen_common.mk` von GrapheneOS | gering |
| Stift | Touch-Treiber | Die Einstellungen aus LineageOS für den Stiftmodus fehlen. Schreiben sollte gehen, Sonderfunktionen eventuell nicht |
| Streamen auf Fernseher (Miracast) | – | bewusst entfernt |
