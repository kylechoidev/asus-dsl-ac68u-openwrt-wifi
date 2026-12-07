# Tested Hardware & Verification Results

All identifiers (MAC addresses, serial numbers, public IPs, and private keys) have been redacted.

## Hardware Under Test
- **Model:** ASUS DSL-AC68U (BCM4708A0 dual-core ARMv7 Cortex-A9 @ 800 MHz, 256 MB RAM, 128 MB Spansion NAND)
- **Board NVRAM Identity:** `model=DSL-AC68U`, `boardtype=0x0646`, `boardrev=0x1100`, `clkfreq=800,666`
- **PCIe Wi-Fi Radios:**
  - `0000:01:00.0`: `0x14e4:0x4360` (BCM4360 rev `0x03`, pkg `0x01`, 2.4 GHz `0:devid=0x43A1`, `0:sromrev=11`, `0:femctrl=3`)
  - `0001:01:00.0`: `0x14e4:0x4360` (BCM4360 rev `0x03`, pkg `0x01`, 5 GHz `1:devid=0x43A2`, `1:sromrev=11`, `1:femctrl=3`)
- **BCMA 802.11 Cores (`id=0x812`):**
  - `bcma1:1`: `manuf=0x4BF id=0x812 rev=0x2A` (core rev 42)
  - `bcma2:1`: `manuf=0x4BF id=0x812 rev=0x2A` (core rev 42)
  - *(Note: despite some wiki tables listing `cor_rev 40` on 5 GHz, this hardware unit reports genuine core rev 42 on both radios.)*

## Built Firmware
- **Base:** OpenWrt `main` + PR `#26717` (`624949c`)
- **Kernel:** `Linux 6.18.66 #0 SMP armv7l`
- **Wi-Fi Driver:** `kmod-b43-next` (`2026-12-04`, commit `1027a141`, `b43-firmware-784-ac` v784.2)
- **Image Size:** `9.8 MB` (`openwrt-bcm53xx-generic-asus_rt-ac68u-squashfs.trx`)
- **Flash & RAM After Full Setup (LuCI HTTPS + WireGuard + Watchcat + Tailscale 1.106.4):**
  - `/overlay`: `13.0 MB` used / `82.0 MB` available (`99.8 MB` UBI volume)
  - RAM: `43 MB` used / `169 MB` free (`248 MB` total)

## Kernel Bring-Up (`dmesg` Excerpt)
```text
b43-phy0: Broadcom 4360 WLAN found (core revision 42)
b43-phy0: Found PHY: Analog 12, Type 11 (AC), Revision 1
b43-phy0: Found Radio: Manuf 0x17F, ID 0x2069, Revision 4, Version 0
b43-phy1: Broadcom 4360 WLAN found (core revision 42)
b43-phy1: Found PHY: Analog 12, Type 11 (AC), Revision 1
b43-phy1: Found Radio: Manuf 0x17F, ID 0x2069, Revision 4, Version 0
ieee80211 phy0: Selected rate control algorithm 'minstrel_ht'
ieee80211 phy1: Selected rate control algorithm 'minstrel_ht'
b43-phy1: Loading firmware version 784.2 (2012-08-15 21:43:22)
b43-phy1: beaconing: width 3, tuned 3, MACCTL 0x44160402 ... TX cores 0007
```

## Live Dual-Band Wi-Fi Verification (After Full 15-Second Cold Power Cycle)
Both radios initialized cleanly from a true cold power-off/on cycle under `country KR`:

- **2.4 GHz (`phy0-ap0`):** Channel `1` (`2412 MHz`), `HT20`, WPA2-CCMP, `20 dBm`, visible at `100%` signal
- **5 GHz (`phy1-ap0`):** Channel `36` (`5180 MHz`, `80 MHz VHT80`, center `5210 MHz`), WPA2-CCMP, `20 dBm`
- **Live 5 GHz Client Association (`iw dev phy1-ap0 station dump`):**
  - **2×2 Laptop Client:**
    - `signal: -50 dBm`
    - `tx bitrate: 866.7 MBit/s VHT-MCS 9 80MHz short GI VHT-NSS 2`
    - `rx bitrate: 866.7 MBit/s VHT-MCS 9 80MHz short GI VHT-NSS 2`
    - `tx retries: 200 / 17619` (~1.1%), `tx failed: 1`, `rx drop misc: 0`
  - **1×1 Phone Client:**
    - `tx bitrate: 433.3 MBit/s VHT-MCS 9 80MHz short GI VHT-NSS 1`
    - `rx bitrate: 433.3 MBit/s VHT-MCS 9 80MHz short GI VHT-NSS 1`

## VPN & WAN Verification
- **Ethernet WAN:** Physical yellow port `4` (`lan4`) pulled DHCP cleanly from upstream router (`192.168.55.x` double-NAT) with live internet routing.
- **Tailscale Exit Node (`v1.106.4`, native `nftables`, `GOMEMLIMIT=64MiB`):** Authenticated, approved as Exit Node + `192.168.1.0/24` subnet router, and verified end-to-end over mobile cellular data (Wi-Fi disabled on phone) returning the home residential ISP IPv4 with zero port forwarding on the upstream router.
- **Native Kernel WireGuard (`wg0`):** Kernel module loaded, interface active on UDP `51820` with PresharedKey peers and `fw4` NAT/forwarding rules.
- **Reboot Persistence:** Verified full warm reboot and cold DC power cycle bring up Ethernet WAN, dual-band Wi-Fi beacons, `wg0`, `tailscaled`, `watchcat`, and LuCI HTTPS automatically.
