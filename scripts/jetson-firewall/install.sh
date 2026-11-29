#!/usr/bin/env bash
# Install the tailnet-only firewall for the Jetson's Docker-published infra
# ports (Portainer agent 9001, cAdvisor 8080, node-exporter 9100).
# Run once on jetson-field. See jetson-firewall.sh for why nftables'
# ts_filter table alone does not cover these ports.
#
# Usage (on the Jetson, from repo checkout):
#   ./scripts/jetson-firewall/install.sh
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${REPO_ROOT}/scripts/jetson-firewall"

log() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[[ -f /etc/nv_tegra_release ]] || die "this firewall is for the Jetson host only"
[[ -f "${SRC}/jetson-firewall.sh" ]] || die "missing ${SRC}/jetson-firewall.sh"

log "Installing jetson-firewall.sh to /usr/local/sbin"
sudo install -m 755 "${SRC}/jetson-firewall.sh" /usr/local/sbin/jetson-firewall.sh

log "Installing and enabling jetson-firewall.service"
sudo cp "${SRC}/jetson-firewall.service" /etc/systemd/system/jetson-firewall.service
sudo systemctl daemon-reload
sudo systemctl enable --now jetson-firewall.service
sudo systemctl restart jetson-firewall.service

cat <<'EOF'

jetson-firewall installed.

  Rules:   sudo iptables -nvL JETSON-TAILNET-ONLY
  Status:  systemctl status jetson-firewall.service

Verify from a LAN device that is NOT on the tailnet (each should time out):
  curl -m 5 http://<jetson-lan-ip>:9100/metrics
  curl -m 5 http://<jetson-lan-ip>:8080/metrics
  curl -m 5 -k https://<jetson-lan-ip>:9001/ping

And from the homelab server over the tailnet (each should still work):
  curl -sf http://<jetson-tailnet-ip>:9100/metrics | head -1
EOF
