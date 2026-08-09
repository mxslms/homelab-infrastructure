#!/usr/bin/env bash
# Emits patch/update status as Prometheus textfile-collector metrics.
#
# Deployed onto each host (homelab-server, jetson-field) via
# scripts/patch-metrics/install.sh — not run from the workstation.
#
# On Jetson hosts, also emits the current L4T/JetPack release as an info
# metric (read from /etc/nv_tegra_release). Detecting whether a *newer*
# JetPack exists is intentionally out of scope -- NVIDIA publishes no clean
# machine-readable release feed for that. Check manually a few times a year.
#
set -euo pipefail

OUT_DIR="/var/lib/node_exporter/textfile"
OUT_FILE="${OUT_DIR}/patch-metrics.prom"

mkdir -p "$OUT_DIR"
TMP_FILE="$(mktemp "${OUT_DIR}/.patch-metrics.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

sim_upgrade="$(apt-get -s upgrade 2>/dev/null | grep '^Inst ' || true)"
pending_total="$(printf '%s\n' "$sim_upgrade" | grep -c '^Inst ' || true)"
pending_security="$(printf '%s\n' "$sim_upgrade" | grep -c -- '-security' || true)"

if systemctl is-enabled --quiet unattended-upgrades.service 2>/dev/null; then
  ua_enabled=1
else
  ua_enabled=0
fi

if [[ -f /var/run/reboot-required ]]; then
  reboot_required=1
else
  reboot_required=0
fi

last_update="$(stat -c %Y /var/lib/apt/periodic/update-success-stamp 2>/dev/null || echo 0)"

{
  echo "# HELP node_pending_updates_total Packages with a pending update (apt-get -s upgrade)"
  echo "# TYPE node_pending_updates_total gauge"
  echo "node_pending_updates_total ${pending_total}"

  echo "# HELP node_pending_security_updates_total Packages with a pending update from a -security pocket"
  echo "# TYPE node_pending_security_updates_total gauge"
  echo "node_pending_security_updates_total ${pending_security}"

  echo "# HELP node_unattended_upgrades_enabled Whether unattended-upgrades.service is enabled"
  echo "# TYPE node_unattended_upgrades_enabled gauge"
  echo "node_unattended_upgrades_enabled ${ua_enabled}"

  echo "# HELP node_reboot_required Whether /var/run/reboot-required is present"
  echo "# TYPE node_reboot_required gauge"
  echo "node_reboot_required ${reboot_required}"

  echo "# HELP node_apt_last_update_timestamp Unix timestamp of the last successful apt update (apt's own cadence, not this script's)"
  echo "# TYPE node_apt_last_update_timestamp gauge"
  echo "node_apt_last_update_timestamp ${last_update}"

  echo "# HELP node_patch_metrics_last_run_timestamp Unix timestamp this script last executed -- use for freshness/heartbeat checks, not node_apt_last_update_timestamp"
  echo "# TYPE node_patch_metrics_last_run_timestamp gauge"
  echo "node_patch_metrics_last_run_timestamp $(date +%s)"

  if [[ -f /etc/nv_tegra_release ]]; then
    l4t_release="$(sed -n 's/^# \(R[0-9]*\) (release), REVISION: \([0-9.]*\).*/\1.\2/p' /etc/nv_tegra_release)"
    l4t_release="${l4t_release:-unknown}"
    echo "# HELP node_jetpack_version_info Current L4T/JetPack release (see script header: no update-check, current version only)"
    echo "# TYPE node_jetpack_version_info gauge"
    echo "node_jetpack_version_info{version=\"${l4t_release}\"} 1"
  fi
} > "$TMP_FILE"

mv "$TMP_FILE" "$OUT_FILE"
chmod 644 "$OUT_FILE"
