Bong POS Print Agent for Linux
==============================

Runs on any always-on Linux computer in the restaurant (Ubuntu 20.04+, Debian 10+,
Raspberry Pi OS 64-bit, ...) with systemd. Nothing else to install: Node.js is
built into the restro-print-agent program.

Install
-------
1. In Bong POS open Settings > Thermal Printers > Print Agents, click Add Agent
   and copy the token. For several restaurants, add one agent (token) in each.
2. On this computer:

     tar -xzf restro-print-agent-*-linux-*.tar.gz
     cd restro-print-agent-*-linux-*
     sudo ./install.sh --server https://your-pos-domain --token rpa_...

   More than one token:

     sudo ./install.sh --server https://your-pos-domain --token rpa_aaa --token rpa_bbb

The agent runs as the "restro-print" service, starts at boot, and restarts by
itself if it stops. Running install.sh again upgrades it and keeps the settings.

Tokens
------
  sudo restro-print-agent --list-tokens
  sudo restro-print-agent --add-token rpa_... --name "Branch 2"
  sudo restro-print-agent --add-token rpa_... --server https://other-pos-domain
  sudo restro-print-agent --remove-token <last 6 characters of the token>
  sudo restro-print-agent --test          (checks every token)

The running agent picks up added and removed tokens within 15 seconds.

Printers
--------
  restro-print-agent --list-printers       USB / CUPS printers (use the exact name in POS)
  restro-print-agent --scan                find network printers on port 9100
  restro-print-agent --test-print 192.168.1.200
  restro-print-agent --test-print "EPSON_TM_T82"

USB printers must be added to CUPS first (a raw queue is enough), for example:
  sudo lpadmin -p Kitchen -E -v usb://EPSON/TM-T82 -m raw

Status and logs
---------------
  systemctl status restro-print-agent
  journalctl -u restro-print-agent -f
  Printer Tools page: http://localhost:17171 (on this computer only)

Settings: /var/lib/restro-print-agent/config.json (readable only by the service)

Remove
------
  sudo ./uninstall.sh            (keeps the settings)
  sudo ./uninstall.sh --purge    (also deletes settings and logs)
