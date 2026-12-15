# Configuration

## terra.yaml

The terra.yaml file is the only Terra-specific addition required. This file defines inputs that the
install form in Orion Apps, powered by the
[Terra](https://docs.juno-innovations.com/Orion-Documentation/latest/services/terra/) service, uses to
display storage options, connection settings, and configuration parameters.

```yaml linenums="1" title="Example terra.yaml structure"
--8<-- "plugins/deadline10/terra.yaml"
```

#### Plugin Metadata

| Key         | Type             | Description                                                                                                                                          |
|-------------|------------------|------------------------------------------------------------------------------------------------------------------------------------------------------|
| resource_id | String           | (Deprecated)                                                                                                                                         |
| name        | String           | Release Name used to identify the install                                                                                                            |
| icon        | String           | http(s) link to the icon image                                                                                                                       |
| description | String           | Brief description of your plugin                                                                                                                     |
| category    | String           | The world your plugin is a part of                                                                                                                   |
| tags        | Array of Strings | Tags are used for searching in Orion Apps and informing Terra what this Plugin is a part of. This is also where you tag a plugin for only use at the Cluster level |
| fields      | Array of Fields  | The UI fields you would like to have injected into your values.yaml file during install                                                              |

#### Field Metadata

| Key         | Type   | Description                                                       |
|-------------|--------|-------------------------------------------------------------------|
| name        | String | Key in the values.yaml file this will be mapped to                |
| description | String | Description that will be displayed to the user in Orion Apps       |
| required    | String | 'true' or 'false' if this field is required                       |
| type        | String | The type of field. See below for available options                |
| default     | string | A default value for a field                                       |
| options     | list   | A list of options for the multi, and select field types           |

## Field Types

- **string**: A simple text input field
- **int**: A simple integer text input field
- **boolean**: A True/False Boolean Field
- **multi**: A multi selection box, This will require the options property
- **select**: A single selection box, This will require the options property
- **shared-volume**: A shared volume input field, allowing multiple plugins to access the same storage
- **exclusive-volume**: An exclusive volume input field, ensuring only this plugin can access the storage

Please note: Not all Genesis/Terra release versions have full field support. Field type and support is continuously 
added in newer release version as we find the need for additional field handling.

### String

Pretend you have a simple Plugin that just needs to receive a string value from the user. Let's say you need to know the 
uid of the user that should own the application on disk.

1. Define the field in your `terra.yaml`:

    ```yaml linenums="1" title="my-plugin/terra.yaml"
    fields:
      - name: user_uid
        description: "The UID of the user that should own the application on disk"
        required: true
        type: string
    ```

2. In your `values.yaml`, you can set a default value or leave it empty:

    ```yaml linenums="1" title="my-plugin/values.yaml"
    user_uid: ""
    ```
   
    !!! note "Default Value and IDE Autocompletion"
        This is actually not needed for Terra to function, but it is good practice to have a 
        default value or an empty string to avoid errors. It also allows many IDEs to auto 
        complete for the values in the templates directory.

3. In your chart's template, you can access this value using Helm's templating syntax:

    ```yaml linenums="1" title="my-plugin/templates/configmap.yaml"
    apiVersion: v1
    kind: ConfigMap
    metadata:
      name: my-config
    data:
      user_uid: {{ .Values.user_uid | quote }}
    ```

For most cases, the String type can satisfy your needs. Yaml in general will evaluate even integers are strings, so you 
can use it for any string value you need to pass to your templates.

!!! note "Boolean Values"
    For true/false settings, use the `boolean` field type rather than a `"true"`/`"false"` string.
    See [Plugin Fields](plugin-fields.md#boolean).

## Storage

Plugins never create the storage a user picks. Storage is set up by an admin on the **Storage** page of
the [**Orion Admin**](https://docs.juno-innovations.com/Orion-Documentation/latest/genesis/intro/) dashboard (see the
[Orion Admin storage docs](https://docs.juno-innovations.com/Orion-Documentation/latest/genesis/storage/)),
and a plugin only consumes it. Before reading the field types below, it helps to know what Orion Admin
creates.

### How Orion Admin storage works

An admin creates a **mount** in a workspace. Each mount is a Persistent Volume Claim (PVC) in that
workspace's namespace, and it is one of two kinds:

| Mount kind | Backed by | Access mode | Used by |
|------------|-----------|-------------|---------|
| **Shared** | A file share: the Storage NFS or Storage HostPath plugin, or a manual `ReadWriteMany` Persistent Volume. Shared mounts also carry a **container path** (where it appears inside containers) and an optional **sub path** (the directory on the volume to start from) | `ReadWriteMany` | Every workload launched in the workspace by a user in the mount's **Access** groups, plus any plugin that asks for a `shared-volume` |
| **Exclusive** | Block storage: an existing `ReadWriteOnce` Persistent Volume, such as one from the Storage iSCSI plugin | `ReadWriteOnce` | One pod. Usually a namespaced plugin's database, through an `exclusive-volume` field |

Plugins use storage in two separate ways, depending on the plugin type:

| Plugin type | What storage is for | How | Section |
|-------------|---------------------|-----|---------|
| Namespaced or cluster-level | Installing apps onto the shared storage, or giving a service a disk of its own | `shared-volume` / `exclusive-volume` fields (namespaced only), or a StorageClass field and a PVC in the chart | [Plugin storage](#plugin-storage-terrayaml) |
| Workload template | Making launched workloads pick up the mounts set up in Orion Admin | The `volumes` / `volumeMounts` loop in the embedded chart | [Workload template storage](#workload-template-storage) |

The two meet in the "install once, use everywhere" model. For example, the Firefox plugin uses a
`shared-volume` field to download its AppImage into the workspace's shared `/apps` mount. Every
workstation launched in that workspace picks up the `/apps` mount through the loop, so Firefox is
available in all of them without being baked into any image.

### Plugin storage (`terra.yaml`)

Namespaced and cluster-level plugins choose storage **at install time**, through `terra.yaml` fields.
There are three cases:

| You need | Use | Plugin type | Example |
|----------|-----|-------------|---------|
| To install apps or data onto the workspace's shared storage | A [`shared-volume`](#shared-volume) field | Namespaced | `plugins/firefox/` |
| A disk for a database, from an Orion Admin exclusive mount | An [`exclusive-volume`](#exclusive-volume) field | Namespaced | `plugins/deadline10/` |
| A disk for a service, from a StorageClass | A `string` field naming the class, and a PVC in the chart ([StorageClass disk](#storageclass-disk)) | Usually cluster-level | `plugins/simple-ldap/`, `plugins/slinky/` |

`shared-volume` and `exclusive-volume` pick an existing Orion Admin mount, and a mount is a PVC in
the workspace's namespace. A pod can only mount a PVC in its own namespace, so only namespaced plugins,
which install into that workspace, can use these fields. Cluster-level plugins install into the Genesis
namespace or their own namespaces and use a StorageClass field instead.

`shared-volume` and `exclusive-volume` only work in `terra.yaml`. Workload templates can't use them.

#### Shared Volume

A `shared-volume` field shows the user a dropdown of the workspace's **shared** mounts. Use it when the
plugin writes something that workstations should run or read, such as an AppImage, a render client, or
a model cache. Install it under the mount's container path, and every workload that mounts the shared
volumes sees it at the same path.

The user only picks a mount by name. Your chart receives this structure in its values:

```yaml linenums="1" title="Example my-plugin/values.yaml structure"
# shared volume schema
my_shared_volume:   # key that is defined in terra.yaml
  name:             # name of the mount's Persistent Volume Claim
  sub_path:         # directory on the volume the mount starts from (may be empty)
  container_path:   # where workloads see this mount, e.g. /apps
```

Mount the claim at `container_path` with `subPath: sub_path`, the same way [Kuiper](https://docs.juno-innovations.com/Orion-Documentation/latest/kuiper/intro/) mounts it into
workloads. Your plugin then sees the same files at the same paths a workstation does, so a path such as
`/apps/firefox` means the same thing in both places.

To use this setup, you can follow these steps:

1. Define the field in your `terra.yaml`:

    ```yaml linenums="1" title="my-plugin/terra.yaml"
    fields:
      - name: my_shared_volume
        description: "The shared volume to use for this plugin"
        required: true
        type: shared-volume
    ```
   
2. In your `values.yaml`, you can set a default value or leave it empty:

    ```yaml linenums="1" title="my-plugin/values.yaml"
    my_shared_volume:
      name: ""
      sub_path: ""
      container_path: ""
    ```
   
    !!! note "Default Value and IDE Autocompletion"
        This is actually not needed for Terra to function, but it is good practice to have a 
        default value or an empty string to avoid errors. It also allows many IDEs to auto 
        complete for the values in the templates directory.

3. In your chart's templates, mount the claim at the mount's container path. Only set `subPath` when
   the mount has one. This example is an installer Job like the one in `plugins/firefox/`:

    ```yaml linenums="1" title="my-plugin/templates/installer.yaml"
    apiVersion: batch/v1
    kind: Job
    metadata:
      name: my-installer
    spec:
      template:
        spec:
          restartPolicy: Never
          containers:
            - name: installer
              image: my-image
              env:
                # Install under the container path so workstations find it at the same path
                - name: DESTINATION
                  value: "{{ .Values.my_shared_volume.container_path }}/my-app"
              volumeMounts:
                - name: shared-volume
                  mountPath: {{ .Values.my_shared_volume.container_path }}
                  {{- if .Values.my_shared_volume.sub_path }}
                  subPath: {{ .Values.my_shared_volume.sub_path }}
                  {{- end }}
          volumes:
            - name: shared-volume
              persistentVolumeClaim:
                claimName: {{ .Values.my_shared_volume.name }}
    ```

Examples in this repo: `plugins/firefox/` (installs an AppImage) and `plugins/deadline10/` (installs the
Deadline client and repository).

#### Exclusive Volume

An `exclusive-volume` field shows the user a dropdown of the workspace's **exclusive** mounts. These are
`ReadWriteOnce` block storage volumes: they attach to one node, and only one pod should use them. Use
this for a database or another service in a namespaced plugin that needs a disk of its own, such as the
MongoDB database in `plugins/deadline10/`.

The admin creates the exclusive mount in Orion Admin from an existing `ReadWriteOnce` Persistent
Volume, such as an iSCSI LUN from the [Storage iSCSI](plugins/Storage/storage-iscsi.md) plugin. That
plugin's volumes use the `Retain` reclaim policy, so the data is kept if the mount is deleted.

If the service should get its disk straight from a StorageClass such as `longhorn` instead, use a
[StorageClass disk](#storageclass-disk).

Your chart receives the mount's PVC name:

```yaml linenums="1" title="Example my-plugin/values.yaml structure"
# exclusive volume schema
my_exclusive_volume:  # key that is defined in terra.yaml
  name:               # name of the mount's Persistent Volume Claim
```

An exclusive mount has no container path or sub path. Mount it wherever the service expects its data.

!!! warning "One pod at a time"
    A `ReadWriteOnce` volume can only be attached to one node. Run the pod that uses it with
    `replicas: 1`. Use a StatefulSet, or a Deployment with `strategy: type: Recreate`. A Deployment's
    default rolling update starts the new pod before the old one stops, and the new pod waits forever
    for a disk that is still attached elsewhere.

To use this setup, you can follow these steps:

1. Define the field in your `terra.yaml`:

    ```yaml linenums="1" title="my-plugin/terra.yaml"
    fields:
      - name: my_exclusive_volume
        description: "The exclusive volume to use for this plugin"
        required: true
        type: exclusive-volume
    ```
   
2. In your `values.yaml`, you can set a default value or leave it empty:

    ```yaml linenums="1" title="my-plugin/values.yaml"
    my_exclusive_volume:
      name: ""
    ```
   
    !!! note "Default Value and IDE Autocompletion"
        This is actually not needed for Terra to function, but it is good practice to have a 
        default value or an empty string to avoid errors. It also allows many IDEs to auto 
        complete for the values in the templates directory.

3. In your chart's templates, mount the claim wherever the service keeps its data:

    ```yaml linenums="1" title="my-plugin/templates/database.yaml"
    apiVersion: apps/v1
    kind: StatefulSet
    metadata:
      name: my-database
    spec:
      replicas: 1
      selector:
        matchLabels:
          app: my-database
      template:
        metadata:
          labels:
            app: my-database
        spec:
          containers:
            - name: database
              image: my-image
              volumeMounts:
                - name: data
                  mountPath: /data  # wherever the service stores its data
          volumes:
            - name: data
              persistentVolumeClaim:
                claimName: {{ .Values.my_exclusive_volume.name }}
    ```

#### StorageClass disk

When a service needs a disk of its own but doesn't use an Orion Admin mount, let the user name a StorageClass
and a size, and create the PVC in the chart. This is the usual pattern for cluster-level plugins,
which can't use `shared-volume` or `exclusive-volume`. On-prem the class is usually `longhorn`, from the
[Longhorn Storage](plugins/Storage/longhorn.md) plugin. On EKS it is usually `gp3`.

`terra.yaml` has no StorageClass picker, so use a `string` field. Leave it optional and empty means the
cluster's default StorageClass:

```yaml linenums="1" title="my-plugin/terra.yaml"
fields:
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

```yaml linenums="1" title="my-plugin/templates/pvc.yaml"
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

Mount `claimName: {{ .Release.Name }}-data` in the service's pod, with the same one-pod rules as an
exclusive volume. If the plugin installs an upstream chart, pass the class into that chart's
persistence settings instead of creating the PVC yourself. Examples in this repo:
`plugins/simple-ldap/templates/pvc.yaml` (own PVC) and `plugins/slinky/` (a StatefulSet
`volumeClaimTemplates` entry for the accounting database, and the class passed to the upstream Slurm
chart).

### Workload template storage

Workload templates don't pick mounts from a dropdown. The admin has already set up the
workspace's mounts in Orion Admin, and the workload's job is to **pick them up** when it launches. At
launch, the workspace's shared mounts are passed to the embedded chart as the `volumes` and
`volumeMounts` values, and the chart has to add them to its pod.

!!! warning "Without the loop, the workload gets no shared storage"
    [Kuiper](https://docs.juno-innovations.com/Orion-Documentation/latest/kuiper/intro/) does not add
    the mounts for you. A workload chart that leaves out the `volumes` /
    `volumeMounts` loop launches normally but never sees `/apps`, project shares or any other
    Orion Admin mount, so software installed by a `shared-volume` plugin is missing from the workload.

See [Workload Templates → Storage](workload-templates.md#storage) for the loop and the less common case
of a workload that needs a private disk of its own for app data.
