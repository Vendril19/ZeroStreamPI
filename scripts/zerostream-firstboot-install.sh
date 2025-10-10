#!/usr/bin/env bash
set -euo pipefail

LOG_FILE="/var/log/zerostream-firstboot.log"
mkdir -p "$(dirname "$LOG_FILE")"
exec > >(tee -a "$LOG_FILE") 2>&1

echo "[zerostream-firstboot] Starting installation at $(date -Is)"

REPO_DIR="/usr/local/src/zerostream"
INSTALLER="${REPO_DIR}/install.sh"
if [ ! -x "$INSTALLER" ]; then
  echo "Install script not found at $INSTALLER" >&2
  exit 1
fi

# Ensure PATH includes common system directories when invoked by systemd.
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

if ( cd "$REPO_DIR" && bash "./$(basename "$INSTALLER")" ); then
  echo "[zerostream-firstboot] Installation succeeded"
  systemctl disable zerostream-firstboot.service >/dev/null 2>&1 || true
  rm -f /etc/systemd/system/multi-user.target.wants/zerostream-firstboot.service
  exit 0
else
  status=$?
  echo "[zerostream-firstboot] Installation failed with status $status" >&2
  echo "[zerostream-firstboot] Service will retry on next boot"
  exit "$status"
fi
