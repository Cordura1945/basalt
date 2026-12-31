# Sicherheitskorrekturen im Kernel

Stand 26. Dezember 2026. Verglichen wurde der festgelegte LineageOS-Kernel `2f6fa004a57d` mit den 49 Basalt-Patches davor.

**Ergebnis:** 298 Korrekturen sind einzeln übernommen (Patches 0050 bis 0347), 240 davon mit CVE-Nummer. Der Kernel baut damit, und die
28 Prüfungen in QEMU bestehen. **Auf einem Tablet lief er noch nicht.** 1.286 CVEs bleiben offen, siehe unten.

## Quellen

| Quelle | Stand | Befund |
|---|---|---|
| OpenELA 4.14 | 4.14.357 vom 13. März 2026, neuester Stand | Im LineageOS-Kernel schon vollständig enthalten, nichts zu übernehmen |
| kernel.org 5.10 | 5.10.276 vom 1. Dezember 2026 | 191 Korrekturen |
| OpenELA 5.4 | 5.4.305 vom 2. November 2026 | 60 Korrekturen |
| kernel.org 4.19 | 4.19.325, wird nicht mehr gepflegt | 7 Korrekturen |
| Qualcomm, neuester Stand für den SM8150 | Kernel, Ton- und WLAN-Treiber mit Tag `LA.UM.9.1.r1-16400-SMxxx0.QSSI14.0` | Im LineageOS-Kernel schon vollständig enthalten, nichts zu übernehmen |
| Qualcomm, über LineageOS | LineageOS-Kernel für den SM8250 vom 9. Dezember 2026, dort sind Qualcomms Korrekturen eingepflegt | 19 Korrekturen |
| Qualcomm, direkt | Neuere Zweige für verwandte Chips auf `git.codelinaro.org`, bis 16. Dezember 2026 | 21 Korrekturen |
| CVE-Zuordnung | Liste der kernel.org-CVEs vom 24. Dezember 2026 | – |

Für den SM8150 hat Qualcomm nach diesem Tag keinen neueren veröffentlicht. Spätere Fehler in denselben Treibern sind nur in den Zweigen für andere
Chips behoben (`SMxx50`, `KAMORTA`, `SDM660`, `LAHAINA`, `MANNAR`). Aus deren Kernel, WLAN- und Ton-Treibern wurden die Korrekturen
gesucht, deren Titel auf einen Speicher-, Längen- oder Sperrfehler hinweist. Qualcomm nennt in den Commits meist keine CVE-Nummer, deshalb fehlt sie in der Liste.

## Auswahl

Zuerst kam, was auf dem Tablet erreichbar ist: aus dem Netz (IPv4, IPv6, WLAN, VPN), durch angesteckte USB-Geräte, durch Apps (Sockets, Binder,
Grafik, DSP, `futex`, Dateisysteme, Ton) und durch Hardware-Dienste. Teile, die nabu nicht baut, blieben außen vor. 41 Patches mussten von Hand
an 4.14 angepasst werden, jeder nennt den Grund in einer Zeile `[Basalt: …]`. Spätere Korrekturen der übernommenen Korrekturen (`Fixes:`) wurden
gesucht und, soweit sie 4.14 betreffen, mit übernommen. Keine Kerneloption wurde geändert.

## Was offen bleibt

Die Zahlen folgen der CVE-Liste von kernel.org. Sie vergibt fast jeder Fehlerkorrektur eine Nummer. Ein Eintrag beweist also keine
ausnutzbare Lücke, und ein fehlender Eintrag keine Sicherheit.

| Gruppe | Anzahl | Bedeutung |
|---|---|---|
| Keine Rückportierung | 589 | Nur in Kerneln neuer als 5.10 behoben, die Übertragung wäre eigene Entwicklung |
| Passt nicht ohne Anpassung | 339 | Der Code in 4.14 weicht ab, die Übertragung ist Handarbeit |
| Passt, nicht übernommen | 358 | Nach Durchsicht der Titel und Dateien zurückgestellt: nur mit Systemrechten erreichbar, im Tablet nicht benutzt oder geringe Wirkung |

Alle 1.286 stehen mit Datei und Bewertung in [`kernel-cves-offen.tsv`](kernel-cves-offen.tsv). 430 davon haben eine CVSS-Bewertung ab 7. Weitere 3.928 CVEs
betreffen Dateien, die der nabu-Kernel nicht baut. Einige offene Einträge sind in 4.14 anders gelöst, zum Beispiel die Binder-Fehler
CVE-2026-64468 und CVE-2026-64469 und die Längenprüfung in CVE-2025-37810.

Bekannte Lücken in erreichbaren oder größeren Teilen, die noch Arbeit brauchen:

- **Kamera (Qualcomm):** Die Bandbreiten-Einstellung des Bildprozessors liest Daten zweimal aus gemeinsamem Speicher, und die
  Speicherverwaltung zählt Verweise nicht vollständig. Erreichbar über den Kameradienst. Quellen: `4d0d0f5dfe18` und `55069d35504c` im SM8250-Kernel.
- **Ton (Qualcomm):** Vier Korrekturen für gleichzeitige Zugriffe in den Treibern für Spracherkennung (LSM) und komprimierte Wiedergabe passen nicht zum
  Code in 4.14 und müssten neu geschrieben werden. Erreichbar über den Audiodienst. Quellen: `b7a1578`, `a2a24e4`, `a104ea1` und `1c6f0f0` in Qualcomms audio-kernel.
- **WLAN (Qualcomm):** Zwei Längenprüfungen für eigene Beacons (Hotspot und Wi-Fi Direct, Daten kommen aus der Firmware) und einige nicht freigegebene
  Verweise fehlen. Quellen: `d59f0d5`, `4117e36` und `9f16b48` in Qualcomms WLAN-Treiber.
- **USB:** CVE-2024-26659 (Fehlerbehandlung im xHCI-Treiber) und CVE-2025-68287 (dwc3) brauchen größere Umbauten.
- **Netz:** CVE-2025-40074 (Lebensdauer von Netzwerkgeräten in Routen) hängt an Umbauten, die 4.14 nicht hat.
- **ext4 und f2fs:** Viele Prüfungen gegen absichtlich beschädigte Dateisysteme fehlen. Android bindet solche nur von internen Partitionen ein.
- **Bluetooth im Kernel:** Offen, aber der nabu-Kernel enthält keinen Treiber dafür. Android spricht den Chip selbst an.
- **Firmware** von WLAN, GPU, DSP und TrustZone lässt sich so nicht korrigieren.

## Prüfung

- Alle Patches passen in Reihenfolge auf den festgelegten Commit und ergeben denselben Quelltext wie die Arbeitskopie.
- Vollständiger Build mit LTO, CFI und Shadow Call Stack, die 318 geforderten Optionen sind unverändert.
- 28 von 28 Prüfungen in QEMU. Sie prüfen die Basalt-Funktionen und dass der Kernel startet, **nicht** jede einzelne Korrektur.
- Qualcomm-Treiber (GPU, DSP, Kamera, Ton, TrustZone-Schnittstelle), WLAN und USB laufen in QEMU nicht oder nur teilweise. Sie sind nur kompiliert und durchgesehen und
  müssen auf dem Tablet getestet werden.

## Übernommene Korrekturen

„Angepasst“ heißt: von Hand an 4.14 angeglichen.

| Patch | Korrektur | CVE | Herkunft | Angepasst |
|---|---|---|---|---|
| 0050 | net: add dev\_net\_rcu() helper | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/0c009aaa2dbeb8b5b2d877f94076553529ab606e) | ja |
| 0051 | ALSA: usb-audio: Cancel pending work at closing a MIDI substream | CVE-2022-49545 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/40bdb5ec957aca5c5c1924602bef6b0ab18e22d3) | ja |
| 0052 | net: fix UAF issue in nfqnl\_nf\_hook\_drop() when ops\_init() failed | CVE-2022-50780 | [kernel.org 4.19.y](https://github.com/gregkh/linux/commit/5a2ea549be94924364f6911227d99be86e8cf34a) |  |
| 0053 | udplite: Fix NULL pointer dereference in \_\_sk\_mem\_raise\_allocated(). | CVE-2023-54004 | [kernel.org 4.19.y](https://github.com/gregkh/linux/commit/cc56de054d828935aa37734b479f82fa34b5f9bd) | ja |
| 0054 | arp: Prevent overflow in arp\_req\_get(). | CVE-2024-26733 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/dbc9b22d0ed319b4e29034ce0a3fe32a3ee2c587) | ja |
| 0055 | net/ipv6: avoid possible UAF in ip6\_route\_mpath\_notify() | CVE-2024-26852 | [kernel.org 4.19.y](https://github.com/gregkh/linux/commit/31ea5bcc7d4cd1423de6be327a2c034725704136) |  |
| 0056 | drm/client: Fully protect modes[] with dev->mode\_config.mutex | CVE-2024-35950 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/5a2f957e3c4553bbb100504a1acfeaeb33f4ca4e) |  |
| 0057 | ipv6: prevent possible NULL dereference in rt6\_probe() | CVE-2024-40960 | [kernel.org 4.19.y](https://github.com/gregkh/linux/commit/f0cda984e4e634b221dbf9642b8ecc5b4806b41e) |  |
| 0058 | vfs: Don't evict inode under the inode lru traversing context | CVE-2024-45003 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/3525ad25240dfdd8c78f3470911ed10aa727aa72) |  |
| 0059 | selinux,smack: don't bypass permissions check in inode\_setsecctx hook | CVE-2024-46695 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2dbc4b7bac60b02cc6e70d05bf6a7dfd551f9dda) |  |
| 0060 | security/keys: fix slab-out-of-bounds in key\_task\_permission | CVE-2024-50301 | [kernel.org 4.19.y](https://github.com/gregkh/linux/commit/c3ce634ad953ce48c75c39bdfd8b711dd95f346f) |  |
| 0061 | net: do not delay dst\_entries\_add() in dst\_release() | CVE-2024-50036 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/547087307bc19417b4f2bc85ba9664a3e8db5a6a) |  |
| 0062 | netlink: terminate outstanding dump on socket close | CVE-2024-53140 | [kernel.org 4.19.y](https://github.com/gregkh/linux/commit/114a61d8d94ae3a43b82446cf737fd757021b834) |  |
| 0063 | mm: revert "mm: shmem: fix data-race in shmem\_getattr()" | CVE-2024-53136 | [kernel.org 4.19.y](https://github.com/gregkh/linux/commit/36b537e8f302f670c7cf35d88a3a294443e32d52) |  |
| 0064 | net/ipv6: release expired exception dst cached in socket | CVE-2024-56644 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/a95808252e8acc0123bacd2dff8b9af10bc145b7) | ja |
| 0065 | HID: wacom: fix when get product name maybe null pointer | CVE-2024-56629 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/d031eef3cc2e3bf524509e38fb898e5335c85c96) |  |
| 0066 | net: inet6: do not leave a dangling sk pointer in inet6\_create() | CVE-2024-56600 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/f2709d1271cfdf55c670ab5c5982139ab627ddc7) |  |
| 0067 | net: inet: do not leave a dangling sk pointer in inet\_create() | CVE-2024-56601 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/f8a3f255f7509a209292871715cda03779640c8d) |  |
| 0068 | af\_packet: avoid erroring out after sock\_init\_data() in packet\_create() | CVE-2024-56606 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/71b22837a5e55ac27d6a14b9cdf2326587405c4f) |  |
| 0069 | selinux: ignore unknown extended permissions | CVE-2024-57931 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/f45a77dd24ae9ddb474303ec3975c376bd99fc51) |  |
| 0070 | af\_packet: fix vlan\_get\_protocol\_dgram() vs MSG\_PEEK | CVE-2024-57901 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/560cbdd26b510626f3f4f27d34c44dfd3dd3499d) |  |
| 0071 | af\_packet: fix vlan\_get\_tci() vs MSG\_PEEK | CVE-2024-57902 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/66ffb0cf2125dcf9e902eede4a43653a24fd9cb2) |  |
| 0072 | ipv6: avoid possible NULL deref in rt6\_uncached\_list\_flush\_dev() | CVE-2024-47707 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/a61a174280dad99f25a7dee920310885daf2552b) |  |
| 0073 | net: fix data-races around sk->sk\_forward\_alloc | CVE-2024-53124 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/695fb0b9aecfd5dd5b2946ba8897ac2c1eef654d) |  |
| 0074 | media: uvcvideo: Fix double free in error path | CVE-2024-57980 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/d6e5ba2516c5bef87c1fcb8189b6f3cad7c64b2d) |  |
| 0075 | vrf: use RCU protection in l3mdev\_l3\_out() | CVE-2025-21791 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/6ccaa5797f5362a2aad6baa6ddaf4715ac2dd51e) |  |
| 0076 | HID: multitouch: Add NULL check in mt\_input\_configured | CVE-2024-58020 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/a04d96ef67a42165f93194eef22a270acba4b74c) |  |
| 0077 | USB: hub: Ignore non-compliant devices with too many configs or interfaces | CVE-2025-21776 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/49f077106fa07919a6a6dda99bb490dd1d1a8218) |  |
| 0078 | ipv6: use RCU protection in ip6\_default\_advmss() | CVE-2025-21765 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/78ad057472d8c76e0602402269222f9f9c698790) |  |
| 0079 | ndisc: use RCU protection in ndisc\_alloc\_skb() | CVE-2025-21764 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/96fc896d0e5b37c12808df797397fb16f3080879) |  |
| 0080 | arp: use RCU protection in arp\_xmit() | CVE-2025-21762 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/10f555e3f573d004ae9d89b3276abb58c4ede5c3) |  |
| 0081 | ndisc: extend RCU protection in ndisc\_send\_skb() | CVE-2025-21760 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/10a1f3fece2f0d23a3a618b72b2b4e6f408ef7d1) |  |
| 0082 | USB: gadget: f\_midi: f\_midi\_complete to call queue\_work | CVE-2025-21859 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/727dee0857946b85232526de4f5a957fe163e89a) | ja |
| 0083 | wifi: cfg80211: regulatory: improve invalid hints checking | CVE-2025-21910 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/62b1a9bbfebba4b4c2bb6c1ede9ef7ecee7a9ff6) |  |
| 0084 | tracing: Fix oob write in trace\_seq\_to\_buffer() | CVE-2025-37923 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/f4b0174e9f18aaba59ee6ffdaf8827a7f94eb606) |  |
| 0085 | \_\_legitimize\_mnt(): check for MNT\_SYNC\_UMOUNT should be under mount\_lock | CVE-2025-38058 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/628fb00195ce21a90cf9e4e3d105cd9e58f77b40) |  |
| 0086 | do\_change\_type(): refuse to operate on unmounted/not ours mounts | CVE-2025-38498 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/787937c4e373f1722c4343e5a5a4eb0f8543e589) |  |
| 0087 | HID: usbhid: Eliminate recurrent out-of-bounds bug in usbhid\_parse() | CVE-2025-38103 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/7a6d6b68db128da2078ccd9a751dfa3f75c9cf5b) |  |
| 0088 | posix-cpu-timers: fix race between handle\_posix\_cpu\_timers() and posix\_cpu\_timer\_del() | CVE-2025-38352 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/78a4b8e3795b31dae58762bc091bb0f4f74a2200) |  |
| 0089 | arm64/ptrace: Fix stack-out-of-bounds read in regs\_get\_kernel\_stack\_nth() | CVE-2025-38320 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/64773b3ea09235168a549a195cba43bb867c4a17) |  |
| 0090 | netlink: Fix wraparounds of sk->sk\_rmem\_alloc. | CVE-2025-38465 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/9da025150b7c14a8390fc06aea314c0a4011e82c) |  |
| 0091 | usb: gadget: configfs: Fix OOB read on empty string write | CVE-2025-38497 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/78b41148cfea2a3f04d87adf3a71b21735820a37) |  |
| 0092 | HID: core: ensure the allocated report buffer can contain the reserved report ID | CVE-2025-38495 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/7228e36c7875e4b035374cf68ca5e44dffa596b2) |  |
| 0093 | HID: core: do not bypass hid\_hw\_raw\_request | CVE-2025-38494 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/dd8e8314f2ce225dade5248dcfb9e2ac0edda624) |  |
| 0094 | ipv6: reject malicious packets in ipv6\_gso\_segment() | CVE-2025-38572 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/5dc60b2a00ed7629214ac0c48e43f40af2078703) |  |
| 0095 | f2fs: fix to avoid panic in f2fs\_evict\_inode | CVE-2025-38577 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/15df59809c54fbd687cdf27efbd2103a937459be) |  |
| 0096 | net/packet: fix a race in packet\_set\_ring() and packet\_notifier() | CVE-2025-38617 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/18f13f2a83eb81be349a9757ba2141ff1da9ad73) |  |
| 0097 | usb: gadget : fix use-after-free in composite\_dev\_cleanup() | CVE-2025-38555 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/dba96dfa5a0f685b959dd28a52ac8dab0b805204) |  |
| 0098 | fs: Prevent file descriptor table allocations exceeding INT\_MAX | CVE-2025-39756 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/b4159c5a90c03f8acd3de345a7f5fc63b0909818) |  |
| 0099 | media: uvcvideo: Fix 1-byte out-of-bounds read in uvc\_parse\_format() | CVE-2025-38680 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/9ad554217c9b945031c73df4e8176a475e2dea57) |  |
| 0100 | fs/buffer: fix use-after-free when call bh\_read() helper | CVE-2025-39691 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/70a09115da586bf662c3bae9c0c4a1b99251fad9) |  |
| 0101 | udp: Fix memory accounting leak. | CVE-2025-22058 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/13550273171f5108b1ac572d8f72f4256ab92854) |  |
| 0102 | Input: uinput - zero-initialize uinput\_ff\_upload\_compat to avoid info leak | CVE-2025-40035 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/1b317796013f666ae5040edbf0f230ec61496d42) |  |
| 0103 | usbnet: Prevents free active kevent | CVE-2025-68312 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/285d4b953f2ca03c358f986718dd89ee9bde632e) |  |
| 0104 | ipv4: route: Prevent rt\_bind\_exception() from rebinding stale fnhe | CVE-2025-68241 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/69d35c12168f9c59b159ae566f77dfad9f96d7ca) |  |
| 0105 | usb: storage: Fix memory leak in USB bulk transport | CVE-2025-68288 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/83f0241959831586d9b6d47f6bd5d3dec8f43bf0) |  |
| 0106 | crypto: authencesn - reject too-short AAD (assoclen&lt;8) to match ESP/ESN spec | CVE-2026-23060 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/df22c9a65e9a9daa368a72fed596af9d7d5876bb) |  |
| 0107 | ALSA: usb-audio: Fix use-after-free in snd\_usb\_mixer\_free() | CVE-2026-23089 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/51b1aa6fe7dc87356ba58df06afb9677c9b841ea) |  |
| 0108 | f2fs: fix to avoid UAF in f2fs\_write\_end\_io() | CVE-2026-23234 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/0fb58aff0dafd6837cc91f4154f3ed6e020358fa) |  |
| 0109 | HID: magicmouse: Do not crash on missing msc->input | CVE-2026-43140 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/db5ba06e7af9325519a03e52fccf4a9e7c1fd9b2) |  |
| 0110 | wifi: radiotap: reject radiotap with unknown bits | CVE-2026-23367 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6f80f6a60f5d87e5de5fb2732751fce799991c24) |  |
| 0111 | unshare: fix unshare\_fs() handling | CVE-2026-43472 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/845bf3c6963a52096d0d3866e4a92db77a0c03d8) |  |
| 0112 | netfilter: x\_tables: guard option walkers against 1-byte tail reads | CVE-2026-43452 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c2a445367a496a3c25dbc940c10c8bd1cfd4c14a) |  |
| 0113 | cgroup: fix race between task migration and iteration | CVE-2026-43439 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/7c85debc35e6d131bd29c64f2ae78c6ede0e55c4) |  |
| 0114 | net/tcp-md5: Fix MAC comparison to be constant-time | CVE-2026-43383 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/821c8751fdeecdeecabeb11704dd33439c9e4bbc) |  |
| 0115 | netfilter: nf\_conntrack\_h323: fix OOB read in decode\_int() CONS case | CVE-2026-23456 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a2cd54b9348e485d338b3c132338a4410c99afaf) |  |
| 0116 | icmp: fix NULL pointer dereference in icmp\_tag\_validation() | CVE-2026-23398 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/571d9d7b650f02d1e38c01128817868bceac9edd) |  |
| 0117 | netfilter: nf\_conntrack\_h323: check for zero length in DecodeQ931() | CVE-2026-23455 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2121f5fbe88daff0f1fc5bc47d359426c74b86b0) |  |
| 0118 | net: fix fanout UAF in packet\_release() via NETDEV\_UP race | CVE-2026-31504 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/ee642b1962caa9aa231c01abbd58bc453ae6b66e) |  |
| 0119 | ipv6: icmp: clear skb2->cb[] in ip6\_err\_gen\_icmpv6\_unreach() | CVE-2026-43038 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c438ba010171b70bad22fc18b1d5bdc3627476e8) |  |
| 0120 | HID: multitouch: Check to ensure report responses match the request | CVE-2026-43047 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/516da3f25cfe18643835af1cf09b0e9ffc36c383) |  |
| 0121 | HID: wacom: fix out-of-bounds read in wacom\_intuos\_bt\_irq | CVE-2026-43051 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/d0ae84b3c9f3ea1a564eb1b7612113ca9fe8aada) |  |
| 0122 | net: ipv6: flowlabel: defer exclusive option free until RCU teardown | CVE-2026-31680 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/4b6798024f7b2d535f3db1002c760143cdbd1bd3) |  |
| 0123 | ipv6: avoid overflows in ip6\_datagram\_send\_ctl() | CVE-2026-31415 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2dbfb003bbf3fc0e94f07efefab0ebcf83029a2a) |  |
| 0124 | xfrm\_user: fix info leak in build\_mapping() | CVE-2026-43089 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/521385cbd50ca9474396d88462fcdfa6489685d9) |  |
| 0125 | usb: gadget: f\_ncm: validate minimum block\_len in ncm\_unwrap\_ntb() | CVE-2026-31617 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/068a7f2749fff6462a0a908ec415b885fe430f50) |  |
| 0126 | xfrm: clear trailing padding in build\_polexpire() | CVE-2026-31664 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a5127501c8d30b5728791b1e340284ca5c9cc4bd) |  |
| 0127 | ALSA: usb-audio: stop parsing UAC2 rates at MAX\_NR\_RATES | CVE-2026-46018 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/5436bc1b07d4656f99412dc72871d250d7d55205) |  |
| 0128 | ALSA: control: Validate buf\_len before strnlen() in snd\_ctl\_elem\_init\_enum\_names() | CVE-2026-46088 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/708f6ec9bcdf58bfd561409110baaf4fd3be4ea3) |  |
| 0129 | HID: usbhid: fix deadlock in hid\_post\_reset() | CVE-2026-53037 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/56d318ef8766f0deb08517fd8f3007256ea7997d) |  |
| 0130 | ipv6: fix possible UAF in icmpv6\_rcv() | CVE-2026-53006 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/7bff2c8fe5c35ae58bf73104f53db3676e6e5d94) |  |
| 0131 | ipv6: exthdrs: refresh nh pointer after ipv6\_hop\_jumbo() | CVE-2026-63924 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b3ac54e5c905f86d22b502eacb5686a282c5659f) |  |
| 0132 | ipv6: validate extension header length before copying to cmsg | CVE-2026-63920 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/81394827dfb72772c50d0ae3bdfa094428a5d76d) |  |
| 0133 | HID: wacom: Fix OOB write in wacom\_hid\_set\_device\_mode() | CVE-2026-63916 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2add311d99646c9d235b2c44f9c169ba30f5db3a) |  |
| 0134 | bpf: Free reuseport cBPF prog after RCU grace period. | CVE-2026-52910 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/08264d5bba0bdd3a79bc2984fee09286aba0c4eb) |  |
| 0135 | ipv4: restrict IPOPT\_SSRR and IPOPT\_LSRR options | CVE-2026-53249 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/4cd6e9ed49347d3a2fdaaf07e32fb524756dddc2) |  |
| 0136 | signal: clear JOBCTL\_PENDING\_MASK for caller in zap\_other\_threads() | CVE-2026-53352 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2b32b2fb241435145ea199efac024540759d2495) |  |
| 0137 | net: guard timestamp cmsgs to real error queue skbs | CVE-2026-53223 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/24a0d548d3a765cd4558224e4f8e06e14cba26e3) |  |
| 0138 | net/packet: fix TOCTOU race on mmap'd vnet\_hdr in tpacket\_snd() | CVE-2026-31700 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/0f4c9754956b86de158a4af5278c5cf5bda9439e) |  |
| 0139 | net: skbuff: fix missing zerocopy reference in pskb\_carve helpers | CVE-2026-52943 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/8dbed691e43a50903658130bde0fcb5abc425b37) |  |
| 0140 | lib/crypto: mpi: Fix integer underflow in mpi\_read\_raw\_from\_sgl() | CVE-2026-43492 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a1793a48881ec8d26e9c79b0ee65753f1c6846a4) |  |
| 0141 | xfrm: esp: avoid in-place decrypt on shared skb frags | CVE-2026-43284 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/3fd70f5de9d2d2988f4b4ee2e38f8df7784e9dde) |  |
| 0142 | fuse: limit FUSE\_NOTIFY\_RETRIEVE to uptodate folios | CVE-2026-53167 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/feafe8ccb1584254f59fbd4946d6ca7ef1e3e99c) |  |
| 0143 | xfrm: defensively unhash xfrm\_state lists in \_\_xfrm\_state\_delete | CVE-2026-46116 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6b4dc3181b4bfc5f5fc33ab33b1dc6e15759f4b6) |  |
| 0144 | usb: xhci: Fix sleep in atomic context in xhci\_free\_streams() | CVE-2026-64465 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/e623e4a203f56d5c57519a9a3cb29600551534ad) |  |
| 0145 | ipv4: igmp: remove multicast group from hash table on device destruction | CVE-2026-64423 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/412ba7def06ffe974ba9a1d862b022362c54ffa5) |  |
| 0146 | HID: wacom: stop hardware after post-start probe failures | CVE-2026-68091 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/5a7ca028facf04921b2c1c2e4d1ee7f282510555) |  |
| 0147 | posix-cpu-timers: Fix pid refcount leak in do\_cpu\_nanosleep() error path | CVE-2026-64370 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/afed3cdc1cca133f804fcf57ff228974f424b23a) |  |
| 0148 | usb: gadget: composite: fix dead empty check in the USB\_DT\_OTG handler | CVE-2026-64347 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2454264b2ab4cf0055c0bfd39e79f830452bd0db) |  |
| 0149 | fuse: re-lock request before returning from fuse\_ref\_folio() | CVE-2026-64266 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/1f9156714592356b4fda57beac7eab9c2a462dd3) |  |
| 0150 | tcp: ipv6: clamp default adverting MSS to avoid GSO\_BY\_FRAGS (0xFFFF) | CVE-2026-72502 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/560b33b434e922ef97f9ff23aa2e909ef7aacd5c) |  |
| 0151 | xfrm: validate selector family and prefixlen during match | CVE-2026-72450 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/87a5bbccc7ff4edb3f42fea387124237d2ba91ee) |  |
| 0152 | net: usb: net1080: validate packet\_len before pad-byte access in rx\_fixup | CVE-2026-64547 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/f42217fa7d535e9ec4151f7971f06f6ea65e850a) |  |
| 0153 | netfilter: nf\_conntrack\_reasm: guard mac\_header adjustment after IPv6 defrag | CVE-2026-72250 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6e8cd710ca35c576f5f2e5a396047c9ac61f75e5) |  |
| 0154 | netfilter: nf\_conntrack\_irc: fix parse\_dcc() off-by-one OOB read | CVE-2026-80603 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/abb8c32b88ea3f46beb68c34fe9a3ac8ed664e7e) |  |
| 0155 | usb: gadget: f\_fs: initialize reset\_work at allocation time | CVE-2026-64594 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/7fe895e0a9651518c4fc082487da770ff9c14c7f) |  |
| 0156 | usb: gadget: f\_ncm: validate datagram bounds in ncm\_unwrap\_ntb() | CVE-2026-68368 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/35d15bbaec0557330e774ec31412ef508de6e0e0) |  |
| 0157 | ALSA: usb-audio: Clamp frame size in implicit-feedback mode | CVE-2026-74497 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2d39fea6d3c19a2f5811d123114d92e3d0115fd1) |  |
| 0158 | ALSA: usb-audio: Fix DMA buffer out-of-bounds write when fill\_max is set | CVE-2026-74498 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/10c24e6fddf4bdff0b6b05a47a4347b38e6960e8) |  |
| 0159 | ALSA: usb-audio: fix OOB write in snd\_usbmidi\_akai\_output() | CVE-2026-74499 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/78dfdeb8d2065524ed5928d6470bf3d3244d1009) |  |
| 0160 | udp: fix potential use-after-free in tunnel segmentation | CVE-2026-74705 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6a733a38b983d8c2e222f13968209010cf44de87) |  |
| 0161 | Input: evdev - sanitize event type index when fetching event masks | CVE-2026-74683 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c79b08d8fa230871a3634e34a66e591ac2d084ef) |  |
| 0162 | usb: gadget: f\_ncm: Use unsigned int for ndp\_index | CVE-2026-74679 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/9c8c6825a750fcd3efbe922847ca70ccd5a66857) |  |
| 0163 | ipv6: fix Route Information option length validation | CVE-2026-74598 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2f6f94eda12430fb41b24b44a71e2ea4e93561d7) |  |
| 0164 | ipv6: prevent in6\_dev\_get() from resurrecting inet6\_dev | CVE-2026-74630 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/785d908f8d21c8bc78b6fb2c2932ab662bf6918a) |  |
| 0165 | selinux: require every boolean value to be defined | CVE-2026-80913 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/4d0ece18e648bd4362704fd087249ac697f2b7fb) |  |
| 0166 | ipv4: reject undersized MTUs in ip\_do\_fragment() | CVE-2026-80793 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a716a64a4ba68cd46f2745fba2b1099fe8e0aa59) |  |
| 0167 | xfrm: fix sk\_dst\_cache double-free in xfrm\_user\_policy() | CVE-2026-64581 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/e8686fd8d18b99f3a9038683045b2f2338a7706d) |  |
| 0168 | HID: magicmouse: Prevent out-of-bounds (OOB) read during DOUBLE\_REPORT\_ID | CVE-2026-99998 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/8d287fc6d95540072c96b765ed44b157abc6f4e8) |  |
| 0169 | HID: core: fix number/pointer type confusion on long items | CVE-2026-80918 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/bed7fe3a936b6bdd84671385951397ca673cf6e7) |  |
| 0170 | inet: frags: strip GSO state from fragments before reassembly | CVE-2026-80590 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/cfdbc8c2e6f9ef5d8b8e54859da03dfe682b0bee) |  |
| 0171 | ipv4: igmp: Fix potential UAF in igmp\_gq\_start\_timer() | CVE-2026-72323 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/7265c747eec415ca3109a6a14a419f7ae433b780) |  |
| 0172 | HID: magicmouse: do not keep a stale msc->input if no input is claimed | CVE-2026-80782 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c3597923932bb90d4fc2186aef552f6677175e4a) |  |
| 0173 | usb: core: Add lock to usb\_wakeup\_notification() | CVE-2026-80830 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a7a16167991c88016acef720927400404039d850) |  |
| 0174 | usb: usbfs: fix use-after-free of usb\_device in usbdev\_release() | CVE-2026-80824 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/0a960b88c5979f853019d4dc4957dfbeeb193440) |  |
| 0175 | ALSA: usb-audio: fix OOB write in snd\_usbmidi\_novation\_output() | CVE-2026-80829 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/558fc4485ecc704edfe7876d6cebae4738ff7ef8) |  |
| 0176 | usb: gadget: f\_fs: Prevent deadlock during ep0 read loop | CVE-2026-89732 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/fbe3db4b650c284df8eb4cb68eebcf270cf861b5) |  |
| 0177 | net: skbuff: don't skb\_tx\_error() the source skb in skb\_zerocopy() | CVE-2026-90049 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/849bdb83123760a865bcb2970127f4c0b9423ba3) |  |
| 0178 | net: skbuff: don't touch shared zerocopy state in skb\_tx\_error() | CVE-2026-80977 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6493165034bca14033bf49c9cec7b45e97a91497) |  |
| 0179 | usb: gadget: u\_audio: Fix use-after-free on sound card disconnect | CVE-2026-89736 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a7ecd1a04f4f485d7be6443d0f0b2c61a800cb82) |  |
| 0180 | HID: wacom: validate report length in wacom\_intuos\_pro2\_bt\_irq | CVE-2026-89999 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/d2844f3fcd058113acbe0aa110ab13ef28b98d9f) | ja |
| 0181 | ALSA: usb-audio: fix OOB write in snd\_usbmidi\_us122l\_output() | CVE-2026-90033 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/5538daf2a5cc80ac3f3e913c0db045d92d995d40) |  |
| 0182 | dm: fix resume-vs-remove race | CVE-2026-89997 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/9757367bcf1d5d2c50b94d005abca21f3eedd7c3) |  |
| 0183 | ALSA: pcm: Fix race between non-atomic ops and trigger-start | CVE-2026-89979 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b1d12144557fceed5de6e22e2c2e30a40ed37702) |  |
| 0184 | HID: core: quiesce input in hid\_hw\_stop() to prevent use-after-free | CVE-2026-93189 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/0744cb9520aade37e78f69134f3111086158f1d2) |  |
| 0185 | usb: gadget: configfs: fix out-of-bounds read of qw\_sign | CVE-2026-93120 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b895dbed8ac9e12a5ffa1a2165575a8469f8340d) |  |
| 0186 | tcp: fix corruption of urgent data on multi-segment retransmit | CVE-2026-90054 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/8eb51013b6308870479a64b4a2a018697b997849) |  |
| 0187 | crypto: asymmetric\_keys - prevent overflow in asymmetric\_key\_generate\_id | CVE-2025-68724 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/5f0c7fd36a50f91e215085c5076f4ed9ab55382c) |  |
| 0188 | ALSA: usb-mixer: us16x08: validate meter packet indices | CVE-2025-68783 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/2a025b730cf8bd5021e84d2f00308c69051f773e) |  |
| 0189 | ipv6: Fix potential uninit-value access in \_\_ip6\_make\_skb() | CVE-2024-36903 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/183741052e3a3571157326a5c3de2971e10b8f29) |  |
| 0190 | ipv4: Fix uninit-value access in \_\_ip\_make\_skb() | CVE-2024-36927 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/60e84db8f64ea0174c85e49091a02e8e1752a919) |  |
| 0191 | HID: core: Harden s32ton() against conversion to 0 bits | CVE-2025-38556 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/0b9e1d04101417b277b5f2af8cb0a6c3374538a4) |  |
| 0192 | usb: gadget: udc: fix use-after-free in usb\_gadget\_state\_work | CVE-2025-68282 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/078d95ab6556c10d23c8fcf3f3907b5fa4341659) |  |
| 0193 | wifi: avoid kernel-infoleak from struct iw\_point | CVE-2026-22978 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/dc9dc7ff3fd8f4d278c6af4c94a7f09889674d08) |  |
| 0194 | usb: core: hcd: fix possible deadlock in rh control transfers | CVE-2026-97483 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/8461eda5af77c44d216cec66455bd5b01ee35c9a) |  |
| 0195 | netfilter: nf\_conntrack: use get\_unaligned\_be32() in tcp\_sack() | CVE-2026-97417 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/740ad3d17a281f7764dda4dbeb37cea52e2e31ae) |  |
| 0196 | ipv6: fix fib6 walker UAF on seq stop | CVE-2026-97940 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/9a3f73d62c86271614eda4c43315230896a37018) |  |
| 0197 | ipv6: mcast: extend RCU protection in igmp6\_send() | CVE-2025-21759 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/638e8fe3563a82f298fe537a28d5342a97278cf1) |  |
| 0198 | wifi: cfg80211: only group hidden BSSes with beacon entries | CVE-2026-98340 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/4cd6a518ce7527284bbc9baab5fa2453a7d477c2) |  |
| 0199 | ALSA: pcm: set timer->private\_data before registering the PCM timer | CVE-2026-98314 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/27f167e117eca310661fbcbacb352ea08face067) |  |
| 0200 | tcp: Don't call skb\_clone\_and\_charge\_r() for close()d listener in tcp\_v6\_do\_rcv(). | CVE-2026-98300 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a23a3bc5004df6434de05797e0b6b2ecf864b86a) |  |
| 0201 | tcp: exclude old ACKs from tcp fast path | CVE-2026-98255 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/07cacab90290f795bad2e566790f4ba8e84cdf5f) |  |
| 0202 | ipv6: xfrm: use full sockets in local error paths | CVE-2026-98241 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b1a88633c36d2cbc3831382f3846754d344276fd) |  |
| 0203 | Input: zero ff\_effect before compat copy in input\_ff\_effect\_from\_user | CVE-2026-98201 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/ed0905fda39682d3da7937184397d3276abbffa8) |  |
| 0204 | net: skbuff: fix pull-bound underflow in skb\_checksum\_setup\_ipv6() | CVE-2026-98573 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/9c4e432132a97b82edf28fa172c39f743e6bfb26) |  |
| 0205 | ipv6: do not let ipv6\_find\_hdr() return an offset past the packet end | CVE-2026-98532 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/ca96b38730e31357ef4a9d76af1336958ac670d7) |  |
| 0206 | mm/rmap: fix missing barrier between anon\_vma init and vma->anon\_vma publish | CVE-2026-98507 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/badedec499f6320742368c73fa77cd63dcf8ca55) |  |
| 0207 | usb: core: clear both ep\_in and ep\_out for non-ep0 control endpoints | CVE-2026-98763 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/59d2c9d70fa42e2290ff68e6430d38a1c817fcb7) |  |
| 0208 | usb: storage: sierra\_ms: reject short SWoC info transfers | CVE-2026-98771 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/353ca2623104a3baf5642c3ea31569df04ce4aaf) |  |
| 0209 | usb: gadget: f\_fs: Fix NULL pointer dereference in FUNCTIONFS\_ENDPOINT\_DESC | CVE-2026-98764 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c5f452e057df6ef89300523d13ad6833bfd199cd) |  |
| 0210 | tty: fix saved termios reset race | CVE-2026-98750 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/15ddaf908a8eee14e1872ff9c4cdb73562634e7e) |  |
| 0211 | tty: tty\_port: restore TTY\_IO\_ERROR on activation failure | CVE-2026-98753 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/761e8c5eb13d1b5e196b0b39bdfed6fc67af9dd2) |  |
| 0212 | dm ioctl: don't let data\_start run past the buffer | CVE-2026-99063 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/aaa93e41ae308ad9ff9d9ba3296a0d0f4d45bad3) |  |
| 0213 | flow\_dissector: avoid u16 truncation of skb->len when computing thoff | CVE-2026-98955 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/3f6000fdf8a57b9786669869af8a3e050b541bf3) |  |
| 0214 | dm: fix reading free memory in do\_resume | CVE-2026-99036 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2bc5df0cf906f36a8f59ac864139ee2b7b53d3c0) |  |
| 0215 | pipe: preserve existing fasync readers on writer setup failure | CVE-2026-99203 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6041bcd185d4df051490fe166e64feae6c3b8291) |  |
| 0216 | netlink: avoid hashing the network namespace pointer | CVE-2026-99201 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c61431f3b8c9824e9848a0308054f92b27fa7794) | ja |
| 0217 | security/keys: fix missed RCU read section on lookup | CVE-2026-64015 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/1d8d987a2aacde238ecd0f4946f28cef74c42b79) | ja |
| 0218 | keys: Protect the type name while describing a key | CVE-2026-99224 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/19c4de819e52b7f606468fbfe4fcef4e812e2777) |  |
| 0219 | net: ipv6: ndisc: fix ndisc\_ra\_useropt to initialize nduseropt\_padX fields to zero to prevent an info-leak | CVE-2026-43040 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/976406f63bb4493bf40c8c5856e4eac22495a7b8) |  |
| 0220 | netfilter: nf\_conntrack\_h323: fix OOB read in decode\_choice() | CVE-2026-43233 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/99e384d6ceb13d9a29b2fcb02d5f050bf0d56373) |  |
| 0221 | ipv6: prevent possible UaF in addrconf\_permanent\_addr() | CVE-2026-43339 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/d27ca57760bcc93aea0400ffe9a49d3ae35a4f9c) |  |
| 0222 | ipv4: raw: reject IP\_HDRINCL packets with ihl &lt; 5 | CVE-2026-64114 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/15f984f40ba74bb1f66ea9a7c848673dc4a1fdd3) |  |
| 0223 | coredump: hold RCU while releasing parked threads | CVE-2026-99218 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/bdb000141ece9ceff6df225a24ac2b9ceed780ce) |  |
| 0224 | klist: avoid accesses after waking klist\_remove() | CVE-2026-99488 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/224f1c87086b9bc15bfc2dc0fd6f23df265eb976) |  |
| 0225 | serial: core: shut down initialized port on removal | CVE-2026-99455 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/ab8b95daebb4109e454e1f10364aa38d978ca330) |  |
| 0226 | drm/drm\_crtc: ensure dma\_fence\_ops remain valid during device unbind | CVE-2026-99773 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6b046b7132b194c73078d237e4220497516011dd) |  |
| 0227 | mm/mmu\_gather: fix flushing ranges with 4 GiB or larger | CVE-2026-99659 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b0f998ce242e2c310f69e55018639f3b8cc727fd) |  |
| 0228 | usb: xhci: Fix bounce buffer overflow | CVE-2026-99308 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/781847f821ab08e22819704b9c6b7ca451854e7b) |  |
| 0229 | mm/page\_vma\_mapped: continue past nonmatching huge PMDs | CVE-2026-99915 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/208c01e3b948911a03f3c00ebfb02d4669f5ff23) |  |
| 0230 | mm: disallow ioremap'ing ordinary RAM in generic\_access\_phys() | CVE-2026-99924 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/745135bdd05d32717770cd110883f5e548dc53d5) |  |
| 0231 | iommu/dma: Catch scatterlist length overflows | CVE-2026-138854 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c267a09141bc992fd59f1b09017ed86290478221) |  |
| 0232 | fuse: don't launder folios of a bad inode | CVE-2026-100047 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/d845e4306bcb56cecf47006e12d4a9c2424b76dc) |  |
| 0233 | mm/mlock: use a long for the page count in mlock\_fixup() | CVE-2026-99920 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/29a776866a79df875295ac30bb3551ed1a67d1cd) |  |
| 0234 | net/packet: check TX\_RING fragments before memory accounting | CVE-2026-99835 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/7e6e5dbf857af7d3a1cb85338e2969911bfcaf64) |  |
| 0235 | aio: fix NULL deref when a fault races ring truncation | CVE-2026-99829 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b031d0c04290243518e039722c71a6f79c6da58f) |  |
| 0236 | usb: gadget: f\_mass\_storage: ignore class requests while inactive | CVE-2026-139713 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b329c38b42433ee0b3558523ab50fcd3c990dd2d) |  |
| 0237 | ALSA: rawmidi: Drain input work before freeing the runtime | CVE-2026-139416 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/d2ee58c9cc55dc5f8a4b6e076d0dd29e55528ef9) |  |
| 0238 | ALSA: jack: Fix kctl free at error in snd\_jack\_kctl\_new() | CVE-2026-139388 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/7532fde634304fec4acbeac32829375770ffa1ec) |  |
| 0239 | HID: wacom: fix wacom\_intuos\_irq NULL pen\_input deref | CVE-2026-142900 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/d7e6b3ad0190c598d4ddcfff6d541b2015cf72e5) |  |
| 0240 | netfilter: nf\_conntrack: avoid truncating IPv6 nexthdr offset | CVE-2026-139281 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c540c1de02e9bc08a9880cee39a4757ef23365c9) |  |
| 0241 | netlink: fix out-of-bounds bitmap access clearing stale mc groups | CVE-2026-139201 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/fa376aae81ca0065b777fb21d126257a01342f85) |  |
| 0242 | Input: destroy force-feedback device on input unregistration | CVE-2026-143398 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/d4dbb53c0d20ce8e19deb043ae3b8b90bb2fb91e) |  |
| 0243 | locking/osq: Fix unlink queue corruption | CVE-2026-143257 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/ce9d4f9098feee0065853afe5a55b1f35f69cbb3) |  |
| 0244 | igmp: use the joined device when leaving a multicast group | CVE-2026-143195 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/30bf9b05b315e1e2acae8278ae319c31f3c54c6d) |  |
| 0245 | ALSA: usb-audio: Drop capture packets with bogus actual\_length | CVE-2026-143180 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/8967e16646a9c67ff2c45558dd15ee4fd4fb1fd3) |  |
| 0246 | aio: don't let exit\_aio() return before complete() is done | CVE-2026-143173 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/8a8b40a5fc1f0ccf2e41d36ca64e22b5aab76389) |  |
| 0247 | usb: gadget: f\_midi: fix UAF race during IN request handling | CVE-2026-142986 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/e43bc0f68b596a20fe7d4b65231e7d27192d5bb5) |  |
| 0248 | usb: gadget: f\_mass\_storage: take filesem in nofua store to fix backing-file UAF | CVE-2026-142987 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/94bc557fc0c78e7c148974baf0be33db9b3cbc93) | ja |
| 0249 | tcp: fix NULL pointer dereference when restarting a Fast Open listener | CVE-2026-142949 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/95daf3d2051c8f7df4e81f1f41b465b0294efb3a) |  |
| 0250 | netlink: Fix rmem check in netlink\_broadcast\_deliver(). | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a363f5719d7198212369a286d0da6437554887e0) |  |
| 0251 | netlink: avoid infinite retry looping in netlink\_unicast() | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6bee383ff83352a693d03efdf27cdd80742f71b2) |  |
| 0252 | fs: don't lose inodes that another LRU walker is isolating | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/9cd62043153bb009ab94c5bb6a397ddc9baf3ad5) |  |
| 0253 | fs: rotate inodes whose page cache could not be dropped | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/73cc9975db55ff9567f3f9840627fad73e9eb9d7) | ja |
| 0254 | tcp: make sure init the accept\_queue's spinlocks once | CVE-2024-26614 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/bc99dcedd2f422d602516762b96c8ef1ae6b2882) |  |
| 0255 | ipv6: init the accept\_queue's spinlocks in inet6\_create | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a3eba5989fc90dc9d4ccd6a12eb51e2007ff61b0) |  |
| 0256 | tcp/dccp: Don't use timer\_pending() in reqsk\_queue\_unlink(). | CVE-2024-50154 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/106e457953315e476b3642ef24be25ed862aaba3) | ja |
| 0257 | tcp: Clear tcp\_sk(sk)->fastopen\_rsk in tcp\_disconnect(). | CVE-2025-39955 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/7ec092a91ff351dcde89c23e795b73a328274db6) |  |
| 0258 | f2fs: fix to wait dio completion | CVE-2024-47726 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/7be13b73409b553d9d9a6cbb042b4d19e2631cc7) |  |
| 0259 | fs/proc: fix uaf in proc\_readdir\_de() | CVE-2025-40271 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/1d1596d68a6f11d28f677eedf6cf5b17dbfeb491) | ja |
| 0260 | fs: writeback: fix use-after-free in \_\_mark\_inode\_dirty() | CVE-2025-39866 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/e2a14bbae5d8bacaa301362744a110e2be40a3a3) | ja |
| 0261 | procfs: fix missing RCU protection when reading real\_parent in do\_task\_stat() | CVE-2026-46259 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/fefa0fcd78be465b7ad4c497fa6ec90d64194c04) |  |
| 0262 | xfrm6: fix uninitialized saddr in xfrm6\_get\_saddr() | CVE-2026-43139 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/4f28141786e1fe884ce42a5197ba9beed540f0ea) | ja |
| 0263 | ALSA: pcm: fix use-after-free on linked stream runtime in snd\_pcm\_drain() | CVE-2026-43437 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/9baee36e8c5443411c4629afabafaff8a46a23fd) | ja |
| 0264 | ALSA: pcm: Unlink substreams before releasing them | CVE-2026-139384 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/bf3ef3f1610b59e13c3df322879f7cc16f545376) |  |
| 0265 | ptrace: slightly saner 'get\_dumpable()' logic | CVE-2026-46333 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/93d4ba49d18e3d7fb41a9927c2d0cca5e9dfefd6) |  |
| 0266 | net: skbuff: propagate shared-frag marker through frag-transfer helpers | CVE-2026-43503 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/fbeab9555564a1b98e8582cd106dfe46c4606991) | ja |
| 0267 | net: skbuff: preserve shared-frag marker during coalescing | CVE-2026-46300 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/3599e6b3cc1ada96883d496a50a210d3afbb6987) |  |
| 0268 | HID: core: clamp report\_size in s32ton() to avoid undefined shift | CVE-2026-31624 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/76ad02854a30c394e0c076e6e6bed0a388573a94) |  |
| 0269 | HID: synchronize input before cleaning up a failed probe | CVE-2026-90329 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/3ffb088a2ed34ca982cfc2c81d107ce370aa45f1) | ja |
| 0270 | netfilter: conntrack\_irc: fix possible out-of-bounds read | CVE-2026-53268 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/4cdda7f868f48e2f81579371584fdbdce37df2c8) |  |
| 0271 | xfrm6: fix out-of-bounds write in xfrm6\_input\_addr() when secpath is full | CVE-2026-89783 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/91fc387f63c00ddfb5221127a17bac97549a8343) |  |
| 0272 | ipv4: free inet\_opt and ireq\_opt after an RCU grace period | CVE-2026-98432 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b3b027ef0cd322bfa839b9aaf5b27551eea54cf6) | ja |
| 0273 | ipv4: validate checksum\_start before completing checksum | CVE-2026-99999 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/a464d950f31c89565cbaae038cc60db04fe01956) | ja |
| 0274 | namespace: don't inherit MNT\_UMOUNT in clone\_mnt() | CVE-2026-98993 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/b201d59d047a5e05728c10864a56bdb67950d0b1) | ja |
| 0275 | ipv4: avoid divide by zero in fib\_rebalance | CVE-2026-99121 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/baf3a767b2845eb8e68f056ee4aa5b41b151e990) |  |
| 0276 | inet: reject unhashed sockets during established lookups | CVE-2026-99288 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/82b98cca88e1856245e5f18fd3ddd99b6dab4550) | ja |
| 0277 | mm/memory: reject remote COW faults on PFN mappings | CVE-2026-99655 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/ccc4249323a503d4a6331351287155c30417b33d) |  |
| 0278 | neighbour: use RCU protection in \_\_neigh\_notify() | CVE-2025-21763 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/e1aed6be381bcd7f46d4ca9d7ef0f5f3d6a1be32) |  |
| 0279 | use uniform permission checks for all mount propagation changes | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c41a18d0ccc379b70270a6bd7d17cba50344d2de) | ja |
| 0280 | netlink: make sure we allow at least one dump skb | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/5db2f768a8f8374607e1b10ecc8937668b7729aa) |  |
| 0281 | netlink: check sk\_rcvbuf before charging the dump skb | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/fa98c8e74c1e58f3ab20c4cbc74c4792d48176b2) |  |
| 0282 | soc: qcom: mdt\_loader: Ensure we don't read past the ELF header | CVE-2025-39787 | [OpenELA 5.4](https://github.com/openela/kernel-lts/commit/1096eb63ecfc8df90b70cd068e6de0c2ff204dfd) | ja |
| 0283 | tcp: fix potential race in tcp\_v6\_syn\_recv\_sock() | CVE-2026-43198 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/aef4a9ae95d1bc4f7897065011e6261026719aeb) | ja |
| 0284 | msm: adsprpc: Avoid double free on map | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/1f0408fc9dc4e2947998337c315647ab5244877a) |  |
| 0285 | qcedev: fix UAF in qcedev\_smmu | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/f983b5a134dac0b7deb6193be017162fd1e7e4b8) |  |
| 0286 | msm: ipa3: add check in odl pipe cleanup | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/833e1f740898a2c9dea28e79e45bd0162d6aac72) |  |
| 0287 | platform: msm: usb\_bam: Fix potential use-after-free in connect\_pipe | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/b296c4b171750957908f24cfaac81222a1680a37) |  |
| 0288 | msm: adsprpc: Fix double fetch from fastrpc HLOS driver | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/30bbe6f2689774a4a8a94a1c716bbe64e41addce) | ja |
| 0289 | msm: adsprpc: Do length check to avoid arbitrary memory access | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/e61ba983c1e88e968e41c42d8046121b36b33489) |  |
| 0290 | msm:ipa3: Fixed pointer dereference issue without checking for null | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/b7dd6d98bcbe699ddc029398af4cfc28b6d4abe6) |  |
| 0291 | perf/ftrace: Fix WARNING in \_\_unregister\_ftrace\_function | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/5fc7a10746ad91c4c7ce370cc6cf2d31beaad028) |  |
| 0292 | msm: ipa3: fix pointer arithmetic to avoid out-of-bound | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/b5387191d97a9360ac8dc88d5aa5cd9b21f25423) |  |
| 0293 | msm: ADSPRPC: Fix to avoid Use after free in fastrpc\_init\_process | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/6f1c3ed7087df0571494a046c49e1a3060be5fa0) |  |
| 0294 | BACKPORT: binder: prevent UAF read in print\_binder\_transaction\_log\_entry() | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/544b1575a0e19d44a80a285aa0833448e8efadb6) |  |
| 0295 | rpmsg: glink: smem: order FIFO read after availability check | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/aced522709e06bfb90e0d7147c2c104669aa197e) |  |
| 0296 | kgsl: Add buffer overflow check for perfcounter dynamic list | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/5ec500f71729ac5ad7c5c399fc22a19751f92337) | ja |
| 0297 | msm: kgsl: Fix upper bound check for iommu address | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/f2f1efbbc24153d3d5abf844fc4f87ff48bffbba) |  |
| 0298 | msm: kgsl: Fix buffer overflow while capturing memory entries | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/6f98a7970d8ce838c1081807e18468fbe6821720) |  |
| 0299 | net: qrtr: fix 32-bit integer overflow in qrtr\_endpoint\_post() | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/3665e644ea081c4624a1637023b0de3b29f4ae04) |  |
| 0300 | qseecom : qseecom\_scale\_bus\_bandwidth doesn't check the negative mode | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/bb0d7a5112fd32bf00f269174386c7a3cf291101) |  |
| 0301 | Slimbus: slim-msm-ngd: Avoid accessing deallocated stack | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/bad018aefc79de4fed3365f4727275f675308863) | ja |
| 0302 | net: qualcomm: rmnet: fix global oob in rmnet\_policy | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/2295c22348faf795e1ccdf618f6eb7afdb2f7447) | ja |
| 0303 | usb: gadget: function: rndis: add length check to response query | CVE-2026-68088 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/efcf4e4eeea0d69d8da72a7bc5cbd49b6192260e) |  |
| 0304 | msm: camera: icp: io buf config num validation | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/70df7d0210bcce2b1d928ae34679b006fe7fb9eb) |  |
| 0305 | msm-4.19: qseecom: Fix possible race condition | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/392fcd22965393279fbb533a3995d9bd6e6c9466) | ja |
| 0306 | HID: core: Fix out-of-bounds left shift by 32 in s32ton() | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/982413b709dd105cdf34bdfa9c4a8063ce574dea) |  |
| 0307 | ALSA: PCM: Fix wait queue list corruption in snd\_pcm\_drain() on linked streams | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/cac5bf3500ee6422cf64e0df0b5daeecfed42917) | ja |
| 0308 | tcp: Don't call reqsk\_fastopen\_remove() in tcp\_conn\_request(). | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/ff6a8883f96a5bc74241ce5b3d431a6dcfa2124d) |  |
| 0309 | soc: qcom: mdt\_loader: Deal with zero e\_shentsize | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/15242e385f4a7ececbc8137517602d77df16aa20) |  |
| 0310 | net: fix UaF in netns ops registration error path | – | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/d4c008f3b7f7d4ffd311eb2dae5e75b3cbddacd0) | ja |
| 0311 | msm:adsprpc: Separate overlap handling for ION and non-ION buffers | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/8306eff95a3f6730e6db5739004eb5323750d47d) | ja |
| 0312 | msm: camera: sensor: TOCTOU error handling in eeprom | – | [Qualcomm, über sm8250](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/commit/3653d9b45010cfb9160f126f94e58db79cd5b806) | ja |
| 0313 | HID: core: fix OOB read of field->usage in hid\_set\_field() | CVE-2026-80781 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/465544b3d6602cfbdc2305d5cbfb7f4954353b63) |  |
| 0314 | ALSA: usb-audio: fix OOB write on Type II inbound URBs | CVE-2026-74682 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/6af5f29af7711233ae68d3b25c15d67478468900) |  |
| 0315 | ALSA: usb-audio: Bound MIDI endpoint descriptor scans | CVE-2026-52963 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/e2f1260a056eb3215c13c48c5378f3e4112dc3af) |  |
| 0316 | ALSA: usb-audio: Bound packet copies by the PCM buffer size | CVE-2026-99882 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/668186369809b69a724c8982d256a3a88f7d952b) |  |
| 0317 | Input: evdev - zero absinfo before partial copy in EVIOCSABS | CVE-2026-98205 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c0aebb57b73c7d06ad21731099afe119b113c403) |  |
| 0318 | iio: event: Fix event FIFO reset race | CVE-2026-64496 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/9dc84ba4be5bbeb29ee49efe6cea2cb32c461424) |  |
| 0319 | xfrm: esp: restore combined single-frag length gate | CVE-2026-63912 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/566295735530ee513326049b0540f32ec050bf2e) |  |
| 0320 | ip6\_vti: fix incorrect tunnel matching in vti6\_tnl\_lookup() | CVE-2026-53221 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/c327fa4fca31415431202e063767a7ae342e19c6) |  |
| 0321 | pstore/ram: fix buffer overflow in persistent\_ram\_save\_old() | CVE-2026-46253 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/58bda5a1d1ee98254383ef34f76b2c35140513ea) |  |
| 0322 | ipv6: mcast: Fix potential UAF in MLD delayed work | CVE-2026-72322 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/f12b63ef26a035c5a29b3ef56401e38199010d4a) | ja |
| 0323 | ipv6: mcast: Fix use-after-free when processing MLD queries | CVE-2026-53275 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/dfaf1f5e7eb81be87582bd6a57d34e61a57d5dea) | ja |
| 0324 | ipv6: addrconf: bail out of dad\_failure when state is no longer POSTDAD | CVE-2026-74398 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/47b05836705b63dab93d9ac7c69a3a507375ef80) |  |
| 0325 | usb: core: config: Prevent OOB read in SS endpoint companion parsing | CVE-2025-39760 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/5c3097ede7835d3caf6543eb70ff689af4550cd2) | ja |
| 0326 | msm: ipa: Fix to validate the NAT table entries during NAT table init | – | [Qualcomm](https://git.codelinaro.org/clo/la/kernel/msm-4.19/-/commit/ea678482681d347288b10ec5c449ef27d9316fa3) |  |
| 0327 | qseecom: Clear sec\_buf\_fd after dma\_free\_coherent() | – | [Qualcomm](https://git.codelinaro.org/clo/la/kernel/msm-4.19/-/commit/95efbe5dccf048e48c16eaa56183e8e46a0301f0) |  |
| 0328 | kgsl: Validate set\_draw\_state packet size before parsing | – | [Qualcomm](https://git.codelinaro.org/clo/la/kernel/msm-4.19/-/commit/276922f2034b3b9d191ac4b9593390ad5daec0fd) |  |
| 0329 | kgsl: snapshot: limit recursion depth in IB parser | – | [Qualcomm](https://git.codelinaro.org/clo/la/kernel/msm-4.19/-/commit/7333355644e74894e12c0dd3c8c481752ffff627) |  |
| 0330 | net: qrtr: fix OOB Read in qrtr\_endpoint\_post | – | [Qualcomm](https://git.codelinaro.org/clo/la/kernel/msm-4.19/-/commit/37bf25e5bd2b0078d7b300990ee14dc5bd9e62ed) |  |
| 0331 | qcacmn: Add NULL check for dbr\_psoc\_obj pointer | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qca-wifi-host-cmn/-/commit/0b8090e2e770ea21ef0d4ffe1d0b8798808b961a) |  |
| 0332 | qcacmn: Fix potential OOB read in util\_scan\_parse\_mbssid() | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qca-wifi-host-cmn/-/commit/9770361f6d90b63fc2fa2a7d8612a3ed4b736f6a) |  |
| 0333 | qcacmn: Fix out of bounds read in extract\_roam\_scan\_ap\_stats\_tlv | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qca-wifi-host-cmn/-/commit/a676bd5e81d78c678a77f4933d82ab095cf51aab) |  |
| 0334 | qcacld-3.0: Add a sanity check to prevent integer overflow | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qcacld-3.0/-/commit/a2e071e2d5f94dc308c417a4ae1500556eda4e5d) |  |
| 0335 | qcacld-3.0: Fix potential OOB memory access | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qcacld-3.0/-/commit/c69a241cd99da17fe666564deaaebe07bf40fefc) |  |
| 0336 | qcacld-3.0: Add Validation for WMA Handle and PSOC in Wake Event | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qcacld-3.0/-/commit/8be762469ab18b40e4cea9223a1bf86fa203159d) |  |
| 0337 | qcacld-3.0: Fix MMIE length underflow in RMF disconnect frame | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qcacld-3.0/-/commit/24ecc08e1913862776156977f0f1fa1e435d8aa9) |  |
| 0338 | qcacld-3.0: Fix OOB heap read in lim\_process\_auth\_wrapped\_data | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qcacld-3.0/-/commit/bcb69085ab4f8a508094ade53d052dbe72b67d5f) |  |
| 0339 | dsp: q6asm increase the locking range | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/opensource/audio-kernel/-/commit/19475bc169d4a3806e3a12d0917d1bc8fc3d8786) |  |
| 0340 | audio-kernel: avoid out of bound read while checking a bit | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/opensource/audio-kernel/-/commit/0fd04bae821fa5a27e4896fd02a3a04982b9c83e) |  |
| 0341 | dsp: q6adm: Checking array sizeof channel\_type | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/opensource/audio-kernel/-/commit/c3f431c2c71092950f625e5869fa418bbe09463f) | ja |
| 0342 | asoc: handle heap overflow in effect driver | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/opensource/audio-kernel/-/commit/62a56196062d4c8cd71b3b9cc05fa6a72b07cc15) |  |
| 0343 | asoc: compress: race condition handling in msm\_compr\_volume\_put function | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/opensource/audio-kernel/-/commit/3db176d8cacf7b19069f7695df12f197319bee0c) |  |
| 0344 | net: qrtr: fix another OOB Read in qrtr\_endpoint\_post | – | [Qualcomm](https://git.codelinaro.org/clo/la/kernel/msm-4.19/-/commit/c6a8b4809d4d81f7be1ca1f4041bad7228d4048b) | ja |
| 0345 | asoc: msm-lsm-client: check for param size before copying | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/opensource/audio-kernel/-/commit/2bec615f5c58bc8e7ecffdb6feabcd7cd10b059b) | ja |
| 0346 | qcacmn: Fix OOB reads in util\_gen\_new\_ie | – | [Qualcomm](https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/qca-wifi-host-cmn/-/commit/9f52922253d73e9666c00f66ba23b0e8f9241980) | ja |
| 0347 | ipv6: raw: fix use-after-free in rawv6\_send\_hdrinc() | CVE-2026-99320 | [kernel.org 5.10.y](https://github.com/gregkh/linux/commit/cf0ac98b750292a2389cd21af7cf0e89c712ee09) |  |
