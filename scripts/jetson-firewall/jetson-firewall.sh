#!/usr/bin/env bash
# Restricts the Docker-published infra ports on the Jetson to the tailnet:
#   9001 - Portainer agent (docker.sock + / mounted: root-equivalent)
#   8080 - cAdvisor (privileged)
#   9100 - node-exporter
#
# Why this exists alongside the nftables ts_filter table: Docker-published
# ports are DNAT'd in PREROUTING and then routed through FORWARD, not INPUT,
# so an input-hook drop policy never sees them. edge-ai-vision learned this
# on 2026-08-14 for ports 5000/8000 (see its edge-ai-vision-firewall.sh);
# these three ports have the same exposure. DOCKER-USER is the chain Docker
# evaluates first and never rewrites.
#
# Traffic is dropped only when it is a NEW connection to one of the ports
# above that did not arrive on tailscale0, a Docker bridge, or loopback --
# so container-to-container traffic and containers' own outbound
# connections to remote :8080/:9100 services are left alone.
#
# Idempotent: safe to re-run; the chain is rebuilt each time.
set -euo pipefail

PORTS="${JETSON_TAILNET_ONLY_PORTS:-9001,8080,9100}"
CHAIN="JETSON-TAILNET-ONLY"

# DOCKER-USER only exists once Docker has started at least once.
iptables -nL DOCKER-USER >/dev/null 2>&1 || {
  echo "DOCKER-USER chain missing -- is Docker running?" >&2
  exit 1
}

iptables -N "${CHAIN}" 2>/dev/null || true
iptables -F "${CHAIN}"
iptables -A "${CHAIN}" -i tailscale0 -j RETURN
iptables -A "${CHAIN}" -i lo -j RETURN
iptables -A "${CHAIN}" -i docker+ -j RETURN
iptables -A "${CHAIN}" -i br-+ -j RETURN
iptables -A "${CHAIN}" -j DROP

JUMP=(-p tcp -m multiport --dports "${PORTS}" -m conntrack --ctstate NEW -j "${CHAIN}")
if ! iptables -C DOCKER-USER "${JUMP[@]}" 2>/dev/null; then
  iptables -I DOCKER-USER "${JUMP[@]}"
fi

echo "Tailnet-only rules active for TCP ports ${PORTS} (chain ${CHAIN})."
