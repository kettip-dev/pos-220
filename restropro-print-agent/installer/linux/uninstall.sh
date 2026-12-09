#!/usr/bin/env bash
# Removes the Bong POS print agent.
#   sudo ./uninstall.sh           keep the settings (tokens) for a later reinstall
#   sudo ./uninstall.sh --purge   also delete the settings, logs and service account
set -euo pipefail

INSTALL_DIR=/opt/restro-print-agent
DATA_DIR=/var/lib/restro-print-agent
SERVICE=restro-print-agent
SERVICE_USER=restro-print

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0 $*" >&2; exit 1; }
PURGE=0
[ "${1:-}" = "--purge" ] && PURGE=1

if command -v systemctl >/dev/null 2>&1; then
  systemctl disable --now "$SERVICE" >/dev/null 2>&1 || true
  rm -f "/etc/systemd/system/$SERVICE.service"
  systemctl daemon-reload
fi
rm -f /usr/local/bin/restro-print-agent
rm -rf "$INSTALL_DIR"

if [ "$PURGE" -eq 1 ]; then
  rm -rf "$DATA_DIR"
  id "$SERVICE_USER" >/dev/null 2>&1 && userdel "$SERVICE_USER" 2>/dev/null || true
  echo "Bong POS print agent removed, with its settings."
else
  echo "Bong POS print agent removed. Settings kept in $DATA_DIR (delete with --purge)."
fi
