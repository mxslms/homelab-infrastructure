# Jetson monitoring stack

Infra-only monitoring for `jetson-field`. Deploy via **Portainer → jetson-field environment → Git stack**.

| Service | Port | Image | Deploy |
|---------|------|-------|--------|
| node-exporter | 9100 | `prom/node-exporter` | Portainer stack |
| cAdvisor | 8080 | `gcr.io/cadvisor/cadvisor` | Portainer stack |
| Promtail | — | `grafana/promtail` | Portainer stack (pushes to homelab Loki) |
| GPU exporter | 9101 | jtop (systemd) | **Manual once** — `gpu-exporter/install.sh` |

All published ports bind `0.0.0.0`; `scripts/jetson-firewall/` restricts them to `tailscale0` (run its `install.sh` once on the Jetson). The nftables `ts_filter` table does not cover Docker-published ports, because Docker routes them through FORWARD, not INPUT.

## Portainer stack setup

- **Compose path:** `jetson-monitoring/docker-compose.yml`
- **Environment variables** (from `.env.example`):

  | Variable | Example |
  |----------|---------|
  | `LOKI_URL` | `http://100.74.115.48:3100/loki/api/v1/push` |
  | `DEVICE_NAME` | `jetson-field` |

Set env vars **before** Pull and redeploy — `LOKI_URL` is required.

Promtail config is generated inside the container at start (see compose `command`). Do not rely on a Git bind mount for `promtail-config.yml`; Portainer Git stacks often fail that mount. The repo file `promtail-config.yml` is kept as a readable reference only.

After deploy, **Pull and redeploy** the homelab `monitoring` stack so Prometheus picks up target files.

## GPU exporter (one-time on Jetson)

jtop requires host integration — not containerized:

```bash
cd ~/homelab-infrastructure
git pull
chmod +x jetson-monitoring/gpu-exporter/install.sh
./jetson-monitoring/gpu-exporter/install.sh
```

Verify:

```bash
curl -sf http://localhost:9101/metrics | head
```

## Verify all agents

```bash
curl -sf http://localhost:9100/metrics | head   # node-exporter
curl -sf http://localhost:8080/metrics | head   # cAdvisor (may redirect)
curl -sf http://localhost:9101/metrics | head   # GPU exporter
```

From homelab over tailnet:

```bash
curl -sf http://100.90.234.112:9100/metrics | head
curl -sf http://100.90.234.112:8080/metrics | head
curl -sf http://100.90.234.112:9101/metrics | head
```

Prometheus → Status → Targets: `node-exporter`, `cadvisor`, `jetson-gpu-exporter` jobs should show `jetson-field` targets UP.

Grafana:

```promql
node_cpu_seconds_total{device="jetson-field"}
container_memory_usage_bytes{device="jetson-field"}
jetson_gpu_usage_percent{device="jetson-field"}
```

Jetson GPU dashboard: import Grafana ID `25079`.
