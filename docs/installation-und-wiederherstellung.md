# Installation und Wiederherstellung

> **Stand:** Dieser Ablauf wurde noch auf keinem Pad 5 ausprobiert. Er folgt der
> [Installationsanleitung von LineageOS für nabu](https://wiki.lineageos.org/devices/nabu/install)
> und den Partitionen im Gerätebaum. Kein Skript dieses Projekts schreibt auf das Tablet, jeder
> `fastboot`-Befehl unten wird von Hand ausgeführt.

## Zwei Regeln, die immer gelten

1. **Den Bootloader nicht wieder sperren.** Es ist nicht bekannt, ob die Xiaomi-Firmware ein mit
   eigenem Schlüssel signiertes System bei gesperrtem Bootloader startet. Falls nicht, startet das Tablet
   danach nicht mehr. Deshalb nie `fastboot flashing lock`, `fastboot oem lock`, `flash_all_lock` oder in
   Mi Flash „clean all and lock“ verwenden. Mi Flash hat das Sperren **voreingestellt**
   ([Xiaomi](https://www.mi.com/global/support/faq/details/KA-07238/)).
2. **Keine ältere Firmware mit niedrigerem Anti-Rollback-Stand einspielen.** Xiaomis Schutz gilt auch bei
   entsperrtem Bootloader. Danach hilft nur noch der EDL-Modus mit einem autorisierten Konto
   ([XDA](https://www.xda-developers.com/xiaomi-anti-rollback-protection-brick-phone)).

## Phase 0: bis zur Entsperrung

Am Tablet ist nichts zu tun. Damit eine laufende Wartezeit nicht neu beginnt:

- im verknüpften Xiaomi-Konto angemeldet bleiben, kein anderes Konto anmelden. Ein Kontowechsel startet die
  Zählung laut [Xiaomi](https://www.mi.com/global/support/faq/details/KA-07238/) neu,
- nicht auf Werkseinstellungen zurücksetzen,
- in den Entwickleroptionen „Mi Unlock-Status“ nicht noch einmal verknüpfen,
- HyperOS vorher nicht eigens aktualisieren. Die nötige Firmware kommt in Phase 2 dazu.

Von inoffiziellen Umgehungen der Wartezeit rate ich ab, sie können das Konto sperren.
Das Entsperren löscht alle Daten auf dem Tablet, also vorher sichern.

## Phase 1: Vorbereitung am Computer

1. Platform-Tools (`adb`, `fastboot`) von Google installieren.
2. Die ROM bauen und signieren, siehe [README](../README.md). Gebraucht werden ein `userdebug`-Build für die
   erste Sicherung und der `user`-Build für den Alltag, beide mit denselben Schlüsseln signiert.
3. Beide originalen Xiaomi-Pakete für **EEA**, Version `OS1.0.6.0.TKXEUXM`, herunterladen:

   | Paket | MD5 | Zweck |
   |---|---|---|
   | [Recovery-Paket](https://bn.d.miui.com/OS1.0.6.0.TKXEUXM/miui_NABUEEAGlobal_OS1.0.6.0.TKXEUXM_d2d151c706_13.0.zip) | `d2d151c706af84deeef54ab08f279e42` | Prüfen der Vendor-Dateien |
   | [Fastboot-Paket](https://xmfirmwareupdater.com/hyperos/nabu/stable/OS1.0.6.0.TKXEUXM) | `dd27c366778a5a305a2170af3551f428` | Firmware und Rettung |

   Das Tablet hat derzeit 1.0.1.0. LineageOS verlangt für die verwendeten Vendor-Dateien genau 1.0.6.0
   ([Quelle](https://github.com/LineageOS/lineage_wiki/blob/main/_data/devices/nabu.yml)). Die Prüfsummen
   stammen von xmfirmwareupdater.com, nicht von Xiaomi. MD5 erkennt nur Übertragungsfehler.
4. Im Fastboot-Paket `flash_all.sh` (Linux) oder `flash_all.bat` lesen: Es darf kein `lock` enthalten, und die
   Zeile `CURRENT_ANTI_VER` nennt den Anti-Rollback-Stand des Pakets.

## Phase 2: originale Firmware auf 1.0.6.0 bringen

**Freigabepunkt 1.** Dieser Schritt schreibt auf das Tablet und löscht alle Daten.

1. Tablet ausschalten, Leiser + Ein/Aus halten, bis „FASTBOOT“ erscheint.
2. Nur lesen:

   ```
   fastboot getvar product     # muss nabu sein
   fastboot getvar unlocked    # muss yes sein
   fastboot getvar anti        # Anti-Rollback-Stand des Tablets
   fastboot getvar current-slot
   ```

   Ist `anti` größer als `CURRENT_ANTI_VER` im Paket: **abbrechen**.
3. Akku über 60 %, gutes Kabel, kein USB-Hub. Dann `flash_all` aus dem Fastboot-Paket ausführen, nicht
   `flash_all_lock`. Nicht unterbrechen.
4. HyperOS einmal starten und WLAN, Ton, Kamera, Stift und Laden prüfen.

Damit ist die Firmware aktuell, und der Rettungsweg ist einmal erprobt, bevor er gebraucht wird.

## Phase 3: Sicherung und Installation

**Freigabepunkt 2.** Alle Dateien kommen aus dem eigenen `publish`-Ordner.

1. Dateien auf Übertragungsfehler prüfen: `sha256sum -c SHA256SUMS`. Die Signaturen des Images hat `release.sh` schon mit
   `verify_release.py` geprüft, die OTA-Datei prüft erst die Recovery.
2. `nabu-img-<Nummer>.zip` des **userdebug**-Builds entpacken und im Bootloader:

   ```
   fastboot flash dtbo dtbo.img
   fastboot flash boot boot.img
   fastboot flash vendor_boot vendor_boot.img
   fastboot flash vbmeta vbmeta.img
   ```

   Ohne `--disable-verity` und ohne `--disable-verification`.
3. Tablet ausschalten, Lauter + Ein/Aus halten, bis das Xiaomi-Logo erscheint. Es startet die Recovery.
4. Noch vor der Installation die gerätespezifischen Partitionen sichern (liest nur):

   ```
   scripts/backup-partitions.sh nabu-sicherung
   ```

   **Nur weitermachen, wenn das Skript ohne Fehler endet und die Datei `COMPLETE` da ist.** Persönliche Daten und die schon
   ersetzten Boot-Images sind nicht enthalten.
   Die Sicherung enthält Schlüssel und Seriennummern. Verschlüsselt und an zwei Orten aufbewahren.
5. In der Recovery „Factory reset“, danach „Apply update“ und „Apply from ADB“:

   ```
   adb sideload nabu-ota_update-<Nummer>.zip
   ```
6. Erster Start. Die [Tests auf dem Tablet](testbericht.md#noch-offen-tests-auf-dem-tablet) mit dem
   userdebug-Build durchgehen. Er ist weniger geschützt, also keine persönlichen Daten darauf ablegen.
7. Danach denselben Weg mit dem **user**-Build, wieder mit „Factory reset“.

Beim Einrichten erscheint die Seite „Bootloader is unlocked“. Im Original fordert GrapheneOS dort zum Sperren auf
und bietet den Neustart in den Bootloader an. Beides ist in BasaltOS entfernt.

## Updates

In der Recovery ohne „Factory reset“ die neue `nabu-ota_update-*.zip` per `adb sideload` einspielen. Das
geht nur mit Dateien, die mit den eigenen Schlüsseln signiert sind. Vorher die Daten sichern, solange
Updates auf dem Tablet nicht erprobt sind.

## Wiederherstellung

| Lage | Weg |
|---|---|
| Startet nicht, Recovery geht | Recovery, „Factory reset“. Hilft das nicht, OTA erneut per Sideload einspielen. |
| Nach einem Update kein Start | Nach mehreren Fehlversuchen sollte das Tablet selbst auf den alten Slot wechseln. Von Hand: `fastboot getvar current-slot`, dann `fastboot set_active a` oder `b`. |
| Recovery geht nicht, Fastboot geht | Phase 2 wiederholen (originales 1.0.6.0, `flash_all`, nicht `_lock`). |
| Partitionstabelle beschädigt | Das Fastboot-Paket enthält `gpt_both0.bin`; `fastboot flash partition:0 images/gpt_both0.bin` stellt die originale Tabelle her ([Beispiel](https://pocketblue.github.io/devices/xiaomi-nabu)). Löscht Android-Daten und ein installiertes Windows. |
| WLAN-/Bluetooth-Adresse oder Sensorabgleich weg | Einzelne Partition, meist `persist`, aus der eigenen Sicherung zurückschreiben. Nur als letztes Mittel, nie von einem anderen Gerät. |
| Weder Fastboot noch Recovery | EDL-Modus. Braucht ein von Xiaomi autorisiertes Konto, also Kundendienst. |

## Zurück zu HyperOS

Phase 2 ausführen. Der Bootloader bleibt auch dann entsperrt, HyperOS läuft so.
