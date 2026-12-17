# TopoMojo Helm Chart

[TopoMojo](https://cmu-sei.github.io/crucible/topomojo/) is the [Crucible](https://cmu-sei.github.io/crucible/) application for designing labs and challenges using a simple user interface. Deploy and configure virtual machines, define networks, and write a guide.

This Helm chart deploys TopoMojo with both [API](https://github.com/cmu-sei/TopoMojo) and [UI](https://github.com/cmu-sei/TopoMojo-ui) components.

## Prerequisites

- Kubernetes 1.19+
- Helm 3.0+
- PostgreSQL or SQL Server database
- Identity provider (e.g., [Keycloak](https://www.keycloak.org/)) for OAuth2/OIDC authentication
- Supported Hypervisor (VMware vSphere/vCenter or Proxmox). Note that each TopoMojo instance supports either vSphere or Proxmox, not both simultaneously.
- Persistent storage for VM files and ISOs

## Installation

```bash
helm repo add sei https://cmu-sei.github.io/helm-charts
helm install topomojo sei/topomojo -f values.yaml
```

## TopoMojo API Configuration

The following are configured via the `topomojo-api.env` settings. These TopoMojo API settings reflect the application's [appsettings.conf](https://github.com/cmu-sei/TopoMojo/blob/main/src/TopoMojo.Api/appsettings.conf) which may contain more settings than are described here.

### General Settings

| Setting | Description | Default |
|---------|-------------|---------|
| `PathBase` | Path base for virtual directory hosting (e.g., `/tm` when serving from a subpath) | `""` |

### Database Settings

| Setting | Description | Values | Example |
|---------|-------------|--------|---------|
| `Database__Provider` | Database type | `InMemory`, `PostgreSQL`, `SqlServer` | `InMemory` |
| `Database__ConnectionString` | Database connection string | Connection string | `Server=postgres;Port=5432;Database=topomojo;Username=topomojo;Password=PASSWORD;` |
| `Database__AdminId` | Initial admin user ID (subject claim) | GUID or email | `<GUID>` |
| `Database__AdminName` | Initial admin display name | String | `Admin` |

**Important:**
- `InMemory` is for development only - data is lost on restart
- For production, use `PostgreSQL` or `SqlServer`
- `AdminId` should match the user's subject claim from your identity provider

### Cache Settings

| Setting | Description | Default |
|---------|-------------|---------|
| `Cache__RedisUrl` | Redis connection URL for distributed caching. Leave empty to use the default in-process cache. | `""` |
| `Cache__Key` | Cache key prefix used to namespace entries in the cache store. | `""` |
| `Cache__SharedFolder` | Path to a shared folder used for file-based cache sharing between replicas. | `""` |

### Authentication (OIDC)

| Setting | Description | Default |
|---------|-------------|---------|
| `Oidc__Authority` | Identity provider URL | `http://localhost:5000` |
| `Oidc__Audience` | Expected audience in tokens | `topomojo-api` |
| `Oidc__ServiceAccountClientIdClaimType` | JWT claim type used to identify service account clients. Set to `"null"` to disable client credentials authentication. | `client_id` |

#### Identity Provider Role Mapping

TopoMojo can ingest roles from the identity provider. For example, an identity administrator can add roles like administrator, builder, or any custom role of their choosing and configure TopoMojo's API to map those IDP roles to TopoMojo roles.

Use the `Oidc__UserRolesClaimPath` setting to provide the JWT path to identity role assignments.

You can add any number of unique entries in this format to TopoMojo API's configuration to map an identity role to a TopoMojo role. For example, if you want to map users with the identity role "powerUser" to the TopoMojo role "Builder", you'd add an entry that looks like this: `Oidc__UserRolesClaimMap__powerUser = Builder`.

**If you specify any Oidc__UserRolesClaimMap__\* values in your application configuration, no default mappings will be applied.** If you don't specify any claim mappings, you'll automatically receive the default mappings.

**Upgrade note for `2.13.0`:** a mapping to `Disabled` (for example `Oidc__UserRolesClaimMap__banned: Disabled`) is ignored, and the API logs a warning at startup naming it. Before upgrading, set the role of each user the mapping kept out to **Disabled** in TopoMojo's admin Users tab; a user with that role can't sign in whatever role the identity provider gives. For people who have never signed in to TopoMojo, and so have no TopoMojo account to disable, deny them access to TopoMojo's client at the identity provider. `2.13.0` also requires the Administrator role for any account that registers gamespaces for other players, so give the TopoMojo account behind Gameboard or the Moodle plugin that role before upgrading.

| Setting | Description | Default |
|---------|-------------|---------|
| `Oidc__UserRolesClaimPath` | Path to roles in JWT | `realm_access.roles` (Keycloak default). <br> Set this to `""` to disable IDP role mapping. |
| `Oidc__UserRolesClaimMap__[identityRoleName]` | Identity role name to map to TopoMojo role | Default mapping below. |

##### Default Mapping
```yaml
topomojo-api:
  env:
    Oidc__UserRolesClaimPath: "realm_access.roles"         # Keycloak default roles path
    Oidc__UserRolesClaimMap__administrator: Administrator  # Full access
    Oidc__UserRolesClaimMap__builder: Builder              # Create/manage workspaces
    Oidc__UserRolesClaimMap__creator: Creator              # Create gamespaces
    Oidc__UserRolesClaimMap__observer: Observer            # Read-only
    Oidc__UserRolesClaimMap__user: User                    # Standard user
```

### Certificate Trust

Trust custom certificate authorities by referencing a Kubernetes ConfigMap that contains the CA bundle.

```yaml
topomojo-api:
  certificateMap: "custom-ca-certs"
```

### File Storage

TopoMojo writes uploaded files to several directories inside the API pod. The most important is the path that holds ISOs, because ISOs ultimately need to be written where the hypervisor can read them. There are two ways the chart can deliver an uploaded ISO to the hypervisor:

| Mode | Where TopoMojo writes the file | Where the hypervisor reads from | When to use |
|---|---|---|---|
| **Mounted ISO datastore** (default) | `FileUpload__IsoRoot` — a path inside the container backed by the storage the hypervisor also uses | The same storage, mounted on ESXi as a vSphere datastore or as the Proxmox ISO storage named in `Pod__IsoStore` | When TopoMojo can mount the hypervisor's ISO storage. For Proxmox the path must end in `/template/iso`. |
| **Datastore API upload** (`FileUpload__UseDatastoreApi: true`) | `FileUpload__TempRoot` — a transient staging dir on the API pod, then uploaded over HTTP | The vSphere datastore or Proxmox ISO storage named in `Pod__IsoStore`, populated by the upload | VMware Cloud on AWS, or any environment where the hypervisor cannot mount your share. Proxmox datastore uploads require TopoMojo `2.9.1` or later. |

In mounted-datastore mode, `IsoRoot` is the *final destination* — the file is written once and stays there, visible to both TopoMojo and the hypervisor through the shared mount. In datastore-API mode, `TempRoot` is just a staging area: the file is written there, optionally wrapped in an ISO, uploaded over HTTP to the vSphere datastore through vCenter or directly to the Proxmox ISO storage, and then reaped by the Janitor when stale.

`TempRoot` is therefore unrelated to `IsoRoot`. They never both contain the same file. `TempRoot` is only read when `UseDatastoreApi=true`; `IsoRoot` is only used as a destination when `UseDatastoreApi=false`. Both are still set on the chart at all times — they're just unused in the mode they don't apply to.

#### Path settings

| Setting | Description | Chart default |
|---------|-------------|---------------|
| `FileUpload__TopoRoot` | Root directory for workspace import/export zips and other persistent files. Backed by the topomojo PVC mount. | `/mnt/tm` |
| `FileUpload__IsoRoot` | Directory for ISO files in mounted-datastore mode. Must be accessible to both TopoMojo and the hypervisor — typically an NFS share ESXi mounts as a vSphere datastore, or the mount of the Proxmox ISO storage, in which case the path must end in `/template/iso`. Unused when `FileUpload__UseDatastoreApi=true`. | `/mnt/tm/isos` |
| `FileUpload__DocRoot` | Directory where workspace document images are stored and served. Points at the chart's dedicated `wwwroot/docs` mount so uploaded images are served by ASP.NET's static-file handler. | `/home/app/wwwroot/docs` |
| `FileUpload__TempRoot` | Staging directory for datastore-API uploads. Backed by a subdirectory on the topomojo PVC; the vol-permissions init container creates and chowns it. Override only if you have provisioned alternative storage yourself. Unused when `FileUpload__UseDatastoreApi=false`. | `/mnt/tm/_iso-staging` |

**Important**
- These paths must be on persistent storage for data to remain after a pod restart.
- **Mounted-datastore mode:** the chart default `FileUpload__IsoRoot` points at the topomojo PVC, which is *not* readable by the hypervisor. Override it to a path mounted from the same storage your hypervisor uses (the datastore or ISO storage named in `Pod__IsoStore`); otherwise uploaded ISOs never reach the hypervisor.
- **Datastore-API mode:** `TempRoot` does **not** need to be visible to the hypervisor — only the API pod writes to it. ISOs reach the hypervisor over HTTP, via vCenter for vSphere or the Proxmox API for Proxmox.
- See the [Storage Section](#storage) for more information on storage.

#### Datastore-API upload settings

In environments where the ESXi hosts cannot mount the shared NFS share
backing `Pod__IsoStore` — most notably **VMware Cloud on AWS**, where
the SDDC's hosts can only see datastores presented by the SDDC itself
(vSAN or attached VMFS) — set `FileUpload__UseDatastoreApi: true`.
TopoMojo will stage uploads to `FileUpload__TempRoot` and then HTTP PUT
them to the vSphere datastore named in `Pod__IsoStore` through vCenter.
The chart provisions `TempRoot` automatically; no extra storage values
are required.

As of TopoMojo `2.9.1` this mode also works with Proxmox: uploads are staged to `FileUpload__TempRoot` and pushed to the Proxmox storage named in `Pod__IsoStore` through the Proxmox API, so no mounted `/template/iso` share is required and `FileUpload__IsoRoot` is unused.

To enable:

```yaml
topomojo-api:
  env:
    FileUpload__UseDatastoreApi: true
```

Optional tuning knobs (defaults shown):

| Setting | Description | Default |
|---------|-------------|---------|
| `FileUpload__MaxFileBytes` | Max upload size in bytes (`0` for unlimited) | `0` |
| `FileUpload__UploadTimeoutMinutes` | HTTP timeout for the datastore upload. The chart ships a commented suggestion of `180` for large ISOs. | `60` |
| `FileUpload__TempFileExpirationHours` | Stale temp file cleanup threshold | `24` |

Existing NFS-mount deployments leave `FileUpload__UseDatastoreApi`
unset (the default is `false`) and behavior is unchanged.

### Core Application Settings

| Setting | Description | Default |
|---------|-------------|---------|
| `Core__DefaultGamespaceMinutes` | Default gamespace duration in minutes | `120` |
| `Core__DefaultGamespaceLimit` | Max concurrent gamespaces, set on each user when TopoMojo creates them (0=unlimited). Changing it doesn't affect existing users; edit their limit in the admin Users tab. | `0` |
| `Core__DefaultWorkspaceLimit` | Max workspaces a user can create, set on each user when TopoMojo creates them (0=none; Creator role and above aren't limited). Changing it doesn't affect existing users; edit their limit in the admin Users tab. | `0` |
| `Core__DefaultTemplateLimit` | Max templates per workspace, set on each workspace when a user below the Creator role creates it. Changing it doesn't affect existing workspaces; edit their limit in the admin Workspaces tab. | `3` |
| `Core__DefaultUserScope` | Scope added to every user's scope when matching workspace audiences, so a workspace audience with this value is open to all users | `everyone` |
| `Core__ReplicaLimit` | Maximum **Replicas** value on a template | `5` |
| `Core__GameEngineIsoFolder` | Folder name within the ISO store used by the game engine | `static` |
| `Core__LaunchUrl` | URL path used for gamespace launch links | `/lp` |
| `Core__DocPath` | Server-relative path where workspace document assets are served from | `wwwroot/docs` |
| `Core__AllowUnprivilegedVmReconfigure` | Allow unprivileged users to set VM networks to reserved network segments | `false` |
| `Core__AllowPrivilegedNetworkIsolationExemption` | On vSphere, let Builders connect a VM to any hypervisor network, not only the workspace's networks and the shared networks | `false` |
| `Core__CapacityHeadroomPercent` | Share of each host's memory, in percent, held back before the workspace capacity estimate (`GET api/workspace/{id}/capacity`) counts it free. The estimate is advisory; nothing is reserved. The admin dashboard's **Hypervisor Capacity** shows raw use, without headroom. Values are limited to 0–90. | `20` |
| `Core__CapacityCacheSeconds` | How long, in seconds, a hypervisor capacity read is reused, by both the workspace estimate and the admin dashboard. TopoMojo UI `2.9.0`'s dashboard always says its figures can be up to 30 seconds old; its "as of" time shows when they were read. | `30` |
| `Core__EnableTemplateSources` | Show admins the **Disks** tab, which lists the disks (vSphere) or template VMs (Proxmox) a template can deploy from. On vSphere it searches the whole disk store each time the tab loads. | `false` |

#### Janitor Settings

The Janitor cleans up idle workspace VMs, orphaned workspace documents and, from TopoMojo `2.13.0`, orphaned ISOs, and reports stale workspaces. A workspace counts as *published* when its audience isn't empty. Durations use a number and a unit: `s`, `m` (minutes), `d`, `w` or `y`, such as `1d`, `1w` or `1y`. Hours (`h`) aren't accepted, and a value TopoMojo can't read counts as 0.

| Setting | Description | Default |
|---------|-------------|---------|
| `Core__Expirations__DryRun` | Report idle workspace VMs, orphaned workspace documents and orphaned ISOs without removing them. Set to `false` to let the Janitor remove them. Stale workspaces are always report-only. | `true` |
| `Core__Expirations__IdleWorkspaceVmsExpiration` | Remove workspace VMs idle longer than this. Only the deployed VMs are removed; the workspace's templates and saved disks aren't affected. | `1d` |
| `Core__Expirations__UnpublishedWorkspaceTimeout` | Report unpublished workspaces idle longer than this | `1w` |
| `Core__Expirations__InactiveWorkspaceExpiration` | Report published workspaces with no launches for longer than this | `1y` |

**Upgrade notes for `2.13.0`:**

- Whatever `Core__Expirations__DryRun` is set to, deleting a workspace deletes the ISOs uploaded to it that no template or active gamespace in this instance still uses.
- With `Core__Expirations__DryRun: false`, the Janitor also deletes ISOs left in the ISO store by workspaces that don't exist in this instance's database. Review the `OrphanedIso` entries in a dry-run report before turning it off.
- Deleted ISOs can't be recovered by rolling back. If several TopoMojo instances share one ISO store, one instance can delete ISOs another still uses: the sweep doesn't know the other instance's workspaces, and a workspace imported between instances can keep its id, so deleting it on one instance removes ISOs both use. Give each instance its own ISO store. Keeping `Core__Expirations__DryRun: true` on all of them stops only the Janitor sweep, not deletion with a workspace.
- Chart versions `0.11.0` to `0.14.0` set `Core__Expirations__UnpublishedWorkspaceTimeout` and `Core__Expirations__InactiveWorkspaceExpiration` to `""`, which TopoMojo reads as 0, so the Janitor reported every workspace as stale. If a values file saved from one of them, or the overrides stored in your release (`helm get values <release>`), still has those two empty keys, remove them or set them to `1w` and `1y` when you upgrade. If you upgrade with `--reuse-values`, Helm also keeps the earlier chart's defaults, which `helm get values` doesn't show: check `helm get values --all <release>`, or upgrade with `--reset-then-reuse-values` so this chart's defaults apply. That flag still keeps stored overrides, so if the empty keys are among them, set them to `1w` and `1y` explicitly, or pass your cleaned values with `--reset-values`.

### OpenAPI/Swagger

| Setting | Description | Example |
|---------|-------------|---------|
| `OpenApi__Enabled` | Enable the built-in Swagger/OpenAPI UI and JSON endpoint. | `false` (Default) |
| `OpenApi__ApiName` | Display name for the API in the Swagger/OpenAPI UI. | `TopoMojo API` (Default) |
| `OpenApi__Client__ClientId` | OAuth2/OpenID Connect client ID used for authenticating via the Swagger UI. | `topomojo-swagger` |

### Mock Hypervisor Configuration

**Without a hypervisor** (`Pod__Url` empty), TopoMojo runs in "mock hypervisor" mode for testing.

### vSphere Configuration

See the [TopoMojo documentation](https://github.com/cmu-sei/TopoMojo/blob/main/docs/vSphere.md) for more details and an example vSphere configuration.

| Setting | Description | Example |
|---------|-------------|---------|
| `Pod__HypervisorType` | Set to `Vsphere` for vSphere mode | `Vsphere` |
| `Pod__IgnoreCertificateErrors` | Skip TLS validation of the hypervisor API certificate. Debug use only; prefer [Certificate Trust](#certificate-trust). | `false` |
| `Pod__Url` | vCenter SDK URL | `https://vcenter.example.com/sdk` |
| `Pod__User` | vCenter username | `topomojo@vsphere.local` |
| `Pod__Password` | vCenter password | `abcd1234` |
| `Pod__PoolPath` | vSphere resource pool path | `/Datacenter/host/Cluster/Resources/TopoMojo` |
| `Pod__VmStore` | Datastore for running VM files | `[datastore1] _run/` |
| `Pod__DiskStore` | Datastore for virtual disks | `[datastore1] topomojo/` |
| `Pod__IsoStore` | Datastore for ISO files | `[nfs-isos] iso/` |
| `Pod__Uplink` | Virtual switch for VM networking | `dvs-topomojo` or `vSwitch0` or `vmc-hostswitch` |
| `Pod__Vlan__Range` | Available VLAN IDs for isolation | `100-200` or `10,20,30-40` |
| `Pod__IsNsxNetwork` | Set to `true` when using NSX Networking. | `false` (default) |
| `Pod__TicketUrlHandler` | Method used to construct VM console ticket URLs. | `querystring` |
| `Pod__Sddc__AuthUrl` | When using a VMware Cloud SDDC, set the URL for SDDC authentication. | `https://console.cloud.vmware.com/csp/gateway/am/api/auth/api-tokens/authorize` |
| `Pod__Sddc__MetadataUrl` | When using a VMware Cloud SDDC, set the URL used to read SDDC Metadata such as the NSX endpoint URLs | `https://vmc.vmware.com/vmc/api/orgs/<org_id>/sddcs/<sddc_id>` |
| `Pod__Sddc__ApiKey` | When using a VMware Cloud SDDC, set the value of an API key for authentication | `api_key` |
| `Pod__Sddc__ApiUrl` | SDDC/vSphere API base URL for direct API calls (distinct from MetadataUrl). | `""` |
| `Pod__Sddc__SegmentApiPath` | NSX-T API path used to manage SDDC network segments. | `policy/api/v1/infra/tier-1s/cgw/segments` |
| `Pod__Sddc__CertificatePath` | Path to a client certificate file used for SDDC API authentication. | `""` |
| `Pod__Sddc__CertificatePassword` | Password for the SDDC client certificate. | `""` |
| `Pod__ExcludeNetworkMask` | Exclude network segments from TopoMojo | `vmcloud` |
| `Pod__KeepAliveMinutes` | Connection keepalive interval | `10` |
| `Pod__DebugVerbose` | Enable verbose hypervisor logging | `false` |
| `Pod__Vlan__Reservations__*__Id` | VLAN ID for a reserved VLAN segment made available to elevated users. This is useful for providing a shared/persistent VLAN segment for accessing the internet (commonly called `bridge-net`). <br> Replace the `*` with an index (e.g., `0`, `1`, etc.) Reserve multiple segments by defining this key multiple times with a different index.  | `200` |
| `Pod__Vlan__Reservations__*__Name` | VLAN name for a reserved VLAN segment made available to elevated users. This is useful for providing a shared/persistent VLAN segment for accessing the internet (commonly called `bridge-net`). <br> Replace the `*` with an index (e.g., `0`, `1`, etc.) Reserve multiple segments by defining this key multiple times with a different index.  | `bridge-net` |

#### vSphere Storage Notes
- Storage Path Format: `[datastore-name] path/`
- Use Block Storage (VMFS/VSAN) for `VmStore` and `DiskStore`
- NFS Storage: Required for `IsoStore` (must be accessible to both TopoMojo and ESXi hosts)

#### vSphere Networking Notes
- Format: Comma-separated ranges or individual VLANs
- VLANs must be trunked on physical network
- Required for network isolation between labs
- Only users with elevated permissions can use reserved VLANs unless `Core__AllowUnprivilegedVmReconfigure` is set to `true`.

#### Console Proxy

TopoMojo can proxy VM console connections through an nginx ingress.

Example:

```yaml
topomojo-api:
  env:
    Core__ConsoleHost: connect.example.com

  consoleIngress:
    deployConsoleProxy: true
    hosts:
      - host: connect.example.com
        paths: []
    tls:
      - secretName: console-tls
        hosts:
          - connect.example.com
```

##### Requirements
- Nginx ingress controller must allow snippet annotations:
  - `allow-snippet-annotations: true`
  - `annotations-risk-level: critical`

##### How it works
- UI connects to: `wss://connect.example.com/console/ticket/TICKET?vmhost=10.4.52.68`
- Nginx proxies to: `https://10.4.52.68/ticket/TICKET`

##### When to use
- vCenter hosts are on private network unreachable from browsers
- Additional security layer for console connections
- Centralized TLS termination


### Proxmox Configuration

See the [TopoMojo documentation](https://github.com/cmu-sei/TopoMojo/blob/main/docs/Proxmox.md) for more details and an example Proxmox configuration. **There are several prerequisite configurations outlined in that documentation.**

**Upgrade note for `2.9.1`:** TopoMojo now validates Proxmox API certificates. It previously ignored `Pod__IgnoreCertificateErrors` on Proxmox and never validated. Before upgrading, deployments whose PVE nodes serve self-signed or otherwise untrusted certificates must either set `Pod__IgnoreCertificateErrors: true` or make the certificate trusted (see [Certificate Trust](#certificate-trust)), or every Proxmox API call will fail.

| Setting | Description | Example |
|---------|-------------|---------|
| `Pod__HypervisorType` | Set to `Proxmox` for Proxmox mode | `Proxmox` |
| `Pod__Url` | Set to the URL of your primary Proxmox node | `https://proxmox.local` |
| `Pod__AccessToken` | Proxmox authentication access token | `root@pam!TopoMojo=4c4fbe1e-b31e-55a9-9fg0-2de4a411cd23` |
| `Pod__SDNZone` | Name of the Proxmox SDN Zone to use for VM networking (VXLAN is the only supported type) | `topomojo` |
| `Pod__Password` | (Optional) Set this to the password of the **root** user account to enable Guest Settings support. <br>If no password or an invalid root password is provided, Guest Settings will be disabled. | `<root-password>` |
| `Pod__Vlan__ResetDebounceDuration` | (Optional) Number of milliseconds to wait after a virtual network operation is initiated before reloading Proxmox's SDN. | `2000` |
| `Pod__Vlan__ResetDebounceMaxDuration` | (Optional) Maximum number of milliseconds TopoMojo will debounce before it reloads Proxmox's SDN following a network operation. | `5000` |
| `Pod__IsoStore` | Datastore for ISO files | `iso` |
| `FileUpload__IsoRoot` | Mounted-datastore mode only. Path mounted to the container that ISOs uploaded through TopoMojo will be saved to - should map to the same storage as `Pod__IsoStore`. **For Proxmox deployments, this path must end with `/template/iso`.** Not required when `FileUpload__UseDatastoreApi` is `true`, which uploads through the Proxmox API instead. | `/mnt/isos/template/iso` |
| `Pod__IgnoreCertificateErrors` | Skip TLS validation of the Proxmox API certificate. Debug use only; prefer [Certificate Trust](#certificate-trust). See the upgrade note above. | `false` |
| `Pod__IsoScopeSeparator` | (Optional) Separator folded into an uploaded ISO filename to carry workspace scope, as `{workspaceId}{separator}{filename}`, because a Proxmox ISO store is flat. Proxmox rewrites any character outside `[-a-zA-Z0-9_.]`. The legacy `{workspaceId}#{filename}` layout stays readable and deletable. | `__` |
| `Pod__EnableHA` | Register deployed VMs as cluster HA resources so the Proxmox Cluster Resource Scheduler (CRS) can place and rebalance them. Also required for workspace Host Affinity on Proxmox. See [High Availability and CRS](#high-availability-and-crs) below. | `false` |
| `Pod__RequireHA` | Fail a deployment when a VM cannot be registered as an HA resource, rather than deploying it un-managed. No effect unless `Pod__EnableHA` is `true`. | `false` |
| `Pod__HaAutoRebalance` | Allow CRS to migrate HA managed VMs during automatic rebalancing. No effect unless `Pod__EnableHA` is `true`. | `true` |
| `Pod__HaMaxRestart` | Maximum times the HA manager retries starting a VM on a node after a failed start. Leave unset for the Proxmox default. | `1` |
| `Pod__HaMaxRelocate` | Maximum times the HA manager retries relocating a VM that fails to start. Leave unset for the Proxmox default. | `1` |

#### High Availability and CRS

By default TopoMojo picks a node when it deploys a VM and the VM stays there for its lifetime. Proxmox's [Cluster Resource Scheduler](https://pve.proxmox.com/wiki/High_Availability#ha_manager_crs) only places and rebalances VMs registered as cluster HA resources, so it has no effect on a default installation. Setting `Pod__EnableHA: true` registers each deployed VM as an HA resource with `auto_rebalance` enabled, letting CRS choose the node a VM starts on and move it later as cluster load changes.

Prerequisites, all on the Proxmox side:

- Proxmox **9** — HA rules and the per-resource `auto_rebalance` option are PVE 9 features.
- At least three nodes, so the cluster can hold quorum.
- VM disks on **shared** storage (Ceph, NFS, iSCSI). TopoMojo deploys linked clones, and a linked clone on node-local storage cannot be migrated, so CRS cannot rebalance it.
- CRS enabled in `/etc/pve/datacenter.cfg`, for example `crs: ha=static,ha-rebalance-on-start=1`. The `ha-rebalance-on-start=1` part is what makes CRS pick the best node when a VM starts.
- VMs with the VNC clipboard enabled can only be live migrated on PVE 9.1 or later, and only when the VM's QEMU machine version is 10.1 or later. A VM pinned to an older machine version will not be moved by CRS.

With HA enabled the HA manager owns VM power state, and a VM may not be on the node it was cloned to — TopoMojo resolves the current node before console, save, reconfigure, and delete operations. If registering an HA resource fails the deployment still succeeds and the VM is simply not HA managed, unless `Pod__RequireHA` is `true`, in which case the clone is destroyed and the deployment fails. See the [TopoMojo Proxmox documentation](https://github.com/cmu-sei/TopoMojo/blob/main/docs/Proxmox.md#high-availability-and-crs) for the full behavior list and for guidance on updating templates that predate PVE 9.1.

These settings require TopoMojo API `2.9.1` or later.

### Helm Deployment Configuration

The following are configurations for the TopoMojo API Helm Chart rather than application configurations.

#### Ingress
Configure the ingress to allow connections to the application (typically uses an ingress controller like [ingress-nginx](https://github.com/kubernetes/ingress-nginx)).

```yaml
  ingress:
    enabled: true
    className: nginx
    # optional ingress annotations to adjust ingress behavior
    annotations:
      nginx.ingress.kubernetes.io/proxy-read-timeout: '3600'
      nginx.ingress.kubernetes.io/proxy-send-timeout: '3600'
      nginx.ingress.kubernetes.io/proxy-body-size: 30m
      nginx.ingress.kubernetes.io/use-regex: "true"

    hosts:
      - host: topomojo.example.com
        paths:
          - path: /tm/(api|hub|docs|theme)
            pathType: ImplementationSpecific
    tls:
      - secretName: tls-secret-name # this tls secret should already exist
        hosts:
         - topomojo.example.com
```

#### Storage
Configure TopoMojo to use a new/existing Kubernetes Persistent Volume Claim (see the Kubernetes documentation for creating [Persistent Volumes and Persistent Volume Claims](https://kubernetes.io/docs/tasks/configure-pod-container/configure-persistent-volume-storage/)).

```yaml
topomojo-api:
  storage:
    # Option 1: Use existing PVC
    existing: "topomojo-storage"

    # Option 2: Create new PVC
    size: "100Gi"
    mode: ReadWriteOnce
    class: "nfs-client"
```

The chart does not impose a default `storage.size` — operators choose a value appropriate for their usage based on factors such as: workspace import/export volume, document-image footprint, and ISO uploads (if using datastore-API mode).

##### Sizing for ISO uploads (datastore-API mode only)

This guidance **only applies when `FileUpload__UseDatastoreApi: true`**. In NFS mode (the default), uploaded ISOs are written directly to the NFS share backing `Pod__IsoStore` and never touch this PVC, so PVC sizing is governed only by `TopoRoot` (workspace export data) and `DocRoot` (documents and images).

When the datastore-API upload feature is enabled, TopoMojo stages each upload at `FileUpload__TempRoot` (a subdirectory on this PVC) before HTTP PUT to vSphere. Sizing this directory has to account for two cases:

- **Non-ISO uploads are wrapped into an ISO before transfer.** A user can upload any file (e.g., an installer or media file) and TopoMojo will build a `.iso` container around it. During that wrap step the staging directory holds *both* the original file *and* the generated ISO — roughly **2× the original size** — until the wrap completes. The original is then deleted immediately, before the upload to vCenter starts.

To size the PVC:

1. **Cap per-upload size** by setting `FileUpload__MaxFileBytes` to a non-zero value. The chart default of `0` means unlimited. Pick a size based on the largest file you expect operators to upload (ISO or otherwise).
2. **Allow at least 4× `FileUpload__MaxFileBytes`** of headroom on top of your normal `TopoRoot` working set. This covers a few concurrent uploads in flight (each transiently 2× during the ISO wrap step for non-ISO files). Environments expecting many simultaneous uploaders should size higher.
3. **Shorten `FileUpload__TempFileExpirationHours`** if mid-upload crashes are leaving residue — successful and failed uploads both clean up immediately, so this knob only governs how long files orphaned by an unclean pod restart linger.

Example for a deployment expecting up to 20 GB ISOs:

```yaml
topomojo-api:
  storage:
    size: "100Gi"  # ~80Gi staging headroom + TopoRoot working set
  env:
    FileUpload__UseDatastoreApi: true
    FileUpload__MaxFileBytes: 21474836480  # 20 GB cap
```

#### Volume Permissions

On startup, an init container chowns the paths under `FileUpload__TopoRoot` and `FileUpload__DocRoot` to UID/GID `1654` (the .NET runtime user). Set `SKIP_VOL_PERMISSIONS` to `"true"` to skip this step — for example, when using a storage class that handles ownership automatically or when the pod runs with a different security context.

```yaml
topomojo-api:
  env:
    SKIP_VOL_PERMISSIONS: "true"
```

#### Extra Environment Sources

Inject additional environment variables into the API container from existing Kubernetes Secrets or ConfigMaps using `extraEnvFrom`. This is useful for integrating with external secret managers such as AWS Secrets Manager (via the [External Secrets Operator](https://external-secrets.io/)) or HashiCorp Vault.

```yaml
topomojo-api:
  extraEnvFrom:
    - secretRef:
        name: my-secret
    - configMapRef:
        name: my-configmap
```

Each entry follows the standard Kubernetes [`envFrom`](https://kubernetes.io/docs/tasks/configure-pod-container/configure-pod-configmap/#configure-all-key-value-pairs-in-a-configmap-as-container-environment-variables) spec and supports both `secretRef` and `configMapRef`.

### Logging Settings

| Setting | Description | Default |
|---------|-------------|---------|
| `Logging__Console__DisableColors` | Disable ANSI color codes in console log output (useful in environments that don't support color). | `false` |
| `Logging__LogLevel__Default` | Default minimum log level for all categories. Valid values: `Trace`, `Debug`, `Information`, `Warning`, `Error`, `Critical`, `None`. | `Information` |

### OpenTelemetry

TopoMojo.Api is wired with [Crucible.Common.ServiceDefaults](https://github.com/cmu-sei/crucible-common-dotnet/tree/main/src/Crucible.Common.ServiceDefaults), which auto-enables [OpenTelemetry](https://opentelemetry.io/) logs/traces/metrics. Configure the OTLP exporter endpoint and service name for TopoMojo to send OTLP to an OpenTelemetry Collector (e.g., [Otel Collector](https://opentelemetry.io/docs/collector/) or [Grafana Alloy](https://grafana.com/docs/alloy/latest/)):

```yaml
topomojo-api:
  env:
    # This can be a kubernetes service address if the collector is running in the cluster
    OTEL_EXPORTER_OTLP_ENDPOINT: http://otel-collector:4317

    # Optional: force HTTP instead of the default gRPC protocol
    # OTEL_EXPORTER_OTLP_PROTOCOL: http/protobuf
    # Optional: override the service name reported to collectors
    # OTEL_SERVICE_NAME: topomojo-api

    # These settings toggle ServiceDefaults configurations for Otel
    # The values listed here are the defaults
    # OpenTelemetry__AddAlwaysOnTracingSampler: false
    # OpenTelemetry__AddConsoleExporter: false
    # OpenTelemetry__AddPrometheusExporter: false
    # OpenTelemetry__IncludeDefaultActivitySources: true
    # OpenTelemetry__IncludeDefaultMeters: true
```

| Setting | Description | Default |
|---------|-------------|---------|
| `OpenTelemetry__AddAlwaysOnTracingSampler` | Always sample every trace (useful for development; not recommended in high-traffic production) | `false` |
| `OpenTelemetry__AddConsoleExporter` | Export traces and metrics to stdout in addition to the OTLP endpoint | `false` |
| `OpenTelemetry__AddPrometheusExporter` | Expose a `/metrics` scrape endpoint for Prometheus | `false` |
| `OpenTelemetry__IncludeDefaultActivitySources` | Register the default ASP.NET Core, HttpClient, and EF Core activity sources | `true` |
| `OpenTelemetry__IncludeDefaultMeters` | Register the default ASP.NET Core, HttpClient, and runtime meters | `true` |

#### Default metrics from ServiceDefaults
- Instrumentations: ASP.NET Core, HttpClient, Entity Framework Core, .NET runtime, and process resource metrics.
- Built-in meters: `Microsoft.AspNetCore.Hosting`, `Microsoft.AspNetCore.Server.Kestrel`, `System.Net.Http`, `System.Net.NameResolution`, `Microsoft.EntityFrameworkCore`, plus runtime/process meters.
- Resource attribute `service_name` defaults to `topomojo-api` (or your `OTEL_SERVICE_NAME` override).

#### Custom Start Script

For custom initialization (e.g., trusting CA certificates):

```yaml
topomojo-api:
  customStart:
    command: ['/bin/sh']
    args: ['/home/app/start/start.sh']
    files:
      start.sh: |
        #!/bin/sh
        cp /home/app/start/*.crt /usr/local/share/ca-certificates
        update-ca-certificates
        cd /home/app && exec ./TopoMojo.Api
      custom-ca.crt: |
        -----BEGIN CERTIFICATE-----
        ...
        -----END CERTIFICATE-----
```
#### UI Branding
Configure this variable in the API environment settings area and specify the location and name of the file which is already mounted in the volume.

| Setting | Description | Example |
|---------|-------------|---------|
| `UI__Branding__BackgroundImageUrl` | Set the location and name of the file. | `theme/background.png` |


## TopoMojo UI Configuration

Use `settingsYaml` to configure settings for the Angular UI application. Example settings are provided in the [application repository](https://github.com/cmu-sei/topomojo-ui/blob/main/projects/topomojo-work/src/assets/example-settings.json).

| Setting | Description | Example |
|---------|-------------|---------|
| `appname` | The display name of the application shown in the UI and browser title. | `TopoMojo` |
| `docsUrl` | Overrides the documentation link shown on the UI "About" page. Defaults to the Crucible TopoMojo docs if not set. | `https://cmu-sei.github.io/crucible/topomojo` |
| `disableExternalLinks` | Set to `true` in air-gapped/restricted environments to remove external linking from the UI. | `true` |
| `oidc.client_id` | The OIDC client identifier used when authenticating the UI with the identity provider. | `topomojo-ui` |
| `oidc.authority` | The base URL of the identity provider (OIDC authority) that issues tokens. | `https://identity.example.com` |
| `oidc.redirect_uri` | The URL where users are redirected after a successful login via OIDC. | `https://topomojo.example.com/oidc` |
| `oidc.silent_redirect_uri` | The hidden iframe endpoint used for silently renewing tokens without user interaction. | `https://topomojo.example.com/oidc-silent.html` |
| `oidc.response_type` | The OAuth2 flow response type to request during login, typically `code` for PKCE authorization code flow. | `code` |
| `oidc.scope` | The list of identity and API scopes requested during authentication. | `openid profile topomojo-api` |
| `oidc.automaticSilentRenew` | Enables automatic background token refresh before expiration to maintain user sessions. | `true` |
| `oidc.useLocalStorage` | Stores authentication tokens in localStorage instead of sessionStorage to persist login across browser sessions. | `true` |
| `HeaderBarSettings.enabled` | Show or hide the classification banner. It shows only when `enabled` is `true`, `classification_text` or `message_text` is not empty, and TopoMojo is not framed by another page | `false` |
| `HeaderBarSettings.banner_background_color` | Background color of the banner (hex with alpha) | `#d40000ff` |
| `HeaderBarSettings.classification_text` | Classification label displayed in the banner | `""` |
| `HeaderBarSettings.classification_text_color` | Color of the classification label text | `#ffffff` |
| `HeaderBarSettings.classification_text_fontsize` | Font size (px) of the classification label | `"22"` |
| `HeaderBarSettings.message_text` | Secondary message text displayed in the banner | `""` |
| `HeaderBarSettings.message_text_color` | Color of the secondary message text | `#ffffff` |
| `HeaderBarSettings.message_text_fontsize` | Font size (px) of the secondary message text | `"18"` |


### Ingress

To host TopoMojo from a subpath, set `basehref` and configure the ingress accordingly

```yaml
topomojo-ui:
  basehref: "/topomojo"
  ingress:
    enabled: true
    className: nginx
    hosts:
      - host: topomojo.example.com
        paths:
          - path: /topomojo
            pathType: ImplementationSpecific
    tls:
      - secretName: tls-secret-name # this tls secret should already exist
      hosts:
         - topomojo.example.com
```

### OpenGraph

You can configure OpenGraph for enhanced link preview support.

```yaml
topomojo-ui:
  openGraph: >
    <!-- Open Graph info for link previews -->
    <meta property="og:title" content="TopoMojo" />
    <meta property="og:type" content="website" />
    <meta property="og:image" content="https://topomojo.example.com/topomojo/favicon.ico" />
    <meta property="og:url" content="https://topomojo.example.com/topomojo" />
    <meta property="og:description" content="TopoMojo is a lab building environment" />
```

### Favicons

You can customize favicons using a URL to a tgz favicon bundle. The bundle's `favicon.html` will be merged into `index.html`.

```yaml
topomojo-ui:
  faviconsUrl: https://example.com/files/topomojo-favicons.tgz
```

## Troubleshooting

### Database Connection Issues
- Verify database is accessible from pod
- Check connection string format matches provider
- Ensure database user has CREATE permissions for migrations

### Hypervisor Connection Failures
- Verify `Pod__Url` is accessible (try from within a pod)
- Check credentials (`Pod__User` and `Pod__Password`)
- For self-signed certs, add the CA via [Certificate Trust](#certificate-trust) or set `Pod__IgnoreCertificateErrors: true`. Proxmox enforces certificate validation as of TopoMojo `2.9.1`.
- Enable `Pod__DebugVerbose: true` for detailed logs

### ISO Mounting Problems
- Verify `Pod__IsoStore` datastore exists on the Hypervisor
- Ensure hypervisor hosts can access the ISO datastore
- Check that TopoMojo can write to `FileUpload__IsoRoot`
- For block storage, use separate NFS datastore for ISOs

### Storage/File Issues
- Ensure storage is persistent (not `emptyDir`)
- Check that `FileUpload__TopoRoot` is writable
- Check volume permissions (owner should be `UID 1654`)

### Console Connection Issues
- If using proxy: verify `Core__ConsoleHost` matches ingress host
- Check that ingress controller allows snippet annotations
- Verify WebSocket connections aren't blocked
- Try direct connection first (without proxy) to isolate issue

## References

- [TopoMojo Documentation](https://cmu-sei.github.io/crucible/topomojo)
- [TopoMojo API Repository](https://github.com/cmu-sei/TopoMojo)
- [TopoMojo UI Repository](https://github.com/cmu-sei/topomojo-ui)
- [Additional API Settings](https://github.com/cmu-sei/TopoMojo/blob/main/src/TopoMojo.Api/appsettings.conf)
