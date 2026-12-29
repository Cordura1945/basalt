# Windows 11 als zweites System

Es wurde nichts partitioniert. Dieses Dokument prüft nur, ob BasaltOS den späteren Wunsch verbaut.

**Ergebnis:** BasaltOS und Windows passen auf dasselbe Tablet. Empfohlen ist, Windows über ein UEFI zu starten,
das `fastboot boot` nur in den Arbeitsspeicher lädt. Die verbreiteten Umschalter, die Androids `boot`-Partition verändern,
passen nicht zu Basalts Verified Boot.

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
| Kernel-Patcher (DBKP) | Schreibt ein UEFI in das `boot`-Image. | Der Hash in `vbmeta` stimmt nicht mehr, und jedes Update überschreibt den Patch. **Nicht verwenden.** |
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
4. Windows bei Bedarf starten: Tablet in Fastboot, dann `fastboot boot <UEFI-Image>`. An Android ändert sich dadurch nichts.
   Der Nachteil ist, dass zum Umschalten ein zweites Gerät mit `fastboot` nötig ist.

Dieser Ablauf ist nicht auf Hardware getestet.
