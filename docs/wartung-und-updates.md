# Wartung und Updates

Sicherheitsupdates für das System kommen von GrapheneOS, für Kernel und Gerätebaum von LineageOS. BasaltOS ist eine
kleine Schicht darüber. Je seltener sie wächst, desto länger bleibt sie pflegbar.

## Monatlicher Ablauf

1. **Neue Version wählen.** [GrapheneOS-Releases](https://grapheneos.org/releases) ansehen und in `scripts/lib.sh`
   `GRAPHENEOS_TAG` und `GRAPHENEOS_MANIFEST_COMMIT` ändern. Die Signatur des Tags prüft `sync.sh`.
2. **Gerätebaum.** Neue Commits der Zweige in `manifests/basalt.xml` (Attribut `upstream`) ansehen, dann `revision` ändern.
   Wichtig sind `kernel/xiaomi/sm8150`, `device/xiaomi/*`, `hardware/qcom-caf/*` und `vendor/xiaomi/*`.
3. **Apps.** `tools/update_apps.py` schreibt die aktuellen Versionen von F-Droid und den mitgelieferten Apps in
   `device/basalt/apps/apps.lock`. Unterschied ansehen, dann mit `scripts/fetch-apps.sh` laden und
   `APPS=<Ordner> tests/test_apps.py` ausführen. Auf dem Tablet aktualisiert F-Droid sie auch ohne neue Systemversion.
4. **Holen und patchen.** `scripts/sync.sh <Verzeichnis>`. Passt ein Patch nicht, hält das Skript an diesem Projekt an. Dort
   `git am --3way` verwenden, lösen und mit `tools/export_patches.sh` neu exportieren.
5. **Schnelle Prüfungen**, zusammen unter 10 Minuten:

   ```
   basalt/tests/check_product_config.sh .
   basalt/tests/check_sepolicy.py --checkpolicy out/host/linux-x86/bin/checkpolicy .
   AVB=external/avb python3 basalt/tests/test_verify_release.py
   sudo basalt/tests/duress/run_vold_test.sh system/vold
   basalt/tests/duress/run_java_test.sh frameworks/base
   ```
6. **Bauen.** `build-kernel.sh`, `build.sh`, `release.sh`.
7. **Testen**, zuerst die kurze Liste im [Testbericht](testbericht.md), dann per Sideload einspielen.

### Kernel-Korrekturen abgleichen

Neue Korrekturen erscheinen in kernel.org 5.10, OpenELA 4.14 und 5.4 und für Qualcomm-Treiber im LineageOS-Kernel für den SM8250 und in den Zweigen für verwandte Chips auf `git.codelinaro.org`. Deren Patches passen oft nur ungefähr und landen dann leicht in der falschen Funktion, deshalb jeden Treffer von Hand prüfen. Beim Übernehmen:

- Jede Korrektur bleibt ein eigener Patch mit ursprünglichem Autor und den Zeilen `CVE:` und `Origin:`. Anpassungen erklärt eine Zeile `[Basalt: …]`.
- In den Quellen nach späteren Commits suchen, die die Korrektur mit `Fixes:` nennen. Beim ersten Abgleich brachten mehrere Korrekturen selbst Fehler mit.
- `kfree_rcu()` verträgt in 4.14 kein `NULL`, `guard()` und XArray gibt es dort nicht. Solche Stellen kompilieren teilweise trotzdem.
- Offene CVEs stehen in der [Liste](kernel-sicherheitskorrekturen.md). Die Kamera-Treiber sind als Nächstes sinnvoll.
- Danach den Kernel bauen und `tests/kernel/run_qemu.sh` ausführen. Kommen Korrekturen im LineageOS-Kernel an, entfällt der eigene Patch.

Bei einem Sprung auf eine neue Android-Version zuerst warten, bis LineageOS nabu darauf unterstützt, und die Patches unter
`patches/system`, `patches/hardware` und `patches/packages` mit deren Stand vergleichen. Einige gehören dort zum Standard.

## Wann das Projekt enden sollte

GrapheneOS veröffentlicht nur Updates für die jeweils neueste Android-Version. Wenn LineageOS nabu nicht mehr pflegt oder eine neue
Android-Version Kernel 4.14 endgültig ausschließt, gibt es keine Sicherheitsupdates mehr. Ab da sollte das Tablet keine vertraulichen Daten
mehr tragen.

## Schlüssel

- `scripts/generate-keys.sh` legt sie einmalig an, mit Passphrase verschlüsselt. **Verlust heißt:** kein Update ohne Löschen des Tablets.
- `keys/nabu-kernel-modules.pem` ist unverschlüsselt. Er signiert nur Kernelmodule, von denen BasaltOS keine ausliefert. Er
  gehört trotzdem nicht in ein öffentliches Repository, und ohne ihn ist das Kernel-Image nicht bitgenau wiederholbar.
- Sicherung verschlüsselt an zwei Orten, nie auf dem Build-Rechner allein.

## Eigener Update-Server (optional)

Der Updater von GrapheneOS ist nicht enthalten, weil er sonst `releases.grapheneos.org` fragen würde. Für Updates über das Netz:

1. Einen HTTPS-Webspace für statische Dateien einrichten und den Inhalt von `releases/<Nummer>/publish/` hochladen. Die Dateien
   `nabu-stable`, `nabu-beta` und `nabu-alpha` sind die Kanäle, die der Updater liest.
2. Die Adresse in `packages/apps/Updater/res/values/config.xml` (`url`) per Patch ändern und das Paket `Updater` in
   `device/basalt/nabu/nabu.mk` aufnehmen. `OFFICIAL_BUILD` bleibt ungesetzt.

Der Server braucht keine Schlüssel: Das Tablet nimmt nur Pakete an, die mit den eigenen Schlüsseln signiert und nicht älter sind. Vorher
muss ein A/B-Update auf dem Tablet erfolgreich getestet sein, weil BasaltOS dafür den nachgerüsteten Kernel-Treiber `dm-user` verwendet.

## Nächste sinnvolle Arbeiten

1. Vollständiger Build und erste Tests auf dem Tablet.
2. Notfall-PIN auf dem Tablet prüfen (siehe [Testbericht](testbericht.md)). Danach entscheiden, ob der UFS-Befehl „Purge“ im Kernel
   ergänzt wird. Er würde auch alte Kopien im Speicher löschen, lässt sich ohne das Tablet aber nicht sinnvoll testen.
3. Kernel-Fixes von OpenELA und Qualcomm regelmäßig abgleichen.
4. Übernommene Einstellungen für den Stift prüfen.
