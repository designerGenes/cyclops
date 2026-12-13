#!/bin/sh
# Provision a Cyclops LuckFox eye as a WireGuard peer.
#
#   provision-wireguard.sh <node_name> <100.64.0.X> [hub=100.110.159.78] [endpoint=192.168.1.18]
#
#   1. Generates the eye's WireGuard keypair on the hub (SSH).
#   2. Appends a [Peer] block to the hub's wg0.conf, restarts wg-quick.
#   3. Writes the eye-side config + init script via adb.
#
# Prerequisites:
#   - Eye flashed with the TUN-enabled firmware (CONFIG_TUN=y image).
#   - The eye's `wg` static binary at /tmp/wg-static on this Mac (built from
#     the SDK buildroot with BR2_PACKAGE_WIREGUARD_TOOLS=y; see sdk-integration
#     README). Without it the script skips the binary push.
set -eu

NAME=${1:?usage: provision-wireguard.sh <node_name> <100.64.0.X>}
ADDR=${2:?usage: provision-wireguard.sh <node_name> <100.64.0.X>}
HUB=${3:-100.110.159.78}
ENDPOINT=${4:-192.168.1.18}
HUB_USER=jadennation

SSH="ssh -o ConnectTimeout=8 ${HUB_USER}@${HUB}"

echo "[wg] generating keypair for $NAME on the hub"
PRIV=$($SSH 'umask 077; wg genkey')
PUB=$($SSH "printf '%s' '$PRIV' | wg pubkey")
HUB_PUB=$($SSH 'cat /etc/wireguard/publickey')

echo "[wg] adding peer $NAME ($ADDR) to hub wg0.conf"
$SSH "sudo -n sh -c 'printf \"\n[Peer]\nPublicKey = $PUB\nAllowedIPs = $ADDR/32\n\" >> /etc/wireguard/wg0.conf'"
$SSH "sudo -n systemctl restart wg-quick@wg0"

echo "[wg] writing eye-side config via adb"
adb wait-for-device
adb shell "mkdir -p /oem/etc/wireguard && printf '[Interface]\nPrivateKey = $PRIV\nAddress = $ADDR/32\n\n[Peer]\nPublicKey = $HUB_PUB\nEndpoint = $ENDPOINT:51820\nAllowedIPs = 100.64.0.0/24\nPersistentKeepalive = 25\n' > /oem/etc/wireguard/wg0.conf && chmod 600 /oem/etc/wireguard/wg0.conf"

echo "[wg] installing init script S97wireguard"
adb shell "printf '#!/bin/sh\nip link add wg0 type wireguard 2>/dev/null\nwg setconf wg0 /oem/etc/wireguard/wg0.conf\nip addr add $ADDR/32 dev wg0 2>/dev/null\nip link set wg0 up\n' > /etc/init.d/S97wireguard && chmod 755 /etc/init.d/S97wireguard"

if [ -f /tmp/wg-static ]; then
  echo "[wg] pushing static wg binary"
  adb push /tmp/wg-static /usr/bin/wg >/dev/null
  adb shell "chmod 755 /usr/bin/wg; /usr/bin/wg --version 2>/dev/null | head -1 || true"
else
  echo "[wg] NOTE: /tmp/wg-static not found — build the static wg from the SDK buildroot first"
fi

echo "[wg] done. After the eye boots: ssh $HUB_USER@$HUB 'sudo wg show' should list $NAME"