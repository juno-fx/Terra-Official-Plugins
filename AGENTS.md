# AGENTS.md — Terra Official Plugins

This file provides authoritative guidance for AI agents and automated tools working in this repository.
Read this before making any changes to plugins or tooling.

**Agent reading order** — navigate by priority, not sequence: (1) Critical Rules → (2) Plugin
Authoring — Probe First → (3) **"Adding a New Plugin — Checklist"** — creation tasks start there,
it sequences probe → scaffold → files → check → package → verify → (4) Concept Routing — consult
only the concept file a probe or task hits. The reference tables below (Kuiper Annotations, Field
Types, terra.yaml properties, values keys, Make Targets) are consult-on-demand only — do **not**
pre-read them. AGENTS.md tables are authoritative; `concepts/` and `docs/` mirror them. A
small-context model needs only this preamble + Critical Rules + the checklist + one routed concept.

---

## Repository Purpose

This repository is the official plugin catalog for the **Juno platform** (Terra/Genesis/Kuiper/ArgoCD stack).
Plugins are Helm charts that Terra installs into Kubernetes clusters via ArgoCD `Application` resources.

**Platform component roles:**

| Component | Product it powers | Role |
|-----------|-------------------|------|
| **Terra** | Orion Apps | Plugin marketplace — installs plugins as ArgoCD Applications |
| **ArgoCD** | — | GitOps engine — syncs Helm charts from this repo into the cluster |
| **Genesis** | Orion Admin | Admin dashboard — lists workload schemas from ConfigMaps; admins create workload templates from them |
| **Hubble** | Orion Workspaces | Workspace UI — users launch and connect to workloads from workload templates |
| **Kuiper** | Orion Workspaces | Workload launcher — renders embedded Helm charts at workload launch time |

**Naming in user-facing text** (docs, READMEs, field descriptions): use the product name for what
people see and do (Orion Apps install form, Orion Admin workload template form, launching in Orion
Workspaces) and the service name for what happens behind the scenes (Terra syncs, Genesis reads the
schema, Kuiper renders). `terra.yaml` and the repo name keep "Terra". See `docs/index.md` → Platform names.

All plugins live in `plugins/<plugin-name>/`. Do not create plugins outside this directory.

**Logo and icon placement** — logo/icon files live at the plugin root in `assets/`
(`plugins/<plugin-name>/assets/logo.png`), as a sibling of `scripts/`. Never put images inside
`scripts/`: the entire `scripts/` directory is gzip-compressed, base64-encoded, and shipped inside
the packaged scripts ConfigMap, so images there consume the 1MiB ConfigMap budget for no benefit.
`terra.yaml`'s `icon` field and any README badges reference the root asset path
(`https://raw.githubusercontent.com/juno-fx/Terra-Official-Plugins/refs/heads/main/plugins/<plugin-name>/assets/logo.png`).

---

## Plugin Type Taxonomy

There are three distinct plugin types. Identify a plugin's type by examining its files.

### 1. Namespaced Plugin

A standard Helm chart of any contents installed into the user's project namespace. There are no
structural requirements — it can contain any valid Kubernetes objects (Deployments, Jobs, CronJobs,
ConfigMaps, RBAC, etc.) organized however makes sense for the plugin.

**Identifying marker:**
- `terra.yaml` tags array does **not** include `cluster-level`

**Example:** `plugins/ollama/`, `plugins/firefox/`, `plugins/deadline10/`

**Install target:** User's project namespace

---

### 2. Cluster-Level Plugin

Identical to a namespaced plugin mechanically — a standard Helm chart of any contents. The only
difference is that Terra installs it into the Genesis namespace (`argocd` by default) instead of the user's project
namespace. The plugin is expected to create and manage its own namespaces if needed.

**Identifying marker:**
- `terra.yaml` tags array includes `cluster-level`

**Example:** `plugins/nvidia-gpu-operator/`, `plugins/longhorn/`, `plugins/cert-manager/`

**Install target:** Genesis namespace (`argocd` by default)

**Never hardcode `argocd` as a namespace** — Genesis can be deployed into a custom namespace. Anything
that must live alongside Genesis/ArgoCD (ArgoCD `Application` CRs, Ingresses for `argocd-server`,
`namespaceSelector`s that target Genesis) uses `{{ .Release.Namespace }}`. `argocd.argoproj.io/*`
annotations and finalizers are API-group names, not namespaces — leave those alone.

---

### 3. Workload Template

A schema plugin consumed by Genesis and Kuiper. Does **not** deploy a running workload at install time.
Instead, it installs a **workload schema**: a ConfigMap containing an embedded Helm chart
(`scripts/chart/`) plus the schema fields defined in `templates/metadata.yaml`. An admin creates a
**workload template** from the schema in Orion Admin by filling in those fields; users then launch the
template from Orion Workspaces, and Kuiper renders the embedded chart with the template's values.

**Identifying markers:**
- `templates/metadata.yaml` has label `kuiper.juno-innovations.com/chart: "{{ .Release.Name }}-scripts-configmap"`
- `templates/metadata.yaml` has annotation `juno-innovations.com/workload: "<Type>"`
- `templates/metadata.yaml` `data.fields:` is populated with a YAML list
- `scripts/chart/` directory exists containing a nested Helm chart
- `terra.yaml` tags array includes `cluster-level`
- No `templates/wave-1/` directory

**Example:** `plugins/helios/`, `plugins/web-ide/`, `plugins/jupyter-notebook/`

**Install target:** Genesis namespace (`argocd` by default)

**The `workload` tag** — every workload template's `terra.yaml` tags array must include `workload`
alongside `cluster-level`. Orion Apps (Terra) uses this tag to drive its workloads filter, so a
workload template without it will not appear when users filter the store by workloads.

**Only workload template plugins may carry this tag.** Do not add it to a namespaced or cluster-level
plugin — those install a running service directly and are not launchable workloads, so tagging one
puts it in a store filter it does not belong in. If a plugin has no `templates/metadata.yaml` carrying
the `kuiper.juno-innovations.com/chart` label, it does not get the `workload` tag.

**Directory structure:**

```
plugins/my-template/
├── Chart.yaml
├── terra.yaml                          # tags: [cluster-level, workload], fields: []
├── values.yaml
├── templates/
│   ├── metadata.yaml                   # THE CONTRACT — discovery label + fields schema + env_hints: [...]
│   ├── packaged-scripts.yaml           # GENERATED — never edit
│   └── packaged-scripts-cleanup.yaml   # GENERATED — never edit
└── scripts/
    ├── entrypoint.sh
    └── chart/                          # THE PAYLOAD — embedded Helm chart
        ├── Chart.yaml
        ├── values.yaml                 # Must contain all fields from metadata.yaml
        ├── files/
        │   └── nginx/nginx.conf        # Sidecar config — Hubble auth, proxy, timeouts
        └── templates/
            ├── workload.yaml           # StatefulSet — app container + nginx sidecar
            ├── nginx.yaml              # Renders files/nginx/nginx.conf into a ConfigMap
            ├── service.yaml            # Targets the sidecar port only
            ├── ingress.yaml            # Plain Ingress — no controller annotations
            └── network-policy.yaml     # Allows traffic in on the sidecar port only
```

**`env_hints` in `templates/metadata.yaml`** — for workload templates whose
`scripts/chart/templates/workload.yaml` ranges over `.Values.env` (i.e. the chart actually wires up Genesis's
built-in custom env var field — see the `env` field type in Field Types Reference below), `templates/metadata.yaml`'s
`data:` block may carry an `env_hints:` key (a sibling of `fields:`, using the same string-block-scalar
convention since ConfigMap `data` values must be strings) documenting the upstream image's most commonly used
custom env vars:

```yaml
data:
  fields: |
    - name: ...
  env_hints: |
    - name: EXAMPLE_VAR
      description: What this variable does and when to set it.
      expose: true   # optional — also offer this var to non-admin users launching from Hubble
```

**`env_hints` entry keys:**

| Key | Required | Description |
|-----|----------|-------------|
| `name` | yes | The environment variable name |
| `description` | yes | What the variable does and when to set it |
| `expose` | no | `true` \| `false` (default `false`). Admin/Kuiper users always see **every** `env_hints` entry in the **Advanced** dropdown when launching the workload from Hubble. `expose: true` additionally makes that hint available to **all users** at launch time, in the same dropdown. Unexposed hints stay admin/Kuiper-only |

**When to set `expose: true`** — only for variables an individual end user would reasonably set for their own
session (e.g. Helios's `PASSWORD`, the user's terminal session password). Leave privilege- or
infrastructure-level variables unexposed (e.g. Helios's `SUDO`, `REMOTE_PROTOCOL`) so only admin/Kuiper
users are offered them. See `plugins/helios/templates/metadata.yaml` for the reference.

This lives in `metadata.yaml` rather than `terra.yaml` because it needs to travel through the same ConfigMap
Genesis already reads (label `kuiper.juno-innovations.com/chart`) to reach the workload-launch UI — `terra.yaml`
is install-time only (Rule 5) and Genesis never reads it. See `concepts/env.md` for the
full env-var conventions (platform-set vars, `.Values.env` wiring, README mirroring).

Rules:
- **List only the handful of variables end users would actually set** — not every variable the upstream image
  supports. This is a curated "commonly useful" list, not exhaustive reference documentation.
- **Never list a variable already set by the platform** at runtime (e.g. `JUNO_WORKSTATION`,
  `JUNO_PROJECT`, `JUNO_ENVIRONMENT`, `USER`, `HOME`, `UID`/`PUID`, `GID`/`PGID`, `PREFIX`/`SUBFOLDER`) — see
  `concepts/env.md`'s platform-set table. A suggested var that collides with a platform-set one is misleading.
- If the upstream image has no well-known custom env vars, set `env_hints: |` followed by an indented
  `[]` rather than omitting the key (see `plugins/proxmox/templates/metadata.yaml`).
- Mirror the same list in the plugin's `README.md`, under a `### Custom Environment Variables` subsection inside
  `## Configuration` (table of `Variable` / `Description`, one row per entry) — see any workload template plugin
  under `plugins/` for the established format. Entries with `expose: true` are noted in their README description
  as available to all users at launch (Hubble → Advanced).
- Do not add a "don't override" callout to the README — the goal is a short, useful suggestion list, not a
  cautionary reference.
- `template/workload/templates/metadata.yaml` and `template/workload/README.md` carry `TODO` placeholders for
  this — fill them in (or delete down to `env_hints: |` + `[]`) when scaffolding a new workload template.

---

## Critical Rules — Read Before Making Changes

### Rule 1: Always repackage after changing `scripts/`

`templates/packaged-scripts.yaml` and `templates/packaged-scripts-cleanup.yaml` are **generated files**.
They are produced by `make package <plugin>` and contain the entire `scripts/` directory base64-encoded
into a Kubernetes ConfigMap. They must **never** be hand-edited.

**After any change to `scripts/` or `scripts/chart/` for any plugin, you MUST run:**

```bash
make package <plugin-name>
```

Failure to do this will result in the old scripts being deployed, with no error message from Terra or ArgoCD.
This is the most common source of bugs in this repository.

**To verify all plugins are packaged:**

```bash
make verify
```

This will hard-fail listing every plugin with stale packages.

### Rule 2: The 1MiB ConfigMap limit

Kubernetes enforces a 1MiB limit on ConfigMap data. The entire `scripts/` directory (gzip-compressed,
then base64-encoded) must fit within this limit. `make package` automatically runs `make check-size`
to warn at 900KB and error at 1MiB. If you add large files to `scripts/` or `scripts/chart/`,
check the size:

```bash
make check-size <plugin-name>
```

**Never add large binaries, media files, or uncompressed data to `scripts/`.** Trim unnecessary files
from `scripts/chart/` if approaching the limit.

### Rule 3: `metadata.yaml` is the workload template contract

For workload template plugins, `templates/metadata.yaml` defines two things:

1. **Discovery** — the `kuiper.juno-innovations.com/chart` label tells Genesis to list this plugin as a
   workload schema in Orion Admin
2. **Schema** — the `data.fields:` YAML block defines the **workload schema fields** an admin fills in
   when creating a workload template from the schema in Orion Admin. The values are saved with the
   template and become Helm values passed to `scripts/chart/` by Kuiper when it is launched

The file name `metadata.yaml` is a convention every plugin here follows; Genesis finds the ConfigMap
by its label, not its file name.

**Field names in `data.fields:` must exactly match value names in `scripts/chart/values.yaml`.**
Adding a field without a corresponding value in `values.yaml` will cause Helm template rendering to fail
when a workload is launched.

### Rule 4: Never modify generated files

These files are always overwritten by `make package` — do not edit them:

- `plugins/*/templates/packaged-scripts.yaml`
- `plugins/*/templates/packaged-scripts-cleanup.yaml`

### Rule 5: `terra.yaml` fields are install-time only

Fields in `terra.yaml` are shown to users in the Orion Apps install form **at install time**. They become Helm
values passed to `templates/` at ArgoCD sync time. They are **not** the same as workload schema fields
in `templates/metadata.yaml`, which an admin fills in **when creating a workload template** in Orion Admin.

---

## Concept Guides — Agent Routing

When a feature is requested, read the matching concept file before touching a chart. Each file
is a self-contained how-to: the Helm values involved, the template pattern, conventions,
gotchas, and real-plugin examples.

**Creating a plugin?** Skip ahead to "Adding a New Plugin — Checklist" — it sequences
probe → scaffold → per-type files → best-practices check → package → verify. The table below
routes individual features to concepts.

| Feature request | Read | Covers |
|-----------------|------|--------|
| New plugin or new feature — what does it need? | `concepts/probing.md` | the ASK/SUGGEST probe checklist, feature→concept mapping |
| Plugin quality, best practices, review bar | `concepts/best-practices.md` | **policy, not how-to** — the MUST/SHOULD/Consider quality bar, baseline hygiene, per-feature bars, type minimums, PR review checklist |
| Node placement, affinity, tolerations, node selectors, `.Values.selector` | `concepts/affinity.md` | nodeAffinity/nodeSelector, podAffinity/podAntiAffinity — avoid others / pack together, taints/tolerations, Kuiper's anti-blacklist injection |
| Resources, CPU/memory limits, priority classes, replicas, hostname | `concepts/scheduling.md` | `cpu`/`memory`/`cpuLimit`/`memoryLimit` wiring, `k8sPriority`, workload shape |
| Storage, PVCs, volumes, mounts, storage classes, shared volumes, DataVolumes | `concepts/storage.md` | install-time vs launch-time storage, `volumeMounts`/`volumes`, `k8sStorageClass`/`dataVolume`, Kuiper-managed mount annotations |
| GPU, CUDA, inference, `runtimeClassName` | `concepts/gpu.md` | `gpu` field, nvidia runtime, driver prerequisite, GPU-node targeting |
| Image, registry, pull secrets, command/args, probes, sidecars | `concepts/runtime.md` | image wiring, `pullSecret`, startup/liveness probes, nginx auth sidecar (container, config, port, image pinning) |
| Ingress, routes, auth, endpoint visibility, paths | `concepts/ingress.md` | namespace-prefixed paths, plain controller-agnostic Ingress, sidecar Hubble auth / Genesis annotation auth, NetworkPolicy, `ingress-hide`/`ingress-extras`, PREFIX matching |
| Env vars, env_hints, custom environment | `concepts/env.md` | `.Values.env` range, `env_hints`, platform-set pass-through vars (wire only what the image consumes) |
| Kuiper annotations, labels, actions, connection, adopt, EC2 exposure | `concepts/labels-annotations.md` | plugin-author vs Kuiper-managed annotations, `plugin` label, Crossplane/EC2 keys |
| Virtual machines, KubeVirt, DataVolumes, VM console | `concepts/vm.md` | VirtualMachine shape, VirtualMachinePreference, DataVolumeTemplates, firmware/TPM, GPU device passthrough, kubevirt-console sidecar |
| Cloud instances, Crossplane, EC2, adopt | `concepts/crossplane.md` | CR-based workloads, providerConfig, expose/aws-remote-connection/use-private-dns, ExternalName Service + adopt |
| Connection brokers, external backends, no-pod workloads | `concepts/connection-brokers.md` | selector-less NodePort + EndpointSlice, port mapping, IPv4-only constraint |
| Service exposure, NodePort, LoadBalancer, non-HTTP workloads | `concepts/service-exposure.md` | Service types (ClusterIP/NodePort/LoadBalancer), nodePort strategies (auto/fixed/adjacent range), no-ingress workload shape |

Files are additive how-tos — the critical **rules** above and the reference tables below remain
authoritative. Where a concept file and a table disagree, the table wins.

---

## Plugin Authoring — Probe First

**Before writing chart code for a new plugin or any new feature, probe what the workload
actually needs.** The template is a deliberately generic baseline — no env vars, no probes, no
mounts, no GPU. The one built-in is the nginx auth sidecar (see "Ingress & nginx Sidecar"), which
every HTTP workload ships; any other sidecar is added per workload. Features are added per
workload, not pre-baked.

1. **ASK** — walk the probe checklist (`concepts/probing.md`): purpose/type, interface
   (web/API/desktop/headless), GPU, persistence, ingress protection (protected vs public),
   runtime quirks, env needs, image source, node targeting.
2. **SUGGEST** — the author may not know what their workload needs. Propose candidates from
   characteristics: Chromium/Electron → `/dev/shm` mount, ML/LLM/render → GPU, web app → auth,
   stateful data → storage, long-lived websockets / large uploads → sidecar timeouts and
   `client_max_body_size`. **Never add silently** — confirm each
   with the author.
3. **WIRE from concepts** — each confirmed need maps to its concept file; every field added to
   `templates/metadata.yaml` needs the matching key in `scripts/chart/values.yaml` (Rule 3).
4. **Add only what was confirmed** — the template baseline stays intact; features arrive as
   small, concept-backed additions.

---

## File Ownership Map

| File/Directory | Authored | Generated | Notes |
|----------------|----------|-----------|-------|
| `plugins/*/Chart.yaml` | ✓ | | Helm chart metadata |
| `plugins/*/terra.yaml` | ✓ | | Terra UI descriptor |
| `plugins/*/values.yaml` | ✓ | | Helm default values |
| `plugins/*/templates/*.yaml` | ✓ | | Helm templates (except packaged-scripts*) |
| `plugins/*/templates/packaged-scripts.yaml` | | ✓ | Generated by `make package` |
| `plugins/*/templates/packaged-scripts-cleanup.yaml` | | ✓ | Generated by `make package` |
| `plugins/*/scripts/` | ✓ | | Source scripts — edit these |
| `plugins/*/scripts/chart/` | ✓ | | Workload template Helm chart (workload plugins only) |

---

## Packaging Workflow

```
scripts/                                    ← edit these files
    └── entrypoint.sh
    └── chart/                              ← workload template embedded Helm chart
        └── templates/workload.yaml
            make package <plugin>
                ↓ tar --owner=0 ... -czf scripts.tar scripts/
                ↓ base64 -w 0 scripts.tar
                ↓ inject into ConfigMap YAML
templates/packaged-scripts.yaml             ← generated, committed to git
templates/packaged-scripts-cleanup.yaml     ← generated, committed to git
                ↓ ArgoCD syncs
ConfigMap in Genesis namespace              ← Genesis reads packaged_scripts.base64
                ↓ Genesis catalog API
Kuiper receives base64 chart string
                ↓ b64decode → tar extract → helm template
Workload manifests applied to cluster
```

---

## Workload Template — Full Data Flow

1. **Plugin install:** Terra creates an ArgoCD `Application` pointing at `plugins/<name>/`. ArgoCD syncs, creating:
   - `<release>-terra-metadata` ConfigMap — carries the `kuiper.juno-innovations.com/chart` label and `fields:` schema
   - `<release>-scripts-configmap` ConfigMap — carries `packaged_scripts.base64` (the base64 gzip tarball of `scripts/`)

2. **Workload schema (Genesis → Orion Admin):** Genesis lists all ConfigMaps in the Genesis namespace with
   label `kuiper.juno-innovations.com/chart` and shows each as a workload schema in Orion Admin.
   For each, it reads:
   - `data.fields` → the schema fields shown in the Orion Admin workload template form
   - `data.chart` → name of the scripts ConfigMap
   - `data.env_hints`, if present → suggested custom env vars for the auto-injected `env` field (this
     key exists in the ConfigMap for Genesis to consume; whether Genesis's UI currently reads and displays it is
     outside this repo's control — see the `env_hints` subsection above). In Hubble's launch **Advanced**
     dropdown, admin/Kuiper users see every hint; other users see only entries marked `expose: true`
   - Then fetches that scripts ConfigMap and reads `packaged_scripts.base64`

3. **Workload template (Orion Admin):** An admin creates a workload template from the schema and fills
   in its fields. The values are saved with the template; nothing is deployed yet.

4. **Workload launch (Hubble → Kuiper, Orion Workspaces):** A user launches the template from Hubble.
   Kuiper receives the base64 chart string, decodes it, extracts `scripts/chart/`, runs `helm template`
   with the template's values (plus any env vars the user adds from Hubble's **Advanced** dropdown),
   and applies the rendered manifests.

---

## `metadata.yaml` Anatomy — Workload Template

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: "{{ .Release.Name }}-terra-metadata"
  labels:
    # REQUIRED: lists this plugin as a workload schema in Orion Admin. Value must point to the scripts ConfigMap.
    kuiper.juno-innovations.com/chart: "{{ .Release.Name }}-scripts-configmap"
  annotations:
    # REQUIRED: workload category shown in Orion Admin (Genesis) and Orion Workspaces (Hubble).
    # Valid values: Application | Terminal | Workspace | Server | Virtual Machine
    juno-innovations.com/workload: "Application"
data:
  # REQUIRED: must match the label value above.
  chart: "{{ .Release.Name }}-scripts-configmap"
  # Optional: shown with the schema in Orion Admin.
  description: "Human-readable description"
  # REQUIRED: workload schema fields for the Orion Admin workload template form.
  # Each entry becomes a Helm value passed to scripts/chart/ by Kuiper at launch.
  fields: |
    - name: registry
      description: "Container registry"
      type: string
      required: true
      default: "docker.io"
      # Optional: collapsible form section — see "Field groups" in the Field Types Reference.
      group: Image Settings
    - name: repo
      description: "Image repository"
      type: string
      required: true
      group: Image Settings
    - name: gpu
      description: "Attach a GPU"
      type: boolean
      required: true
  # Optional: suggestions surfaced next to the auto-injected `env` field at workload-launch time.
  # See the `env_hints` subsection above.
  env_hints: |
    - name: EXAMPLE_VAR
      description: "What this variable does and when to set it"
      # Optional (default false): admin/Kuiper users always see every hint in Hubble's launch
      # Advanced dropdown; true also shows this one to all other users.
      expose: true
```

**The `juno-innovations.com/workload` annotation must also appear in `scripts/chart/templates/workload.yaml`**
on the StatefulSet metadata — this is how Hubble categorizes the running workload in its UI.

**Valid `juno-innovations.com/workload` values:**

| Value | Used for |
|-------|---------|
| `Application` | General GUI applications |
| `Terminal` | Shell / terminal workloads |
| `Workspace` | Full desktop or IDE environments |
| `Server` | Headless server workloads |
| `Virtual Machine` | KubeVirt VM workloads |

---

## `scripts/chart/values.yaml` — Standard Kuiper-Injected Keys

Kuiper always injects these keys when rendering the embedded chart. They must be present in
`scripts/chart/values.yaml` or Helm rendering will fail. Do not remove them from the scaffold.
`selector` is the one exception — a chart-declared convention key Kuiper does **not** inject
(see `concepts/affinity.md`); it stays because a dozen charts range it into `nodeAffinity`.

```yaml
# Kuiper-injected standard values — do not remove (selector: declared, not injected)
name: my-template
user:
group:
cpu: "1"
memory: "1Gi"
cpuLimit: null
memoryLimit: null
idx: 0
guid: 0
puid: 0
host:
pullSecret:
session:
volumeMounts: []
volumes: []
env: []        # populated at launch from the auto-injected `env` field
selector:
plugins: []
_kuiper:
```

User-facing fields from `metadata.yaml` are added below these standard keys. Every HTTP workload
also carries the nginx sidecar image fields — they are user-facing (declared in `metadata.yaml`
`fields:` and mirrored in the README launch-fields table), not Kuiper-injected:

```yaml
nginx_registry: "docker.io"
nginx_repo: "nginx"
nginx_tag: "1.30.7"   # or "1.30.7-alpine" — pinned; keep each plugin's existing variant on bumps
```

---

## `scripts/chart/templates/workload.yaml` — Required Conventions

The StatefulSet that Kuiper deploys must follow these conventions:

- **Ownership label** — use `kuiper.juno-innovations.com/kuiper-instance: "{{ .Values.name }}"` for the StatefulSet
  selector, pod template labels, and Service selector. Kuiper injects the same label into top-level resource
  metadata at launch (value = workload name), so it matches without extra labels. The pod template must declare
  the label itself — Kuiper's injection does not reach `spec.template.metadata.labels`.
- **`juno-innovations.com/workload` annotation** — must match `metadata.yaml` value
- **nginx sidecar (HTTP workloads)** — an `nginx` container next to the app, image
  `{{ .Values.nginx_registry }}/{{ .Values.nginx_repo }}:{{ .Values.nginx_tag }}`, with the
  `{{ .Values.name }}-nginx` ConfigMap mounted at `/etc/nginx/nginx.conf` (`subPath: nginx.conf`).
  See "Ingress & nginx Sidecar" below.
- **Conditional: plugin mounts** — when the workload consumes Helios plugin scripts, range over `.Values.plugins`
  (mounted at `/etc/helios/init.d/<name>/<file>`); see `plugins/helios/scripts/chart/templates/workstation.yaml`.
- **Conditional: env vars** — pass-through only: wire `JUNO_WORKSTATION`, `JUNO_WORKSPACE` (formerly
  `JUNO_PROJECT`, still set for backwards compatibility), `USER`, `HOME`, `PREFIX` **only when the
  upstream image is built to consume them** (check image docs before wiring; the template ships none by
  default — see "Plugin Authoring — Probe First"). Full table: `concepts/env.md`.

See `plugins/helios/scripts/chart/templates/workstation.yaml` for the full reference implementation.

---

## Ingress & nginx Sidecar — Required Conventions

HTTP workload templates do **not** depend on ingress-nginx. The Ingress is plain and
controller-agnostic; an nginx sidecar in the pod enforces the Hubble login and owns every
controller-specific behaviour. This works the same behind ingress-nginx, Traefik, or any other
controller. **The scaffold in `template/workload/` is the canonical implementation — copy from
it.** Existing plugins predate parts of this convention: some lack the slashless redirect or
`X-Forwarded-Proto`, and some still send `$scheme`. Cite them only for a specific extra:
`plugins/helios/` (HTTPS upstream, streaming), `plugins/n8n/` (rewrites, public webhook paths,
rate limiting), `plugins/vm-ephemeral/` (websocket timeouts, non-default port, sidecar in a
separate Deployment).

| File | Convention |
|------|------------|
| `scripts/chart/files/nginx/nginx.conf` | The sidecar config, templated with Helm values. `auth_request /auth` on every protected `location`, with `location = /auth` proxying to `http://hubble.{{ .Release.Namespace }}.svc.cluster.local:3000/api/auth-workstation/{{ .Values.name }}/`. Gate `auth_request` with `{{- if not .Values.publicAccess }}`. Proxies to the app on `127.0.0.1:<app port>` |
| `scripts/chart/templates/nginx.yaml` | ConfigMap `{{ .Values.name }}-nginx`. Key `nginx.conf: \|` (block scalar), followed on the **next line, at column 0**, by `{{ tpl (.Files.Get "files/nginx/nginx.conf") . \| indent 4 }}`. Copy `template/workload/scripts/chart/templates/nginx.yaml` rather than this cell |
| `scripts/chart/templates/workload.yaml` | `nginx` container (image from `nginx_registry`/`nginx_repo`/`nginx_tag`), `containerPort` = sidecar port, `resources.requests` `50m`/`64Mi`, ConfigMap mounted at `/etc/nginx/nginx.conf` via `subPath` |
| `scripts/chart/templates/service.yaml` | `port`/`targetPort` = the **sidecar** port, never the app port |
| `scripts/chart/templates/ingress.yaml` | `ingressClassName: nginx` (Kuiper ≥ 4.8.0 overwrites it with the launching namespace's IngressClass; `nginx` is the fallback). Backend = the sidecar port. **No `nginx.ingress.kubernetes.io/*` annotations and no `kubernetes.io/ingress.class` annotation**. Kuiper (`ingress-hide`/`ingress-extras`), cert-manager and external-dns annotations are fine |
| `scripts/chart/templates/network-policy.yaml` | `podSelector` on the `kuiper-instance` label; `ingress` allows **only the sidecar port** (no `from` — the sidecar does its own auth, so any controller namespace is accepted). The app port stays blocked. Egress is decided per plugin |
| `README.md` | "Access and authentication" paragraph under How It Works; `nginx_registry`/`nginx_repo`/`nginx_tag` rows in the launch-fields table; a Note that the app must not listen on the sidecar port |

**Sidecar port** — `8080` by default. If the app already listens on `8080`, pick the next free
port (`8081`, `8082`) and use it consistently in `listen`, `containerPort`, Service, Ingress
backend and NetworkPolicy.

**Everything controller-specific lives in `nginx.conf`** — proxy timeouts (long-lived
websockets), `client_max_body_size` (nginx defaults to 1m; use `0` for uploads),
`proxy_buffering off` for streaming, path rewrites, rate limits, CIDR allow lists. Never put them
back on the Ingress as annotations.

**Standard `location` blocks:**
- Slashless redirect — `location = /<path>` with `absolute_redirect off; return 301 $uri/;`
  (an absolute redirect would leak the sidecar's `http://…:8080`).
- Main location — `auth_request /auth;`, `proxy_http_version 1.1`, `Upgrade`/`Connection
  "upgrade"` headers for websockets, `Host`, `X-Real-IP`, `X-Forwarded-For`, and
  `X-Forwarded-Proto $http_x_forwarded_proto` (`$scheme` inside the sidecar is always `http`).
- `location = /auth` — `internal;`, `proxy_pass_request_body off;`,
  `proxy_set_header Content-Length "";`, `proxy_set_header X-Original-URI $request_uri;`.

**Unauthenticated modes skip the sidecar.** Where a workload offers an explicitly
unauthenticated mode (runtime templates' `network_mode: ingress-noauth`, custom `domain` routes),
the Ingress and Service may route straight to the app port and the NetworkPolicy allows that
port instead. `publicAccess` keeps the sidecar and only drops `auth_request`.

---

## `terra.yaml` Top-Level Properties

| Property | Required | Description |
|----------|----------|-------------|
| `resource_id` | yes | Unique identifier for the plugin (used by Terra internally) |
| `name` | yes | Display name shown in Orion Apps |
| `icon` | yes | Icon URL or identifier shown in Orion Apps |
| `description` | yes | Short description shown in Orion Apps |
| `category` | yes | Category grouping in Orion Apps |
| `tags` | yes | List of tags. Include `cluster-level` for cluster-level plugins. Include `workload` **only** for workload template plugins — it drives the Orion Apps workloads filter |
| `fields` | yes | List of install-time field definitions (can be empty `[]`) |
| `editable` | no | `true` \| `false` — allows users to edit field values after install. Default: `false` |
| `compatibility` | no | Pip-style platform version constraint string. Terra blocks install if not met. Example: `genesis-deployment>=3.0.2,orion-deployment>=3.1.0` |

---

## Kuiper Annotations Reference

Annotations are set on Kubernetes resources inside `scripts/chart/templates/` to control how Kuiper
manages the workload. All keys use the `kuiper.juno-innovations.com/` prefix unless noted.

**These annotations only apply to workload template plugins.** Namespaced and cluster-level plugins
are synced directly by ArgoCD and never pass through Kuiper — annotations have no effect there.

For the plugin-author view with per-annotation usage examples (and the one `kuiper-instance`
exception on pod templates), see `concepts/labels-annotations.md`.

### Ingress Path Convention

Workload ingress paths start with the release namespace; a plugin may add its own segment
after it:

```yaml
- path: "/{{ .Release.Namespace }}/{{ .Values.name }}/"   # no segment (template default)
- path: "/{{ .Release.Namespace }}/<segment>/{{ .Values.name }}/"   # optional plugin segment
```

The template starts with **no segment**. Many catalog workload charts add one — the heritage
segment is `polaris` (web-ide, proxmox, helios, boinc, jupyter-notebook, lsio-webtop,
runtime-python/go/js/cpp); other charts choose their own (gitea → `/gitea/`, k9s → `/k9s/`).
End-to-end routing, sidecar auth, endpoint visibility, and the no-rewrite gotcha:
`concepts/ingress.md`.

The rule nginx actually enforces is that **host + path must be unique cluster-wide** — object names are
namespaced, routing rules are not. So two environments sharing a hostname that both render
`/<namespace>/<name>/` (or `/polaris/<name>/`) collide, and the second to launch is rejected by the
ingress admission webhook.

An environment given its own hostname (`<env>.example.com`) satisfies uniqueness through the host alone
and does not strictly need the namespace segment. Include it anyway: this catalog is installed into many
deployments, and a plugin author cannot know whether a given environment gets its own DNS or shares one.
The namespaced segment is harmless where it is redundant and required where it is not.

The Ingress never rewrites the path, so the sidecar receives the full URL. Unless the sidecar's
`nginx.conf` deliberately rewrites it (n8n strips the prefix with `rewrite … break`), the app
receives it too, and **every in-container reference must match the ingress path exactly**:

| Where | Example |
|-------|---------|
| `PREFIX` env | `value: "/{{ .Release.Namespace }}/{{ .Values.name }}/"` |
| nginx sidecar | `location /{{ .Release.Namespace }}/{{ .Values.name }}/ { … }` |
| App base-url flags | `--baseURL`, `--ServerApp.base_url`, `ROOT_URL` |
| Gateway API | `HTTPRoute` `URLRewrite` value |

If the chart renders a segment (`/ns/<segment>/<name>/`), every reference carries it too.

Changing the ingress alone routes the request to the pod, which then 404s because it is still serving at
the old path — it fails *after* appearing to work.

`ingress-hide` matches by **exact string** against the rendered path, so hide values must be the full
namespaced path, not a bare sub-path. `ingress-extras` matches by prefix and appends the remainder.

### Ingress Authentication

**Workload templates** — authenticate via Hubble **inside the pod**, using the nginx sidecar's
`auth_request` (see "Ingress & nginx Sidecar"). The Ingress carries no auth annotations:
```nginx
location /{{ .Release.Namespace }}/{{ .Values.name }}/ {
  {{- if not .Values.publicAccess }}
  auth_request /auth;
  {{- end }}
  proxy_pass http://127.0.0.1:{{ .Values.port }};
}
location = /auth {
  internal;
  proxy_pass http://hubble.{{ .Release.Namespace }}.svc.cluster.local:3000/api/auth-workstation/{{ .Values.name }}/;
  proxy_pass_request_body off;
  proxy_set_header Content-Length "";
  proxy_set_header X-Original-URI $request_uri;
}
```

**Namespaced / cluster-level plugins** — authenticate via Genesis with ingress-nginx annotations.
These plugins are not part of the sidecar migration:
```yaml
nginx.ingress.kubernetes.io/auth-url: "http://genesis.{{ .Release.Namespace }}.svc.cluster.local:3000/api/auth-service/{{ .Release.Name }}/"
nginx.ingress.kubernetes.io/auth-signin: /unauthorized/
```

**Custom domain routes cannot use either gate.** The platform session cookie is scoped to the
platform host and the browser never sends it to another domain, so an auth subrequest (sidecar
`auth_request` or `auth-url`) on a custom domain rejects every caller, authenticated or not. Any route a plugin publishes on its own
hostname is therefore outside the platform gate by construction. Plugins must make that exposure
explicit rather than silent: only honour a domain from a state that already declares itself
unauthenticated (the runtime templates require `network_mode: ingress-noauth`), or rely on the
application's own login (n8n), or put basic auth or a CIDR allow list in front (domain-route).

### Plugin-Author Annotations

These are set by plugin authors in their Helm chart templates.

#### General

| Annotation | Applies To | Value Format | Description |
|------------|-----------|--------------|-------------|
| `kuiper.juno-innovations.com/actions` | any resource | comma-separated action names | Whitelist of callable actions on a resource (e.g. `restart,stop,scale`). Only listed actions are callable via the Kuiper API. |
| `kuiper.juno-innovations.com/connection` | any resource | `key=value,key=value` | Connection details surfaced as endpoint metadata in the Hubble UI (e.g. `username=admin,port=5900`). |
| `kuiper.juno-innovations.com/adopt-<name>` | any resource | Kubernetes Kind (e.g. `Service`) | Adopts a deterministically-named resource created **outside** the chart into the workload. The suffix `<name>` is the resource name; value is its Kind. Kuiper patches the ownership label onto it so it is tracked and cleaned up with the workload. Canonical use: adopting the ExternalName Service Kuiper creates post-launch for an EC2 instance. |
| `kuiper.juno-innovations.com/plugin` (label) | ConfigMap | `"true"` | Marks a ConfigMap as plugin scripts (e.g. a Helios init script). Kuiper discovers labeled ConfigMaps and makes them available to workloads via the `plugins:` value that workstation charts range over (mounted at `/etc/helios/init.d/<name>/<file>`). See `plugins/helios-auto-shutdown/templates/wave-1/plugin.yaml` for a canonical example. |

#### Ingress

| Annotation | Applies To | Value Format | Description |
|------------|-----------|--------------|-------------|
| `kuiper.juno-innovations.com/ingress-hide` | Ingress | comma-separated URL paths | Hides listed paths from the endpoint list in Hubble (e.g. `/admin,/metrics`). |
| `kuiper.juno-innovations.com/ingress-extras` | Ingress | comma-separated sub-paths | Appends extra sub-paths to existing ingress endpoints in Hubble without adding new Ingress rules. |

#### Crossplane / EC2

| Annotation | Applies To | Value Format | Description |
|------------|-----------|--------------|-------------|
| `kuiper.juno-innovations.com/expose` | Crossplane EC2 Instance | comma-separated port numbers | Kuiper auto-creates a Kubernetes ExternalName Service exposing these ports once EC2 DNS is available. |
| `kuiper.juno-innovations.com/aws-remote-connection` | Crossplane EC2 Instance | `"true"` | Triggers Kuiper to compute and write the `connection` annotation once EC2 DNS is available. |
| `kuiper.juno-innovations.com/use-private-dns` | Crossplane EC2 Instance | `"true"` | Use the private address instead of the public DNS name: `privateDnsName` for the ExternalName Service, and the private IP for the connection annotation. |
| `kuiper.juno-innovations.com/aws-load-balancer` | Crossplane EC2 Instance | `"true"` | Kuiper creates a `LoadBalancer` Service plus an EndpointSlice pointing at the instance's private IP, copying the Instance's `service.beta.kubernetes.io/*` annotations onto it. The connection annotation uses the LB address. See `concepts/crossplane.md`. |

---

### Kuiper-Managed Annotations (do not set)

These are written by Kuiper itself at runtime. Do not set them in your Helm charts.

| Annotation | Description |
|------------|-------------|
| `kuiper.juno-innovations.com/kuiper-instance` | Primary ownership label injected onto every resource at launch. Used as the label selector for all discovery and deletion. |
| `kuiper.juno-innovations.com/hidden` | Marks internal Kuiper ConfigMaps as hidden from API responses. |
| `kuiper.juno-innovations.com/delete-protection` | Set by Kuiper on resources it wants to orphan rather than delete on workload shutdown. |
| `kuiper.juno-innovations.com/container-path` | Mount target path inside the container. Set by Kuiper on PVCs it manages. |
| `kuiper.juno-innovations.com/sub-path` | Sub-directory within a PVC to mount. Set by Kuiper on PVCs it manages. |
| `kuiper.juno-innovations.com/mount-access` | JSON array of Juno usernames or group names permitted to use a mount. Set by Kuiper. |
| `kuiper.juno-innovations.com/service-provisioned` | Idempotency flag — ExternalName Service for EC2 instance already created. |
| `kuiper.juno-innovations.com/connection-provisioned` | Idempotency flag — connection annotation for EC2 instance already written. |
| `kuiper.juno-innovations.com/user-created-datavolume` | Written on DataVolume clones. Used as the label selector for the `dataVolume` field type in Orion Admin. |
| `juno-innovations.com/kuiper-instance` | **Deprecated.** Legacy ownership label. Migrated to the `kuiper.juno-innovations.com/` prefix automatically on first read. |

---

## Field Types Reference

### `terra.yaml` fields (install-time, Orion Apps install form)

| Type | Description | Extra keys |
|------|-------------|------------|
| `string` | Text input | `default` |
| `int` | Integer input | `default` |
| `boolean` | True/False toggle | `default` |
| `select` | Single-choice dropdown | `options: [...]` |
| `multi` | Multi-choice select | `options: [...]` |
| `shared-volume` | Picker for the workspace's shared (RWX) Orion Admin mounts; value carries `name`, `sub_path`, `container_path`. **Namespaced plugins only** | — |
| `exclusive-volume` | Picker for the workspace's exclusive (RWO, existing PV) Orion Admin mounts; value carries `name`. **Namespaced plugins only** | — |

Cluster-level plugins can't mount workspace PVCs; they take a `string` StorageClass field and create
their own PVC instead (`concepts/storage.md` A3).

### Workload schema fields (`metadata.yaml`, Orion Admin workload template form)

All types above except `shared-volume` / `exclusive-volume`, plus:

| Type | Description | Extra keys |
|------|-------------|------------|
| `env` | Environment variable input — auto-injected for all schemas; set on the workload template in Orion Admin, plus any the launching user adds from Hubble's **Advanced** dropdown | — |
| `multi-line` | Multi-line text input | — |
| `list` | Repeatable group of sub-fields. **Cannot nest a `list` inside a `list`.** | `fields: [...]` |
| `k8sPriority` | K8s PriorityClass picker — queries cluster for available classes | — |
| `k8sStorageClass` | K8s StorageClass picker — queries cluster for available classes | — |
| `k8sIngressClass` | K8s IngressClass picker — queries cluster for available classes | — |
| `k8sServiceAccount` | K8s ServiceAccount picker — queries cluster, returns namespace-mapped dict | — |
| `dataVolume` | KubeVirt DataVolume picker — only returns DVs with label `kuiper.juno-innovations.com/user-created-datavolume` | — |

### Field groups (`terra.yaml` and workload schema fields)

Any field in either file may carry an optional `group: <name>` key. The form renders each group as a
collapsible section; ungrouped fields are shown above the groups. A group is collapsed by default when
all its required fields have a value (defaults count) and expanded when one is empty. `group` is
layout only — the field `name` is still the Helm value key, so regrouping never touches `values.yaml`.

| Group | Fields |
|-------|--------|
| `Image Settings` | App image fields (`registry`, `repo`, `tag`) — no plugin-name prefix |
| `Ingress` | nginx sidecar image fields (`nginx_registry`, `nginx_repo`, `nginx_tag`) |
| `Storage Settings` | Storage class, size and mount fields |

- A group needs **2+ fields** — a lone field stays ungrouped.
- Leave per-launch decisions (project URLs, account keys, `gpu`) ungrouped so they stay at the top.
- Spell a group identically on every field in it.

Genesis renders `group` on workload schema fields from Genesis 6.3.0 / Orion 4.11.0; the Orion Apps
install form applies the same rules to `terra.yaml` fields. Full reference: `docs/plugin-fields.md#field-groups`.

---

## Make Targets Reference

| Target | Usage | Description |
|--------|-------|-------------|
| `make new-plugin` | interactive | Create a new plugin with type-aware scaffolding |
| `make package <name>` | `make package ollama` | Repackage scripts/ into ConfigMap YAML |
| `make verify` | `make verify` | Check all plugins have up-to-date packages (CI) |
| `make check-size <name>` | `make check-size helios` | Check packaged size vs 1MiB limit |
| `make watch <name>` | `make watch helios` | Auto-repackage on scripts/ changes (dev) |
| `make test <name>` | `make test ollama` | Deploy to local Kind cluster via ArgoCD |
| `make test-plugin <name>` | `make test-plugin helios` | TDK workflow: deploy to live cluster |
| `make test-catalog` | `make test-catalog` | TDK workflow: test full catalog |
| `make deploy` | `make deploy` | Deploy changed plugins to live cluster |
| `make lint` | `make lint` | Helm lint all plugins |
| `make docs` | `make docs` | Serve docs site locally |
| `make down` | `make down` | Destroy local Kind cluster |

---

## Common Mistakes

| Mistake | Symptom | Fix |
|---------|---------|-----|
| Forgot `make package` after editing `scripts/` | Old behavior in cluster; no error | `make package <plugin>` |
| `make verify` failing in CI | CI fails with stale package list | `make package` each listed plugin |
| `fields:` name doesn't match `values.yaml` key | Workload launch fails with Helm error | Align field `name:` with values.yaml key |
| Missing `kuiper.juno-innovations.com/chart` label | Schema not listed in Orion Admin | Add label to `templates/metadata.yaml` |
| Missing `juno-innovations.com/workload` annotation | Not categorized in Orion Admin or Orion Workspaces | Add annotation to both `metadata.yaml` and `workload.yaml` |
| No `volumes` / `volumeMounts` loop in the workload pod spec | Workload launches but Orion Admin shared mounts (e.g. `/apps`) are missing | Add the loop (`concepts/storage.md` B1) |
| Scripts directory exceeds 1MiB | ArgoCD sync fails silently | `make check-size`, trim `scripts/` |
| Hand-editing `packaged-scripts.yaml` | Overwritten next `make package` | Edit `scripts/` instead, then repackage |
| `env_hints` entry duplicates a platform-set var | Misleading docs — the suggested var is silently shadowed by the platform-set one | Check `concepts/env.md`'s platform-set var table before adding to `metadata.yaml` |
| `env_hints` in `metadata.yaml` and `README.md` fall out of sync | Docs disagree with what Genesis actually suggests | Keep both lists identical; update together |
| `expose: true` on a privilege/infrastructure var (e.g. `SUDO`) | Every non-admin user can set it from Hubble's Advanced dropdown at launch | Expose only per-user session vars; admin/Kuiper users already see every hint |
| Ingress path omits `{{ .Release.Namespace }}` | Passes in a single-environment cluster; once a second environment shares the hostname, launches fail with an admission-webhook 400 (`host … and path … is already defined in ingress <ns>/<name>`) part-way through, leaving a partial workload to clean up | Prefix the path with `/{{ .Release.Namespace }}/` (see Ingress Path Convention) |
| Ingress path changed without updating the in-container path | nginx routes to the pod correctly, then the app 404s or serves a page whose assets all 404 — fails *after* looking like it worked | Update `PREFIX`, nginx `location`/`rewrite`/`sub_filter`, `--baseURL`/`ROOT_URL`/`base_url` and `HTTPRoute` rewrites in the same pass |
| Required podAffinity/podAntiAffinity in a small cluster | Pods unschedulable — stranded at launch | Use `preferred` unless correctness requires `required` |
| `nginx.ingress.kubernetes.io/*` annotations on a workload Ingress (auth, timeouts, body size) | Works on ingress-nginx, silently ignored on Traefik and other controllers — auth or timeouts disappear | Move the behaviour into the sidecar's `nginx.conf` (`auth_request`, `proxy_read_timeout`, `client_max_body_size`) |
| Service or Ingress backend points at the app port instead of the sidecar port | Requests bypass the sidecar — no Hubble login check; the NetworkPolicy then blocks them, so the workload looks down | Target the sidecar port in Service, Ingress backend and NetworkPolicy |
| App listens on the sidecar port (e.g. both on `8080`) | One container fails to bind and crash-loops | Move the sidecar to `8081`/`8082` and update every reference |
| Absolute redirect from the sidecar | Browser is sent to `http://<pod>:8080/...` | `absolute_redirect off;` on the slashless-redirect location |
| `$scheme` used for `X-Forwarded-Proto` in the sidecar | App thinks it is served over HTTP — mixed-content or redirect loops behind TLS | `proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;` |

---

## Known Quirks

- `plugins/helios/` and `plugins/vm-ephemeral/` are missing the `juno-innovations.com/workload`
  annotation on their `templates/metadata.yaml`. They function as workload templates but will not be
  categorized correctly in Hubble. This is a known gap from before the annotation convention was established.

- `make verify` was disabled in earlier versions of this repo (`echo "Verify is disabled"`). It is now
  re-enabled with full stale-package detection. CI runs it on every push to `plugins/**`.

- The `packaged-scripts-template.yaml` and `packaged-scripts-template-cleanup.yaml` files in `template/`
  are the base templates used by `make package`. Do not modify them unless changing the bootstrap script behavior
  for all plugins.

---

## Adding a New Plugin — Checklist

1. **Probe the workload first** — ASK/SUGGEST what it needs (`concepts/probing.md`), confirm the feature set with the author, then `make new-plugin` with the confirmed needs in hand
2. Edit `terra.yaml` — set `name`, `description`, `category`, `icon`, `fields`
3. Edit `Chart.yaml` — bump version if needed
4. **Namespaced:** add your Kubernetes objects to `templates/resources.yaml` (any valid K8s manifests)
5. **Cluster-level:** add your Kubernetes objects to `templates/resources.yaml` (ArgoCD `Application` delegating to upstream chart is a common pattern)
6. **Workload template:**
   - Edit `terra.yaml` — add `workload` to `tags` so the plugin appears in the Orion Apps workloads filter
   - Edit `templates/metadata.yaml` — set `description`, tune `fields:`
   - Edit `scripts/chart/values.yaml` — ensure all field names are present as keys
   - Edit `scripts/chart/templates/workload.yaml` — set correct image, app port, probes; set `juno-innovations.com/workload` annotation to match `metadata.yaml`. Keep the scaffold's `nginx` sidecar container for any HTTP workload
   - **Non-HTTP only** (game server, raw TCP/UDP, no web UI): remove `ingress.yaml`, `nginx.yaml`, `files/nginx/`, the `nginx` container and the `nginx_*` fields, and retarget `service.yaml` and `network-policy.yaml` at the app's ports. The scaffold NetworkPolicy admits only TCP 8080 and silently drops everything else. **HTTP + non-HTTP:** keep the sidecar and add the extra ports to the NetworkPolicy. See `concepts/service-exposure.md`
   - Edit `scripts/chart/files/nginx/nginx.conf` — set the `location` paths to match the ingress path, `proxy_pass` to the app port, and add any timeouts, body size or rewrites the app needs (see "Ingress & nginx Sidecar")
   - Edit `scripts/chart/templates/ingress.yaml` — keep it plain (`ingressClassName: nginx`, no `nginx.ingress.kubernetes.io/*` annotations), backend = the sidecar port, path
     `/{{ .Release.Namespace }}/{{ .Values.name }}/` or `/{{ .Release.Namespace }}/<segment>/{{ .Values.name }}/` (see Ingress Path Convention)
   - Check `scripts/chart/templates/service.yaml` and `network-policy.yaml` target the sidecar port (`8080` unless the app needs it), plus any non-HTTP container ports the workload exposes, each with its protocol
   - Make every in-container reference to that path match it exactly — `PREFIX`, nginx sidecar `location`/`rewrite`/`sub_filter`, `--baseURL`/`ROOT_URL`/`base_url`, `HTTPRoute` rewrites. The ingress does not rewrite the path away
   - In `README.md`, keep the "Access and authentication" paragraph and the `nginx_*` launch-field rows
   - If `workload.yaml` ranges over `.Values.env`, edit `templates/metadata.yaml`'s `env_hints:` key (or set it to `|` + `[]`)
     and mirror it in `README.md` under `### Custom Environment Variables` — see the `env_hints` guidance above
7. **Run the best-practices check** — required before packaging/verifying: baseline + per-feature quality + your type's minimums (`concepts/best-practices.md` review checklist). The check is **advisory** — it states issues and makes recommendations, blocks nothing, and the author makes the final decision
8. `make package <plugin-name>` — **required** for any plugin with a `scripts/` directory
9. `make check-size <plugin-name>` — verify under 1MiB
10. `make verify` — confirm nothing is stale
11. `make test <plugin-name>` or `make test-plugin <plugin-name>` — deploy and test
12. Commit both `scripts/` changes AND the updated `templates/packaged-scripts*.yaml` files

---

## Documentation Reference

Human-readable docs live in `docs/`. Key pages for workload template authors:

| File | Contents |
|------|----------|
| `docs/workload-templates.md` | Overview — what workload templates are, full data flow diagram, directory structure, `metadata.yaml` anatomy, `values.yaml` matching, `workload.yaml` conventions, packaging, authoring checklist, common mistakes |
| `docs/workload-configuration.md` | Configuration reference — field types (links to `plugin-fields.md`), ingress authentication patterns, full Kuiper annotations reference with per-annotation examples, quick-reference table |
| `docs/workload-guides.md` | Annotated examples — `simple-app` (StatefulSet + Service + Ingress with all plugin-author annotations) and `ec2-workstation` (Crossplane EC2 + `adopt` pattern) |
| `docs/plugin-fields.md` | Full field type reference for both `terra.yaml` (install-time, Orion Apps) and workload schema (`metadata.yaml`, Orion Admin workload template form) fields |
| `docs/plugin-types.md` | Plugin type comparison, decision tree, identifying markers |
| `docs/workflow.md` | Contributor workflow — branching, CI, deploy process |
| `docs/advanced.md` | Packaging internals — how `make package` works, ConfigMap bootstrap |
