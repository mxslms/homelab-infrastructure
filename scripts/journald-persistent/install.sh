#!/usr/bin/env bash
# Enable persistent journald logging (survives reboots).
#
# Run on any host that needs post-mortem logs -- both homelab-server and
# jetson-field. Without this, `journalctl -b -1` returns nothing and an
# overnight failure cannot be diagnosed after the recovery reboot.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

sudo mkdir -p /etc/systemd/journald.conf.d
sudo cp "${SRC}/persistent.conf" /etc/systemd/journald.conf.d/persistent.conf
sudo systemctl restart systemd-journald

echo "Persistent journald enabled. Current storage:"
journalctl --disk-usage
echo
echo "Verify after the next reboot with:  journalctl --list-boots"
