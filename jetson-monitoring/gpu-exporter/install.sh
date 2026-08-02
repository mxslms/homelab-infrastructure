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

# Always ensure prometheus_client is present for system python3 (the systemd
# unit runs /usr/bin/python3). jtop may already exist from a user install —
# do not skip dep install just because the jtop command is on PATH.
log "Installing Python deps for system python3 (jetson-stats, prometheus_client)"
if ! command -v jtop >/dev/null 2>&1; then
  sudo pip3 install -U jetson-stats prometheus_client
else
  sudo pip3 install -U prometheus_client
fi
# Verify the interpreter the unit will use can import the module
/usr/bin/python3 -c "import prometheus_client" \
  || die "prometheus_client not importable by /usr/bin/python3 — install failed"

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
