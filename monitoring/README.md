# Monitoring stack

Docker Compose observability for the homelab server, with remote scrape targets for Jetson edge devices running the [edge-ai-vision](https://github.com/mxslms/edge-ai-vision) stack.

## What's included

| Service | Port | Role |
|---------|------|------|
| Prometheus | 9090 | Metrics collection |
| Grafana | 3000 | Dashboards |
| node-exporter | 9100 | Homelab host metrics |
| cAdvisor | 8080 | Homelab container metrics |
| Loki | 3100 | Log aggregation |
| Promtail | — | Ships local Docker logs → Loki |
| Uptime Kuma | 3001 | Uptime checks |

The x86 edge-ai-vision stack (DCGM + fish-detection-app) joins the same `monitoring-net` network on this host and is scraped via Docker DNS.

## First-time setup

```bash
docker network create monitoring-net
docker network create web-network
docker volume create monitoring_prometheus_data
docker volume create monitoring_grafana-storage

cd monitoring
docker compose up -d
```

## Monitor a Jetson remotely

The Jetson runs its own lightweight monitoring agents (node-exporter, cAdvisor, Promtail, jetson-orin-exporter). Prometheus on this server **pulls** metrics over the LAN — the Jetson does not need its own Prometheus/Grafana stack.

### 1. On the Jetson

After installing the vision app:

```bash
export HOMELAB_IP=192.168.1.10        # this server's LAN IP
export DEVICE_NAME=jetson-orin-nano
./scripts/install-jetson-monitoring.sh
```

Or combine with the main installer:

```bash
export HOMELAB_IP=192.168.1.10
./scripts/install-jetson.sh --with-monitoring
```

Verify locally on the Jetson:

```bash
curl -sf http://localhost:9100/metrics | head
curl -sf http://localhost:8080/metrics | head
curl -sf http://localhost:9101/metrics | head
curl -sf http://localhost:5000/metrics | head
```

### 2. On this server

Register the Jetson IP so Prometheus starts scraping it:

```bash
./scripts/register-jetson-target.sh 192.168.1.50 jetson-orin-nano
curl -X POST http://localhost:9090/-/reload   # optional; file_sd refreshes in ~30s
```

Check targets in Prometheus → **Status → Targets**. You should see four `jetson-*` jobs healthy.

### 3. Grafana

Add panels filtered by `device="jetson-orin-nano"`. For GPU/thermal/power on Jetson, import the [jetson-orin-exporter dashboard](https://grafana.com/grafana/dashboards/25079-jetson-orin-exporter-jtop/) (ID `25079`).

Jetson container logs appear in Loki with `device="jetson-orin-nano"` once Promtail on the Jetson is pointed at `http://<homelab-ip>:3100/loki/api/v1/push`.

## Network requirements

Ensure the homelab server can reach the Jetson on:

| Port | Service |
|------|---------|
| 9100 | node-exporter |
| 8080 | cAdvisor |
| 9101 | jetson-orin-exporter (GPU / power) |
| 5000 | edge-ai-vision app metrics |

Ensure the Jetson can reach this server on port **3100** (Loki) for log shipping.

No inbound ports need to be opened on the Jetson for Prometheus beyond the exporter ports above.

## Adding more Jetsons

Edit `monitoring/targets/jetson-*.yml` to include multiple entries (one YAML list item per device), or extend `register-jetson-target.sh` to append rather than replace.
