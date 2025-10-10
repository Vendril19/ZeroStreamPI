#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: stage_firstboot_install.sh <rootfs> [VAR=value ...]

Prepare a Raspberry Pi OS root filesystem for running the Zerostream
installer automatically on the first boot. <rootfs> should be the path
where the Pi's root partition is mounted (for example /mnt/pi-root).

Optionally override installer environment variables by passing
VAR=value pairs. Supported keys:
  ZS_SSID        Wi-Fi SSID advertised by Zerostream
  ZS_PSK         WPA2 passphrase
  ZS_COUNTRY     Regulatory domain for Wi-Fi
  ZS_WIFI_IF     Wi-Fi interface name (default wlan0)
  ZS_WAN_IF      Upstream interface (default eth0)
  ZS_AP_IP       Management IP address (default 10.10.0.1)

Example:
  sudo ./scripts/stage_firstboot_install.sh /mnt/pi-root \
       ZS_SSID=MyAP ZS_PSK=SuperSecret
USAGE
}

if [ "${1:-}" = "" ] || [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  usage
  exit 0
fi

if command -v realpath >/dev/null 2>&1; then
  ROOTFS="$(realpath "$1")"
else
  ROOTFS="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1")"
fi
shift
[ -d "$ROOTFS" ] || { echo "Rootfs '$ROOTFS' does not exist" >&2; exit 1; }

ssid="${ZS_SSID:-}"
psk="${ZS_PSK:-}"
country="${ZS_COUNTRY:-}"
wifi_if="${ZS_WIFI_IF:-}"
wan_if="${ZS_WAN_IF:-}"
ap_ip="${ZS_AP_IP:-}"

for arg in "$@"; do
  case "$arg" in
    ZS_SSID=*) ssid="${arg#*=}" ;;
    ZS_PSK=*) psk="${arg#*=}" ;;
    ZS_COUNTRY=*) country="${arg#*=}" ;;
    ZS_WIFI_IF=*) wifi_if="${arg#*=}" ;;
    ZS_WAN_IF=*) wan_if="${arg#*=}" ;;
    ZS_AP_IP=*) ap_ip="${arg#*=}" ;;
    *) echo "Unsupported override '$arg'" >&2; exit 1 ;;
  esac
done

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST_SRC="${ROOTFS}/usr/local/src/zerostream"
DEST_BIN="${ROOTFS}/usr/local/sbin"
DEST_ETC="${ROOTFS}/etc/zerostream"
SYSTEMD_DIR="${ROOTFS}/etc/systemd/system"

rm -rf "$DEST_SRC"
mkdir -p "$DEST_SRC"
# Copy the repository contents except git metadata/dist artifacts.
( cd "$PROJECT_ROOT" && tar --exclude=.git --exclude=dist -cf - . ) | \
  ( cd "$DEST_SRC" && tar -xf - )
chmod +x "${DEST_SRC}/install.sh"

install -d "$DEST_BIN"
install -m 755 "${PROJECT_ROOT}/scripts/zerostream-firstboot-install.sh" \
  "${DEST_BIN}/zerostream-firstboot-install.sh"

install -d "$SYSTEMD_DIR"
install -m 644 "${PROJECT_ROOT}/systemd/zerostream-firstboot.service" \
  "${SYSTEMD_DIR}/zerostream-firstboot.service"

install -d "${SYSTEMD_DIR}/multi-user.target.wants"
ln -sf ../zerostream-firstboot.service \
  "${SYSTEMD_DIR}/multi-user.target.wants/zerostream-firstboot.service"

if [ -n "$ssid" ] || [ -n "$psk" ] || [ -n "$country" ] || \
   [ -n "$wifi_if" ] || [ -n "$wan_if" ] || [ -n "$ap_ip" ]; then
  install -d "$DEST_ETC"
  {
    [ -n "$ssid" ] && echo "ZS_SSID=${ssid}"
    [ -n "$psk" ] && echo "ZS_PSK=${psk}"
    [ -n "$country" ] && echo "ZS_COUNTRY=${country}"
    [ -n "$wifi_if" ] && echo "ZS_WIFI_IF=${wifi_if}"
    [ -n "$wan_if" ] && echo "ZS_WAN_IF=${wan_if}"
    [ -n "$ap_ip" ] && echo "ZS_AP_IP=${ap_ip}"
  } >"${DEST_ETC}/firstboot.env"
else
  rm -f "${DEST_ETC}/firstboot.env"
fi

echo "Zerostream first boot installer staged in ${ROOTFS}"
