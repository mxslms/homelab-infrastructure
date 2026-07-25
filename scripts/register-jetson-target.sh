#!/usr/bin/env bash
# Register a Jetson so the homelab Prometheus stack scrapes:
#   1. Hardware  — node-exporter (:9100) + jetson-orin-exporter (:9101 GPU/power/thermals)
#   2. AI inference — fish-detection-app (:5000/metrics → edge_* metrics)
#   3. Containers — cAdvisor (:8080)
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
  sed -n '2,14p' "$0"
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

# Hardware
write_target "jetson-node.yml" "${JETSON_IP}:${NODE_PORT}"
write_target "jetson-gpu.yml" "${JETSON_IP}:${GPU_PORT}"
write_target "jetson-cadvisor.yml" "${JETSON_IP}:${CADVISOR_PORT}"

# AI inference (same job as server app: edge-vision-app)
write_target "jetson-app.yml" "${JETSON_IP}:${APP_PORT}"

cat <<EOF
Registered Jetson for Prometheus scraping: ${DEVICE_NAME} (${JETSON_IP})

  Hardware
    node-exporter        ${JETSON_IP}:${NODE_PORT}   (job=node-exporter)
    jetson-gpu-exporter  ${JETSON_IP}:${GPU_PORT}   (job=jetson-gpu-exporter)

  AI inference
    edge-vision-app      ${JETSON_IP}:${APP_PORT}   (job=edge-vision-app → edge_* metrics)

  Containers
    cAdvisor             ${JETSON_IP}:${CADVISOR_PORT}   (job=cadvisor)

Existing server jobs (dcgm-exporter, edge-vision-app on fish-detection-app) are unchanged.

Prometheus will pick these up within ~30s, or reload now:
  curl -X POST http://localhost:9090/-/reload

Verify in Prometheus → Status → Targets, then in Grafana:
  edge_inference_latency_seconds{device="${DEVICE_NAME}"}
  jetson_gpu_usage_percent{device="${DEVICE_NAME}"}
  node_cpu_seconds_total{device="${DEVICE_NAME}"}
EOF
