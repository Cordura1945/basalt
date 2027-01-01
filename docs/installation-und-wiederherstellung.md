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

- das Tablet mit dem Internet verbunden lassen. Laut [Xiaomi](https://www.mi.com/global/support/faq/details/KA-07238/)
  zählen nur Tage mit Verbindung,
- im verknüpften Xiaomi-Konto angemeldet bleiben, kein anderes Konto anmelden. Ein Kontowechsel startet die
  Zählung laut [Xiaomi](https://www.mi.com/global/support/faq/details/KA-07238/) neu,
- nicht auf Werkseinstellungen zurücksetzen,
- in den Entwickleroptionen „Mi Unlock-Status“ nicht noch einmal verknüpfen,
- HyperOS vorher nicht eigens aktualisieren. Die nötige Firmware kommt in Phase 2 dazu.

Von inoffiziellen Umgehungen der Wartezeit rate ich ab, sie können das Konto sperren.
Das Entsperren löscht alle Daten auf dem Tablet, also vorher sichern.

## Phase 1: Vorbereitung am Computer

1. Platform-Tools (`adb`, `fastboot`) von Google installieren.
2. Die ROM bauen, siehe [README](../README.md). Gebraucht werden ein `userdebug`-Build für die
   erste Sicherung und der `user`-Build für den Alltag. Tragen beide dieselben Schlüssel, passt der eine als
   Update auf den anderen. Der `userdebug`-Build darf auch mit Einmal-Schlüsseln signiert sein, die danach
   gelöscht werden. Dann braucht der Wechsel zum `user`-Build zwingend „Factory reset“ (Phase 3, Schritt 7).
   Der `user`-Build bekommt immer die eigenen Schlüssel, die nie auf einem gemieteten Rechner liegen.
   Builds von einem Mietserver signiert `scripts/sign-on-pc.sh <Ordner im Speicher>` auf dem eigenen PC,
   unter Windows in Ubuntu (WSL 2). Es lädt den Build, prüft ihn und legt das Ergebnis nach `BasaltOS` im
   Benutzerordner von Windows.
3. Beide originalen Xiaomi-Pakete für **EEA**, Version `OS1.0.6.0.TKXEUXM`, herunterladen:

   | Paket | MD5 | Zweck |
   |---|---|---|
   | [Recovery-Paket](https://bn.d.miui.com/OS1.0.6.0.TKXEUXM/miui_NABUEEAGlobal_OS1.0.6.0.TKXEUXM_d2d151c706_13.0.zip) | `d2d151c706af84deeef54ab08f279e42` | Prüfen der Vendor-Dateien |
   | [Fastboot-Paket](https://bn.d.miui.com/OS1.0.6.0.TKXEUXM/nabu_eea_global_images_OS1.0.6.0.TKXEUXM_20240914.0000.00_13.0_eea_dd27c36677.tgz) | `dd27c366778a5a305a2170af3551f428` | Firmware und Rettung |

   Das Tablet hat derzeit 1.0.1.0. LineageOS verlangt für die verwendeten Vendor-Dateien genau 1.0.6.0
   ([Quelle](https://github.com/LineageOS/lineage_wiki/blob/main/_data/devices/nabu.yml)). Die Prüfsummen
   stammen von [xmfirmwareupdater.com](https://xmfirmwareupdater.com/hyperos/nabu/stable/OS1.0.6.0.TKXEUXM), nicht von Xiaomi. MD5 erkennt nur Übertragungsfehler.
4. Das Fastboot-Paket entpacken und **`flash_all_lock.bat` und `flash_all_lock.sh` sofort löschen**. Sie unterscheiden sich
   von `flash_all` nur in der letzten Zeile, die den Bootloader sperrt. Im geprüften Paket (MD5 oben) enthält `flash_all`
   keinen Sperrbefehl und rührt `persist` nicht an. Der Anti-Rollback-Stand ist dort 1: Meldet das Tablet mehr, bricht
   das Skript vor dem ersten Schreiben ab.

Unter Windows erledigt `scripts/windows/vorbereiten.ps1` die Platform-Tools sowie Laden, Prüfen und Entpacken des
Fastboot-Pakets und löscht die Sperr-Skripte. Es ändert nichts am Tablet:
`powershell -ExecutionPolicy Bypass -File vorbereiten.ps1`

## Entsperren

1. Alles sichern, was auf dem Tablet bleiben soll. Das Entsperren löscht den Speicher.
2. Xiaomis [Mi Unlock](http://en.miui.com/unlock/) auf einem Windows-Rechner starten und mit **demselben** Konto wie auf dem
   Tablet anmelden. Andere Programme und Dienste, die das Entsperren versprechen, nicht verwenden.
3. Tablet ausschalten, Leiser + Ein/Aus halten, bis „FASTBOOT“ erscheint, anschließen und auf „Unlock“ klicken.
4. Nennt das Programm eine restliche Wartezeit, diese abwarten und am Tablet nichts ändern.

Die Erlaubnis läuft laut [Xiaomi](https://www.mi.com/global/support/faq/details/KA-07238/) nach einiger Zeit ab, das
Entsperren also nicht wochenlang aufschieben.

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
   Nennt das Tablet kein `anti`, ebenfalls **abbrechen**: `flash_all` behandelt einen fehlenden Wert wie 0.
   Der Pfad zum Paket darf **kein Leerzeichen** enthalten. `flash_all.bat` verwendet ihn ohne Anführungszeichen und
   scheitert sonst erst, nachdem es `boot` gelöscht hat.
   Unter Windows prüft `scripts/windows/pruefen.ps1` das alles und liest dabei nur.
   Wartet `fastboot` unter Windows endlos auf ein Gerät, fehlt der USB-Treiber. Er kommt mit Mi Unlock oder als
   [USB-Treiber von Google](https://developer.android.com/studio/run/win-usb). Dasselbe gilt für `adb` in der Recovery.
3. Akku über 60 %, gutes Kabel, kein USB-Hub. Dann `flash_all` aus dem Fastboot-Paket ausführen, nicht
   `flash_all_lock`. Nicht unterbrechen.
   Bricht es mit einem Fehler ab: in Fastboot bleiben, **nicht neu starten**, die Fehlermeldung festhalten und erst die
   Ursache klären. `boot` ist dann schon gelöscht, ein Neustart gelingt nicht mehr.
4. HyperOS einmal starten und WLAN, Ton, Kamera, Stift und Laden prüfen.

Damit ist die Firmware aktuell, und der Rettungsweg ist einmal erprobt, bevor er gebraucht wird.

## Phase 3: Sicherung und Installation

**Freigabepunkt 2.** Alle Dateien kommen aus dem eigenen `publish`-Ordner.

1. Dateien auf Übertragungsfehler prüfen: `sha256sum -c SHA256SUMS`. Die Signaturen des Images hat `release.sh` schon mit
   `verify_release.py` geprüft, die OTA-Datei prüft erst die Recovery.
2. `nabu-img-<Nummer>.zip` des **userdebug**-Builds entpacken und das Tablet in den Bootloader starten.
   Vorher unter Windows `pruefen.ps1 -ErwarteterSlot a` starten: `fastboot` schreibt hier nur in den aktiven Slot, und
   `flash_all` hat zuletzt a aktiv gesetzt. Ist b aktiv, hat sich seitdem etwas geändert: **anhalten**.
   Erst danach:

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

   Unter Windows geht es ohne Ubuntu mit `scripts/windows/sichern.ps1` (dasselbe Ergebnis, bisher nur mit einem
   nachgebildeten Tablet getestet): `powershell -ExecutionPolicy Bypass -File sichern.ps1`

   WSL sieht das Tablet nicht direkt. Dort das `adb` von Windows verwenden:
   `ADB=/mnt/c/<Pfad>/platform-tools/adb.exe scripts/backup-partitions.sh nabu-sicherung`

   **Nur weitermachen, wenn das Skript ohne Fehler endet und die Datei `COMPLETE` da ist.** Persönliche Daten und die schon
   ersetzten Boot-Images sind nicht enthalten.
   Die Sicherung enthält Schlüssel und Seriennummern. Verschlüsselt und an zwei Orten aufbewahren.
5. In der Recovery „Factory reset“, danach „Apply update“ und „Apply from ADB“:

   ```
   adb sideload nabu-ota_update-<Nummer>.zip
   ```
6. Erster Start. Die [Tests auf dem Tablet](testbericht.md#noch-offen-tests-auf-dem-tablet) mit dem
   userdebug-Build durchgehen. Er ist weniger geschützt, also keine persönlichen Daten darauf ablegen.
7. Danach denselben Weg mit dem **user**-Build, mit eigener Freigabe:

   - Den ersten Build nach dem ersten Start mindestens 15 Minuten laufen lassen. Erst dann ist das Virtual-A/B-Update
     abgeschlossen. In Fastboot muss `fastboot getvar snapshot-update-status` danach `none` melden.
   - `pruefen.ps1 -ErwarteterSlot b` starten, denn die Installation hat auf b gewechselt. Dann Schritt 2, 3 und 5 mit den
     Dateien des user-Builds, wieder mit „Factory reset“.
   - Kam der user-Build in Teilen auf den Laptop, setzt `scripts/windows/zusammensetzen.ps1` sie zusammen und prüft sie.

Beim Einrichten erscheint die Seite „Bootloader is unlocked“. Im Original fordert GrapheneOS dort zum Sperren auf
und bietet den Neustart in den Bootloader an. Beides ist in BasaltOS entfernt.

## Updates

In der Recovery ohne „Factory reset“ die neue `nabu-ota_update-*.zip` per `adb sideload` einspielen. Das
geht nur mit Dateien, die mit den eigenen Schlüsseln signiert sind. Vorher die Daten sichern, solange
Updates auf dem Tablet nicht erprobt sind.

## Wiederherstellung

| Lage | Weg |
|---|---|
| Startet nach der Installation nie, Recovery geht | Erst die Ursache klären. „Factory reset“ verwirft hier das Update und stellt den anderen Slot als aktiv ein (`HandleImminentDataWipe` in libsnapshot); danach muss die Installation wiederholt werden. |
| Startete schon einmal, jetzt nicht mehr, Recovery geht | Recovery, „Factory reset“. Hilft das nicht, OTA erneut per Sideload einspielen. |
| Nach einem Update kein Start | Nach mehreren Fehlversuchen sollte das Tablet selbst auf den alten Slot wechseln. Von Hand: `fastboot getvar current-slot`, dann `fastboot set_active a` oder `b`. |
| Recovery geht nicht, Fastboot geht | Phase 2 wiederholen (originales 1.0.6.0, `flash_all`, nicht `_lock`). |
| Partitionstabelle beschädigt | Das Fastboot-Paket enthält `gpt_both0.bin`; `fastboot flash partition:0 images/gpt_both0.bin` stellt die originale Tabelle her ([Beispiel](https://pocketblue.github.io/devices/xiaomi-nabu)). Löscht Android-Daten und ein installiertes Windows. |
| WLAN-/Bluetooth-Adresse oder Sensorabgleich weg | Einzelne Partition, meist `persist`, aus der eigenen Sicherung zurückschreiben. Nur als letztes Mittel, nie von einem anderen Gerät. |
| Weder Fastboot noch Recovery | EDL-Modus. Braucht ein von Xiaomi autorisiertes Konto, also Kundendienst. |

## Zurück zu HyperOS

Phase 2 ausführen, mit eigener Freigabe. Nach der Installation von BasaltOS ist Slot b normal, `pruefen.ps1` läuft dann
ohne `-ErwarteterSlot a`. Der Bootloader bleibt auch dann entsperrt, HyperOS läuft so.
