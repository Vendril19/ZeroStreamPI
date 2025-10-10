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

## Release ZIPs
When you push a tag like `v1.0.0`, GitHub Actions builds and publishes `zerostream-1.0.0.zip` to the Release automatically.
