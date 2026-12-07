#!/usr/bin/env bash
set -euo pipefail

# Parameterized post-flash setup script for ASUS DSL-AC68U running OpenWrt 6.18 + b43-next.
# Configures:
#   - Physical LAN 4 as Ethernet WAN (LAN 1-3 + Wi-Fi on br-lan 192.168.1.1/24)
#   - Dual-band BCM4360 Wi-Fi (2.4 GHz HT20 ch 1 + 5 GHz VHT80 ch 36, WPA2-CCMP)
#   - Software flow offloading (fw4)
#   - Native kernel WireGuard server (wg0, UDP 51820) + 1 client profile & QR code
#   - Dedicated Tailscale firewall zone (fw4 nftables, ready for Tailscale Exit Node)
#   - Watchcat (auto-restarts WAN interface after 15m ping loss)

ROUTER_IP="${ROUTER_IP:-192.168.1.1}"
HOSTNAME="${HOSTNAME:-asus-vpn}"
TIMEZONE="${TIMEZONE:-UTC}"
ZONENAME="${ZONENAME:-UTC}"
WIFI_COUNTRY="${WIFI_COUNTRY:-US}"
WIFI_2G_SSID="${WIFI_2G_SSID:-OpenWrt-2G}"
WIFI_5G_SSID="${WIFI_5G_SSID:-OpenWrt-5G}"
WIFI_PASSWORD="${WIFI_PASSWORD:?Set WIFI_PASSWORD (min 8 chars)}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:?Set ADMIN_PASSWORD}"
WG_PORT="${WG_PORT:-51820}"
WG_ENDPOINT="${WG_ENDPOINT:-YOUR_HOME_IP_OR_DDNS}"
OUT_DIR="${OUT_DIR:-./router-vpn-output}"

mkdir -p "$OUT_DIR"
chmod 700 "$OUT_DIR"

ssh "root@${ROUTER_IP}" "
set -e

# 1. Root password and system identity
printf '%s\n%s\n' '$ADMIN_PASSWORD' '$ADMIN_PASSWORD' | passwd root >/dev/null
uci set system.@system[0].hostname='$HOSTNAME'
uci set system.@system[0].zonename='$ZONENAME'
uci set system.@system[0].timezone='$TIMEZONE'
uci commit system

# 2. Repurpose physical LAN 4 as Ethernet WAN; keep LAN 1-3 in br-lan
uci -q delete network.@device[0].ports || true
uci add_list network.@device[0].ports='lan1'
uci add_list network.@device[0].ports='lan2'
uci add_list network.@device[0].ports='lan3'
uci set network.wan.device='lan4'
uci set network.wan.proto='dhcp'
uci set network.wan6.device='lan4'
uci set network.wan6.proto='dhcpv6'

# 3. Generate WireGuard server + client keys on the router
umask 077
mkdir -p /etc/wireguard
wg genkey | tee /etc/wireguard/server.key | wg pubkey > /etc/wireguard/server.pub
wg genkey | tee /etc/wireguard/client1.key | wg pubkey > /etc/wireguard/client1.pub
wg genpsk > /etc/wireguard/client1.psk

SRV_PRIV=\$(cat /etc/wireguard/server.key)
SRV_PUB=\$(cat /etc/wireguard/server.pub)
CLI_PRIV=\$(cat /etc/wireguard/client1.key)
CLI_PUB=\$(cat /etc/wireguard/client1.pub)
CLI_PSK=\$(cat /etc/wireguard/client1.psk)

uci -q delete network.wg0 || true
uci set network.wg0=interface
uci set network.wg0.proto='wireguard'
uci set network.wg0.private_key=\"\$SRV_PRIV\"
uci set network.wg0.listen_port='$WG_PORT'
uci add_list network.wg0.addresses='10.66.66.1/24'

uci -q delete network.wg_client1 || true
uci set network.wg_client1=wireguard_wg0
uci set network.wg_client1.description='client1'
uci set network.wg_client1.public_key=\"\$CLI_PUB\"
uci set network.wg_client1.preshared_key=\"\$CLI_PSK\"
uci add_list network.wg_client1.allowed_ips='10.66.66.2/32'
uci set network.wg_client1.route_allowed_ips='1'

# Unmanaged interface for Tailscale (tailscale0)
uci -q delete network.tailscale || true
uci set network.tailscale=interface
uci set network.tailscale.proto='none'
uci set network.tailscale.device='tailscale0'

uci commit network

# 4. Firewall (fw4 nftables): software flow offloading, WireGuard, Tailscale Exit Node
uci set firewall.@defaults[0].flow_offloading='1'
uci -q del_list firewall.@zone[0].network='wg0' || true
uci add_list firewall.@zone[0].network='wg0'

uci -q delete firewall.tailscale_zone || true
uci set firewall.tailscale_zone=zone
uci set firewall.tailscale_zone.name='tailscale'
uci add_list firewall.tailscale_zone.network='tailscale'
uci set firewall.tailscale_zone.input='ACCEPT'
uci set firewall.tailscale_zone.output='ACCEPT'
uci set firewall.tailscale_zone.forward='ACCEPT'
uci set firewall.tailscale_zone.masq='1'
uci set firewall.tailscale_zone.mtu_fix='1'

uci -q delete firewall.ts_to_wan || true
uci set firewall.ts_to_wan=forwarding
uci set firewall.ts_to_wan.src='tailscale'
uci set firewall.ts_to_wan.dest='wan'

uci -q delete firewall.ts_to_lan || true
uci set firewall.ts_to_lan=forwarding
uci set firewall.ts_to_lan.src='tailscale'
uci set firewall.ts_to_lan.dest='lan'

uci -q delete firewall.lan_to_ts || true
uci set firewall.lan_to_ts=forwarding
uci set firewall.lan_to_ts.src='lan'
uci set firewall.lan_to_ts.dest='tailscale'

uci -q delete firewall.allow_wg || true
uci set firewall.allow_wg=rule
uci set firewall.allow_wg.name='Allow-WireGuard'
uci set firewall.allow_wg.src='wan'
uci set firewall.allow_wg.proto='udp'
uci set firewall.allow_wg.dest_port='$WG_PORT'
uci set firewall.allow_wg.target='ACCEPT'

uci -q delete firewall.allow_ts || true
uci set firewall.allow_ts=rule
uci set firewall.allow_ts.name='Allow-Tailscale'
uci set firewall.allow_ts.src='wan'
uci set firewall.allow_ts.proto='udp'
uci set firewall.allow_ts.dest_port='41641'
uci set firewall.allow_ts.target='ACCEPT'

uci commit firewall

# 5. Dual-Band BCM4360 Wi-Fi (b43-next) - non-DFS WPA2-CCMP baseline
uci set wireless.radio0.channel='1'
uci set wireless.radio0.htmode='HT20'
uci set wireless.radio0.country='$WIFI_COUNTRY'
uci set wireless.radio0.txpower='20'
uci set wireless.radio0.cell_density='0'
uci set wireless.radio0.disabled='0'

uci set wireless.default_radio0.ssid='$WIFI_2G_SSID'
uci set wireless.default_radio0.encryption='psk2+ccmp'
uci set wireless.default_radio0.key='$WIFI_PASSWORD'
uci set wireless.default_radio0.disabled='0'

uci set wireless.radio1.channel='36'
uci set wireless.radio1.htmode='VHT80'
uci set wireless.radio1.country='$WIFI_COUNTRY'
uci set wireless.radio1.txpower='20'
uci set wireless.radio1.cell_density='0'
uci set wireless.radio1.disabled='0'

uci set wireless.default_radio1.ssid='$WIFI_5G_SSID'
uci set wireless.default_radio1.encryption='psk2+ccmp'
uci set wireless.default_radio1.key='$WIFI_PASSWORD'
uci set wireless.default_radio1.disabled='0'

uci commit wireless

# 6. Watchcat: restart WAN interface if 1.1.1.1 ping fails for 15 minutes
if uci -q get watchcat.@watchcat[0] >/dev/null 2>&1; then
  uci set watchcat.@watchcat[0].period='15m'
  uci set watchcat.@watchcat[0].mode='restart_iface'
  uci set watchcat.@watchcat[0].interface='wan'
  uci set watchcat.@watchcat[0].pinghosts='1.1.1.1'
  uci set watchcat.@watchcat[0].reset_failure_timer='1'
  uci commit watchcat
fi

# 7. Write WireGuard client profile + ASCII QR code
cat << WGCONF > /tmp/client1.conf
[Interface]
PrivateKey = \$CLI_PRIV
Address = 10.66.66.2/32
DNS = 10.66.66.1
MTU = 1380

[Peer]
PublicKey = \$SRV_PUB
PresharedKey = \$CLI_PSK
Endpoint = ${WG_ENDPOINT}:${WG_PORT}
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
WGCONF

if command -v qrencode >/dev/null 2>&1; then
  qrencode -t ansiutf8 < /tmp/client1.conf > /tmp/client1-qr.txt
fi

/etc/init.d/system restart
/etc/init.d/firewall restart
/etc/init.d/network reload
/etc/init.d/watchcat restart 2>/dev/null || true
wifi reload
sleep 5
wg show
iw dev
"

scp -O "root@${ROUTER_IP}:/tmp/client1.conf" "$OUT_DIR/"
scp -O "root@${ROUTER_IP}:/tmp/client1-qr.txt" "$OUT_DIR/" 2>/dev/null || true
ssh "root@${ROUTER_IP}" "rm -f /tmp/client1.conf /tmp/client1-qr.txt"
chmod 600 "$OUT_DIR"/*

echo "Done! WireGuard client config saved to $OUT_DIR/client1.conf"
