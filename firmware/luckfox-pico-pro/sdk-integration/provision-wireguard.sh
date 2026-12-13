#!/bin/sh
# Provision a Cyclops LuckFox eye as a WireGuard peer (pattern proven 2026-12-12).
#
#   provision-wireguard.sh <node_name> <100.64.0.X> [hub=192.168.1.18] [endpoint=192.168.1.18] [eye_host]
#
#   1. Generates the eye's WireGuard keypair on the hub (SSH).
#   2. Appends a [Peer] block to the hub's wg0.conf and restarts wg-quick.
#   3. Deploys to the eye: the uClibc `wg` binary, /etc/wireguard/wg0.conf,
#      and the S97wireguard boot script — via adb (default) over USB, or via
#      ssh (key ~/.ssh/puppets_trumpet) when eye_host is provided.
#
# Prereqs (all true of the 2026-12-12 images and later):
#   - Kernel: CONFIG_WIREGUARD=y and CONFIG_TUN=y (verified in objs_kernel/.config).
#   - Eye: sshd running at boot (S50sshd) with ~/.ssh/puppets_trumpet authorized.
#   - Mac: the eye's wg binary at ~/cyclops-luckfox/usr/bin/wg (extracted from the
#     SDK rootfs tar; also baked into cyclops-update.img since the wireguard-tools
#     buildroot rebuild).
#
# Gotchas the final flow accounts for:
#   - `wg setconf` REJECTS `Address=`. The /32 address must go via `ip addr add`.
#   - `wg setconf` does NOT install a main-table route for AllowedIPs; the
#     `ip route add 100.64.0.0/24 dev wg0` line is mandatory, or eye traffic
#     egresses plaintext via the default route (handshakes still work, which
#     made this a fun one to find).
#   - The hub must NOT run tailscaled while using 100.64.0.0/24: tailscaled's
#     ts-input chain drops saddr 100.64.0.0/10 from any non-tailscale iface.
set -eu

NAME=${1:?usage: provision-wireguard.sh <node_name> <100.64.0.X> [hub] [endpoint] [eye_host]}
ADDR=${2:?usage: provision-wireguard.sh <node_name> <100.64.0.X> [hub] [endpoint] [eye_host]}
HUB=${3:-192.168.1.18}
ENDPOINT=${4:-192.168.1.18}
EYE_HOST=${5:-}                       # if set, deploy over ssh instead of adb

HUB_USER=jadennation
HUB_PUB=QRG1eoM8yItBQDIC+Zsocg1H2mbol5XfquUqsA9nYjA=
WG_BIN="${WG_BIN:-$HOME/cyclops-luckfox/usr/bin/wg}"
LOCAL_KEY="${LOCAL_KEY:-$HOME/.ssh/puppets_trumpet}"

SSH_HUB="ssh -o ConnectTimeout=8 ${HUB_USER}@${HUB}"

echo "[wg] generating keypair for $NAME on the hub"
PRIV=$($SSH_HUB 'umask 077; wg genkey')
PUB=$($SSH_HUB "printf '%s' '$PRIV' | wg pubkey")

echo "[wg] adding peer $NAME ($ADDR) to hub wg0.conf"
$SSH_HUB "sudo -n sh -c 'printf \"\\n[Peer]\\nPublicKey = $PUB\\nAllowedIPs = $ADDR/32\\n\" >> /etc/wireguard/wg0.conf'"
$SSH_HUB 'sudo -n systemctl restart wg-quick@wg0'

echo "[wg] rendering eye config + init script"
CONF_TMP=$(mktemp)
printf '[Interface]\nPrivateKey = %s\n\n[Peer]\nPublicKey = %s\nEndpoint = %s:51820\nAllowedIPs = 100.64.0.0/24\nPersistentKeepalive = 25\n' \
       "$PRIV" "$HUB_PUB" "$ENDPOINT" > "$CONF_TMP"
INIT_TMP=$(mktemp)
printf '#!/bin/sh\ncase "$1" in\n  stop) ip link del wg0 2>/dev/null ;;\n  *) ip link add wg0 type wireguard 2>/dev/null; wg setconf wg0 /etc/wireguard/wg0.conf; ip addr add %s/32 dev wg0 2>/dev/null; ip link set wg0 up; ip route add 100.64.0.0/24 dev wg0 2>/dev/null ;;\nesac\n' "$ADDR" > "$INIT_TMP"

if [ -n "$EYE_HOST" ]; then
  echo "[wg] deploying over ssh to root@$EYE_HOST"
  EYE_SSH="ssh -i $LOCAL_KEY -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new root@$EYE_HOST"
  $EYE_SSH 'mkdir -p /etc/wireguard'
  scp -i "$LOCAL_KEY" -o ConnectTimeout=8 "$WG_BIN" root@$EYE_HOST:/usr/bin/wg
  scp -i "$LOCAL_KEY" -o ConnectTimeout=8 "$CONF_TMP" root@$EYE_HOST:/etc/wireguard/wg0.conf
  scp -i "$LOCAL_KEY" -o ConnectTimeout=8 "$INIT_TMP" root@$EYE_HOST:/etc/init.d/S97wireguard
  $EYE_SSH 'chmod 755 /usr/bin/wg /etc/init.d/S97wireguard; chmod 600 /etc/wireguard/wg0.conf; /etc/init.d/S97wireguard stop 2>/dev/null; /etc/init.d/S97wireguard start; sleep 1; ip route show | grep -c 100.64'
else
  echo "[wg] deploying over adb"
  adb wait-for-device
  adb push "$WG_BIN" /usr/bin/wg >/dev/null
  adb push "$CONF_TMP" /etc/wireguard/wg0.conf >/dev/null
  adb push "$INIT_TMP" /etc/init.d/S97wireguard >/dev/null
  adb shell 'chmod 755 /usr/bin/wg /etc/init.d/S97wireguard; chmod 600 /etc/wireguard/wg0.conf; /etc/init.d/S97wireguard stop 2>/dev/null; /etc/init.d/S97wireguard start; sleep 1; wg show | head -2'
fi
rm -f "$CONF_TMP" "$INIT_TMP"

echo "[wg] done. Verify:  ssh $HUB_USER@$HUB 'sudo wg show'   (peer $NAME handshake) and"
echo "    ssh $HUB_USER@$HUB 'ping -c3 $ADDR'"