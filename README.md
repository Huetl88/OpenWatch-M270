# OpenWatch-M270

**OpenWrt support for the WatchGuard Firebox M270 | OpenWrt-Unterstützung für die WatchGuard Firebox M270**

Version: **v0.15** · Linux **6.12.122** · x86-64 · Experimental / Beta

[Deutsch](#deutsch) | [English](#english)

---

## Deutsch

### Über das Projekt

OpenWatch-M270 ist ein unabhängiges Community-Projekt mit dem Ziel, die WatchGuard Firebox M270 als leistungsfähige OpenWrt-Plattform weiterzuverwenden. Der integrierte Marvell-Switch wird über Linux Distributed Switch Architecture (DSA) eingebunden, sodass die acht externen Netzwerkanschlüsse als eigenständige Linux-Netzwerkschnittstellen verfügbar sind.

Die Unterstützung besteht aus Kernel-Patches für den Intel-ixgbe- und den Marvell-mv88e6xxx-Treiber, einem plattformspezifischen Kernelmodul sowie Start- und Diagnoseskripten. Es muss weder das EEPROM beschrieben noch die originale Firmware verändert werden, um OpenWrt von einem separaten Bootmedium zu testen.

### Hardware und Funktionen

| Komponente | Beschreibung |
| --- | --- |
| Zielgerät | WatchGuard Firebox M270 |
| Architektur | x86-64 |
| Netzwerkcontroller | Intel X540, Linux-Treiber ixgbe |
| Switch | Marvell 88E6190, Linux-Treiber mv88e6xxx |
| Externe Anschlüsse | 8 × Gigabit-Ethernet |
| Interne CPU-Anbindung | 2 × 2,5 Gbit/s über Switch-Ports 9 und 10 |
| Plattformmodul | `wg_m270` |
| Getesteter Kernel | Linux 6.12.122 |
| Getestete OpenWrt-Basis | OpenWrt 25.12.7 |

**Bereits auf der Hardware erprobt:**

- Initialisierung des Switches einschließlich MDIO- und SerDes-Anbindung.
- DSA-Netzwerkschnittstellen `lan1` bis `lan8`.
- Dual-CPU-Anbindung über `eth0` und `eth1` sowie DSA-Bonding über `bond0`.
- Lastverteilung in beide Richtungen mit Hardware-Hashing auf dem Switch und Linux-Bonding (`balance-xor`, TX-Hash `layer3+4`).
- Dauerhaft reproduzierbare, getrennte MAC-Adressen für alle acht LAN-Anschlüsse ohne EEPROM-Schreibzugriff.
- Änderung der MAC-Adressen im laufenden Betrieb über die üblichen Linux-Netzwerkbefehle.
- Receive Packet Steering (RPS) zur Verteilung der Netzwerkverarbeitung auf mehrere CPU-Kerne.
- Diagnose der Switch-Register, SerDes-Verbindungen und Paketstatistiken.

### Portbelegung

Die Beschriftung an der Vorderseite beginnt mit **0**, während OpenWrt die Schnittstellen ab **1** nummeriert.

| Beschriftung am Gerät | OpenWrt | Switch-Port | Vorgesehene Standardrolle |
| --- | --- | --- | --- |
| 0 | lan1 | 1 | WAN (DHCP-Client) |
| 1 | lan2 | 2 | LAN / Management |
| 2 | lan3 | 3 | Frei konfigurierbar |
| 3 | lan4 | 4 | Frei konfigurierbar |
| 4 | lan5 | 5 | Frei konfigurierbar |
| 5 | lan6 | 6 | Frei konfigurierbar |
| 6 | lan7 | 7 | Frei konfigurierbar |
| 7 | lan8 | 8 | Frei konfigurierbar |

Die internen Schnittstellen `eth0`, `eth1` und `bond0` dienen der CPU-Anbindung und sind keine zusätzlichen externen Anschlüsse.

### Leistung

Die beiden internen 2,5-Gbit/s-Verbindungen ermöglichen theoretisch insgesamt 5 Gbit/s RX und 5 Gbit/s TX gleichzeitig, entsprechend 10 Gbit/s addierter Full-Duplex-Leitungsrate. Ein einzelner externer Anschluss bleibt auf 1 Gbit/s pro Richtung begrenzt.

Gemessene TCP-Datenraten über fünf parallel genutzte Gigabit-Anschlüsse:

| Test | RX an der M270 | TX an der M270 | Summe |
| --- | ---: | ---: | ---: |
| v0.15, Standard-MAC-Adressen, bidirektional | 2,364 Gbit/s | 3,878 Gbit/s | 6,242 Gbit/s |
| v0.15, Test-MAC-Adressen und RPS, bidirektional | 4,092 Gbit/s | 3,137 Gbit/s | **7,229 Gbit/s** |
| v0.15, RX-only | **4,230 Gbit/s** | – | 4,230 Gbit/s |
| v0.15, TX-only | – | **4,491 Gbit/s** | 4,491 Gbit/s |

Testaufbau: iperf3, fünf unabhängige 1-Gbit/s-Verbindungen, vier parallele TCP-Datenströme je Anschluss, 60 Sekunden bidirektional bzw. 30 Sekunden pro Einzelrichtung. Die M270 war der iperf3-Server. RX-Werte stammen aus den Empfänger-, TX-Werte aus den Senderstatistiken der M270. Bei den Einzelrichtungstests waren RPS, angepasste Test-MAC-Adressen und eine manuelle IRQ-Zuordnung aktiv.

Die Messungen erfolgten im isolierten Labornetz ohne aktive Firewall. Sie sind **keine Benchmark für Routing, NAT, VPN oder Firewall-Durchsatz**. Die Hash-Verteilung hängt von den verwendeten MAC-Adressen und Datenströmen ab; gleichmäßige Auslastung beider CPU-Links ist nicht garantiert. Die getrennten RX- und TX-Messungen dürfen nicht zu einem gleichzeitig erreichten Durchsatz addiert werden.

### Installation und erster Start

Sobald ein geprüftes Image im Bereich [Releases](https://github.com/Huetl88/OpenWatch-M270/releases) vorliegt:

1. Das zur M270 passende x86-64-EXT4-EFI-Image herunterladen und dessen SHA-256-Prüfsumme vergleichen.
2. Die bestehende Installation sichern. Das Image auf einen separaten USB-Datenträger schreiben. Achtung: Der gewählte Datenträger wird überschrieben!
3. Die M270 im EFI-Modus vom USB-Datenträger starten. Die serielle Konsole für die Erstinstallation und Fehlerbehebung bereithalten.
4. Einen PC mit Port **1** (`lan2`) verbinden. Für die vorgesehene Standardkonfiguration eine Adresse im Netz `192.168.1.0/24` wählen, z. B. `192.168.1.2/24`.
5. OpenWrt unter `http://192.168.1.1` aufrufen und ein sicheres Root-Passwort setzen. Alternativ das Passwort über die lokale Konsole mit `passwd` setzen.
6. Erst anschließend Port **0** (`lan1`) mit dem WAN verbinden. Dieser ist als DHCP-Client mit der normalen OpenWrt-WAN-Firewallzone vorgesehen. WAN und LAN dürfen nicht dasselbe IP-Subnetz verwenden.

Die öffentliche WAN/LAN-Startkonfiguration muss noch mit dem endgültigen Release-Image geprüft werden. Bis dahin das Gerät nur im isolierten Testnetz betreiben.

### Selbst bauen

Die getestete OpenWrt-Quellbasis und die Feed-Revisionen werden mit `openwrt/upstream.commit` und `openwrt/feeds.conf` festgehalten. Die folgende manuelle Build-Abfolge ist für den vollständigen Release-Quellstand vorgesehen; die abschließende Prüfung aller benötigten Moduloptionen und ein frischer Build mit anschließendem Boot-Test stehen noch aus.

Voraussetzungen: Linux-Buildhost mit den üblichen OpenWrt-Buildabhängigkeiten, Git, ausreichend Speicherplatz und Internetzugang. Als normaler Benutzer (nicht root) bauen.

Vom Stammverzeichnis dieses Repositorys aus:

```bash
(
    set -e
    BUILD=../openwatch-openwrt-build

    git clone --no-checkout https://github.com/openwrt/openwrt.git "$BUILD"
    git -C "$BUILD" checkout --detach "$(cat openwrt/upstream.commit)"

    cp openwrt/feeds.conf "$BUILD/feeds.conf"
    (cd "$BUILD" && ./scripts/feeds update -a && ./scripts/feeds install -a)

    cp -a openwrt/patches/6.12/*.patch "$BUILD/target/linux/x86/patches-6.12/"
    cp -a openwrt/package/wg-m270 "$BUILD/package/kernel/"
    mkdir -p "$BUILD/files"
    cp -a openwrt/files/. "$BUILD/files/"
    cp openwrt/config.seed "$BUILD/.config"

    cd "$BUILD"
    make defconfig
    make -j"$(nproc)" V=s
)
```

Der Befehl setzt ein neues, noch nicht vorhandenes Buildverzeichnis voraus. Das erwartete EFI-Image befindet sich anschließend unter:

```text
../openwatch-openwrt-build/bin/targets/x86/64/
    openwrt-x86-64-generic-ext4-combined-efi.img.gz
```

Die Kernel-Patchserie wurde bereits in einem separaten, frisch vorbereiteten Kernelbaum angewendet. Alle elf betroffenen Kerneldateien stimmten bytegenau mit dem getesteten Arbeitsstand überein. Das ist eine Verifikation der Patchserie, keine Zusicherung eines bitidentisch reproduzierbaren Komplettimages.

### Repository-Struktur

```text
openwrt/
├── config.seed
├── upstream.commit
├── feeds.conf
├── files/
│   ├── etc/init.d/m270
│   └── usr/sbin/
│       ├── m270-bond-setup
│       └── m270-rps-setup
├── package/wg-m270/
│   ├── Makefile
│   └── src/
└── patches/6.12/
    ├── 950-m270-support-v0.13.patch
    ├── 951-m270-dual-cpu-v0.14a.patch
    ├── 952-m270-diagnostics-v0.14b.patch
    └── 953-m270-port-macs-v0.15.patch
scripts/
└── openwatch-diag-v0.14b.sh
```

### Diagnose und Hinweise

Auf dem laufenden OpenWrt-System:

```sh
ip -br link
cat /proc/net/bonding/bond0
ethtool eth0
ethtool eth1
```

Das Diagnoseskript aus `scripts/` kann separat auf das Gerät kopiert und dort ausgeführt werden:

```sh
sh /tmp/openwatch-diag-v0.14b.sh state
sh /tmp/openwatch-diag-v0.14b.sh snapshot all
```

Der Skriptname behält die Versionsnummer v0.14b; die Diagnoseschnittstelle ist auch mit v0.15 verwendbar. Registerbasierte Isolationstests ersetzen keine vollständige Prüfung des tatsächlichen Paketverkehrs. Zustandsverändernde Diagnosemodi ausschließlich über die lokale oder serielle Konsole in einem isolierten Testnetz ausführen.

Die automatisch abgeleiteten MAC-Adressen sind pro Gerät reproduzierbar, aber nicht unbedingt weltweit eindeutig: Die getestete M270 enthält generische MAC- und DMI-Werte. Bei mehreren Geräten im selben Layer-2-Netz sind deshalb eindeutige MAC-Adressen zu konfigurieren. Die MAC-Adressen lassen sich im laufenden Betrieb ändern; eine dauerhafte individuelle Konfiguration muss beim Start erneut angewendet werden.

RPS verteilt die Verarbeitung im Linux-Netzwerkstack auf mehrere Kerne. Die hardwareseitige RSS-Verteilung der DSA-getaggten Empfangspakete blieb im Test auf einzelne RX-Queues konzentriert. Eine feste manuelle IRQ-Zuordnung wird nicht als Standard empfohlen.

### Entwicklungsstand und Ausblick

- [x] OpenWrt-Boot auf der M270 erprobt.
- [x] Dual-CPU-Anbindung, getrennte MAC-Adressen und Lasttests durchgeführt.
- [x] Kernel-Patchserie auf einem frisch vorbereiteten Kernelbaum verifiziert.
- [x] RPS im Betrieb erprobt.
- [ ] Vollständige öffentliche Build- und Boot-Anleitung einschließlich aller Moduloptionen abschließend verifizieren.
- [ ] Automatischen Start mit RPS und öffentliche WAN/LAN-Standardkonfiguration mit dem finalen Image prüfen.
- [ ] VLAN-, Bridge-, Portisolations- und Routing-Tests erweitern.
- [ ] Geprüfte Release-Images und Prüfsummen bereitstellen.

Das Projekt befindet sich im experimentellen Entwicklungsstadium. Nicht ungeprüft als produktive Firewall einsetzen. Unterstützung für andere WatchGuard-Modelle wird derzeit nicht zugesichert.

### Mitwirken und Lizenz

Fehlerberichte, Hardware-Erfahrungen und Pull Requests sind willkommen. Bitte Kernelversion, Projektversion, betroffene Ports und relevante, anonymisierte Diagnosedaten angeben.

Das Plattformmodul ist als GPL-2.0-only gekennzeichnet. Die Kernel-Patches beziehen sich auf den unter der GPLv2 veröffentlichten Linux-Kernel; bestehende Copyright- und Lizenzhinweise bleiben erhalten. Für die einbezogenen Komponenten gelten deren jeweilige Lizenzen. Die vollständigen Lizenzhinweise für das Repository sind vor Veröffentlichung zu ergänzen.

OpenWatch-M270 ist ein unabhängiges Projekt und steht in keiner offiziellen Verbindung zu WatchGuard oder dem OpenWrt-Projekt. Produkt- und Markennamen dienen ausschließlich der Identifikation der kompatiblen Hardware und Software.

---

## English

### About the project

OpenWatch-M270 is an independent community project aimed at repurposing the WatchGuard Firebox M270 as a capable OpenWrt platform. Linux Distributed Switch Architecture (DSA) exposes the integrated Marvell switch's eight external network ports as individual Linux network interfaces.

Support consists of kernel patches for the Intel ixgbe and Marvell mv88e6xxx drivers, a board-specific kernel module, and startup and diagnostic scripts. Testing OpenWrt from a separate boot medium does not require writing to the EEPROM or modifying the original firmware.

### Hardware and features

| Component | Description |
| --- | --- |
| Target device | WatchGuard Firebox M270 |
| Architecture | x86-64 |
| Network controller | Intel X540, Linux ixgbe driver |
| Switch | Marvell 88E6190, Linux mv88e6xxx driver |
| External ports | 8 × Gigabit Ethernet |
| Internal CPU connectivity | 2 × 2.5 Gbit/s via switch ports 9 and 10 |
| Platform module | `wg_m270` |
| Tested kernel | Linux 6.12.122 |
| Tested OpenWrt base | OpenWrt 25.12.7 |

**Features tested on actual hardware:**

- Switch initialization, including MDIO and SerDes connectivity.
- DSA network interfaces `lan1` through `lan8`.
- Dual CPU connectivity using `eth0` and `eth1` with DSA bonding through `bond0`.
- Load distribution in both directions using switch hardware hashing and Linux bonding (`balance-xor`, TX hash `layer3+4`).
- Reproducible, separate MAC addresses for all eight LAN ports without EEPROM writes.
- Runtime MAC address changes using standard Linux networking commands.
- Receive Packet Steering (RPS) to distribute network processing across multiple CPU cores.
- Diagnostics for switch registers, SerDes links and packet statistics.

### Port mapping

The physical front-panel labels start at **0**, whereas OpenWrt interface numbering starts at **1**.

| Physical label | OpenWrt | Switch port | Intended default role |
| --- | --- | --- | --- |
| 0 | lan1 | 1 | WAN (DHCP client) |
| 1 | lan2 | 2 | LAN / management |
| 2 | lan3 | 3 | Configurable |
| 3 | lan4 | 4 | Configurable |
| 4 | lan5 | 5 | Configurable |
| 5 | lan6 | 6 | Configurable |
| 6 | lan7 | 7 | Configurable |
| 7 | lan8 | 8 | Configurable |

The internal `eth0`, `eth1` and `bond0` interfaces provide CPU connectivity; they are not additional external ports.

### Performance

The two internal 2.5-Gbit/s links offer a theoretical aggregate line rate of 5 Gbit/s RX and 5 Gbit/s TX simultaneously, or 10 Gbit/s combined full-duplex line rate. Each external port remains limited to 1 Gbit/s per direction.

Measured TCP throughput across five concurrently active Gigabit Ethernet ports:

| Test | M270 RX | M270 TX | Combined |
| --- | ---: | ---: | ---: |
| v0.15, default MAC addresses, bidirectional | 2.364 Gbit/s | 3.878 Gbit/s | 6.242 Gbit/s |
| v0.15, test MAC addresses and RPS, bidirectional | 4.092 Gbit/s | 3.137 Gbit/s | **7.229 Gbit/s** |
| v0.15, RX only | **4.230 Gbit/s** | – | 4.230 Gbit/s |
| v0.15, TX only | – | **4.491 Gbit/s** | 4.491 Gbit/s |

Test setup: iperf3, five independent 1-Gbit/s connections, four parallel TCP streams per port, 60 seconds for bidirectional tests and 30 seconds for single-direction tests. The M270 acted as the iperf3 server. RX figures are based on the M270 receiver statistics and TX figures on its sender statistics. RPS, adjusted test MAC addresses and manual IRQ affinity were active during the single-direction tests.

These results were obtained in an isolated lab network with the firewall disabled. They are **not routing, NAT, VPN or firewall throughput benchmarks**. Hash distribution depends on MAC addresses and traffic flows; equal utilization of the CPU links is not guaranteed. The separate RX and TX measurements must not be added together as a simultaneous throughput result.

### Installation and first boot

Once a validated image is available in [Releases](https://github.com/Huetl88/OpenWatch-M270/releases):

1. Download the appropriate x86-64 EXT4 EFI image and verify its SHA-256 checksum.
2. Back up the existing installation. Write the image to a separate USB drive. Warning: the selected storage device will be overwritten!
3. Boot the M270 from USB in EFI mode. Keep a serial console available for initial setup and troubleshooting.
4. Connect a PC to physical port **1** (`lan2`). For the intended default configuration, assign the PC an address in `192.168.1.0/24`, e.g. `192.168.1.2/24`.
5. Open `http://192.168.1.1` and set a strong root password. Alternatively, use `passwd` from the local console.
6. Only then connect physical port **0** (`lan1`) to the WAN. It is intended to operate as a DHCP client in the standard OpenWrt WAN firewall zone. WAN and LAN must use different IP subnets.

The public WAN/LAN startup configuration still needs validation with the final release image. Until then, operate the device only in an isolated test network.

### Building from source

The tested OpenWrt source revision and feed revisions are recorded in `openwrt/upstream.commit` and `openwrt/feeds.conf`. The manual procedure below is intended for the complete release source tree; final verification of all required module options and a fresh build followed by a boot test are still pending.

Requirements: a Linux build host with the usual OpenWrt build dependencies, Git, sufficient storage space and Internet access. Build as an unprivileged user, not root.

Run from the root of this repository:

```bash
(
    set -e
    BUILD=../openwatch-openwrt-build

    git clone --no-checkout https://github.com/openwrt/openwrt.git "$BUILD"
    git -C "$BUILD" checkout --detach "$(cat openwrt/upstream.commit)"

    cp openwrt/feeds.conf "$BUILD/feeds.conf"
    (cd "$BUILD" && ./scripts/feeds update -a && ./scripts/feeds install -a)

    cp -a openwrt/patches/6.12/*.patch "$BUILD/target/linux/x86/patches-6.12/"
    cp -a openwrt/package/wg-m270 "$BUILD/package/kernel/"
    mkdir -p "$BUILD/files"
    cp -a openwrt/files/. "$BUILD/files/"
    cp openwrt/config.seed "$BUILD/.config"

    cd "$BUILD"
    make defconfig
    make -j"$(nproc)" V=s
)
```

This procedure requires a new build directory that does not already exist. The expected EFI image is:

```text
../openwatch-openwrt-build/bin/targets/x86/64/
    openwrt-x86-64-generic-ext4-combined-efi.img.gz
```

The kernel patch series has already been applied to a separate, freshly prepared kernel tree. All eleven affected kernel files matched the tested working tree byte for byte. This verifies the patch series; it does not establish bit-for-bit reproducibility of the complete image.

### Repository layout

```text
openwrt/
├── config.seed
├── upstream.commit
├── feeds.conf
├── files/
│   ├── etc/init.d/m270
│   └── usr/sbin/
│       ├── m270-bond-setup
│       └── m270-rps-setup
├── package/wg-m270/
│   ├── Makefile
│   └── src/
└── patches/6.12/
    ├── 950-m270-support-v0.13.patch
    ├── 951-m270-dual-cpu-v0.14a.patch
    ├── 952-m270-diagnostics-v0.14b.patch
    └── 953-m270-port-macs-v0.15.patch
scripts/
└── openwatch-diag-v0.14b.sh
```

### Diagnostics and notes

On the running OpenWrt system:

```sh
ip -br link
cat /proc/net/bonding/bond0
ethtool eth0
ethtool eth1
```

The diagnostic script from `scripts/` can be copied to the device and executed there:

```sh
sh /tmp/openwatch-diag-v0.14b.sh state
sh /tmp/openwatch-diag-v0.14b.sh snapshot all
```

The script retains its v0.14b filename; its diagnostic interface also works with v0.15. Register-based isolation checks do not replace verification of actual packet forwarding. Run state-changing diagnostic modes only from a local or serial console in an isolated test network.

Automatically derived MAC addresses are reproducible per device but are not necessarily globally unique: the tested M270 contains generic MAC and DMI values. If multiple units share a Layer 2 network, configure unique MAC addresses for each unit. MAC addresses can be changed at runtime; a persistent custom configuration must reapply them at startup.

RPS distributes processing in the Linux networking stack across multiple cores. Hardware RSS distribution of DSA-tagged receive packets remained concentrated on individual RX queues during testing. Fixed manual IRQ affinity is not recommended as the default configuration.

### Development status and roadmap

- [x] Booted OpenWrt on the M270.
- [x] Tested dual CPU connectivity, separate MAC addresses and network load.
- [x] Verified the kernel patch series against a freshly prepared kernel tree.
- [x] Tested RPS on running hardware.
- [ ] Finalize and verify the public build and boot instructions, including all required module options.
- [ ] Validate automatic RPS startup and the public WAN/LAN defaults using the final image.
- [ ] Extend VLAN, bridge, port isolation and routing tests.
- [ ] Provide validated release images and checksums.

This project is at an experimental stage. Do not deploy it as a production firewall without independent validation. Support for other WatchGuard models is not currently guaranteed.

### Contributing and licensing

Bug reports, hardware testing feedback and pull requests are welcome. Please include the kernel version, project version, affected ports and relevant sanitized diagnostic data.

The platform module is marked GPL-2.0-only. Kernel patches target the GPLv2-licensed Linux kernel; existing copyright and license notices are retained. Individual components remain subject to their respective licenses. Complete repository licensing notices must be added before publication.

OpenWatch-M270 is an independent project and is not officially affiliated with WatchGuard or the OpenWrt project. Product and brand names are used solely to identify compatible hardware and software.
