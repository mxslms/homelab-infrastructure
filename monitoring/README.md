# Monitoring stack

Docker Compose observability for the homelab server. The same Prometheus instance also scrapes Jetson edge devices for **hardware** and **AI inference** metrics.

Website / Uptime Kuma monitoring is out of scope here — this README covers host + edge-ai-vision only.

## What's on the homelab server

| Job | Target | What you get |
|-----|--------|--------------|
| `node-exporter` | local `:9100` | Server CPU / memory / disk |
| `cadvisor` | local `:8080` | Server containers |
| `dcgm-exporter` | local `:9400` | RTX GPU (utilization, temp, power) |
| `edge-vision-app` | Jetson via file_sd | AI inference (`edge_*` metrics) |

Filter in Grafana with `device="homelab-server"` vs `device="jetson-field"`.

## First-time setup (homelab server)

```bash
docker network create monitoring-net
docker network create web-network
docker volume create monitoring_prometheus_data
docker volume create monitoring_grafana-storage

cd monitoring
docker compose up -d
```

Deploy via Portainer Git stack pointing at `monitoring/docker-compose.yml`.

## Jetson onboarding (jetson-field)

Jetson infra is **not** in the vision app repo. Everything runs from this repo:

| Step | Where | What |
|------|-------|------|
| 1 | Jetson (manual once) | [jetson-bootstrap](../jetson-bootstrap/README.md) — Portainer agent |
| 2 | Portainer → jetson-field | Git stack `jetson-monitoring/docker-compose.yml` |
| 3 | Jetson (manual once) | `jetson-monitoring/gpu-exporter/install.sh` |
| 4 | Portainer → homelab | Redeploy `monitoring` stack (Prometheus targets) |
| 5 | Portainer → jetson-field | App stack from `edge-ai-vision` repo (`fish-detection-app`) |

### Jetson agents (Prometheus scrapes over tailnet)

| Agent | Port | Prometheus job | Target file |
|-------|------|----------------|-------------|
| node-exporter | 9100 | `node-exporter` | `targets/jetson-node.yml` |
| cAdvisor | 8080 | `cadvisor` | `targets/jetson-cadvisor.yml` |
| GPU exporter (jtop) | 9101 | `jetson-gpu-exporter` | `targets/jetson-gpu.yml` |
| fish-detection-app | 5000 | `edge-vision-app` | `targets/jetson-app.yml` |
| Promtail | — | (pushes to Loki) | — |

Target files live in `monitoring/targets/` and are bind-mounted into Prometheus. After editing, restart the container to pick up the change:

```bash
docker compose restart prometheus
```

(`--web.enable-lifecycle` / the `/-/reload` endpoint was removed — it allowed unauthenticated remote reload and shutdown. Restarting the container is the tradeoff for closing that off.)

Details: [jetson-monitoring/README.md](../jetson-monitoring/README.md)

### Patch/update metrics

`node-exporter`'s textfile collector picks up `apt`/`unattended-upgrades` status on both hosts. The metrics themselves come from a script + hourly systemd timer, installed once per host (not via Portainer — this is a host-level concern, not a container):

```bash
./scripts/patch-metrics/install.sh
```

Run that on `homelab-server` and on `jetson-field` (from a repo checkout on each). It writes `node_pending_updates_total`, `node_pending_security_updates_total`, `node_unattended_upgrades_enabled`, `node_reboot_required`, `node_apt_last_update_timestamp`, `node_patch_metrics_last_run_timestamp` to `/var/lib/node_exporter/textfile/patch-metrics.prom`, plus `node_jetpack_version_info{version="..."}` on Jetson. `node-exporter` in both compose files already mounts that directory read-only and passes `--collector.textfile.directory` — redeploy the stack after installing so it picks up the new mount.

**`node_apt_last_update_timestamp` vs `node_patch_metrics_last_run_timestamp`** — these answer different questions and were originally conflated in one metric. `node_apt_last_update_timestamp` reflects apt's own periodic-update cadence (`/var/lib/apt/periodic/update-success-stamp`), which moves on apt's own schedule, not this script's. `node_patch_metrics_last_run_timestamp` is stamped fresh on every single execution — use it for "is this script actually still running" freshness/heartbeat checks.

`node_jetpack_version_info` shows the *current* L4T/JetPack release only — there's no reliable machine-readable feed for "is a newer JetPack out," so that stays a manual check a few times a year.

### Container vulnerability scanning (Trivy)

Same pattern as patch metrics — a script + daily systemd timer, installed once per host, writing into the same textfile collector directory:

```bash
./scripts/trivy-scan/install.sh
```

Installs Trivy itself (from the official apt repo) if it isn't already present, then scans every image currently in `docker ps` — not a static list, so it stays accurate as the stack changes. Writes `trivy_vulnerabilities_total{image="...",severity="HIGH"|"CRITICAL"}` and `trivy_last_scan_timestamp` to `/var/lib/node_exporter/textfile/trivy-scan.prom`. First run takes a few minutes (image scans + vuln DB download); after that it's whatever `trivy image` normally takes per image.

### Alerting

Grafana unified alerting, provisioned as code under `grafana/provisioning/alerting/` — contact point, notification policy, and the starter rule set all deploy with the stack, same as dashboards/datasources.

- **Contact point:** email via Resend's SMTP relay (`smtp.resend.com:465`, sending-access-only API key — not a personal account password). Set `GRAFANA_SMTP_PASSWORD` in the stack's Portainer env vars (see `.env.example`).
- **Rules** (`rules.yaml`, folder "Homelab Alerts"): Prometheus target down >5m, security updates pending >0 for >7d, reboot required >7d, Jetson `tj` temperature >80°C, disk usage >85%, post-boot validation failed.
- **Not covered:** Cloudflare tunnel / website reachability. uptime-kuma used to own this but was removed (12 CRITICAL/202 HIGH vulnerabilities, not needed at the time) — nothing currently watches `trailmike.com` uptime. Worth revisiting if that coverage is wanted back.

### Scheduled reboot + post-boot validation

Weekly reboot, one host at a time, plus a script that checks core services actually came back healthy afterward. Host-level systemd concern like patch-metrics/trivy-scan, installed once per host from a repo checkout:

```bash
./scripts/boot-validation/install.sh
```

- **Reboot window:** `jetson-field` Sunday 03:00 UTC, `homelab-server` Sunday 05:00 UTC — staggered so they're never down together, jetson first while the monitoring stack (on homelab-server) is still up to observe it.
- **Validation** (~3 minutes after any boot, not just the scheduled one): all containers running, Tailscale connected, nftables `ts_filter` loaded with `policy drop` (Jetson), `nvidia-smi` healthy (server), no Prometheus targets down for this device, `https://trailmike.com` reachable through the tunnel (server). Writes `node_boot_validation_ok` (1/0) and `node_boot_validation_timestamp` to `boot-validation.prom`.
- Runs after *any* reboot, not just the scheduled one — including a manual one, or a crash recovery.

### Grafana queries

**AI inference:**

```promql
edge_inference_latency_seconds_bucket{device="jetson-field"}
edge_detections_total{device="jetson-field"}
```

**Jetson hardware / GPU:**

```promql
node_cpu_seconds_total{device="jetson-field"}
jetson_gpu_usage_percent{device="jetson-field"}
jetson_temperature_celsius{device="jetson-field"}
```

**Server GPU (unchanged):**

```promql
DCGM_FI_DEV_GPU_UTIL{device="homelab-server"}
```

Jetson GPU dashboard: import [25079](https://grafana.com/grafana/dashboards/25079-jetson-orin-exporter-jtop/).

## Network

Homelab → Jetson (tailnet): ports **9100**, **9101**, **5000**, **8080**.  
Jetson → Homelab (tailnet): port **3100** (Loki log push from Promtail).

Both sides bind `0.0.0.0`; the Jetson nftables firewall restricts inbound to `tailscale0`.

## Legacy: register-jetson-target.sh

`scripts/register-jetson-target.sh` writes all four Jetson target files from an IP + device name. Prefer editing `monitoring/targets/jetson-*.yml` directly in Git now that targets are version-controlled.
