#!/usr/bin/env bash
# Install boot-validation.sh (+ timer) and the scheduled weekly reboot timer.
# Run once on each host (homelab-server, jetson-field).
#
# Usage (on the host, from repo checkout):
#   ./scripts/boot-validation/install.sh
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${REPO_ROOT}/scripts/boot-validation"
TEXTFILE_DIR="/var/lib/node_exporter/textfile"

log() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[[ -f "${SRC}/boot-validation.sh" ]] || die "missing ${SRC}/boot-validation.sh"

if [[ -f /etc/nv_tegra_release ]]; then
  REBOOT_TIMER="scheduled-reboot-jetson.timer"
  log "Detected Jetson host -- using ${REBOOT_TIMER}"
else
  REBOOT_TIMER="scheduled-reboot-server.timer"
  log "Detected non-Jetson host -- using ${REBOOT_TIMER}"
fi

log "Installing boot-validation.sh to /usr/local/bin"
sudo install -m 755 "${SRC}/boot-validation.sh" /usr/local/bin/boot-validation.sh

log "Creating textfile collector dir at ${TEXTFILE_DIR}"
sudo mkdir -p "${TEXTFILE_DIR}"

log "Installing boot-validation service + timer"
sudo cp "${SRC}/boot-validation.service" /etc/systemd/system/boot-validation.service
sudo cp "${SRC}/boot-validation.timer" /etc/systemd/system/boot-validation.timer

log "Installing scheduled-reboot service + ${REBOOT_TIMER}"
sudo cp "${SRC}/scheduled-reboot.service" /etc/systemd/system/scheduled-reboot.service
sudo cp "${SRC}/${REBOOT_TIMER}" "/etc/systemd/system/${REBOOT_TIMER}"

sudo systemctl daemon-reload
sudo systemctl enable --now boot-validation.timer
sudo systemctl enable --now "${REBOOT_TIMER}"

log "Running boot-validation.sh once now to seed the metric"
sudo systemctl start boot-validation.service

cat <<EOF

boot-validation + scheduled reboot installed.
  script:        /usr/local/bin/boot-validation.sh
  boot timer:    boot-validation.timer (OnBootSec=3min)
  reboot timer:  ${REBOOT_TIMER}
  output:        ${TEXTFILE_DIR}/boot-validation.prom

  systemctl list-timers boot-validation.timer ${REBOOT_TIMER}
  journalctl -u boot-validation.service -n 50
  cat ${TEXTFILE_DIR}/boot-validation.prom
EOF
