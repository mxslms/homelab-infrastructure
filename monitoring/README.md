# Monitoring stack

Docker Compose observability for the homelab server. The same Prometheus instance also scrapes Jetson edge devices for **hardware** and **AI inference** metrics.

Website / Uptime Kuma monitoring is out of scope here — this README covers host + edge-ai-vision only.

## What's already on the homelab server (unchanged)

| Job | Target | What you get |
|-----|--------|--------------|
| `node-exporter` | local `:9100` | Server CPU / memory / disk |
| `cadvisor` | local `:8080` | Server containers |
| `dcgm-exporter` | local `:9400` | RTX GPU (utilization, temp, power) |
| `edge-vision-app` | local `fish-detection-app:5000` | AI inference (`edge_*` metrics) |

These job names are preserved so existing Grafana AI / GPU panels keep working.

## First-time setup

```bash
docker network create monitoring-net
docker network create web-network
docker volume create monitoring_prometheus_data
docker volume create monitoring_grafana-storage

cd monitoring
docker compose up -d
```

## Add a Jetson (hardware + AI inference)

The Jetson runs agents; this server **pulls** metrics over the LAN. No Prometheus/Grafana on the Jetson.

### 1. On the Jetson

Requires the vision app already installed (`install-jetson.sh`), then:

```bash
export HOMELAB_IP=192.168.1.10        # this server's LAN IP
export DEVICE_NAME=jetson-orin-nano
./scripts/install-jetson-monitoring.sh
```

Or combined:

```bash
export HOMELAB_IP=192.168.1.10
./scripts/install-jetson.sh --with-monitoring
```

| Agent | Port | Role |
|-------|------|------|
| node-exporter | 9100 | Jetson host hardware |
| jetson-orin-exporter | 9101 | Jetson GPU / power / thermals (jtop) |
| fish-detection-app | 5000 | AI inference (`edge_*`) — already from app install |
| cAdvisor | 8080 | Jetson containers |
| Promtail | — | Optional: push Docker logs → Loki on this server |

Local checks on the Jetson:

```bash
curl -sf http://localhost:9100/metrics | head   # hardware
curl -sf http://localhost:9101/metrics | head   # GPU / power
curl -sf http://localhost:5000/metrics | head   # AI inference
```

### 2. On this server

```bash
./scripts/register-jetson-target.sh 192.168.1.50 jetson-orin-nano
curl -X POST http://localhost:9090/-/reload
```

That attaches the Jetson to the **same** `node-exporter` / `cadvisor` / `edge-vision-app` jobs as the server (plus a Jetson-only `jetson-gpu-exporter` job). Filter in Grafana with `device="jetson-orin-nano"`.

### 3. Grafana queries to confirm both sides

**AI inference (server + Jetson share metric names):**

```promql
edge_inference_latency_seconds_bucket{device="homelab-server"}
edge_inference_latency_seconds_bucket{device="jetson-orin-nano"}
edge_detections_total{device="jetson-orin-nano"}
edge_camera_available{device="jetson-orin-nano"}
```

**Jetson hardware / GPU:**

```promql
node_cpu_seconds_total{device="jetson-orin-nano"}
jetson_gpu_usage_percent{device="jetson-orin-nano"}
jetson_temperature_celsius{device="jetson-orin-nano"}
jetson_power_total_watts{device="jetson-orin-nano"}
```

**Server GPU (unchanged):**

```promql
DCGM_FI_DEV_GPU_UTIL{device="homelab-server"}
```

For Jetson GPU panels, import [dashboard 25079](https://grafana.com/grafana/dashboards/25079-jetson-orin-exporter-jtop/).

## Network

Homelab → Jetson: ports **9100**, **9101**, **5000**, **8080**.  
Jetson → Homelab: port **3100** (Loki), only if you want log shipping.
