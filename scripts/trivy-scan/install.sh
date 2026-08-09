#!/usr/bin/env bash
# Install Trivy (if missing) + trivy-scan.sh + a daily systemd timer.
# Run once on each host (homelab-server, jetson-field).
#
# Usage (on the host, from repo checkout):
#   ./scripts/trivy-scan/install.sh
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${REPO_ROOT}/scripts/trivy-scan"
TEXTFILE_DIR="/var/lib/node_exporter/textfile"

log() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[[ -f "${SRC}/trivy-scan.sh" ]] || die "missing ${SRC}/trivy-scan.sh"

if ! command -v trivy >/dev/null 2>&1; then
  log "Installing Trivy from the official apt repo"
  sudo apt-get update -qq
  sudo apt-get install -y wget gnupg
  wget -qO - https://aquasecurity.github.io/trivy-repo/deb/public.key \
    | gpg --dearmor | sudo tee /usr/share/keyrings/trivy.gpg > /dev/null
  echo "deb [signed-by=/usr/share/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb $(lsb_release -sc) main" \
    | sudo tee /etc/apt/sources.list.d/trivy.list > /dev/null
  sudo apt-get update -qq
  sudo apt-get install -y trivy
else
  log "Trivy already installed ($(trivy --version | head -1))"
fi

command -v jq >/dev/null 2>&1 || { log "Installing jq"; sudo apt-get install -y jq; }

log "Installing trivy-scan.sh to /usr/local/bin"
sudo install -m 755 "${SRC}/trivy-scan.sh" /usr/local/bin/trivy-scan.sh

log "Creating textfile collector dir at ${TEXTFILE_DIR}"
sudo mkdir -p "${TEXTFILE_DIR}"

log "Installing systemd service + timer"
sudo cp "${SRC}/trivy-scan.service" /etc/systemd/system/trivy-scan.service
sudo cp "${SRC}/trivy-scan.timer" /etc/systemd/system/trivy-scan.timer
sudo systemctl daemon-reload
sudo systemctl enable --now trivy-scan.timer

log "Running once now (scans every running image -- can take a few minutes on first run)"
sudo systemctl start trivy-scan.service

cat <<EOF

trivy-scan installed.
  script:   /usr/local/bin/trivy-scan.sh
  timer:    trivy-scan.timer (daily)
  output:   ${TEXTFILE_DIR}/trivy-scan.prom

  systemctl status trivy-scan.timer
  journalctl -u trivy-scan.service -n 50
  cat ${TEXTFILE_DIR}/trivy-scan.prom
EOF
