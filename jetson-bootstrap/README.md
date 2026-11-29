# Jetson Portainer Agent bootstrap

One-time manual step so Portainer Server on the homelab can manage the Jetson (`jetson-field`) over Tailscale. This is the **only** manual deploy in the Jetson onboarding path — after the agent is running, all other stacks come from Git via Portainer.

Uses the **standard Portainer Agent** (not Edge Agent). Portainer Server connects to the agent at `100.90.234.112:9001` over the tailnet.

## Prerequisites

- Jetson on the tailnet (`100.90.234.112`)
- Docker and Docker Compose plugin installed on the Jetson
- nftables firewall allowing inbound only on `tailscale0` (already in place)
- `scripts/jetson-firewall/install.sh` run once: nftables covers host services, but Docker-published ports like `9001` bypass it (they go through FORWARD, not INPUT)
- SSH access to the Jetson

## Run on the Jetson (once)

```bash
git clone https://github.com/mxslms/homelab-infrastructure.git
cd homelab-infrastructure
docker compose -f jetson-bootstrap/docker-compose.yml up -d
```

Verify:

```bash
docker ps --filter name=portainer_agent
curl -k https://localhost:9001/ping   # agent responds locally
```

The agent survives reboots (`restart: unless-stopped`).

## After it's up — add the environment in Portainer

On **Portainer Server** (homelab):

1. **Environments → Add environment**
2. **Docker Standalone → Start Wizard → Agent** (under More options)
3. Skip the copy-paste deploy command — the agent is already running from this repo
4. **Environment details:**
   - **Name:** `jetson-field` (or your preferred label)
   - **Environment URL:** `100.90.234.112:9001` — tailnet IP, no `https://` prefix
5. Click **Connect**

Portainer Server talks to the agent over HTTPS with certs the agent generates on first start. Communication goes over Tailscale; `scripts/jetson-firewall` blocks non-tailnet inbound even though the agent binds `0.0.0.0:9001`.

## After the environment is connected — Git stacks

Switch to the **jetson-field** environment in Portainer, then deploy stacks from this repo:

| Stack | Compose path | Purpose |
|-------|--------------|---------|
| `jetson-monitoring` | `jetson-monitoring/docker-compose.yml` | node-exporter, cAdvisor, Promtail (+ GPU exporter via `gpu-exporter/install.sh`) |
| *(app stack)* | from `edge-ai-vision` repo | `fish-detection-app` only |

**Stacks → Add stack → Git repository** — same pattern as the homelab server stacks, but select the **jetson-field** environment first.

## Optional: pin the agent to your Portainer Server (AGENT_SECRET)

Without a shared secret, the agent trusts whichever Portainer Server connects to it first. To require a secret:

1. Generate one: `openssl rand -hex 32`. Keep it out of this repo.
2. On the homelab, add `AGENT_SECRET=<value>` to the **Portainer Server** container's environment and recreate it.
3. On the Jetson, put the same value in a gitignored `jetson-bootstrap/.env` (`AGENT_SECRET=<value>`) and run `docker compose -f jetson-bootstrap/docker-compose.yml up -d`.

Do step 2 before step 3, and do both together: if only one side has the secret, Portainer loses the `jetson-field` environment until they match. If Portainer Server also manages agents on other hosts, they need the same secret.

## Updating the agent

If this compose file changes, on the Jetson:

```bash
cd homelab-infrastructure
git pull
docker compose -f jetson-bootstrap/docker-compose.yml up -d
```

## Notes

- **`/:/host` mount** enables Portainer host management features (optional but recommended).
- **Do not bind to the tailnet IP** in compose — Tailscale may not be up when Docker starts; `scripts/jetson-firewall` provides the access boundary instead.
- This directory is intentionally separate from `jetson-monitoring/` — bootstrap vs ongoing infra stacks.
