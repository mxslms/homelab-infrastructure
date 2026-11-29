#!/usr/bin/env bash
# Post-boot validation: checks core services actually came back healthy
# after a reboot and emits node_boot_validation_ok as a Prometheus
# textfile-collector metric.
#
# Deployed onto each host (homelab-server, jetson-field) via
# scripts/boot-validation/install.sh -- not run from the workstation.
# Triggered ~3 minutes after boot by boot-validation.timer (OnBootSec),
# not on a recurring schedule -- this is specifically a post-boot check.
#
# Checks that apply to both hosts, plus Jetson-only and server-only checks
# gated on /etc/nv_tegra_release, same detection patch-metrics.sh uses.
#
set -uo pipefail  # no -e: every check should run even if an earlier one fails

OUT_DIR="/var/lib/node_exporter/textfile"
OUT_FILE="${OUT_DIR}/boot-validation.prom"
PROM_URL="http://100.74.115.48:9090"

mkdir -p "$OUT_DIR"
TMP_FILE="$(mktemp "${OUT_DIR}/.boot-validation.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

if [[ -f /etc/nv_tegra_release ]]; then
  IS_JETSON=1
  DEVICE_NAME="jetson-field"
else
  IS_JETSON=0
  DEVICE_NAME="homelab-server"
fi

ok=1
fail() { ok=0; echo "boot-validation FAIL: $*" >&2; }

# 1. All containers running (none exited/restarting)
total="$(docker ps -a -q | wc -l)"
running="$(docker ps -q | wc -l)"
if [[ "$total" -ne "$running" ]]; then
  fail "not all containers running (${running}/${total})"
fi

# 2. Tailscale connected
if ! tailscale ip -4 >/dev/null 2>&1; then
  fail "tailscale not connected"
fi

# 3. nftables ts_filter loaded with policy drop (Jetson only)
if [[ "$IS_JETSON" -eq 1 ]]; then
  if ! nft list table inet ts_filter 2>/dev/null | grep -q 'policy drop'; then
    fail "nftables ts_filter policy drop not loaded"
  fi
fi

# 3b. Docker-published infra ports restricted to the tailnet (Jetson only).
#     nftables ts_filter does not see Docker-forwarded traffic; this does.
if [[ "$IS_JETSON" -eq 1 ]]; then
  if ! iptables -nL DOCKER-USER 2>/dev/null | grep -q 'JETSON-TAILNET-ONLY'; then
    fail "jetson-firewall DOCKER-USER rule missing (run scripts/jetson-firewall/install.sh)"
  fi
fi

# 4. nvidia-smi healthy (server only -- discrete RTX GPU)
if [[ "$IS_JETSON" -eq 0 ]]; then
  if ! nvidia-smi >/dev/null 2>&1; then
    fail "nvidia-smi failed"
  fi
fi

# 5. Prometheus reports no down targets for this device
targets_down="$(curl -s -m 10 "${PROM_URL}/api/v1/query?query=up%7Bdevice%3D%22${DEVICE_NAME}%22%7D%3D%3D0" 2>/dev/null \
  | jq -r '.data.result | length' 2>/dev/null || echo -1)"
if [[ "$targets_down" != "0" ]]; then
  fail "prometheus reports down targets for ${DEVICE_NAME} (or query itself failed): ${targets_down}"
fi

# 6. Website reachable through the Cloudflare tunnel (server only)
if [[ "$IS_JETSON" -eq 0 ]]; then
  site_code="$(curl -s -o /dev/null -w '%{http_code}' -m 10 https://trailmike.com 2>/dev/null || echo 000)"
  if [[ "$site_code" != "200" ]]; then
    fail "https://trailmike.com returned ${site_code}, expected 200"
  fi
fi

{
  echo "# HELP node_boot_validation_ok Whether all post-boot validation checks passed (1) or not (0)"
  echo "# TYPE node_boot_validation_ok gauge"
  echo "node_boot_validation_ok ${ok}"

  echo "# HELP node_boot_validation_timestamp Unix timestamp post-boot validation last ran"
  echo "# TYPE node_boot_validation_timestamp gauge"
  echo "node_boot_validation_timestamp $(date +%s)"
} > "$TMP_FILE"

mv "$TMP_FILE" "$OUT_FILE"
chmod 644 "$OUT_FILE"
