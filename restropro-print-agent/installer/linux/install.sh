#!/usr/bin/env bash
# Bong POS print agent: Linux installer (systemd). Also upgrades an existing install.
#
#   sudo ./install.sh --server https://pos.example.com --token rpa_xxx
#   sudo ./install.sh --server https://pos.example.com --token rpa_aaa --token rpa_bbb   (several restaurants)
#   sudo ./install.sh                                                                     (upgrade, keep settings)
#
# Options:
#   --server URL     POS address (default for every token)
#   --token TOKEN    agent token from Settings > Thermal Printers > Print Agents.
#                    Repeat for more tokens. Replaces the saved tokens.
#   --skip-test      save the settings even if the connection check fails
#   --no-start       install but do not start the service
set -euo pipefail

INSTALL_DIR=/opt/restro-print-agent
DATA_DIR=/var/lib/restro-print-agent
SERVICE=restro-print-agent
SERVICE_USER=restro-print
UNIT_FILE=/etc/systemd/system/$SERVICE.service
WRAPPER=/usr/local/bin/restro-print-agent
HERE="$(cd "$(dirname "$0")" && pwd)"

die() { echo "ERROR: $*" >&2; exit 1; }
info() { printf '==> %s\n' "$*"; }

SERVER=""
TOKENS=()
SKIP_TEST=0
START=1
while [ $# -gt 0 ]; do
  case "$1" in
    --server) [ $# -ge 2 ] || die "--server needs a value"; SERVER="$2"; shift 2 ;;
    --server=*) SERVER="${1#*=}"; shift ;;
    --token) [ $# -ge 2 ] || die "--token needs a value"; TOKENS+=("$2"); shift 2 ;;
    --token=*) TOKENS+=("${1#*=}"); shift ;;
    --skip-test) SKIP_TEST=1; shift ;;
    --no-start) START=0; shift ;;
    -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "Unknown option: $1 (see --help)" ;;
  esac
done

[ "$(id -u)" -eq 0 ] || die "Run as root: sudo $0 $*"
command -v systemctl >/dev/null 2>&1 || die "systemd was not found. Run the agent by hand instead: ./restro-print-agent --server URL --token rpa_..."
[ -x "$HERE/restro-print-agent" ] || die "restro-print-agent not found next to install.sh."
"$HERE/restro-print-agent" --version >/dev/null 2>&1 || die "restro-print-agent does not run on this computer. Is this the package for its CPU ($(uname -m))? x86_64 = linux-x64, aarch64 = linux-arm64, armv7l = linux-armv7l."

VERSION="$("$HERE/restro-print-agent" --version)"
info "Installing Bong POS print agent $VERSION"

# Service account: no login, no home. "lp" lets it print to CUPS queues that are limited to that group.
if ! id "$SERVICE_USER" >/dev/null 2>&1; then
  NOLOGIN="$(command -v nologin || echo /bin/false)"
  useradd --system --home-dir "$DATA_DIR" --no-create-home --shell "$NOLOGIN" "$SERVICE_USER"
fi
if getent group lp >/dev/null 2>&1; then usermod -aG lp "$SERVICE_USER" 2>/dev/null || true; fi

install -d -m 755 "$INSTALL_DIR"
install -d -m 700 -o "$SERVICE_USER" -g "$SERVICE_USER" "$DATA_DIR"

WAS_ACTIVE=0
if systemctl is-active --quiet "$SERVICE" 2>/dev/null; then
  WAS_ACTIVE=1
  info "Stopping the running agent"
  systemctl stop "$SERVICE"
fi

install -m 755 "$HERE/restro-print-agent" "$INSTALL_DIR/restro-print-agent.new"
mv -f "$INSTALL_DIR/restro-print-agent.new" "$INSTALL_DIR/restro-print-agent"

# `restro-print-agent ...` on the command line uses the service's settings folder.
cat > "$WRAPPER" <<EOF
#!/bin/sh
# Bong POS print agent (installed by install.sh). Settings: $DATA_DIR/config.json
export RESTRO_AGENT_HOME=$DATA_DIR
exec $INSTALL_DIR/restro-print-agent "\$@"
EOF
chmod 755 "$WRAPPER"

agent() { RESTRO_AGENT_HOME="$DATA_DIR" "$INSTALL_DIR/restro-print-agent" "$@"; }

ARGS=()
[ -n "$SERVER" ] && ARGS+=(--server "$SERVER")
for t in "${TOKENS[@]+"${TOKENS[@]}"}"; do ARGS+=(--token "$t"); done

if [ ${#TOKENS[@]} -gt 0 ] || [ -n "$SERVER" ]; then
  if [ ${#TOKENS[@]} -gt 0 ] && [ "$SKIP_TEST" -eq 0 ]; then
    info "Checking the POS address and token(s)"
    if ! agent --test "${ARGS[@]}"; then
      [ "$WAS_ACTIVE" -eq 1 ] && systemctl start "$SERVICE"
      die "The connection check failed, so the settings were not changed. Fix the address or token, or add --skip-test."
    fi
  fi
  if ! agent --configure "${ARGS[@]}" >/dev/null; then
    [ "$WAS_ACTIVE" -eq 1 ] && systemctl start "$SERVICE"
    die "Could not save the settings (a token is needed: add --token rpa_...)."
  fi
fi
[ -f "$DATA_DIR/config.json" ] && chown "$SERVICE_USER:$SERVICE_USER" "$DATA_DIR/config.json" && chmod 600 "$DATA_DIR/config.json"
[ -d "$DATA_DIR/logs" ] && chown -R "$SERVICE_USER:$SERVICE_USER" "$DATA_DIR/logs"

sed "s|@INSTALL_DIR@|$INSTALL_DIR|g; s|@DATA_DIR@|$DATA_DIR|g; s|@SERVICE_USER@|$SERVICE_USER|g" \
  "$HERE/restro-print-agent.service" > "$UNIT_FILE"
chmod 644 "$UNIT_FILE"
systemctl daemon-reload
systemctl enable "$SERVICE" >/dev/null 2>&1

if [ "$START" -eq 1 ]; then
  systemctl restart "$SERVICE"
  sleep 3
  systemctl is-active --quiet "$SERVICE" || die "The service did not start. See: journalctl -u $SERVICE -n 50"
fi

echo
echo "Bong POS print agent $VERSION is installed and starts at boot."
if [ -f "$DATA_DIR/config.json" ]; then
  agent --list-tokens | sed 's/^/  /'
else
  echo "  No token yet. Add one (the running agent picks it up within 15 seconds):"
  echo "    sudo restro-print-agent --add-token rpa_... --server https://your-pos-domain"
fi
cat <<EOF

  Status:         systemctl status $SERVICE
  Log:            journalctl -u $SERVICE -f     (also $DATA_DIR/logs/agent.log)
  Printer Tools:  http://localhost:17171 on this computer
  Add a token:    sudo restro-print-agent --add-token rpa_... [--name "Branch 2"] [--server URL]
  Remove a token: sudo restro-print-agent --remove-token <last 6 characters>
  Printers:       restro-print-agent --list-printers   |   restro-print-agent --scan
EOF
