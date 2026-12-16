# Kubernetes Prometheus Stack

![Kubernetes Prometheus Stack](https://raw.githubusercontent.com/juno-fx/Terra-Official-Plugins/refs/heads/main/plugins/kube-prometheus-stack/assets/logo.png)

**Category:** Monitoring
**Type:** Cluster Service
**Tags:** `prometheus` · `grafana` · `alertmanager` · `dashboard`
**Bundle:** Orion Essentials

---

## Overview

The Kubernetes Prometheus Stack deploys the full Prometheus monitoring ecosystem into your cluster — including Prometheus for metrics collection, Grafana for visualization and dashboards, and Alertmanager for alerting. This is the standard observability stack used in production Kubernetes environments, pre-configured with Kubernetes-specific dashboards and service monitors that immediately begin collecting cluster metrics upon installation.

---

## How It Works

**Cluster Service** — Installed once per cluster by an administrator. Once active, Prometheus begins collecting metrics from the entire cluster and Grafana is immediately available at the configured URL — no per-project installation needed.

**Access and authentication** — The ingress routes `<host><path>` to an nginx sidecar in the Grafana pod, which checks the user's Genesis login before forwarding the request to Grafana. Because authentication happens in the sidecar rather than through ingress-controller annotations, it works the same with any ingress controller (ingress-nginx, Traefik, etc.). Grafana runs with anonymous access enabled, so the sidecar is the gate for the Grafana UI. The Grafana Service also targets the sidecar, so in-cluster callers pass the same check.

---

## Prerequisites

- Grafana is served under a sub path of your Genesis host, so no extra DNS record is needed
- The ingress controller that serves Genesis (ingress-nginx, Traefik, etc.)
- Sufficient cluster resources — Prometheus and its components have non-trivial memory requirements in larger clusters

---

## Installation

1. Open **Terra** and navigate to the **Plugin Marketplace**
2. Search for **"Kubernetes Prometheus Stack"**
3. Click **Install**
4. Fill in the configuration fields below
5. Click **Confirm** to deploy

---

## Configuration

### Install-Time Fields

| Field | Details |
|-------|---------|
| `username` | **string** · Required<br>Grafana admin username |
| `password` | **string** · Required<br>Grafana admin password |
| `host` | **string** · Required<br>The DNS name of your Genesis host. Grafana must share it — the Genesis login is only sent to this host, so a separate hostname rejects every user |
| `path` | **string** · Required · Default: `/grafana`<br>Sub path Grafana is served under on the Genesis host. Must not be `/` (that is Genesis itself) and should not end in a slash |
| `ingressClass` | **string** · Optional · Default: `nginx`<br>IngressClass for the Grafana route — use the same class as your Genesis ingress (e.g. `traefik`). Set `default` to use the cluster's default IngressClass |
| `persistentStorage` | **boolean** · Required · Default: `false`<br>Keep Prometheus metrics and Grafana's database on persistent volumes so they survive pod restarts. When off, both use temporary pod storage that is lost on every restart |
| `prometheusStorageClass` | **string** · Optional<br>StorageClass for the Prometheus metrics volume. Leave empty to use the cluster's default StorageClass. Only used when `persistentStorage` is on |
| `prometheusStorageSize` | **string** · Optional · Default: `30Gi`<br>Size of the Prometheus metrics volume. Only used when `persistentStorage` is on. Once the volume exists, changing this does not resize it — expand the PVC directly if your StorageClass allows volume expansion |
| `grafanaStorageClass` | **string** · Optional<br>StorageClass for the Grafana volume. Leave empty to use the cluster's default StorageClass. Only used when `persistentStorage` is on |
| `grafanaStorageSize` | **string** · Optional · Default: `5Gi`<br>Size of the Grafana volume. Only used when `persistentStorage` is on. Once the volume exists, changing this does not resize it |
| `nginx_registry` | **string** · Required · Default: `docker.io`<br>Registry for the nginx auth proxy image — point this at your mirror in air-gapped clusters |
| `nginx_repo` | **string** · Required · Default: `nginx`<br>nginx auth proxy image repository |
| `nginx_tag` | **string** · Required · Default: `1.30.7-alpine`<br>nginx auth proxy image tag |

### Persistent Storage

Turning on `persistentStorage` gives Prometheus and Grafana a persistent volume each. It is off by default, including on installs upgraded from a version without it. Each volume's StorageClass and size can be set separately. An empty StorageClass uses the cluster's default, so the cluster needs a default StorageClass unless both are set — without one, Prometheus and Grafana stay Pending.

| Volume | Persists | Lost on pod restart without it |
|--------|----------|--------------------------------|
| Prometheus (`prometheusStorageClass`) | Collected metrics — the time-series database behind every Grafana graph, kept for the chart's default 10-day retention | All metric history; graphs start empty again from the restart |
| Grafana (`grafanaStorageClass`) | Grafana's database (`grafana.db`): dashboards, folders, data sources and alert rules created in the Grafana UI, users, teams and preferences, plus plugins installed from the UI | Everything changed through the Grafana UI |

Neither volume is needed for the built-in Kubernetes and Juno dashboards, the Prometheus data source, or dashboards deployed as ConfigMaps — those are provisioned again on every start. The admin credentials are also reapplied from the install fields.

Turning persistent storage on for an existing install replaces the temporary storage once, so metrics and Grafana UI changes made up to then are lost; they persist from then on. With persistent storage on, Grafana is updated by stopping the old pod before starting the new one, so a volume that only attaches to one node at a time is never needed by two pods at once — expect a short outage on Grafana updates.

#### Uninstalling

With persistent storage on, uninstalling the plugin treats the two volumes differently:

- **Grafana's volume is deleted.** It is part of the plugin, so it is removed with everything else. If its StorageClass's reclaim policy is `Delete` (the default for most classes, including Longhorn), dashboards and other changes made in the Grafana UI are gone for good.
- **Prometheus's volume is kept.** The Prometheus operator creates it outside the plugin and does not delete it, so the volume and its metrics stay in the `prometheus` namespace, which is also left in place.

If the plugin is reinstalled with persistent storage on, Prometheus finds the kept volume and reuses it, with its old metrics and its original StorageClass and size, whatever the new install sets. Grafana starts with an empty database.

To remove Prometheus's data completely, delete the kept volume after uninstalling:

```bash
kubectl -n prometheus delete pvc prometheus-prometheus-kube-prometheus-prometheus-db-prometheus-prometheus-kube-prometheus-prometheus-0
```

---

## Juno Metrics Gatherer

Installing this plugin unlocks the **Juno Metrics Gatherer** — an Orion monitoring component that collects resource utilisation data across your running workloads and surfaces it in Grafana automatically.

Once the Prometheus Stack is installed, the Metrics Gatherer populates a built-in **Workload Monitoring** dashboard in Grafana, giving administrators visibility into cluster performance and resource consumption across projects and time periods. This dashboard is also surfaced directly in the Genesis admin console.

Full documentation: [Juno Metrics Gatherer](https://juno-fx.github.io/Orion-Documentation/latest/metricsgatherer/intro/)

---

## Custom Dashboards

Grafana includes a selection of official Kubernetes and Juno dashboards out of the box, giving you better visibility into your cluster. Beyond these defaults, you can also build and deploy your own custom dashboards.

There are two ways to do this:

- Via the Grafana web interface — build your dashboard directly in Grafana and save it to Grafana's internal SQLite database. If you choose this approach, turn on `persistentStorage` to back the database with persistent storage, or your dashboards are lost when the pod restarts.
- Via a ConfigMap — deploy your dashboard definition to your cluster as a ConfigMap and label it grafana_dashboard: "1". Grafana will automatically detect and load it.

We recommend the ConfigMap approach, as it's simpler to manage and more robust for production use.

---

## Notes

- This plugin is included in the **Orion Essentials** bundle — you can install the Prometheus Stack, Helios, and the ArgoCD Dashboard together in one step from Terra
- The Grafana admin credentials set here are the initial login credentials — you can create additional users within Grafana after installation
- Prometheus scrapes metrics from all namespaces and includes pre-built Kubernetes dashboards for nodes, pods, deployments, and cluster health
- Alertmanager can be configured within Grafana to send alerts to Slack, PagerDuty, email, and other destinations
- This is a resource-intensive stack — monitor cluster node capacity before installing on smaller clusters
- If `ingressClass` doesn't match a controller in the cluster, the route is never served and Grafana returns 404
