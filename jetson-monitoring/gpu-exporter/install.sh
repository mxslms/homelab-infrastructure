#!/usr/bin/env bash
# Install Jetson GPU / power / thermal metrics exporter (systemd + jtop).
# Run once on the Jetson after jetson-monitoring stack is deployed via Portainer.
#
# Uses a dedicated venv under /opt/jetson_exporter (PEP 668 / externally-managed
# system Python on modern Ubuntu/JetPack).
#
# Usage (on the Jetson, from repo checkout):
#   ./jetson-monitoring/gpu-exporter/install.sh
#
set -euo pipefail

JETSON_EXPORTER_PORT="${JETSON_EXPORTER_PORT:-9101}"
INSTALL_ROOT="/opt/jetson_exporter"
VENV="${INSTALL_ROOT}/venv"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${REPO_ROOT}/jetson-monitoring/gpu-exporter"

log()  { printf '==> %s\n' "$*"; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

[[ "$(uname -m)" == "aarch64" ]] || die "expected aarch64 Jetson host, got $(uname -m)"
[[ -f "${SRC}/jetson_exporter.py" ]] || die "missing ${SRC}/jetson_exporter.py"

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}
need_cmd python3
need_cmd sudo

# PEP 668 hosts need python3-venv for ensurepip
if ! python3 -m venv -h >/dev/null 2>&1 \
  || ! python3 -c "import ensurepip" >/dev/null 2>&1; then
  log "Installing python3-venv (required for venv/ensurepip)"
  sudo apt-get update -qq
  sudo apt-get install -y python3-venv python3-full
fi

log "Creating install dir and venv at ${VENV}"
sudo mkdir -p "${INSTALL_ROOT}"
# Remove a half-created venv from a previous failed attempt
if [[ -d "${VENV}" && ! -x "${VENV}/bin/pip" ]]; then
  log "Removing incomplete venv at ${VENV}"
  sudo rm -rf "${VENV}"
fi
if [[ ! -x "${VENV}/bin/python" || ! -x "${VENV}/bin/pip" ]]; then
  sudo python3 -m venv "${VENV}"
fi
[[ -x "${VENV}/bin/pip" ]] || die "venv creation failed — is python3-venv installed?"

log "Installing Python deps into venv (jetson-stats, prometheus_client)"
sudo "${VENV}/bin/pip" install -U pip
sudo "${VENV}/bin/pip" install -U jetson-stats prometheus_client
"${VENV}/bin/python" -c "import prometheus_client, jtop" \
  || die "venv python cannot import prometheus_client/jtop"

log "Installing jetson-orin-exporter on port ${JETSON_EXPORTER_PORT}"
sudo cp "${SRC}/jetson_exporter.py" "${INSTALL_ROOT}/jetson_exporter.py"
sudo sed -i "s/^PORT = 9101/PORT = ${JETSON_EXPORTER_PORT}/" \
  "${INSTALL_ROOT}/jetson_exporter.py"

if ! id jetson_exporter >/dev/null 2>&1; then
  sudo useradd -r -s /bin/false -M jetson_exporter
fi
sudo usermod -aG jtop jetson_exporter 2>/dev/null || true
sudo chown -R jetson_exporter:jetson_exporter "${INSTALL_ROOT}"

# Host jtop service must be running for the exporter client library
if systemctl list-unit-files jtop.service >/dev/null 2>&1; then
  sudo systemctl enable --now jtop.service || true
fi

sudo cp "${SRC}/jetson-exporter.service" /etc/systemd/system/jetson-exporter.service
sudo systemctl daemon-reload
sudo systemctl enable --now jetson-exporter.service
sleep 2
systemctl --no-pager --full status jetson-exporter.service || true

cat <<EOF

GPU exporter installed.
  venv:     ${VENV}
  listen:   0.0.0.0:${JETSON_EXPORTER_PORT} (nftables protects inbound)

  curl -sf http://localhost:${JETSON_EXPORTER_PORT}/metrics | head
  systemctl is-active jetson-exporter

Prometheus target: monitoring/targets/jetson-gpu.yml (100.90.234.112:${JETSON_EXPORTER_PORT})
EOF
