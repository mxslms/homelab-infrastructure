#!/usr/bin/env bash
# Install Jetson GPU / power / thermal metrics exporter (systemd + jtop).
# Run once on the Jetson after jetson-monitoring stack is deployed via Portainer.
#
# Usage (on the Jetson, from repo checkout):
#   ./jetson-monitoring/gpu-exporter/install.sh
#
set -euo pipefail

JETSON_EXPORTER_PORT="${JETSON_EXPORTER_PORT:-9101}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${REPO_ROOT}/jetson-monitoring/gpu-exporter"

log()  { printf '==> %s\n' "$*"; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

[[ "$(uname -m)" == "aarch64" ]] || die "expected aarch64 Jetson host, got $(uname -m)"
[[ -f "${SRC}/jetson_exporter.py" ]] || die "missing ${SRC}/jetson_exporter.py"

log "Installing jetson-stats (jtop) for GPU / power metrics"
if ! command -v jtop >/dev/null 2>&1; then
  sudo pip3 install -U jetson-stats prometheus_client
fi

log "Installing jetson-orin-exporter on port ${JETSON_EXPORTER_PORT}"
sudo mkdir -p /opt/jetson_exporter
sudo cp "${SRC}/jetson_exporter.py" /opt/jetson_exporter/jetson_exporter.py
sudo sed -i "s/^PORT = 9101/PORT = ${JETSON_EXPORTER_PORT}/" \
  /opt/jetson_exporter/jetson_exporter.py

if ! id jetson_exporter >/dev/null 2>&1; then
  sudo useradd -r -s /bin/false -M jetson_exporter
fi
sudo usermod -aG jtop jetson_exporter 2>/dev/null || true
sudo chown -R jetson_exporter:jetson_exporter /opt/jetson_exporter

sudo cp "${SRC}/jetson-exporter.service" /etc/systemd/system/jetson-exporter.service
sudo systemctl daemon-reload
sudo systemctl enable --now jetson-exporter.service
systemctl --no-pager --full status jetson-exporter.service || true

cat <<EOF

GPU exporter installed. Binds 0.0.0.0:${JETSON_EXPORTER_PORT} (nftables protects inbound).

  curl -sf http://localhost:${JETSON_EXPORTER_PORT}/metrics | head

Prometheus target: monitoring/targets/jetson-gpu.yml (100.90.234.112:${JETSON_EXPORTER_PORT})
EOF
