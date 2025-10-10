# ZeroStreamPI

Turn a **Raspberry Pi Zero 2 W** into an **offline Wi‑Fi hotspot** running **Jellyfin**, managed by a tiny **HTTPS web dashboard**.

## Features
- 📶 Self-contained Wi-Fi AP (no internet required)
- 🎬 Jellyfin preinstalled (HTTP/HTTPS on 8096)
- 🖥️ Dashboard (HTTPS) at `https://10.10.0.1/`
- 🔒 Change SSID/password
- 🧱 Hardened mode (read-only root via overlay)
- 🌍 Internet passthrough via Ethernet (NAT)
- 🎞️ Set Jellyfin media path (USB auto-mount to `/media/usb*`)
- 🔁 Reboot / 📴 Shutdown buttons
- 📊 Status page + JSON API

## Quick Install (on the Pi)
```bash
sudo apt update -y && sudo apt install -y curl
curl -fsSL https://raw.githubusercontent.com/Vendril19/ZeroStreamPI/main/install.sh | sudo bash
sudo reboot
```

Connect to Wi-Fi:
- **SSID:** `Zerostream`
- **Password:** `Zerostream1234`

Open:
- Dashboard → `https://10.10.0.1/` (accept self-signed cert)
- Jellyfin  → `https://10.10.0.1:8096/`

## Update
Re-run installer (idempotent):
```bash
curl -fsSL https://raw.githubusercontent.com/Vendril19/ZeroStreamPI/main/install.sh | sudo bash
```

## Pre-stage for First Boot Installation
To have Zerostream install itself automatically on the very first boot of a
fresh Raspberry Pi OS image:

1. Flash Raspberry Pi OS Bookworm Lite to an SD card.
2. Mount the root partition of the SD card on your workstation (for example
   at `/mnt/pi-root`).
3. From this repository, run:
   ```bash
   sudo ./scripts/stage_firstboot_install.sh /mnt/pi-root \
        ZS_SSID="MyAP" ZS_PSK="SuperSecret"
   ```
   (Optional `VAR=value` pairs override the installer defaults; leave them
   out to use the built-in values.)
4. Unmount the card and boot the Pi. On first boot the systemd unit
   `zerostream-firstboot.service` will run `install.sh`, apply any overrides,
   and then disable itself once the installation succeeds.

## Release ZIPs
When you push a tag like `v1.0.0`, GitHub Actions builds and publishes `zerostream-1.0.0.zip` to the Release automatically.
