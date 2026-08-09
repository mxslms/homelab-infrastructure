#!/usr/bin/env bash
# Install the patch-metrics textfile-collector script + hourly systemd timer.
# Run once on each host (homelab-server, jetson-field).
#
# Usage (on the host, from repo checkout):
#   ./scripts/patch-metrics/install.sh
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${REPO_ROOT}/scripts/patch-metrics"
TEXTFILE_DIR="/var/lib/node_exporter/textfile"

log() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[[ -f "${SRC}/patch-metrics.sh" ]] || die "missing ${SRC}/patch-metrics.sh"

log "Installing patch-metrics.sh to /usr/local/bin"
sudo install -m 755 "${SRC}/patch-metrics.sh" /usr/local/bin/patch-metrics.sh

log "Creating textfile collector dir at ${TEXTFILE_DIR}"
sudo mkdir -p "${TEXTFILE_DIR}"

log "Installing systemd service + timer"
sudo cp "${SRC}/patch-metrics.service" /etc/systemd/system/patch-metrics.service
sudo cp "${SRC}/patch-metrics.timer" /etc/systemd/system/patch-metrics.timer
sudo systemctl daemon-reload
sudo systemctl enable --now patch-metrics.timer

log "Running once now to generate the first metrics file"
sudo systemctl start patch-metrics.service
sleep 1

cat <<EOF

patch-metrics installed.
  script:   /usr/local/bin/patch-metrics.sh
  timer:    patch-metrics.timer (hourly)
  output:   ${TEXTFILE_DIR}/patch-metrics.prom

  systemctl status patch-metrics.timer
  cat ${TEXTFILE_DIR}/patch-metrics.prom

Node-exporter needs --collector.textfile.directory=${TEXTFILE_DIR}
(read-only bind mount) to pick these up — see monitoring/README.md.
EOF
