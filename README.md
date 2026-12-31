# BasaltOS

Inoffizieller Port von GrapheneOS für das Xiaomi Pad 5 WiFi (`nabu`, Snapdragon 860). BasaltOS gehört nicht zum GrapheneOS-Projekt und
wird von ihm nicht unterstützt. Andere, kleine Linux-Projekte heißen ebenfalls „BasaltOS“, sie haben mit diesem hier nichts zu tun.

**Stand:** Kernel gebaut und in einer virtuellen Maschine getestet, Konfiguration und SELinux-Regeln geprüft. **Die ganze ROM wurde noch nie gebaut und nichts lief bisher auf einem Tablet.**

| Dokument | Inhalt |
|---|---|
| [Entscheidung zur Basis](docs/architektur.md) | Warum direkter Port, was wie angepasst wurde |
| [Feature-Matrix](docs/feature-matrix.md) | Jede Funktion mit Voraussetzung, Umsetzung, Test und Restrisiko |
| [Sicherheitsbewertung](docs/sicherheitsbewertung.md) | Was geschützt ist und was nicht |
| [Installation und Wiederherstellung](docs/installation-und-wiederherstellung.md) | Vom Entsperren bis zur Rettung |
| [Windows-Dual-Boot](docs/dual-boot.md) | Konflikte und empfohlener Weg |
| [Wartung und Updates](docs/wartung-und-updates.md) | Neue Versionen, Schlüssel, Update-Server |
| [Herkunft und Lizenzen](docs/herkunft-und-lizenzen.md) | Quellen und proprietäre Dateien |
| [Testbericht](docs/testbericht.md) | Was geprüft wurde und was fehlt |

## Build-Rechner

x86-64-Linux (Debian 13 oder Ubuntu 24.04), 64 GB RAM, 400 GB freier SSD-Platz, möglichst 16 oder mehr Threads. 32 GB RAM mit viel Swap
kann reichen, wird aber sehr langsam. `scripts/check-host.sh` prüft Speicher, Platz und Programme.

## Bauen

```
git clone basalt.bundle basalt && cd basalt
scripts/check-host.sh /pfad/zur/ssd
scripts/sync.sh /pfad/zur/ssd/basalt-src -j8     # Quellen holen, Signatur prüfen, Patches anwenden
cd /pfad/zur/ssd/basalt-src
B=/pfad/zu/basalt
$B/scripts/generate-keys.sh                       # nur einmal, danach sichern
$B/scripts/build-kernel.sh
$B/scripts/build.sh . userdebug                   # oder user
$B/scripts/release.sh <Build-Nummer>              # signieren und prüfen
```

Das Ergebnis liegt in `releases/<Build-Nummer>/publish/` mit `SHA256SUMS`. Kein Skript greift schreibend auf das Tablet zu.

Beim ersten vollständigen Build ist mit Fehlern im Userspace zu rechnen, weil dieser Teil hier nicht gebaut werden konnte.

## Auf einem Mietserver bauen

`scripts/server-setup.sh` richtet einen neuen Server mit Ubuntu 24.04 ein und baut selbstständig, sobald `basalt.bundle` hochgeladen ist.
Fehlt Arbeitsspeicher, legt es Auslagerungsspeicher an. Nötig sind mindestens 32 GB RAM und 500 GB SSD.

Zum Beispiel: Google Cloud `e2-highmem-8` (8 vCPUs, 64 GB, im kostenlosen Testguthaben möglich), Hetzner `CPX62` (16 vCPUs, 32 GB, 640 GB),
DigitalOcean CPU-Optimized (48 vCPUs, 96 GB, 600 GB).

Für Azure (kostenloses Konto mit Startguthaben) genügt `scripts/azure-start.sh` in der Cloud Shell (`link`, `retry`, `pause`, `delete` als
Argument). Das Skript liest die Grenzen des Kontos aus, sucht eine erlaubte Servergröße ab 4 Kernen und 32 GB RAM und bricht ab, wenn das
Konto kein Ausgabenlimit hat. Der Server holt den Quellcode selbst von GitHub, ist aus dem Internet nicht erreichbar und legt Stand und
Protokoll unter Adressen ab, die das Skript ausgibt. Nach einem Fehler wartet er bis zu 90 Minuten auf eine Korrektur im Repository und macht
damit weiter. Sonst hält er sich an, `retry` startet ihn wieder. Fertige Arbeit bleibt dabei erhalten.
Einen fertigen Build lädt der Server mit Prüfsummen in denselben Speicher, in einen Ordner mit der Buildnummer (mit angehängtem `-2`, falls es ihn schon gibt). Dateien über 4000 MiB
kommen in Teilen an (`cat <Datei>.part-* > <Datei>`). `delete` löscht auch diesen Speicher, die Dateien also vorher herunterladen.

Für Google Cloud erledigt `scripts/google-start.sh` in der Cloud Shell alle Schritte (`status`, `logs`, `delete` als Argument). Bei anderen Anbietern:

1. Server mit SSH-Schlüssel anlegen und den Inhalt von `scripts/server-setup.sh` bei „User data“ (Startskript) einfügen.
2. Quellcode hochladen: `scp basalt.bundle root@<IP-Adresse>:/root/`
3. Stand ansehen: `ssh root@<IP-Adresse> basalt-status`
4. Am Ende oder bei einem Fehler: `scp root@<IP-Adresse>:/root/basalt-logs.tar.gz .`
   Nach einer Korrektur setzt `basalt-build retry` beim fehlgeschlagenen Schritt fort.
5. **Server löschen**, nicht nur ausschalten. Ausgeschaltet kostet er weiter.

Der erste Build ist unsigniert und dient der Fehlersuche. Schlüssel für die Nutzung auf dem Tablet gehören nicht auf einen Mietserver:
`scripts/sign-on-pc.sh <Ordner im Speicher>` lädt den Build auf den eigenen PC und signiert ihn dort.

## Aufbau

- `manifests/`, `patches/`: festgelegte Quellen und alle Änderungen daran, nach Projektpfad sortiert
- `device/basalt/`: Produktdefinition, SELinux-Regeln, Overlay, Startanimation; Aussehen in `look/` (Hintergrund, Farben, Symbole, Startbildschirm), Wetter in `weather/`
- `scripts/`, `tools/`, `tests/`: Ablauf, Hilfsprogramme, Prüfungen

## Lizenz

Apache 2.0 ([LICENSE](LICENSE)). Patches stehen unter der Lizenz des Projekts, das sie ändern, Kernel-Patches also unter GPL 2.0.
