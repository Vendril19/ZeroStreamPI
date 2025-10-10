#!/usr/bin/env bash
set -euo pipefail
: "${ZS_SSID:=Zerostream}"
: "${ZS_PSK:=Zerostream1234}"
: "${ZS_COUNTRY:=US}"
: "${ZS_WIFI_IF:=wlan0}"
: "${ZS_WAN_IF:=eth0}"
: "${ZS_AP_IP:=10.10.0.1}"
err(){ echo "ERROR: $*" >&2; exit 1; }
require_root(){ [ "$(id -u)" -eq 0 ] || err "Run as root (sudo)."; }
require_root
apt-get update -y
apt-get install -y --no-install-recommends \
  hostapd dnsmasq iptables-persistent rfkill haveged curl gnupg \
  ca-certificates udev python3 python3-pip python3-venv openssl \
  python3-pil python3-numpy python3-spidev python3-rpi.gpio
if ! apt-cache policy jellyfin >/dev/null 2>&1; then
  mkdir -p /etc/apt/keyrings
  curl -fsSL https://repo.jellyfin.org/jellyfin_team.gpg | gpg --dearmor -o /etc/apt/keyrings/jellyfin.gpg
  . /etc/os-release
  echo "deb [signed-by=/etc/apt/keyrings/jellyfin.gpg arch=$(dpkg --print-architecture)] https://repo.jellyfin.org/debian ${VERSION_CODENAME} main" >/etc/apt/sources.list.d/jellyfin.list
  apt-get update -y
fi
apt-get install -y jellyfin
pip3 install --no-input --break-system-packages waveshare-epd
grep -q "^interface ${ZS_WIFI_IF}$" /etc/dhcpcd.conf || cat >>/etc/dhcpcd.conf <<EON
interface ${ZS_WIFI_IF}
  static ip_address=${ZS_AP_IP}/24
  nohook wpa_supplicant
EON
systemctl restart dhcpcd
cat >/etc/dnsmasq.d/zerostream.conf <<EOD
interface=${ZS_WIFI_IF}
bind-interfaces
dhcp-range=10.10.0.10,10.10.0.100,255.255.255.0,12h
domain-needed
bogus-priv
EOD
mkdir -p /etc/hostapd
cat >/etc/hostapd/hostapd.conf <<EOD
country_code=${ZS_COUNTRY}
interface=${ZS_WIFI_IF}
ssid=${ZS_SSID}
hw_mode=g
channel=6
wmm_enabled=1
auth_algs=1
wpa=2
wpa_passphrase=${ZS_PSK}
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
ieee80211n=1
ignore_broadcast_ssid=0
EOD
sed -i 's|^#\?DAEMON_CONF=.*|DAEMON_CONF="/etc/hostapd/hostapd.conf"|' /etc/default/hostapd
systemctl mask wpa_supplicant@${ZS_WIFI_IF}.service || true
systemctl disable --now wpa_supplicant.service 2>/dev/null || true
iptables -F; iptables -t nat -F
iptables -P INPUT DROP; iptables -P FORWARD DROP; iptables -P OUTPUT ACCEPT
iptables -A INPUT -i lo -j ACCEPT
iptables -A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A INPUT -i ${ZS_WIFI_IF} -p udp --dport 67:68 -j ACCEPT
iptables -A INPUT -i ${ZS_WIFI_IF} -p udp --dport 53 -j ACCEPT
iptables -A INPUT -i ${ZS_WIFI_IF} -p tcp --dport 53 -j ACCEPT
iptables -A INPUT -i ${ZS_WIFI_IF} -p tcp --dport 80 -j ACCEPT
iptables -A INPUT -i ${ZS_WIFI_IF} -p tcp --dport 443 -j ACCEPT
iptables -A INPUT -i ${ZS_WIFI_IF} -p tcp --dport 8096 -j ACCEPT
iptables -A INPUT -i ${ZS_WIFI_IF} -p icmp -j ACCEPT
sysctl -w net.ipv4.ip_forward=0 >/dev/null
netfilter-persistent save
mkdir -p /srv/media && chown -R jellyfin:jellyfin /srv/media
cat >/etc/udev/rules.d/99-zerostream-usb.rules <<'EOR'
KERNEL=="sd[a-z][0-9]", ACTION=="add", ENV{ID_FS_TYPE}=="ext4|vfat|ntfs|exfat", RUN+="/usr/local/bin/zerostream-mount.sh %k"
EOR
cat >/usr/local/bin/zerostream-mount.sh <<'EOR'
#!/usr/bin/env bash
set -euo pipefail
part="$1"; dev="/dev/${part}"
base="/media"; mkdir -p "$base"
idx=1; while mountpoint -q "${base}/usb${idx}"; do idx=$((idx+1)); done
mnt="${base}/usb${idx}"; mkdir -p "$mnt"
mount -o ro "$dev" "$mnt" || mount "$dev" "$mnt"
chown -R jellyfin:jellyfin "$mnt" || true
EOR
chmod +x /usr/local/bin/zerostream-mount.sh
udevadm control --reload-rules
cat >/usr/local/bin/zerostream-check.sh <<'EOR'
#!/usr/bin/env bash
set -euo pipefail
sleep 5
ss -lnt sport = :53 | awk 'NR>1' | grep -q . || systemctl restart dnsmasq
ss -lnt sport = :8096 | awk 'NR>1' | grep -q . || systemctl restart jellyfin
EOR
chmod +x /usr/local/bin/zerostream-check.sh
install -m 755 scripts/zerostream_epaper.py /usr/local/bin/zerostream-epaper.py
cat >/etc/systemd/system/zerostream-check.service <<'EOR'
[Unit]
Description=Zerostream boot sanity checks
After=network.target hostapd.service dnsmasq.service jellyfin.service
Wants=hostapd.service dnsmasq.service jellyfin.service
[Service]
Type=oneshot
ExecStart=/usr/local/bin/zerostream-check.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOR
cat >/usr/local/bin/zerostream-ro <<'EOR'
#!/usr/bin/env bash
set -euo pipefail
cmd="${1:-}"; [ -n "$cmd" ] || { echo "Usage: zerostream-ro enable|disable"; exit 1; }
enable_ro(){
  apt-get update -y; apt-get install -y overlayroot || true
  mkdir -p /persist/jellyfin /persist/log
  rsync -a /var/lib/jellyfin/ /persist/jellyfin/ || true
  sed -i 's|^overlayroot=.*||' /etc/overlayroot.conf 2>/dev/null || true
  cat >/etc/overlayroot.conf <<EOX
overlayroot="tmpfs:recurse=0"
overlayroot_cfgdisk="disabled"
EOX
  grep -q "/persist/jellyfin" /etc/fstab || cat >>/etc/fstab <<EOX
/persist/jellyfin  /var/lib/jellyfin  none  bind  0  0
/persist/log       /var/log           none  bind  0  0
EOX
  echo "Enabled RO overlay. Reboot required."
}
disable_ro(){
  sed -i 's|^overlayroot=.*||' /etc/overlayroot.conf 2>/dev/null || true
  sed -i '\|/persist/jellyfin|d' /etc/fstab || true
  sed -i '\|/persist/log|d' /etc/fstab || true
  echo "Disabled RO overlay. Reboot required."
}
case "$cmd" in
  enable) enable_ro ;;
  disable) disable_ro ;;
  *) echo "Usage: zerostream-ro enable|disable"; exit 1 ;;
esac
EOR
chmod +x /usr/local/bin/zerostream-ro
install -d /opt/zerostream-web /opt/zerostream-web/templates /etc/zerostream/certs
python3 -m venv /opt/zerostream-web/venv
/opt/zerostream-web/venv/bin/pip install --no-input flask==3.0.0
if [ ! -s /etc/zerostream/certs/zerostream.key ]; then
  openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 365 -subj "/CN=Zerostream" \
    -keyout /etc/zerostream/certs/zerostream.key -out /etc/zerostream/certs/zerostream.crt
  chmod 600 /etc/zerostream/certs/zerostream.key
fi
# Copy web app from repo payload (assumes you're running install from the repo root)
install -m 644 web/app.py /opt/zerostream-web/app.py
install -m 644 web/redirect.py /opt/zerostream-web/redirect.py
install -m 644 web/templates/index.html /opt/zerostream-web/templates/index.html
install -m 644 web/templates/status.html /opt/zerostream-web/templates/status.html
cat >/etc/systemd/system/zerostream-web.service <<'EOR'
[Unit]
Description=Zerostream Tiny Web UI (HTTPS)
After=network.target hostapd.service
[Service]
Type=simple
User=root
Group=root
Environment=ZS_WIFI_IF=wlan0
Environment=ZS_WAN_IF=eth0
Environment=ZS_AP_IP=10.10.0.1
WorkingDirectory=/opt/zerostream-web
ExecStart=/opt/zerostream-web/venv/bin/python /opt/zerostream-web/app.py
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOR
cat >/etc/systemd/system/zerostream-redirect.service <<'EOR'
[Unit]
Description=Zerostream HTTP->HTTPS Redirect (port 80)
After=network.target
[Service]
Type=simple
User=root
Group=root
Environment=ZS_AP_IP=10.10.0.1
WorkingDirectory=/opt/zerostream-web
ExecStart=/opt/zerostream-web/venv/bin/python /opt/zerostream-web/redirect.py
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOR
cat >/etc/systemd/system/zerostream-epaper.service <<'EOR'
[Unit]
Description=Zerostream Waveshare 2.13in e-paper status display
After=network.target hostapd.service jellyfin.service
Wants=hostapd.service jellyfin.service
[Service]
Type=simple
User=root
Group=root
ExecStart=/usr/bin/python3 /usr/local/bin/zerostream-epaper.py
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOR
systemctl enable haveged hostapd dnsmasq jellyfin zerostream-check zerostream-web zerostream-redirect zerostream-epaper
systemctl restart dnsmasq hostapd jellyfin zerostream-web zerostream-redirect zerostream-epaper
echo "Zerostream ready:
  Wi-Fi: ${ZS_SSID} / ${ZS_PSK}
  UI: https://${ZS_AP_IP}/ (accept self-signed)
  Jellyfin: https://${ZS_AP_IP}:8096"
