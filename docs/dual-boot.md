# Windows 11 als zweites System

Es wurde nichts partitioniert. Dieses Dokument prüft nur, ob BasaltOS den späteren Wunsch verbaut.

**Ergebnis:** BasaltOS und Windows passen auf dasselbe Tablet. Umgeschaltet wird mit einem Startmenü beim Einschalten, das
schon beim Bauen in `boot.img` kommt. Ein zweites Gerät und Root sind dafür nicht nötig. Das Menü ist gebaut und im Emulator
getestet, **auf dem Tablet noch nicht**. Die verbreiteten Umschalter, die Androids `boot`-Partition nachträglich verändern,
passen nicht zu Basalts Verified Boot.

## Startmenü

Nach dem Xiaomi-Logo erscheint „BasaltOS“ oder „Windows 11“ im Querformat. Entwurf und Zeichenroutine stammen von ChatGPT. Die Lautstärketasten wählen, Ein/Aus startet. Ohne Tastendruck
startet nach 5 Sekunden BasaltOS. Am unteren Rand steht, welche Tasten gelten. Zum Wechseln in beide Richtungen genügt ein normaler Neustart.

| Teil | Umsetzung |
|---|---|
| Ort | `boot.img` enthält hintereinander Kernel, Menü (`bootmenu/`, eigener Quellcode, 369 KB, davon 343 KB Bilddaten) und UEFI (3 MB). Der erste Befehl des Kernels springt ins Menü. |
| BasaltOS | Das Menü springt mit unveränderten Registern in den unveränderten Kernel. |
| Windows | Das Menü kopiert das UEFI an seine feste Adresse und startet es. Auf den Speicher des Tablets schreibt es nichts. |
| Laden bei ausgeschaltetem Tablet | Kein Menü, der Lademodus startet sofort. |
| Recovery und Fastbootd | Kein Menü. Das Pad 5 hat keine eigene Recovery-Partition, sie startet mit demselben Kernel aus `boot.img`. Das Menü erscheint nur, wenn der Bootloader `androidboot.force_normal_boot=1` übergibt. Danach entscheidet auch Android selbst. |
| Tasten nicht lesbar | BasaltOS startet nach 5 Sekunden. |

Bauen, nur auf Wunsch: `scripts/build-bootmenu.sh`, danach `BASALT_BOOTMENU=true scripts/build.sh`. Ohne die Variable
entsteht die ROM wie bisher, ohne Menü und ohne UEFI.

### Folgen

- **Verified Boot:** Menü und UEFI sind Teil von `boot.img`, ihr Hash steht in `vbmeta` und ist mit dem eigenen Schlüssel
  signiert. Solange der Bootloader offen ist, erzwingt er diese Prüfung nicht. Daran ändert das Menü nichts.
- **Updates:** Jedes BasaltOS-Update bringt das Menü wieder mit, in beiden Slots. Ein neues UEFI kommt nur mit einem neuen
  BasaltOS-Build. Nach einem Update zuerst BasaltOS starten: Jeder Start vor der Bestätigung zählt als Versuch, auch einer von
  Windows, und nach mehreren wechselt das Tablet auf die alte Version.
- **Windows-Updates:** Windows startet dabei mehrmals neu. Jedes Mal muss Windows im Menü gewählt werden.
- **Sicherheit in Android:** kein Root, kein neuer Dienst, keine neuen Rechte. Was Windows selbst darf, steht unter „Sicherheit“.
- **Binärdateien:** Das UEFI enthält Treiber von Qualcomm und Xiaomi ohne Quellcode. Ohne sie startet Windows auf diesem
  Tablet nicht. Das Skript lädt eine feste Version und prüft ihre SHA-256-Summe.

### Was offen ist

- **Größtes Risiko:** Der [DualBoot Kernel Patcher](https://github.com/Project-Aloha/DualBootKernelPatcher) startet das UEFI
  nach demselben Prinzip aus dem Kernel-Image. Laut
  [Anleitung](https://github.com/erdilS/Port-Windows-11-Xiaomi-Pad-5/blob/main/guide/English/dbkp-en.md) startet Windows
  damit bei etwa der Hälfte der Nutzer nicht. Die Ursache ist dort nicht genannt. Ob das Menü davon betroffen ist, zeigt nur
  der Test. Android betrifft das nicht.
- Drehrichtung: Oben liegt der rechte Rand des Panels (`BR_TURN=90`). So steht es auch im
  [Gerätebaum von Linux für das Pad 5](https://github.com/map220v/sm8150-mainline/blob/nabu-6.11/arch/arm64/boot/dts/qcom/sm8150-xiaomi-nabu.dts)
  (`rotation = <90>`), mit BasaltOS ist es nicht gemessen. Steht das Bild kopf, `BR_TURN` in `bootmenu/br_draw.h` auf 270 und
  `TARGET_RECOVERY_DEFAULT_ROTATION` in `device/basalt/nabu/board.mk` auf `ROTATION_LEFT` ändern, immer beide.
- Bildschirmadresse, Farbformat und Tastenregister stammen aus Kernel- und UEFI-Quellcode, nicht aus Messungen.
- Der Emulator hat weder Bildschirm noch Tasten des Tablets, und an der Stelle des UEFI lief ein kleines Testprogramm.

### Erster Test auf dem Tablet

Nach dem Entsperren, mit installiertem BasaltOS und nur mit Freigabe des Projektinhabers: `fastboot boot boot.img` lädt das Image mit Menü
in den Arbeitsspeicher, ohne etwas zu flashen. So lassen sich Bild, Tasten und der Start von BasaltOS prüfen. Hängt es, startet
langes Drücken von Ein/Aus wieder das installierte System. Windows lässt sich erst nach der Partitionierung testen.

## Stand der Windows-Projekte

- Die gepflegte Anleitung für das Pad 5 ist heute
  [Port-Windows-11-Xiaomi-Pad-5](https://github.com/erdilS/Port-Windows-11-Xiaomi-Pad-5). UEFI und Treiber kommen von
  [MiPad5-Windows-Releases](https://github.com/remtrik-stuff/MiPad5-Windows-Releases/releases) (Stand v2611.21), das UEFI
  stammt aus dem Umfeld von Project Aloha.
- Das Renegade Project selbst habe ich nicht im Detail prüfen können: Seine
  [Installationsseite](https://renegade-project.tech/en/install/) lieferte hier keinen Text.
- Treiber und UEFI vor v2501.27 können laut Anleitung den **Speicher des Tablets zerstören**. Für Windows 24H2 ist außerdem eine
  [Korrektur der Partitionstabelle](https://github.com/erdilS/Port-Windows-11-Xiaomi-Pad-5/blob/main/guide/English/fix-gpt-en.md)
  nötig, sonst droht der EDL-Modus.

## Konflikte

| Thema | Wirkung | Folge für BasaltOS |
|---|---|---|
| Partitionierung | Die Anleitung löscht `userdata` (Partition 31, die letzte) und legt sie kleiner neu an, dahinter `esp` und `win`. | `super`, `boot`, `metadata` bleiben. BasaltOS findet Partitionen über ihren Namen und braucht keine Änderung. **Alle Android-Daten gehen verloren.** |
| Platz | Bei 128 GB beginnt `userdata` nach etwa 11 GB. | Realistisch sind rund 55 GB für Android und 55 GB für Windows. |
| Laufendes Android-Update | Ein komprimiertes A/B-Update legt Daten vorübergehend in `userdata` ab. | Nur partitionieren, wenn kein Update ansteht und Android danach einmal gestartet wurde. |
| Kernel-Patcher (DBKP) | Schreibt ein UEFI in das `boot`-Image. | Der Hash in `vbmeta` stimmt nicht mehr, und jedes Update überschreibt den Patch. **Nicht verwenden**, das Startmenü ersetzt ihn. |
| Umschalt-App (WoA Helper) | Braucht Root in Android. | Root hebt das Sicherheitsmodell auf. **Nicht verwenden.** |
| Anleitungen mit `vbmeta-disabled` | Schalten die Prüfung aller Partitionen ab. | **Nicht verwenden.** |
| Originale Partitionstabelle | Mi Flash und `flash_all` können sie wiederherstellen. | Windows geht dabei verloren. |

## Sicherheit

- Windows kann auf den ganzen Speicher zugreifen, auch auf `boot`, `persist` und die verschlüsselte `userdata`.
  Wer Windows übernimmt, kann Android verändern. Bei entsperrtem Bootloader bemerkt das niemand sicher.
- Die Android-Daten bleiben verschlüsselt. Windows kann sie löschen, aber nicht lesen, solange Android nicht manipuliert wurde.
- Windows hat hier kein TPM. BitLocker ist deshalb schwächer als auf einem normalen PC.

Wer Android für vertrauliche Daten braucht, sollte auf Dual-Boot verzichten.

## Empfohlener Ablauf, wenn es so weit ist

1. BasaltOS zuerst installieren und einige Wochen testen. Partitionen und Daten sichern.
2. **Freigabe des Projektinhabers einholen**, erst dann partitionieren, nach der dann aktuellen Anleitung.
3. BasaltOS danach mit „Factory reset“ in der Recovery neu einrichten, damit `userdata` neu formatiert und verschlüsselt wird.
4. BasaltOS mit Startmenü bauen, mit `fastboot boot` testen und erst dann als Update installieren.
5. Startet Windows über das Menü nicht: Tablet in Fastboot, dann `fastboot boot <UEFI-Image>` von einem zweiten Gerät.

Dieser Ablauf ist nicht auf Hardware getestet.
