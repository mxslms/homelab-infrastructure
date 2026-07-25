#!/usr/bin/env bash
# Register a Jetson for remote Prometheus scraping on the homelab server.
#
# Run on the homelab machine (where monitoring/docker-compose.yml runs):
#
#   ./scripts/register-jetson-target.sh 192.168.1.50 jetson-orin-nano
#
# Then reload Prometheus (or wait up to 30s for file_sd refresh):
#   curl -X POST http://localhost:9090/-/reload
#
set -euo pipefail

TARGETS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../monitoring/targets" && pwd)"

usage() {
  sed -n '2,10p' "$0"
  exit 1
}

[[ $# -ge 1 && $# -le 2 ]] || usage

JETSON_IP="$1"
DEVICE_NAME="${2:-jetson-orin-nano}"
NODE_PORT="${NODE_PORT:-9100}"
CADVISOR_PORT="${CADVISOR_PORT:-8080}"
GPU_PORT="${GPU_PORT:-9101}"
APP_PORT="${APP_PORT:-5000}"

write_target() {
  local file="$1"
  local target="$2"
  cat >"${TARGETS_DIR}/${file}" <<EOF
- targets: ['${target}']
  labels:
    device: ${DEVICE_NAME}
EOF
}

write_target "jetson-node.yml" "${JETSON_IP}:${NODE_PORT}"
write_target "jetson-cadvisor.yml" "${JETSON_IP}:${CADVISOR_PORT}"
write_target "jetson-gpu.yml" "${JETSON_IP}:${GPU_PORT}"
write_target "jetson-app.yml" "${JETSON_IP}:${APP_PORT}"

cat <<EOF
Registered Jetson targets for ${DEVICE_NAME} (${JETSON_IP}).

  node-exporter : ${JETSON_IP}:${NODE_PORT}
  cAdvisor      : ${JETSON_IP}:${CADVISOR_PORT}
  GPU exporter  : ${JETSON_IP}:${GPU_PORT}
  edge app      : ${JETSON_IP}:${APP_PORT}

Prometheus will pick these up within ~30s, or reload now:
  curl -X POST http://localhost:9090/-/reload
EOF
