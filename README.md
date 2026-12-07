# ASUS DSL-AC68U on Modern OpenWrt (Linux 6.18 + Open-Source Dual-Band BCM4360 Wi-Fi + WireGuard & Tailscale)

Give an EOL **ASUS DSL-AC68U** a modern **Linux 6.18** kernel, working **open-source 2.4 GHz + 5 GHz VHT80 Wi-Fi** (via `kmod-b43-next`), **native kernel WireGuard**, and **Tailscale Exit Node** support — turning it into a fast, secure wired + wireless router or personal home VPN appliance.

> **Important scope note:** This repurposes the DSL-AC68U as an **Ethernet + Wi-Fi router** (repurposing physical yellow port **LAN 4** as Ethernet WAN). The built-in MediaTek RJ-11 xDSL modem is **not** used or supported under OpenWrt.

---

## Why This Exists

For years, ASUS DSL-AC68U (and RT-AC68U) owners faced a frustrating choice:
- **Stock ASUS / Asuswrt-Merlin 386:** EOL, stuck on **Linux kernel 2.6.36** (no native kernel WireGuard, no modern Tailscale).
- **DD-WRT (RT-AC68U image):** Boots with Wi-Fi + WireGuard, but Northstar builds remain pinned to EOL **Linux 4.4**.
- **Stock OpenWrt 24.10 / 25.12 (Linux 6.12):** Modern kernel & WireGuard, but **no Wi-Fi** (lacks Broadcom SPROM Revision 11 NVRAM calibration parsing and BCM4360 AC-PHY support).

In late 2026, open-source reverse-engineering work by **`aleferri/b43-next`** and OpenWrt PR **`openwrt/openwrt#26717`** (`flatstik`) added native Linux 6.18 `bcma`/`ssb` SPROM Rev 11 support, BCM4360 rev 3 PMU initialization, and the `kmod-b43-next` AC-PHY driver — including the critical `femctrl=3` cold-boot amplifier fix.

On a real **ASUS DSL-AC68U** (BCM4708A0 + dual BCM4360 rev 3, core rev 42, `sromrev=11`, `femctrl=3`), this build achieves:
- **5 GHz VHT80 (80 MHz, MCS 9, 2×2):** **866.7 Mbit/s** link rate (cold-boot & reboot verified)
- **2.4 GHz HT20 (20 MHz):** Full WPA2-CCMP AP mode (cold-boot & reboot verified)
- **Native Kernel WireGuard (`kmod-wireguard`)** + **`kmod-tun`/`ca-bundle`** ready for **Tailscale Exit Node** (even behind double-NAT / CGNAT)
- **`82 MB` free flash** (`/overlay`) and **`169 MB` free RAM** even with LuCI HTTPS, WireGuard, Watchcat, and Tailscale running

---

## Prebuilt Firmware (GitHub Releases)

Don't want to spend 1–5 hours compiling OpenWrt from scratch? Grab the clean, unmodified image from **[Releases](../../releases)**:

- `openwrt-bcm53xx-generic-asus_rt-ac68u-squashfs.trx` (`9.8 MB`)
- `openwrt-bcm53xx-generic-asus_rt-ac68u.manifest`
- `SHA256SUMS`

The release image is built from official `openwrt/openwrt` PR `#26717` (`624949c`, Linux `6.18.66`, `aleferri/b43-next` `1027a141`) with **no custom `files/` overlay** (default OpenWrt `192.168.1.1`, blank password, Wi-Fi disabled until you configure it).

**Included packages:** `kmod-b43-next`, `b43-firmware-784-ac`, `wpad-mbedtls`, `iw-full`, `kmod-wireguard`, `wireguard-tools`, `luci-proto-wireguard`, `kmod-tun`, `ca-bundle`, `qrencode`, `luci`, `luci-ssl`, `luci-app-watchcat`, `luci-app-ddns`, `pciutils`, `nvram`.

---

## Hardware Compatibility Check & Brick-Prevention Rules

Before flashing, verify your DSL-AC68U matches the validated hardware revision (if you are already on OpenWrt 24.10/25.12, run `scripts/01-preflight-diag.sh`):

1. **PCIe Wi-Fi radios:** Both report `0x14e4:0x4360` (BCM4360 rev `0x03`)
2. **BCMA 802.11 core revision (`id=0x0812`):** Both `bcma1:1` and `bcma2:1` report `rev=0x2A` (decimal `42`)
3. **NVRAM SPROM calibration:** Both radios have `sromrev=11`, `femctrl=3` (or `1`/`2`/`6`), and populated `pa2ga*` / `pa5ga*` arrays

> **CRITICAL SAFETY RULES:**
> - **NEVER overwrite `mtd0` (the CFE bootloader)** with an RT-AC68U CFE binary, and never write CPU overclocks into CFE. Keeping your original DSL-AC68U CFE intact guarantees you can always recover via CFE miniWeb Server.
> - **Back up `mtd0` (CFE) and `mtd1` (factory NVRAM calibration)** immediately once you have OpenWrt SSH access (`scripts/01-preflight-diag.sh` does this automatically).

---

## Installation Guide

### Method A: Flashing from Stock ASUS / Asuswrt-Merlin (via CFE Recovery Mode)

1. Verify the downloaded `.trx` checksum:
   ```bash
   sha256sum -c SHA256SUMS
   ```
2. Connect your computer via Ethernet to **yellow port 1** on the DSL-AC68U and configure a static IP on your Ethernet interface:
   - IP: `192.168.1.10`, Netmask: `255.255.255.0` (keep Wi-Fi as default gateway if you want to stay online)
3. Put the DSL-AC68U into **ASUS CFE Recovery Mode**:
   - Power off / unplug the router.
   - **Hold down the Reset button** while powering it back on.
   - Keep holding Reset for **~8–10 seconds** until the **Power LED blinks slowly**, then release.
4. Open `http://192.168.1.1/` (`ASUSTek - CFE miniWeb Server`), upload `openwrt-bcm53xx-generic-asus_rt-ac68u-squashfs.trx`, and **do not unplug power** while it writes flash and reboots (~2–3 minutes).
   - *(Tip: if using `curl` instead of a browser, pass `-H "Expect:"` so CFE's tiny HTTP server doesn't stall on `100-continue`: `curl --max-time 180 -H "Expect:" -F "files=@openwrt-bcm53xx-generic-asus_rt-ac68u-squashfs.trx" http://192.168.1.1/f2.htm`)*

### Method B: Upgrading from Existing OpenWrt (e.g., 24.10 / 25.12)

Verify SHA256 on the router, test with `sysupgrade -T`, and flash cleanly (`-n` avoids carrying over stale 6.12 configs across the 6.12 → 6.18 jump):

```bash
scp -O openwrt-bcm53xx-generic-asus_rt-ac68u-squashfs.trx root@192.168.1.1:/tmp/firmware.trx
ssh root@192.168.1.1 "sha256sum /tmp/firmware.trx && sysupgrade -T /tmp/firmware.trx"
ssh root@192.168.1.1 "sysupgrade -n /tmp/firmware.trx"
```

### Mandatory Cold-Boot Verification

After first boot completes, **unplug DC power for 15 seconds and plug it back in**. This verifies that `b43-next` initializes the `femctrl=3` external RF amplifiers cleanly from a true cold start rather than relying on any state latched by stock firmware.

---

## Post-Flash Configuration

### 1. Automated Setup Script (Recommended)

`scripts/02-configure-router.sh` configures:
- **Yellow port `4` (`lan4`)** as **Ethernet WAN** (DHCP), keeping yellow ports `1–3` + dual-band Wi-Fi in `br-lan` (`192.168.1.1/24`)
- **Dual-band Wi-Fi (`b43-next`)**: 2.4 GHz (ch 1, HT20) + 5 GHz (ch 36, VHT80), WPA2-CCMP, your regulatory country code
- **Software flow offloading** (`fw4`)
- **Native WireGuard server (`wg0`, UDP `51820`)** with generated server/client keys & QR code
- **Dedicated `tailscale` firewall zone (`fw4` nftables)** ready for Tailscale Exit Node
- **Watchcat** (`restart_iface` on `wan` after 15 min ping loss)

```bash
ROUTER_IP=192.168.1.1 \
WIFI_COUNTRY=KR \
WIFI_2G_SSID=MyRouter-2G \
WIFI_5G_SSID=MyRouter-5G \
WIFI_PASSWORD='ChangeMe-Strong-Pass' \
ADMIN_PASSWORD='ChangeMeAdminPass' \
./scripts/02-configure-router.sh
```

> **Wi-Fi testing tip:** On BCM4360 with `b43-next`, test 5 GHz connections from **3–5 meters away** rather than right on top of the antennas (extremely high close-range RSSI around `-10` to `-19 dBm` can saturate the receiver and increase retries).

### 2. Installing & Enabling Tailscale Exit Node (Works Behind Double-NAT / CGNAT)

Because `kmod-tun` and `ca-bundle` are already baked into this image, installing Tailscale takes seconds once yellow port `4` (`lan4`) has internet:

```bash
ssh root@192.168.1.1 "apk update && apk add tailscale"
# Cap Go heap memory cleanly on 256 MB RAM:
ssh root@192.168.1.1 "grep -q GOMEMLIMIT /etc/init.d/tailscale || sed -i '/procd_append_param env TS_NO_LOGS_NO_SUPPORT/a\  procd_append_param env GOMEMLIMIT=64MiB' /etc/init.d/tailscale"
ssh root@192.168.1.1 "/etc/init.d/tailscale enable && /etc/init.d/tailscale restart"
ssh root@192.168.1.1 "tailscale up --advertise-exit-node --advertise-routes=192.168.1.0/24 --hostname=asus-vpn"
```

Open the printed login URL, then in the **Tailscale Admin Console** (`Machines → asus-vpn → ⋯`):
1. **Edit route settings** → enable **Use as exit node** (and `192.168.1.0/24` if desired).
2. **Disable key expiry** so the router never logs out while unattended.

### 3. Optional: Stepping Up CPU Clock (NVRAM Only)

The DSL-AC68U ships clocked at `800,666` MHz. With software flow offloading enabled, that already handles typical home broadband & VPN workloads cleanly and runs cool. If you need near-gigabit wired WAN routing (~900+ Mbit/s), you can optionally test stepping NVRAM `clkfreq` conservatively (never write to CFE, and avoid `1400`):

```bash
nvram set clkfreq=1000,666 && nvram commit && reboot
# or 1200,666 if thermally stable
```

---

## Building From Source (100% Reproducible)

See [`build/config.seed`](build/config.seed) and [`build/build.sh`](build/build.sh). On Ubuntu 22.04/24.04 x86_64:

```bash
sudo apt-get update && sudo apt-get install -y \
  build-essential gawk git libncurses-dev libssl-dev zlib1g-dev \
  flex bison swig unzip python3-setuptools rsync wget curl file gettext
./build/build.sh
```

This checks out `openwrt/openwrt` PR `#26717` (`624949c`), applies `build/config.seed`, and produces `bin/targets/bcm53xx/generic/openwrt-bcm53xx-generic-asus_rt-ac68u-squashfs.trx`.

---

## Recovery & Rollback

- **CFE MiniWeb Server:** Power off → hold **Reset** → power on → hold 8–10 seconds until Power LED blinks slowly → set static `192.168.1.10/24` on Ethernet → open `http://192.168.1.1/` to flash any `.trx` (including ASUS stock firmware).
- **Full NVRAM Wipe (if boot-looping after cross-flashing):** Power off → hold **WPS** → power on → hold **30 seconds** until Power LED blinks rapidly → release and wait 2–3 minutes.

---

## Tested Hardware & Benchmarks

See [`docs/tested-hardware.md`](docs/tested-hardware.md) for scrubbed `dmesg`, `iw list`, `iw station dump`, memory/flash usage, and end-to-end VPN verification logs.

---

## Credits & Licensing

Huge thanks to the open-source developers who made BCM4360 Wi-Fi on modern Linux a reality:
- **[`aleferri/b43-next`](https://github.com/aleferri/b43-next)** — open-source AC-PHY BCM4360 driver, SPROM Rev 11 parser, and `femctrl=3` cold-boot fix
- **`flatstik`** — OpenWrt PR **[`openwrt/openwrt#26717`](https://github.com/openwrt/openwrt/pull/26717)** (`kernel: add b43-next` & native Linux 6.18 `bcma`/`ssb` patches)
- **`egc112`** and the **[OpenWrt Discourse `#254888`](https://forum.openwrt.org/t/broadcom-wifi-for-4360-radios-and-support-for-linksys-ea6900/254888)** testers
- **The OpenWrt Project**

Scripts and documentation in this repository are licensed under the MIT License (`LICENSE`). OpenWrt and `b43-next` kernel/userspace binaries are distributed under **GPL-2.0** (matching exact upstream source commit `openwrt/openwrt` PR `#26717` `624949c` and `aleferri/b43-next` `1027a141`). The `b43-firmware-784-ac` package inside the prebuilt image contains Broadcom 802.11 microcode extracted via `b43-fwcutter` during the OpenWrt build process.
