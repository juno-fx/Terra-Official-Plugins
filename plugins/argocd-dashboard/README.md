# ArgoCD Dashboard

![ArgoCD Dashboard](https://github.com/juno-fx/Terra-Official-Plugins/blob/main/plugins/argocd-dashboard/assets/logo.png?raw=true)

**Category:** Infrastructure
**Type:** Cluster Service
**Tags:** `argocd` · `ingress` · `dashboard`
**Bundle:** Orion Essentials

---

## Overview

The ArgoCD Dashboard plugin embeds the ArgoCD web interface directly into your Genesis instance. It publishes the ArgoCD UI under a sub-path on your Genesis host, giving your team a unified view of both the Juno platform and your GitOps deployments without navigating to a separate URL.

> **HTTPS Required:** This plugin works exclusively with Genesis instances accessible via `https://`. HTTP is not supported.

---

## How It Works

**Cluster Service** — Installed once per cluster by an administrator. Once active, the ArgoCD dashboard is available to anyone with access to the Genesis URL — no per-project installation needed.

**Access and authentication** — The ingress routes `<prefix>` to a small nginx proxy deployed by this plugin, which checks the user's Genesis login before forwarding the request to `argocd-server`. Because authentication happens in the proxy rather than through ingress-controller annotations, it works the same with any ingress controller (ingress-nginx, Traefik, etc.). By default, users must also sign in to ArgoCD with an ArgoCD account. If you turn off `require_sign_in`, the proxy is the only gate for both the UI and the ArgoCD API, and everyone it lets through has full ArgoCD admin access.

---

## Prerequisites

- Genesis instance accessible via **HTTPS**
- ArgoCD installed and running in the cluster (standard part of the Juno/Terra platform stack)
- An ingress controller serving the Genesis host (ingress-nginx, Traefik, etc.)
- **Traefik:** a default TLS certificate (`TLSStore`) — without one, the dashboard's streaming connections fail after Traefik reloads with `ERR_CERT_AUTHORITY_INVALID`

---

## Installation

1. Open **Terra** and navigate to the **Plugin Marketplace**
2. Search for **"ArgoCD Dashboard"**
3. Click **Install**
4. Fill in the configuration fields below
5. Click **Confirm** to deploy

Terra will activate the ArgoCD dashboard for your cluster.

---

## Configuration

### Install-Time Fields

| Field | Details |
|-------|---------|
| `host` | **string** · Required<br>The DNS hostname of your Genesis instance (e.g. `genesis.example.com`) |
| `prefix` | **string** · Optional · Default: `/argocd`<br>URL sub-path where the ArgoCD dashboard will be mounted |
| `ingressClass` | **string** · Optional · Default: `nginx`<br>IngressClass for the dashboard route — use the same class as your Genesis ingress (e.g. `traefik`). Set `default` to use the cluster's default IngressClass |
| `require_sign_in` | **boolean** · Required · Default: `true`<br>Require users to sign in to ArgoCD with an ArgoCD account. When off, the dashboard does not require any login other than the Orion login |
| `nginx_registry` | **string** · Required · Default: `docker.io`<br>Registry for the nginx auth proxy image — point this at your mirror in air-gapped clusters |
| `nginx_repo` | **string** · Required · Default: `nginx`<br>nginx auth proxy image repository |
| `nginx_tag` | **string** · Required · Default: `1.30.7-alpine`<br>nginx auth proxy image tag |

### Signing in to ArgoCD

> **Upgrading to 0.0.2:** the dashboard now asks for an ArgoCD login by default. Before upgrading, make sure you know your ArgoCD `admin` password. To keep the previous behaviour, set `require_sign_in` to `false`.

With `require_sign_in` on, users need an ArgoCD account. This plugin doesn't create or manage accounts; it uses the ones already set up in your ArgoCD, and you don't need this dashboard to manage them.

- **First sign-in:** use the `admin` account with its [initial password](https://argo-cd.readthedocs.io/en/stable/getting_started/#4-log-in-using-the-cli). This only works if the password has never been changed
- **Changed or forgotten password:** [reset the admin password](https://argo-cd.readthedocs.io/en/stable/faq/#i-forgot-the-admin-password-how-do-i-reset-it)
- **More users or SSO:** see [user management](https://argo-cd.readthedocs.io/en/stable/operator-manual/user-management/)
- After 5 failed logins, ArgoCD blocks the account for about 5 minutes. During that time, even the correct password shows as invalid

---

## Notes

- This plugin is included in the **Orion Essentials** bundle — you can install the ArgoCD Dashboard, Helios, and the Prometheus Stack together in one step from Terra
- The dashboard is accessible at `https://<host><prefix>` — for example, `https://genesis.example.com/argocd`
- Changing the `prefix` is rarely necessary; the default `/argocd` works in most deployments
- With `require_sign_in` off, the Orion login only protects the dashboard URL. Pods inside the cluster that can reach the `argocd-server` Service directly have admin access without signing in
- With `require_sign_in` on, users sign in to ArgoCD after the Orion login. The plugin does not create ArgoCD accounts — use the built-in `admin` account, or set up SSO or local users in ArgoCD. Users without an ArgoCD role can sign in but see no applications until you assign them one
- If `ingressClass` doesn't match a controller in the cluster, the route is never served and the dashboard returns 404
