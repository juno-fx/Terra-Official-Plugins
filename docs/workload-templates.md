# Overview

Workload templates are the most complex plugin type. This page covers the complete system — what they are,
how the data flows from plugin through the platform to a running workload, and how to author them correctly.

---

## What Is a Workload Template?

A workload template is a plugin that defines a **reusable workload schema** for the Juno platform.

- **At install time:** Terra installs it as an ArgoCD Application into the Genesis namespace (`argocd` by default). No running
  workload is created. What gets created is a pair of ConfigMaps.
- **At authoring time:** An admin opens
  [Orion Admin](https://docs.juno-innovations.com/Orion-Documentation/latest/genesis/intro/), creates a
  **workload template** from the schema and fills in its fields. The values are saved with the
  template. Workloads are not launched from Orion Admin.
- **At launch time:** A user opens their workspace in
  [Orion Workspaces](https://docs.juno-innovations.com/Orion-Documentation/latest/hubble/intro/) and
  launches the template. Hubble, the Orion Workspaces frontend, sends the request to Kuiper, the
  backend, which renders the embedded Helm chart with the template's values and applies the resulting
  manifests to the cluster. The user then connects to the running workload from Hubble.

The key insight: **the plugin ships a Helm chart inside a ConfigMap**. Genesis reads the schema from it
for Orion Admin. Kuiper renders it on demand when a workload is launched.

---

## Full Data Flow

```mermaid
flowchart TD
    subgraph AUTHOR["Plugin Author"]
        A["plugins/my-template/scripts/chart/"]
        B["plugins/my-template/templates/metadata.yaml"]
    end

    subgraph PACKAGE["Packaging  —  make package"]
        C["tar -czf scripts.tar scripts/\nbase64 encode"]
        D["templates/packaged-scripts.yaml\n(generated — do not edit)"]
    end

    subgraph INSTALL["Install Time  —  Terra + ArgoCD"]
        E["&lt;release&gt;-terra-metadata ConfigMap\n(fields:, description:, kuiper label)"]
        F["&lt;release&gt;-scripts-configmap ConfigMap\n(packaged_scripts.base64)"]
    end

    subgraph CATALOG["Authoring  —  Orion Admin (Genesis)"]
        G["Lists ConfigMaps with\nkuiper.juno-innovations.com/chart label"]
        H["Admin creates a workload template:\nfields: → template form, values saved with it\npackaged_scripts.base64 → stored chart"]
    end

    subgraph LAUNCH["Launch Time  —  Orion Workspaces (Hubble → Kuiper)"]
        I["User launches the template from Hubble\nKuiper receives the template's values and chart"]
        J["b64decode → tar extract → scripts/chart/"]
        K["helm template scripts/chart/ -f template-values.yaml"]
        L["kubectl apply rendered manifests"]
    end

    A --> C
    B --> INSTALL
    C --> D
    D --> F
    B --> E
    E --> G
    F --> G
    G --> H
    H --> I
    I --> J
    J --> K
    K --> L
```

---

## Directory Structure

```
scripts/
├── entrypoint.sh              # Required for packaging; not executed at launch
└── chart/
    ├── Chart.yaml
    ├── values.yaml            # All field names from metadata.yaml must exist here
    ├── files/
    │   └── nginx/nginx.conf   # nginx sidecar config — Hubble auth, proxy, timeouts
    └── templates/
        ├── workload.yaml        # Primary workload resource (StatefulSet by convention; Crossplane plugins use xr.yaml) — app + nginx sidecar
        ├── nginx.yaml           # Renders files/nginx/nginx.conf into a ConfigMap
        ├── service.yaml         # ClusterIP Service → sidecar port
        ├── ingress.yaml         # Plain, controller-agnostic Ingress → Service
        └── network-policy.yaml  # Admits traffic on the sidecar port only
```

HTTP workloads authenticate through the nginx sidecar rather than ingress-controller annotations.
See [Ingress Authentication](workload-configuration.md#ingress-authentication) for the full pattern.

---

## `templates/metadata.yaml`

This ConfigMap does two jobs:

**1. Discovery** the `kuiper.juno-innovations.com/chart` label tells Genesis to list this plugin as a
workload schema in Orion Admin.

**2. Schema** the `data.fields:` block defines the form an admin fills in when creating a workload
template from the schema in Orion Admin. The values are saved with the template, and when the template
is launched from Orion Workspaces, Kuiper passes every field to `scripts/chart/` as a Helm value.

```yaml linenums="1" title="templates/metadata.yaml"
apiVersion: v1
kind: ConfigMap
metadata:
  name: "{{ .Release.Name }}-terra-metadata"
  labels:
    # REQUIRED: lists this plugin as a workload schema in Orion Admin.
    # Value MUST point to this plugin's scripts ConfigMap.
    kuiper.juno-innovations.com/chart: "{{ .Release.Name }}-scripts-configmap"
  annotations:
    # REQUIRED: workload category in Orion Admin and in Orion Workspaces.
    # Value can be any string.
    #   - This copy (metadata.yaml) is read by Genesis to categorize the schema in Orion Admin.
    #   - A matching copy on the StatefulSet in scripts/chart/templates/ is read by Hubble
    #     to categorize the running workload in Orion Workspaces.
    juno-innovations.com/workload: "Application"
data:
  # REQUIRED: must exactly match the label value above.
  chart: "{{ .Release.Name }}-scripts-configmap"
  # Optional: shown in Orion Admin.
  description: "My workload description"
  # REQUIRED: schema for the Orion Admin workload template form.
  # Every name: here must exist as a key in scripts/chart/values.yaml.
  fields: |
    - name: icon
      default: "https://example.com/icon.png"
    # Optional group: renders related fields as one collapsible section (see Field Groups below)
    - name: registry
      description: "Container registry"
      type: string
      required: true
      default: "docker.io"
      group: Image Settings
    - name: repo
      description: "Image repository"
      type: string
      required: true
      group: Image Settings
    - name: tag
      description: "Image tag"
      type: string
      required: true
      default: "latest"
      group: Image Settings
    - name: gpu
      description: "Attach a GPU"
      type: boolean
      required: true
    # nginx sidecar image: user-facing on every HTTP workload
    - name: nginx_registry
      description: "Registry to pull the nginx sidecar image from"
      type: string
      required: true
      default: "docker.io"
      group: Ingress
    - name: nginx_repo
      description: "Repository to pull the nginx sidecar image from"
      type: string
      required: true
      default: "nginx"
      group: Ingress
    - name: nginx_tag
      description: "Tag to pull the nginx sidecar image from"
      type: string
      required: true
      default: "1.30.7-alpine"
      group: Ingress
  # Optional: suggested custom environment variables, offered at launch in Orion Workspaces.
  env_hints: |
    - name: EXAMPLE_VAR
      description: "What this variable does and when to set it"
      expose: true
```

### Field Groups

Add a `group` key to a field to put it in a collapsible section of the Orion Admin workload template form. Ungrouped fields
are shown above the groups. A group starts collapsed when all its required fields have a value
(defaults count) and expanded when one is empty. In the example above, `Image Settings` starts expanded
because `repo` has no default, and `Ingress` starts collapsed.

Use the catalog's group names (`Image Settings`, `Ingress`, `Storage Settings`) and give each group at
least two fields. Full rules: [Field Groups](plugin-fields.md#field-groups).

### `env_hints` — Suggested Environment Variables

If your chart ranges over `.Values.env` (the auto-injected [`env` field](plugin-fields.md)), use
`data.env_hints` to list the handful of custom environment variables users of the upstream image
commonly set. Like `fields:`, it is a string block scalar holding a YAML list. If the image has no
well-known custom variables, set it to an empty list:

```yaml
  env_hints: |
    []
```

Each entry supports:

| Key           | Required | Description                                                         |
|---------------|----------|---------------------------------------------------------------------|
| `name`        | yes      | Environment variable name                                           |
| `description` | yes      | What the variable does and when to set it                           |
| `expose`      | no       | `true` / `false` (default `false`) — who is offered the hint, below |

Hints appear in the **Advanced** dropdown when launching the workload in Orion Workspaces:

| Launching user      | Sees                             |
|---------------------|----------------------------------|
| Admin / Kuiper user | Every `env_hints` entry          |
| Any other user      | Only entries with `expose: true` |

Expose only variables an individual user would reasonably set for their own session. Helios, for
example, exposes `PASSWORD` (the user's terminal session password) but leaves `SUDO` and
`REMOTE_PROTOCOL` unexposed so only admin/Kuiper users are offered them:

```yaml linenums="1" title="plugins/helios/templates/metadata.yaml (excerpt)"
  env_hints: |
    - name: PASSWORD
      description: Password set for the users terminal session.
      expose: true
    - name: SUDO
      description: Grants the user sudo access on the container ("true" or "1").
```

!!! warning "Don't list platform-set variables"
    Never list a variable the platform already sets (`JUNO_*`, `USER`, `HOME`, `UID`, `GID`, `PREFIX`).

Mirror the list in the plugin `README.md` under `### Custom Environment Variables`, and note exposed
entries as available to all users at launch.

### `juno-innovations.com/workload` Annotation Values

The values in the table below are the conventional categories used in the Juno platform, but **this
annotation accepts any string**. The value in `metadata.yaml` is read by Genesis to categorize the
schema in Orion Admin. The matching value in `scripts/chart/templates/` is read by Hubble to label the
running workload in Orion Workspaces.

| Value             | Conventional use                 |
|-------------------|----------------------------------|
| `Application`     | General GUI applications         |
| `Terminal`        | Shell / terminal workloads       |
| `Workspace`       | Full desktop or IDE environments |
| `Server`          | Headless server workloads        |
| `Virtual Machine` | KubeVirt VM workloads            |

These are examples — not an exhaustive list. Custom values are valid.

!!! warning "Set this annotation in two places"
    The `juno-innovations.com/workload` annotation must appear in both:

    1. `templates/metadata.yaml` — Genesis uses it to categorize the schema in Orion Admin
    2. `scripts/chart/templates/workload.yaml` on the StatefulSet — Hubble uses it to display
       the running workload type in Orion Workspaces

---

## `scripts/chart/values.yaml`

Every field `name:` in `metadata.yaml` must exist as a key in `scripts/chart/values.yaml`.
Kuiper passes the template's values to Helm as `--set key=value`. If a key is missing from `values.yaml`,
Helm rendering fails silently at workload launch time.

```yaml linenums="1" title="scripts/chart/values.yaml"
# Kuiper-injected standard values — do not remove these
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
env: []
selector:
plugins: []
_kuiper:

# User-facing fields from metadata.yaml — must all be present
icon: ""
registry: docker.io
repo: my-image
tag: latest
port: 3000            # app port — must not be the sidecar port (8080)
publicAccess: false
# nginx sidecar image — pinned; keep the plugin's Debian/Alpine variant on bumps
nginx_registry: "docker.io"
nginx_repo: "nginx"
nginx_tag: "1.30.7-alpine"
```

### Kuiper-Injected Standard Values Reference

| Key                        | Description                                                                                                                                                                                                              |
|----------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `name`                     | Unique name for this workload instance                                                                                                                                                                                   |
| `user`                     | Username of the Juno user who launched the workload                                                                                                                                                                      |
| `group`                    | Primary group of that user                                                                                                                                                                                               |
| `cpu` / `memory`           | Resource requests set on the workload template in Orion Admin                                                                                                                                                            |
| `cpuLimit` / `memoryLimit` | Resource limits; `null` means no limit applied                                                                                                                                                                           |
| `idx`                      | Instance index for multi-instance workloads                                                                                                                                                                              |
| `guid` / `puid`            | Group ID / user ID of the launching user                                                                                                                                                                                 |
| `host`                     | Hostname assigned to this workload at launch time — the same hostname registered with Hubble. Use this to construct the ingress `host:` rule and to pass the base URL into the container (e.g. via the `PREFIX` env var) |
| `session`                  | Unique session token for this workload instance                                                                                                                                                                          |
| `pullSecret`               | Image pull secret name if configured in the cluster                                                                                                                                                                      |
| `volumeMounts` / `volumes` | The workspace's shared Orion Admin mounts, as ready-made pod-spec entries. The chart must add them to its pod or the workload gets no shared storage. See [Storage](#storage)                                             |
| `env`                      | Environment variables set on the workload template in Orion Admin, plus any the launching user adds from the **Advanced** dropdown in Orion Workspaces                                                                    |
| `selector`                 | Label selector injected by Kuiper for resource ownership tracking                                                                                                                                                        |
| `plugins`                  | Helios plugin script mounts                                                                                                                                                                                              |
| `_kuiper`                  | **Deprecated.** Internal Kuiper metadata — do not read or modify. May be removed in a future platform version.                                                                                                           |

!!! warning "Ingress must not use the root path"
    Juno platform services are served from `/` on the cluster ingress. A workload template must
    **not** configure its ingress at the root path — doing so will clash with platform services and
    break routing for the entire cluster.

    Use a namespaced sub-path — `/{{ .Release.Namespace }}/{{ .Values.name }}/` (or with the
    plugin's own segment, `/{{ .Release.Namespace }}/<segment>/{{ .Values.name }}/`) — so that
    environments sharing a hostname cannot claim the same route. The template starts with no
    segment; many catalog charts add a heritage `polaris` one, others their own (gitea → `/gitea/`).
    See "Ingress Path Convention" in `AGENTS.md` for the full rule and the one case where the
    namespace segment is optional.

    Your workload must then actually serve at that path. The Ingress never rewrites the path, so
    the nginx sidecar receives the full URL and passes it on to the app unchanged (unless the
    sidecar is configured to rewrite it). The sidecar's `location` blocks must use the same path. The `PREFIX` environment variable is
    the conventional way to pass the base path in — set it in `workload.yaml` to exactly the
    same value as the ingress path.

---

## `scripts/chart/templates/workload.yaml`

This StatefulSet is what Kuiper deploys when a user launches a workload. It starts as a deliberately
generic baseline — no env vars, no probes, no mounts, no GPU — plus the nginx auth sidecar every
HTTP workload ships. Probe the workload first
(`concepts/probing.md`) and add features per workload, each wired from its concept file
(`concepts/`). Key conventions:

- **Ownership label** — `kuiper.juno-innovations.com/kuiper-instance` in the selector, pod template,
  and Service selector
- **Annotations** — `juno-innovations.com/workload` must match `metadata.yaml`
- **nginx sidecar** — an `nginx` container built from the `nginx_registry`/`nginx_repo`/`nginx_tag`
  fields, with the `<name>-nginx` ConfigMap mounted at `/etc/nginx/nginx.conf`. It is the only
  port the Service, Ingress and NetworkPolicy expose
- **Conditional: plugin mounts** — when the workload consumes Helios plugin scripts, range over
  `.Values.plugins` to mount them at `/etc/helios/init.d/<name>/<file>`
- **Conditional: env vars** — pass-through only: wire `JUNO_WORKSTATION`, `JUNO_WORKSPACE` (formerly
  `JUNO_PROJECT`, still set for backwards compatibility), `USER`, `HOME`, `PREFIX` **only when the
  upstream image is built to consume them** (check image docs before wiring; the template ships none
  by default). Full table: `concepts/env.md`.

See `plugins/helios/scripts/chart/templates/workstation.yaml` for a full feature-complete reference.

---

## Storage

Storage for workloads is set up by admins in the
[Orion Admin](https://docs.juno-innovations.com/Orion-Documentation/latest/genesis/intro/) dashboard,
not by the workload template. The template's job is to make sure launched workloads **pick up** those mounts, which is
what the `volumes` / `volumeMounts` loop below does. Every workload that runs a pod should have it,
unless the app never touches workspace files (for example a self-contained game server).

Installing apps onto shared storage, or giving a service a disk of its own, is done by namespaced and
cluster-level plugins through `terra.yaml` instead. See
[Configuration → Plugin storage](configuration.md#plugin-storage-terrayaml).

### Picking up Orion Admin mounts: the `volumes` / `volumeMounts` loop

Admins create **shared mounts** for a workspace on the Orion Admin **Storage** page, for example an
NFS share at `/apps` holding software that
[Terra](https://docs.juno-innovations.com/Orion-Documentation/latest/services/terra/) plugins installed, or a project share at
`/projects`. These mounts are meant to appear in every workload launched in the workspace.

That does not happen by itself. At launch,
[Kuiper](https://docs.juno-innovations.com/Orion-Documentation/latest/kuiper/intro/) passes the workspace's shared mounts to the chart as
two values, `volumes` and `volumeMounts`, already in pod-spec form. The chart has to put them into the
pod spec. Kuiper only supplies the values and does not add the mounts for you, so a chart that leaves
out this loop launches normally but has none of the workspace's shared storage:

```yaml linenums="1" title="scripts/chart/templates/workload.yaml"
spec:
  template:
    spec:
      containers:
        - name: app
          volumeMounts:
            # ...the chart's own mounts...
            {{- if .Values.volumeMounts }}
            {{- toYaml .Values.volumeMounts | nindent 12 }}
            {{- end }}
      volumes:
        # ...the chart's own volumes...
        {{- if .Values.volumes }}
        {{- toYaml .Values.volumes | nindent 8 }}
        {{- end }}
```

- Add the mounts to every container that needs the files. Usually that is the app container, not the
  nginx sidecar.
- Guard each block with its own value (`if .Values.volumeMounts` for mounts, `if .Values.volumes` for
  volumes).
- The `nindent` width must match the indentation of the list it is added to.
- Don't hardcode workspace PVC names in the chart. Mounts differ per workspace, and the values
  already carry them.
- Workloads that run no pod (VMs, Crossplane cloud instances, connection brokers) have nowhere to put
  these values and leave them unused.

Reference: `plugins/web-ide/scripts/chart/templates/workstation.yaml`, `plugins/gitea/scripts/chart/templates/workstation.yaml`.

### Optional: a private app-data disk for each workload

This is separate from Orion Admin storage and only needed when the app keeps its own state, such as a Git
server's repositories or a workflow tool's database. Most workloads don't need it. When each launched
workload needs its own persistent disk, let the person creating the template pick
a StorageClass and a size, and create the PVC in the chart. This is block storage: `ReadWriteOnce`,
attached to one node, used by one pod. On-prem the class is usually `longhorn`, from the
[Longhorn Storage](plugins/Storage/longhorn.md) plugin. On EKS it is usually `gp3`.

```yaml linenums="1" title="templates/metadata.yaml"
    - name: storage_class
      description: "Storage class for the data disk"
      type: k8sStorageClass
      required: true
      group: Storage Settings
    - name: storage_size
      description: "Size of the data disk"
      type: string
      required: true
      default: "10Gi"
      group: Storage Settings
```

```yaml linenums="1" title="scripts/chart/values.yaml"
storage_class: ""
storage_size: "10Gi"
```

```yaml linenums="1" title="scripts/chart/templates/pvc.yaml"
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: "{{ .Values.name }}-data"
spec:
  accessModes:
    - ReadWriteOnce
  storageClassName: {{ .Values.storage_class | quote }}
  resources:
    requests:
      storage: {{ .Values.storage_size | quote }}
```

```yaml linenums="1" title="scripts/chart/templates/workload.yaml"
          volumeMounts:
            - name: data
              mountPath: /data
            {{- if .Values.volumeMounts }}
            {{- toYaml .Values.volumeMounts | nindent 12 }}
            {{- end }}
      volumes:
        - name: data
          persistentVolumeClaim:
            claimName: "{{ .Values.name }}-data"
        {{- if .Values.volumes }}
        {{- toYaml .Values.volumes | nindent 8 }}
        {{- end }}
```

- Keep the workload a StatefulSet with one replica. A `ReadWriteOnce` disk cannot be attached to two
  nodes at once.
- Name the PVC from `.Values.name` so each launched workload gets its own disk.
- If `storage_class` is optional, wrap `storageClassName` in `{{- if .Values.storage_class }}` so an
  empty value falls back to the cluster's default StorageClass (see `plugins/claude-code/`).
- Say in the README what is stored on the disk.

References: `plugins/gitea/`, `plugins/n8n/`, `plugins/open-webui/`, `plugins/claude-code/`. Virtual
machine templates use `k8sStorageClass` for DataVolume disks instead (`plugins/vm-ephemeral/`).

---

## Packaging

The entire `scripts/` directory (including `scripts/chart/`) must be packaged into a ConfigMap before
deploying. This is done by:

```bash
make package <plugin-name>
```

What it does:

```
scripts/  →  tar -czf scripts.tar  →  base64  →  injected into templates/packaged-scripts.yaml
```

!!! danger "Always repackage after any scripts/ change"
    `templates/packaged-scripts.yaml` is a **generated file**. Editing `scripts/` without repackaging
    means the old version deploys. ArgoCD gives no error. This is the most common source of bugs.

### The 1MiB Limit

Kubernetes enforces a 1MiB limit on ConfigMap data. The base64-encoded tarball must fit within this.
`make package` calls `make check-size` automatically:

- **> 900KB** — warning printed
- **> 1MiB** — error, build blocked

If approaching the limit:

- Move logos and images out of `scripts/` into the plugin-root `assets/` directory
- Remove unused templates from `scripts/chart/templates/`
- Avoid adding binaries or large static files to `scripts/`

### Development Workflow

For active workload template development, use watch mode to auto-repackage on every save:

```bash
make watch <plugin-name>
```

This requires `inotifywait` (available in the devbox shell).

---

## Creating a Workload Template

1. **Probe the workload first** — ASK/SUGGEST what it needs (`concepts/probing.md`), confirm the feature set with the author
2. `make new-plugin` → select type `3` (workload) → select workload category
3. Edit `terra.yaml` — set `name`, `description`, `category`, `icon`
4. Edit `templates/metadata.yaml`:
   - Set `description:`
   - Define `fields:` schema with all user-facing parameters
   - Verify `juno-innovations.com/workload` annotation matches intended category
5. Edit `scripts/chart/values.yaml` — add every field from `metadata.yaml` as a key
6. Edit `scripts/chart/templates/workload.yaml`:
   - Set correct image reference using `{{ .Values.registry }}/{{ .Values.repo }}:{{ .Values.tag }}`
   - Add features confirmed by probing (env vars, probes, mounts, GPU…) — each wired from its concept file
   - Set `juno-innovations.com/workload` annotation to match `metadata.yaml`
   - Keep the scaffold's `nginx` sidecar container
7. Edit `scripts/chart/files/nginx/nginx.conf` — match the `location` paths to the ingress path, point `proxy_pass` at the app port, and add any timeouts, upload limits or rewrites the app needs
8. Check `scripts/chart/templates/service.yaml`, `ingress.yaml` and `network-policy.yaml` all target the sidecar port (`8080` unless the app needs it), and keep `ingress.yaml` free of `nginx.ingress.kubernetes.io/*` annotations
9. **Run the best-practices check** — required before packaging: baseline + per-feature quality + type minimums (`concepts/best-practices.md` review checklist). **Advisory** — states issues and recommendations, blocks nothing; the author makes the final decision
10. `make package <plugin-name>`
11. `make check-size <plugin-name>` — confirm under 1MiB
12. `make verify` — confirm nothing is stale
13. `make test <plugin-name>` or `make test-plugin <plugin-name>`
14. Commit `scripts/`, `templates/metadata.yaml`, AND the generated `templates/packaged-scripts*.yaml`

---

## Schema Changes and Existing Templates

Updating a plugin updates the schema in Orion Admin, not the templates already authored from it. A workload template stays on the schema version it was created with, so fields added by a plugin update do not appear on it, and a workload launched from it in Orion Workspaces renders the old chart. The refresh button on the workloads table in Orion Admin makes sure the cache is reading the latest workload schemas.

Relaunching or recreating the workload changes nothing, because the template is the thing that is pinned. What Orion Admin offers on the template row depends on what changed:

- a chart updated with **no new fields** shows an **Upgrade** button, which moves the template straight onto the latest chart
- a chart that **added fields** shows a **Migrate** button, which routes to the template's edit form so the new fields can be filled in before the move

The [Orion Admin workload documentation](https://docs.juno-innovations.com/Orion-Documentation/latest/genesis/workloads/#upgrade) covers both flows in full.

This matters to plugin authors as much as operators: after shipping a new field, the symptom of an unmigrated template is indistinguishable from the field not working.

---

## Common Mistakes

| Mistake                                            | Symptom                                    | Fix                                                |
|----------------------------------------------------|--------------------------------------------|----------------------------------------------------|
| `fields:` name ≠ `values.yaml` key                 | Workload fails at launch; no visible error | Align names exactly                                |
| Forgot `make package`                              | Old workload behavior after deploy         | `make package <plugin>`                            |
| Missing `kuiper.juno.../chart` label               | Schema absent from Orion Admin             | Add label to `metadata.yaml`                       |
| Missing `juno-innovations.com/workload` annotation | Not categorized in Orion Admin or Orion Workspaces | Add to both `metadata.yaml` and `workload.yaml` |
| `packaged-scripts.yaml` hand-edited                | Overwritten on next `make package`         | Edit `scripts/` instead                            |
| Large assets in `scripts/`                         | Exceeds 1MiB ConfigMap limit               | Use `make check-size`, trim assets                 |
| New field added, template not migrated             | Field absent from the template; old chart renders | Migrate the template in Orion Admin, then relaunch from Orion Workspaces |
| `nginx.ingress.kubernetes.io/*` annotations on the Ingress | Ignored on non-nginx controllers — auth or timeouts silently missing | Move the behaviour into the sidecar's `nginx.conf` |
| Service/Ingress pointed at the app port            | Login skipped; NetworkPolicy blocks the traffic, workload looks down | Target the sidecar port everywhere |
| App and sidecar on the same port                   | One container crash-loops on bind          | Move the sidecar to `8081`/`8082`                  |
| No `volumes` / `volumeMounts` loop in the pod spec | Workload launches but shared mounts (e.g. `/apps`) are missing | Add the loop — see [Storage](#storage)  |

---

## Next Steps

- [Configuration Reference](workload-configuration.md) — field types, Kuiper annotations, ingress authentication
- [Guides](workload-guides.md) — full annotated examples: simple web app, EC2-backed workstation

