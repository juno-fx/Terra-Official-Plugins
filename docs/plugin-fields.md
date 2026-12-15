# Plugin Fields

## Top-Level `terra.yaml` Properties

These are the recognized top-level keys in every plugin's `terra.yaml`. They control how the plugin
is shown and installed in Orion Apps, powered by the
[Terra](https://docs.juno-innovations.com/Orion-Documentation/latest/services/terra/) service.

| Property | Required | Description |
|----------|----------|-------------|
| `resource_id` | yes | Unique identifier for the plugin (used by Terra internally) |
| `name` | yes | Display name shown in Orion Apps |
| `icon` | yes | Icon URL or identifier |
| `description` | yes | Short description shown in Orion Apps |
| `category` | yes | Category grouping in Orion Apps |
| `tags` | yes | List of tags. Include `cluster-level` for cluster-level plugins |
| `fields` | yes | List of install-time field definitions (can be empty `[]`) |
| `editable` | no | `true` \| `false` — allows users to edit field values after install. Default: `false` |
| `compatibility` | no | Pip-style platform version constraint. Terra blocks install if the running platform version does not meet the constraint. |

### `editable`

When `true`, users can return to the plugin's settings in Orion Apps and change field values after
install. Useful for plugins where configuration changes without a reinstall are expected (e.g.
version upgrades, endpoint changes).

```yaml title="terra.yaml"
editable: true
```

### `compatibility`

A pip-style version constraint string referencing named platform components. This value is shown on
the Orion Apps install form — it is informational only. Terra does not perform a runtime
check against the running platform version; no install is blocked based on this value.

```yaml title="terra.yaml"
# Document that genesis-deployment >= 3.0.2 AND orion-deployment >= 3.1.0 are required
compatibility: genesis-deployment>=3.0.2,orion-deployment>=3.1.0
```

Multiple constraints are comma-separated. Supported operators: `>=`, `<=`, `>`, `<`, `==`, `!=`.

---

Terra plugins use two distinct sets of fields:

1. **`terra.yaml` fields** — shown at **install time** in the Orion Apps install form
2. **Workload schema fields** — shown in **Orion Admin** when an admin creates a workload template from a
   workload schema installed from Orion Apps (workload template plugins only). By convention they live
   in `templates/metadata.yaml`

The shared types (available in both) are: `string`, `int`, `boolean`, `select`, `multi`.
Workload schema fields also support additional Kubernetes-aware types not available at install time.
`shared-volume` and `exclusive-volume` are install-time only and cannot be used as workload schema fields.

---

## `terra.yaml` Install Fields

These fields are defined in `terra.yaml` under the `fields:` key. They are presented to users when
they install the plugin from Orion Apps. The values become Helm values injected into
`templates/` at ArgoCD sync time.

```yaml linenums="1" title="terra.yaml field structure"
fields:
  - name: my_field          # key in values.yaml
    description: "..."      # shown in Orion Apps
    required: true          # or false
    type: string            # see type reference below
    default: "value"        # optional pre-filled value
    group: "Image Settings" # optional, see Field Groups below
```

---

## Workload Schema Fields

For workload template plugins only. Installing one of these plugins from Orion Apps adds a **workload
schema** to Orion Admin. When an admin creates a workload template from that schema, Orion Admin shows
the schema's fields in the template form
(see [Schema Fields](https://docs.juno-innovations.com/Orion-Documentation/latest/genesis/workloads/#schema-fields)).
The values are saved with the template, and when a workload is launched from it they become Helm values
passed to `scripts/chart/` by Kuiper.

The fields are defined under `data.fields:`, as a YAML block scalar, in the schema's metadata ConfigMap:
the ConfigMap labelled `kuiper.juno-innovations.com/chart`. Every plugin in this repo keeps it in
`templates/metadata.yaml`, and this page uses that name, but the file name is only a convention.

```yaml linenums="1" title="templates/metadata.yaml fields structure"
data:
  fields: |
    - name: my_field
      description: "..."
      required: true
      type: string
      default: "value"
      group: "Image Settings"   # optional, see Field Groups below
```

!!! warning "Field names must match `scripts/chart/values.yaml`"
    Every `name:` in `data.fields:` must exist as a key in `scripts/chart/values.yaml`.
    Mismatches cause silent failures when a workload is launched.

---

## Field Groups

Any `terra.yaml` field or workload schema field can take an optional `group` key, set to the name of the
group the field belongs to. The form renders each group as a collapsible section titled with the group
name. Fields without a `group` are shown above the groups.

- A group is **collapsed** by default when all of its required fields have a value, including defaults.
- A group is **expanded** by default when one of its required fields is empty, so the user can see
  what still needs to be filled in.

`group` only affects how the form is laid out. The field's `name` is still the Helm value key, so
grouping or regrouping a field does not change `values.yaml` or the chart.

```yaml linenums="1" title="templates/metadata.yaml grouped fields"
data:
  fields: |
    - name: project_url          # no group, shown above the groups
      description: "Project URL"
      type: string
      required: true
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
      default: "example/app"
      group: Image Settings
    - name: storage_class
      description: "Storage class for the data volume"
      type: k8sStorageClass
      required: true            # no default, so Storage Settings opens expanded
      group: Storage Settings
    - name: storage_size
      description: "Data volume size"
      type: string
      required: false
      default: "10Gi"
      group: Storage Settings
```

**Conventions used across this catalog:**

| Group | Fields |
|-------|--------|
| `Image Settings` | The app image fields (`registry`, `repo`, `tag`). No plugin-name prefix |
| `Ingress` | The nginx sidecar image fields (`nginx_registry`, `nginx_repo`, `nginx_tag`) |
| `Storage Settings` | Storage class, size and mount fields |

- Give a group at least two fields. A lone field stays ungrouped rather than sitting in its own
  section.
- Leave the fields a user must think about on every launch (project URLs, account keys, GPU) ungrouped,
  so they stay visible at the top of the form.
- Spell and capitalise a group the same way on every field in it.

!!! info "Platform support"
    Genesis renders `group` on workload schema fields from Genesis 6.3.0 / Orion 4.11.0
    (see the [Orion workload docs](https://docs.juno-innovations.com/Orion-Documentation/latest/genesis/workloads/#field-groups)).
    `group` on `terra.yaml` install fields follows the same rules in the Orion Apps install form.

---

## Field Type Reference

### `string`

Simple text input.

```yaml
- name: registry
  description: "Container registry URL"
  type: string
  required: true
  default: "docker.io"
```

---

### `int`

Integer text input.

```yaml
- name: replica_count
  description: "Number of replicas"
  type: int
  required: true
  default: 1
```

---

### `boolean`

True/False toggle.

```yaml
- name: gpu
  description: "Attach a GPU to this workload"
  type: boolean
  required: true
```

---

### `select`

Single-choice dropdown. Requires an `options:` list.

```yaml
- name: version
  description: "Operator version to install"
  type: select
  required: true
  default: "v25.3.4"
  options:
    - "v25.10.1"
    - "v25.3.4"
```

---

### `multi`

Multi-choice select. Requires an `options:` list.

```yaml
- name: features
  description: "Features to enable"
  type: multi
  options:
    - monitoring
    - logging
    - tracing
```

---

### `shared-volume`

Picker for the workspace's **shared**
[Orion Admin](https://docs.juno-innovations.com/Orion-Documentation/latest/genesis/intro/) mounts (`ReadWriteMany` file shares such as NFS or
HostPath). Use it to install software or data that workstations will use: workloads launched in the
workspace get the same mount at the same container path. Several plugins can use the same shared mount.

The value is an object with the mount's PVC name, sub path and container path. See
[Configuration → Storage](configuration.md#storage) for how shared mounts reach workloads.

!!! warning "Install-time only, namespaced plugins only"
    `shared-volume` is only valid in `terra.yaml`. It cannot be used as a workload schema field.
    The mount is a PVC in the workspace's namespace, so only namespaced plugins can mount it. Cluster-level
    plugins use a [StorageClass field](configuration.md#storageclass-disk) instead.

```yaml
# terra.yaml
- name: install_volume
  description: "Shared volume to install into"
  type: shared-volume
  required: true
```

```yaml
# values.yaml
install_volume:
  name: ""            # the mount's PVC
  sub_path: ""        # directory on the volume (may be empty)
  container_path: ""  # where workloads see the mount, e.g. /apps
```

```yaml
# templates/wave-1/installer.yaml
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

---

### `exclusive-volume`

Picker for the workspace's **exclusive** Orion Admin mounts. These are `ReadWriteOnce` block storage
volumes bound to an existing Persistent Volume, such as an iSCSI LUN from the Storage iSCSI plugin.
Use it for a database or another service that needs its own disk.
Run a single pod against it, because a `ReadWriteOnce` volume attaches to one node at a time.

The value is an object with the mount's PVC `name` only. Exclusive mounts have no sub path or container
path.

!!! warning "Install-time only, namespaced plugins only"
    `exclusive-volume` is only valid in `terra.yaml`. It cannot be used as a workload schema field.
    The mount is a PVC in the workspace's namespace, so only namespaced plugins can mount it. Cluster-level
    plugins use a [StorageClass field](configuration.md#storageclass-disk) instead.

```yaml
# terra.yaml
- name: database_volume
  description: "Volume for the database"
  type: exclusive-volume
  required: true
```

```yaml
# values.yaml
database_volume:
  name: ""
```

```yaml
# templates/wave-1/database.yaml
volumes:
  - name: data
    persistentVolumeClaim:
      claimName: {{ .Values.database_volume.name }}
```

---

### `env` *(workload schemas only)*

Environment variable input. This field type is **automatically injected for all workload schemas** —
you do not need to define it. It is shown in the Orion Admin workload template form and allows admins to
set environment variables that are passed directly into the workload.

Suggest commonly used variables for it with `data.env_hints`, next to `data.fields`. Admin/Kuiper users see
every hint in Hubble's launch **Advanced** dropdown; mark an entry `expose: true` to also offer it to all
other users. See [`env_hints`](workload-templates.md#env_hints-suggested-environment-variables).

---

### `multi-line` *(workload schemas only)*

Multi-line text input. Renders a text area in the Orion Admin workload template form.

```yaml
- name: config
  description: "Custom configuration block"
  type: multi-line
  required: false
```

---

### `list` *(workload schemas only)*

A repeatable group of sub-fields. Users can add multiple entries. Each entry is rendered as a group
of the nested fields. Requires a `fields:` list.

!!! warning "No nested lists"
    You cannot nest a `list` field inside another `list` field.

```yaml
- name: ports
  description: "Ports to expose from the workload"
  required: false
  type: list
  fields:
    - name: name
      description: "Port name"
      type: string
      required: true
      default: "http"
    - name: port
      description: "Port number"
      type: int
      required: true
      default: 8080
    - name: protocol
      description: "Protocol"
      type: select
      required: true
      default: "TCP"
      options:
        - TCP
        - UDP
```

---

### `k8sStorageClass` *(workload schemas only)*

Kubernetes storage class picker. Presents available storage classes from the cluster, such as
`longhorn` (from the Longhorn Storage plugin) or `gp3` (EKS). The value is the class name as a string.

Use it, together with a size field, when each launched workload needs its own disk. The chart creates
a `ReadWriteOnce` PVC from the class and mounts it. This is separate from the workspace's shared
mounts, which [Kuiper](https://docs.juno-innovations.com/Orion-Documentation/latest/kuiper/intro/)
passes in through `volumes` / `volumeMounts`
(see [Workload Templates → Storage](workload-templates.md#storage)).

```yaml
# templates/metadata.yaml (workload schema fields)
- name: storage_class
  description: "Storage class for the workload's disk"
  type: k8sStorageClass
  required: true
  group: Storage Settings
- name: storage_size
  description: "Size of the workload's disk"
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

---

### `k8sPriority` *(workload schemas only)*

Kubernetes PriorityClass picker. Queries the cluster for all available PriorityClass names.

```yaml
- name: priority
  description: "Scheduling priority for the workload"
  type: k8sPriority
  required: false
```

---

### `k8sIngressClass` *(workload schemas only)*

Kubernetes IngressClass picker. Queries the cluster for all available IngressClass names.

```yaml
- name: ingress_class
  description: "Ingress class to use for the workload"
  type: k8sIngressClass
  required: false
```

---

### `k8sServiceAccount` *(workload schemas only)*

Kubernetes service account picker. Presents available service accounts from the namespace.

```yaml
- name: terra_role
  description: "Service account to attach to the workload"
  type: k8sServiceAccount
  required: false
```

---

### `dataVolume` *(workload schemas only)*

KubeVirt DataVolume picker. Used in VM workload templates to select boot disk images.

```yaml
- name: volume
  description: "Boot disk volume"
  type: dataVolume
  required: false
```

---

## Type Availability Summary

| Type                | `terra.yaml` | Workload schema |
|---------------------|:------------:|:---------------:|
| `string`            |      ✓       |        ✓        |
| `int`               |      ✓       |        ✓        |
| `boolean`           |      ✓       |        ✓        |
| `select`            |      ✓       |        ✓        |
| `multi`             |      ✓       |        ✓        |
| `shared-volume`     |      ✓       |        —        |
| `exclusive-volume`  |      ✓       |        —        |
| `multi-line`        |      —       |        ✓        |
| `list`              |      —       |        ✓        |
| `k8sPriority`       |      —       |        ✓        |
| `k8sStorageClass`   |      —       |        ✓        |
| `k8sIngressClass`   |      —       |        ✓        |
| `k8sServiceAccount` |      —       |        ✓        |
| `dataVolume`        |      —       |        ✓        |

!!! warning "Unknown field types on older Genesis"
    If a workload schema field uses a type that is not recognized by the running Genesis version,
    the workload schema is silently unavailable in Orion Admin — admins can't create templates from it.
    Genesis logs an error internally but throws no exception. Always test new field types against
    your target platform version.

!!! info "Evolving support"
    Not all Genesis and Terra release versions support every field type. Types are added as the platform
    evolves. Check the [Orion Documentation](https://juno-fx.github.io/Orion-Documentation/) for
    version-specific field support.
