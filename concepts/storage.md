# Storage — Persistence, Volumes, Mounts

**When to use:** the workload needs persistent data, extra mounts, or user-chosen storage —
PVs, PVCs, shared volumes, block storage / StorageClasses, KubeVirt DataVolumes.

## The model — plugins consume storage, they don't create it

Admins create **mounts** per workspace on the Orion Admin dashboard's Storage page (Genesis is the
service behind it). Each mount is a PVC in the workspace
namespace, of one of two kinds:

| Mount kind | Backing | Access | Carries | Consumed by |
|------------|---------|--------|---------|-------------|
| **Shared** | File share — `storage-nfs` / `storage-hostpath` plugin PV, or manual RWX PV | `ReadWriteMany` | PVC `name`, `sub_path`, `container_path` | Every launched workload (via Kuiper `volumes`/`volumeMounts`) + `shared-volume` terra fields |
| **Exclusive** | Block storage — an existing RWO PV (`storage-iscsi` plugin, or manual) | `ReadWriteOnce` | PVC `name` only | One pod — `exclusive-volume` terra fields (namespaced plugin databases) |

The point of shared mounts is "install once, use everywhere": a namespaced plugin (firefox,
deadline10) installs into the shared mount under its `container_path`; every workload in the
workspace mounts the same PVC at the same `container_path` and finds it there. Both halves must be
wired — the installer side (Path A) and the workload-chart loop (Path B).

Storage plugins (`plugins/storage-nfs/`, `storage-hostpath/`, `storage-iscsi/`, `longhorn/`) are
cluster-level and only create the PV/StorageClass that an Orion Admin mount is then built on.

## Path A — Namespaced / cluster-level plugins (install-time)

Storage is chosen **when the plugin is installed** via `terra.yaml` fields. Three cases:

| Need | Use | Plugin type | Reference |
|------|-----|-------------|-----------|
| Install apps/data onto workspace shared storage | `shared-volume` | Namespaced only | `plugins/firefox/`, `plugins/deadline10/` |
| Database disk from an Orion Admin exclusive mount | `exclusive-volume` | Namespaced only | `plugins/deadline10/` |
| Service disk from a StorageClass | `string` class field + chart-owned PVC (A3) | Usually cluster-level | `plugins/simple-ldap/`, `plugins/slinky/` |

`shared-volume` / `exclusive-volume` hand over an existing Orion Admin mount — a PVC in the workspace
namespace. Pods can only mount PVCs in their own namespace, so **cluster-level plugins cannot use
them** (they install into the Genesis namespace or their own). Terra does not provision anything for
these fields.

### A1 — `shared-volume`: install into the workspace's shared storage

```yaml
# terra.yaml — fields
- name: install_volume
  description: "Shared volume to install into"
  required: true
  type: shared-volume
```

```yaml
# values.yaml — the value is an object, not a string
install_volume:
  name: ""            # the mount's PVC
  sub_path: ""        # directory on the volume (may be empty)
  container_path: ""  # where workloads see the mount, e.g. /apps
```

```yaml
# templates/wave-1/installer.yaml — mount it exactly as Kuiper will in workloads
volumeMounts:
  - name: data
    mountPath: {{ .Values.install_volume.container_path }}
    {{- if .Values.install_volume.sub_path }}
    subPath: {{ .Values.install_volume.sub_path }}
    {{- end }}
volumes:
  - name: data
    persistentVolumeClaim:
      claimName: {{ .Values.install_volume.name }}
```

Install under `container_path` (e.g. `{{ .Values.install_volume.container_path }}{{ .Values.destination }}`)
so the installed path matches what workstations see. References: `plugins/firefox/`,
`plugins/deadline10/` (installer jobs). Don't copy `plugins/ollama/` — it mounts at a fixed
`/root/.ollama` and ignores `sub_path` / `container_path`.

### A2 — `exclusive-volume`: an Orion Admin block disk for one service

```yaml
# terra.yaml — fields
- name: database_volume
  description: "Volume for the database"
  required: true
  type: exclusive-volume
```

```yaml
# values.yaml
database_volume:
  name: ""   # PVC name only — no sub_path / container_path
```

Mount `claimName: {{ .Values.database_volume.name }}` wherever the service keeps its data.
RWO attaches to one node: `replicas: 1`, StatefulSet or Deployment with `strategy: Recreate`
(a RollingUpdate new pod hangs waiting for the still-attached disk). Reference:
`plugins/deadline10/templates/wave-1/mongo.yaml`.

Exclusive mounts are built on an existing RWO PV. For a disk straight from a StorageClass
(`longhorn`, `gp3`), use A3 instead.

### A3 — StorageClass field + chart-owned PVC: a disk for a cluster-level service

No Orion Admin mount involved. `terra.yaml` has no StorageClass picker, so use an optional `string`
field (empty = cluster default) plus a size field, and create the PVC in the chart:

```yaml
# terra.yaml — fields
- name: storage_class
  description: "StorageClass for the data volume. Leave empty to use the cluster default."
  type: string
  required: false
- name: storage_size
  description: "Size of the data volume, e.g. 10Gi"
  type: string
  required: false
  default: "10Gi"
```

```yaml
# templates/pvc.yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: {{ .Release.Name }}-data
spec:
  accessModes:
    - ReadWriteOnce
  {{- if .Values.storage_class }}
  storageClassName: {{ .Values.storage_class | quote }}
  {{- end }}
  resources:
    requests:
      storage: {{ .Values.storage_size | quote }}
```

Same one-pod RWO rules as A2. When delegating to an upstream chart, pass the class into its
persistence values instead. References: `plugins/simple-ldap/templates/pvc.yaml`,
`plugins/slinky/` (`volumeClaimTemplates` in `wave-1/accounting-db.yaml`; upstream persistence in
`wave-2/slurm.app.yaml`).

## Path B — Workload templates (launch-time)

Workload templates don't choose storage — admins set it up in Orion Admin, and the chart's
job is to **pick it up** (B1). Every pod-running workload should have B1 unless the app never
touches workspace files (e.g. a self-contained game server). B2 is an optional extra, only for apps
that keep their own state.

### B1 — Shared mounts: the `volumes` / `volumeMounts` loop

At launch Kuiper passes the workspace's shared mounts as ready-made pod-spec entries in the
`volumes` and `volumeMounts` values. **Kuiper does not
add them to the pod** — the chart must range them through, or the workload silently launches
without any shared storage (`/apps`, project shares, etc.):

```yaml
# scripts/chart/templates/workload.yaml
spec:
  template:
    spec:
      containers:
        - name: app
          volumeMounts:
            - mountPath: /dev/shm
              name: shm
            {{- if .Values.volumeMounts }}
            {{- toYaml .Values.volumeMounts | nindent 12 }}
            {{- end }}
      volumes:
        - name: shm
          emptyDir:
            medium: Memory
            sizeLimit: 1Gi
        {{- if .Values.volumes }}
        {{- toYaml .Values.volumes | nindent 8 }}
        {{- end }}
```

- Guard each block with its own value (`volumeMounts` / `volumes`); match `nindent` to the list.
- Add the mounts to the app container(s) that need the files, not the nginx sidecar.
- Never hardcode workspace PVC names — mounts vary by workspace.
- Pod-less workloads (VMs, Crossplane, connection brokers) leave these values unused.

**The scaffold (`template/workload/`) does not ship this loop** — probe for it (does the workload
work with files users or other plugins provide? — almost always yes) and add it when confirmed. References:
`plugins/web-ide/`, `plugins/gitea/`, `plugins/helios/`.

The `/dev/shm` memory-backed `emptyDir` above is separately probe-added — browsers and Electron
apps fault without writable shared memory, so **suggest it** whenever the workload is
Chromium-based (`concepts/probing.md`, Rule 2).

### B2 — Optional: a private app-data disk per workload (`k8sStorageClass` + chart-owned PVC)

For per-workload persistent state (databases, repos, app config), let the template author pick a
StorageClass and size, and create an RWO PVC named from `.Values.name`:

```yaml
# templates/metadata.yaml — fields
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

```yaml
# scripts/chart/templates/pvc.yaml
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

Mount it with `claimName: "{{ .Values.name }}-data"` alongside the B1 loop. On-prem the class is
usually `longhorn`; on EKS `gp3`. If `storage_class` is optional, wrap `storageClassName` in
`{{- if .Values.storage_class }}` to fall back to the cluster default (`plugins/claude-code/`).
References: `plugins/gitea/`, `plugins/n8n/`, `plugins/open-webui/`, `plugins/claude-code/`.

### Other launch-time storage field types

| Field type | What the user picks |
|------------|---------------------|
| `k8sStorageClass` | A StorageClass name (string) — B2 above; also VM DataVolume disks (`concepts/vm.md`) |
| `dataVolume` | A KubeVirt DataVolume (only DVs labeled `kuiper.juno-innovations.com/user-created-datavolume`) |

Field `name` must match the `values.yaml` key exactly (Rule 3).

### Kuiper-managed mount annotations — do not set

Kuiper writes these onto the PVCs it manages:

- `kuiper.juno-innovations.com/container-path` — mount target inside the container
- `kuiper.juno-innovations.com/sub-path` — sub-directory within a PVC to mount
- `kuiper.juno-innovations.com/mount-access` — JSON array of Juno users/groups permitted to use the mount

Never set them in charts — Kuiper owns them for the mounts it creates.

## Gotchas

- **Missing B1 loop is silent.** The workload starts; shared mounts just aren't there. First thing
  to check when "the app installed via Terra isn't in my workstation".
- **`shared-volume` / `exclusive-volume` are objects.** Use `.Values.<field>.name` for `claimName`;
  `shared-volume` also carries `sub_path` and `container_path`.
- **`shared-volume` / `exclusive-volume` are `terra.yaml`-only and namespaced-only.** Workload
  templates use B1/B2; cluster-level plugins use A3.
- **RWO is one node.** Block storage (Longhorn, gp3, iSCSI) — one replica, no rolling overlap.
- **PVCs persist; pods don't.** The template uses a StatefulSet so stable pod identity and
  volume rebinding survive restarts — don't swap to a Deployment for storage-backed workloads
  without a reattachment story.
- `dataVolume` is KubeVirt-only (Virtual Machine workloads).

## See also

- `docs/configuration.md#storage` — the Orion Admin mount model for plugin authors
- `docs/workload-templates.md#storage` — B1/B2 walkthrough
- `docs/plugin-fields.md` — full field type reference
- `concepts/vm.md` — DataVolume disks
