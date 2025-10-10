#!/usr/bin/env bash
set -euo pipefail
VERSION="${1:-1.0.0}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTDIR="${ROOT}/dist"
PKG="zerostream-${VERSION}"
ZIP="${OUTDIR}/${PKG}.zip"

rm -rf "${OUTDIR}" && mkdir -p "${OUTDIR}"
TMP="$(mktemp -d)"
PKGDIR="${TMP}/${PKG}"
mkdir -p "${PKGDIR}"

copy() { mkdir -p "$(dirname "${PKGDIR}/$2")"; cp -a "${ROOT}/$1" "${PKGDIR}/$2"; }

copy README.md README.md
copy LICENSE LICENSE
copy install.sh install.sh
copy web/app.py web/app.py
copy web/redirect.py web/redirect.py
copy web/templates/index.html web/templates/index.html
copy web/templates/status.html web/templates/status.html
copy scripts/stage_firstboot_install.sh scripts/stage_firstboot_install.sh
copy scripts/zerostream-firstboot-install.sh scripts/zerostream-firstboot-install.sh
copy systemd/zerostream-web.service systemd/zerostream-web.service
copy systemd/zerostream-redirect.service systemd/zerostream-redirect.service
copy systemd/zerostream-firstboot.service systemd/zerostream-firstboot.service

( cd "${TMP}" && zip -r "${ZIP}" "${PKG}" >/dev/null )
mv "${ZIP}" "${OUTDIR}/"
rm -rf "${TMP}"
echo "Built: ${ZIP}"
