#!/usr/bin/env bash
# Scans every image currently running on this host with Trivy and emits
# HIGH/CRITICAL vulnerability counts as Prometheus textfile-collector metrics.
#
# Deployed onto each host (homelab-server, jetson-field) via
# scripts/trivy-scan/install.sh -- not run from the workstation.
#
# Scans whatever `docker ps` reports right now, not a static image list --
# so it stays accurate as the stack changes.
#
set -euo pipefail

OUT_DIR="/var/lib/node_exporter/textfile"
OUT_FILE="${OUT_DIR}/trivy-scan.prom"

mkdir -p "$OUT_DIR"
TMP_FILE="$(mktemp "${OUT_DIR}/.trivy-scan.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

{
  echo "# HELP trivy_vulnerabilities_total HIGH/CRITICAL vulnerabilities found by Trivy, per running image"
  echo "# TYPE trivy_vulnerabilities_total gauge"

  while IFS= read -r image; do
    [[ -z "$image" ]] && continue

    # --scanners vuln: secret scanning adds real overhead on large images
    # (thousands of files under site-packages) and we only track vulns here.
    # --timeout: Trivy's own internal default is 5m, unrelated to any
    # systemd/shell timeout -- too short for large CUDA/ML images.
    json="$(trivy image --quiet --scanners vuln --severity HIGH,CRITICAL --timeout 20m --format json "$image" 2>/dev/null || true)"
    if [[ -z "$json" ]]; then
      echo "warning: trivy scan failed for ${image}, skipping" >&2
      continue
    fi

    counts="$(printf '%s' "$json" \
      | jq -c '[.Results[]?.Vulnerabilities[]?.Severity] | group_by(.) | map({(.[0]): length}) | add // {}' 2>/dev/null || echo '{}')"
    high="$(printf '%s' "$counts" | jq -r '.HIGH // 0' 2>/dev/null || echo 0)"
    critical="$(printf '%s' "$counts" | jq -r '.CRITICAL // 0' 2>/dev/null || echo 0)"

    echo "trivy_vulnerabilities_total{image=\"${image}\",severity=\"HIGH\"} ${high}"
    echo "trivy_vulnerabilities_total{image=\"${image}\",severity=\"CRITICAL\"} ${critical}"
  done < <(docker ps --format '{{.Image}}' | sort -u)

  echo "# HELP trivy_last_scan_timestamp Unix timestamp this host's Trivy scan last completed"
  echo "# TYPE trivy_last_scan_timestamp gauge"
  echo "trivy_last_scan_timestamp $(date +%s)"
} > "$TMP_FILE"

mv "$TMP_FILE" "$OUT_FILE"
chmod 644 "$OUT_FILE"
