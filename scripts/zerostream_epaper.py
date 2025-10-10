#!/usr/bin/env python3
"""Render Wi-Fi credentials and Jellyfin status to a Waveshare 2.13" touch e-paper HAT."""
from __future__ import annotations

import atexit
import logging
import signal
import subprocess
import time
from pathlib import Path
from typing import Tuple

from PIL import Image, ImageDraw, ImageFont  # type: ignore
from waveshare_epd import epd2in13_V4  # type: ignore

HOSTAPD_CONF = Path("/etc/hostapd/hostapd.conf")
UPDATE_INTERVAL = 60


def read_wifi_credentials() -> Tuple[str, str]:
    ssid = "Unknown"
    psk = "Unknown"
    try:
        for raw_line in HOSTAPD_CONF.read_text().splitlines():
            line = raw_line.strip()
            if line.startswith("ssid="):
                ssid = line.partition("=")[2].strip() or ssid
            elif line.startswith("wpa_passphrase="):
                psk = line.partition("=")[2].strip() or psk
    except FileNotFoundError:
        logging.error("hostapd config %s not found", HOSTAPD_CONF)
    except OSError as exc:
        logging.exception("Failed to read %s: %s", HOSTAPD_CONF, exc)
    return ssid, psk


def jellyfin_status() -> str:
    try:
        status = subprocess.check_output(
            ["systemctl", "is-active", "jellyfin"],
            text=True,
        ).strip()
    except subprocess.CalledProcessError as exc:
        logging.warning("systemctl is-active jellyfin failed: %s", exc)
        status = "unknown"
    normalized = status.lower()
    if normalized == "active":
        return "Running"
    if normalized == "inactive":
        return "Stopped"
    return normalized.capitalize()


FONT_CANDIDATES = (
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
)


def load_font(size: int) -> ImageFont.ImageFont:
    for path in FONT_CANDIDATES:
        font_path = Path(path)
        if font_path.exists():
            return ImageFont.truetype(str(font_path), size)
    return ImageFont.load_default()


def build_frame(
    epd: epd2in13_V4.EPD,
    title_font: ImageFont.ImageFont,
    body_font: ImageFont.ImageFont,
    small_font: ImageFont.ImageFont,
    ssid: str,
    psk: str,
    status: str,
    updated_text: str,
) -> Image.Image:
    width, height = epd.height, epd.width  # Waveshare library swaps width/height
    image = Image.new("1", (width, height), 255)
    draw = ImageDraw.Draw(image)

    draw.text((10, 5), "ZeroStream Wi-Fi", font=title_font, fill=0)
    draw.line((10, 30, width - 10, 30), fill=0)

    draw.text((10, 40), f"SSID: {ssid}", font=body_font, fill=0)
    draw.text((10, 65), f"Pass: {psk}", font=body_font, fill=0)

    draw.line((10, 95, width - 10, 95), fill=0)
    draw.text((10, 105), "Jellyfin:", font=body_font, fill=0)
    draw.text((110, 105), status, font=body_font, fill=0)

    draw.line((10, height - 20, width - 10, height - 20), fill=0)
    draw.text((10, height - 18), updated_text, font=small_font, fill=0)

    return image


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    epd = epd2in13_V4.EPD()
    epd.init()
    epd.Clear(0xFF)
    title_font = load_font(20)
    body_font = load_font(16)
    small_font = ImageFont.load_default()

    cleanup_called = False

    def cleanup(*_args) -> None:
        nonlocal cleanup_called
        if cleanup_called:
            return
        cleanup_called = True
        logging.info("Putting e-paper display to sleep")
        try:
            epd.sleep()
        except Exception as exc:  # pylint: disable=broad-except
            logging.error("Failed to sleep display: %s", exc)

    atexit.register(cleanup)
    stop = False

    def handle_signal(signum, _frame):
        nonlocal stop
        logging.info("Received signal %s, stopping e-paper loop", signum)
        stop = True

    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, handle_signal)

    try:
        while not stop:
            ssid, psk = read_wifi_credentials()
            status = jellyfin_status()
            updated_text = time.strftime("Updated %H:%M:%S")
            frame = build_frame(epd, title_font, body_font, small_font, ssid, psk, status, updated_text)
            epd.display(epd.getbuffer(frame))
            time.sleep(UPDATE_INTERVAL)
    except Exception as exc:  # pylint: disable=broad-except
        logging.exception("Unhandled error in e-paper loop: %s", exc)
        cleanup()
        raise
    cleanup()


if __name__ == "__main__":
    main()
