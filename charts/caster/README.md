# Caster Helm Chart

[Caster](https://cmu-sei.github.io/crucible/caster/) is the [Crucible](https://cmu-sei.github.io/crucible/) application that enables the coded design and deployment of cyber topologies. Using Caster Designs, content developers can avoid scripting Terraform/OpenTofu code by defining variables within pre-configured modules. Caster supports deployment to VMware vSphere, Proxmox, and Azure.

This Helm chart deploys Caster with both [API](https://github.com/cmu-sei/Caster.Api) and [UI](https://github.com/cmu-sei/Caster.Ui) components.

## Prerequisites

- Kubernetes 1.19+
- Helm 3.0+
- PostgreSQL database with `uuid-ossp` extension installed
- Identity provider (e.g., [Keycloak](https://www.keycloak.org/)) for OAuth2/OIDC authentication
- Internet access for Terraform plugin installation (or pre-cached plugins)

## Recommended Infrastructure Backends

VMware vSphere, Proxmox, or AWS/Azure cloud infrastructure are all supported options for infrastructure backends for Caster to target deploying workloads.

## Installation

```bash
helm repo add sei https://cmu-sei.github.io/helm-charts
helm install caster sei/caster -f values.yaml
```

## Caster API Configuration

The following settings are applied through `caster-api.env`. These Caster API settings reflect the application's [appsettings.conf](https://github.com/cmu-sei/Caster.Api/blob/main/src/Caster.Api/appsettings.json) which may contain more settings than are described here.

### General Settings

| Setting | Description | Example |
|-----------|-------------|---------|
| `PathBase` | Virtual directory path base | `""` |
| `SKIP_VOL_PERMISSIONS` | Skip volume permissions setup | `false` |
| `AllowedHosts` | Allowed hosts | `"*"` |

### Logging Settings

| Setting | Description | Example |
|-----------|-------------|---------|
| `Logging__IncludeScopes` | Include scopes in logging | `false` |
| `Logging__Debug__LogLevel__Default` | Debug log level default | `Information` |
| `Logging__Debug__LogLevel__Microsoft` | Debug log level Microsoft | `Error` |
| `Logging__Debug__LogLevel__System` | Debug log level System | `Error` |
| `Logging__Console__LogLevel__Default` | Console log level default | `Information` |
| `Logging__Console__LogLevel__Microsoft` | Console log level Microsoft | `Error` |
| `Logging__Console__LogLevel__System` | Console log level System | `Error` |

### Database Settings

| Setting | Description | Example |
|---------|-------------|---------|
| `ConnectionStrings__PostgreSQL` | PostgreSQL connection string for the Caster API | `Server=postgres;Port=5432;Database=caster_api;Username=caster_dbu;Password=PASSWORD;` |
| `Database__AutoMigrate` | Automatically apply database migrations | `true` |
| `Database__DevModeRecreate` | Recreate database on startup (dev only) | `false` |
| `Database__Provider` | Database provider | `PostgreSQL` |

**Important:** Ensure the database has the `uuid-ossp` extension installed:

```sql
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
```

### CORS Policy Settings

| Setting | Description | Example |
|-----------|-------------|---------|
| `CorsPolicy__Origins__0` | First allowed CORS origin | `https://caster.example.com` |
| `CorsPolicy__Methods__0` | CORS allowed methods | `""` |
| `CorsPolicy__Headers__0` | CORS allowed headers | `""` |
| `CorsPolicy__AllowAnyOrigin` | Allow any CORS origin | `false` |
| `CorsPolicy__AllowAnyMethod` | Allow any CORS method | `true` |
| `CorsPolicy__AllowAnyHeader` | Allow any CORS header | `true` |
| `CorsPolicy__SupportsCredentials` | CORS supports credentials | `true` |

**Note:** Additional origins can be added using the pattern `CorsPolicy__Origins__1`, `CorsPolicy__Origins__2`, etc.

### Authentication (OIDC)

| Setting | Description | Example |
|---------|-------------|---------|
| `Authorization__Authority` | Identity provider base URL | `https://identity.example.com` |
| `Authorization__AuthorizationUrl` | Authorization endpoint | `https://identity.example.com/connect/authorize` |
| `Authorization__TokenUrl` | Token endpoint | `https://identity.example.com/connect/token` |
| `Authorization__AuthorizationScope` | OAuth scope requested by the API | `caster-api` |
| `Authorization__ClientId` | OAuth client ID for the API (Swagger or interactive clients) | `caster-api` |
| `Authorization__ClientName` | OAuth2 client display name | `"Caster API"` |
| `Authorization__ClientSecret` | OAuth2 client secret | `""` |
| `Authorization__RequireHttpsMetaData` | Require HTTPS for metadata | `false` |

### Claims Transformation

| Setting | Description | Example |
|-----------|-------------|---------|
| `ClaimsTransformation__EnableCaching` | Enable claims caching | `true` |
| `ClaimsTransformation__CacheExpirationSeconds` | Claims cache expiration in seconds | `60` |

### Service Account (Player / VM API Integration)

| Setting | Description | Example |
|---------|-------------|---------|
| `Client__TokenUrl` | Token endpoint for the service account | `https://identity.example.com/connect/token` |
| `Client__ClientId` | Service account client ID | `caster-admin` |
| `Client__UserName` | Service account username | `caster-sa` |
| `Client__Password` | Service account password | `PASSWORD` |
| `Client__Scope` | Space-delimited scopes required for downstream APIs | `player-api vm-api` |
| `Client__ClientSecret` | Client secret for password flow | `""` |
| `Client__MaxRetryDelaySeconds` | Client max retry delay | `120` |
| `Client__TokenRefreshSeconds` | Client token refresh interval | `600` |

**Note:**

You can store sensitive credentials in a Kubernetes Secret and reference it via `caster-api.existingSecret`.

### Player Integration

The preferred way to integrate Caster with [Player](https://cmu-sei.github.io/crucible/player/) is by using the [Crucible Terraform Provider](https://github.com/cmu-sei/terraform-provider-crucible). However, you can also configure the integration via these settings.

| Setting | Description | Example |
|---------|-------------|---------|
| `Player__VmApiUrl` | Base URL to the VM API | `https://vm.example.com` |
| `Player__VmConsoleUrl` | URL pattern for VM console access | `https://console.example.com/vm/{id}/console` |
| `Player__MaxParallelism` | Player max parallelism | `8` |
| `Player__RemoveLoopSeconds` | Player remove loop interval | `300` |

### Terraform Configuration

| Setting | Description | Example |
|---------|-------------|---------|
| `Terraform__DefaultVersion` | Default Terraform/OpenTofu version used for plans | `1.5.7` |
| `Terraform__MaxParallelism` | Upper limit for a workspace's or directory's **Parallelism**; values must be less than this. Default `25` | `25` |
| `Terraform__GitlabApiUrl` | GitLab API endpoint for state projects | `https://gitlab.example.com/api/v4/` |
| `Terraform__GitlabToken` | GitLab access token with `api` scope | `glpat-xxxxxxxxxxxxxxxxxxxx` |
| `Terraform__GitlabGroupId` | GitLab group ID that will hold Terraform modules | `42` |
| `Terraform__ModuleSources__0__Name` | Name of a plain git module source; prefixes the path of every module found in it. Required for the source to be used | `"crucible-modules"` |
| `Terraform__ModuleSources__0__Description` | Description shown in the Designer for modules that have none of their own | `"Crucible vSphere module catalog"` |
| `Terraform__ModuleSources__0__Provider` | Module source provider | `"Git"` (default) |
| `Terraform__ModuleSources__0__Url` | Clone URL, used verbatim by git and in the generated `source = "git::<Url>?ref=<tag>"`. Required for the source to be used | `"https://git.example.com/your-org/terraform-modules.git"` |
| `Terraform__ModuleSources__0__Layout` | `Root` treats the repository as one module; `Subdirectories` treats each immediate subdirectory containing `variables.tf.json` or `outputs.tf.json` as its own module | `"Root"` (default) |
| `Terraform__ModuleSourceTimeoutSeconds` | Seconds any single git command against a module source may run before it is killed. `0` or less disables the timeout | `120` (default) |
| `Terraform__PluginDirectory` | Optional path containing pre-staged providers (set to `""` when using `terraformrc`) | `""` |
| `Terraform__BinaryPath` | Terraform binary path | `"/terraform/binaries"` |
| `Terraform__PluginCache` | Terraform plugin cache path | `"/terraform/plugin-cache"` |
| `Terraform__RootWorkingDirectory` | Terraform root working directory | `"/terraform/root"` |
| `Terraform__OutputSaveInterval` | Terraform output save interval | `5000` |
| `Terraform__StateRetryCount` | Terraform state retry count | `12` |
| `Terraform__StateRetryIntervalSeconds` | Terraform state retry interval | `5` |
| `Terraform__EnvironmentVariables__InheritAll` | Pass every API environment variable (except secrets) to every run, including the API's own credentials. See [Run Environment](#run-environment) | `"false"` (default) |
| `Terraform__EnvironmentVariables__Inherit__0` | Case-sensitive regex of API environment variables runs inherit when `InheritAll` is `"false"` | `"^(HTTPS?_PROXY\|NO_PROXY)$"` |
| `Terraform__EnvironmentVariables__Direct__<NAME>` | A variable every run gets, with this value | `Terraform__EnvironmentVariables__Direct__VSPHERE_ALLOW_UNVERIFIED_SSL: "false"` |
| `Terraform__Secrets__Patterns__0` | Regex naming the API environment variables that hold secrets for [Environment Sets](#environment-sets) | `"^CASTER_SECRET_"` (default) |
| `Terraform__Secrets__MinimumMaskedLength` | The shortest secret a run accepts; a run with a shorter one fails before Terraform starts, as masking a short value would corrupt run output | `8` (default) |

#### Run Environment

Terraform runs no longer get every API environment variable: `Terraform__EnvironmentVariables__InheritAll` defaults to `"false"` (it was `"true"` before chart 1.12.0). The API's environment holds its database connection string, OIDC client secret and GitLab token, which every run could read with `InheritAll` on.

The chart passes the variables it sets itself to runs through `Direct`, so `gitcredentials` (`GIT_CONFIG_SYSTEM`), `certificateMap` (`SSL_CERT_DIR`) and `terraformrc` (`TF_CLI_CONFIG_FILE`) keep working. In process mode, Caster always passes the API's `PATH` and `HOME`. Anything else runs relied on inheriting must now be listed:

- Provider credentials: move them to `CASTER_SECRET_*` variables and give them to projects with [Environment Sets](#environment-sets).
- Non-secret settings (`HTTP_PROXY`, `HTTPS_PROXY`, `NO_PROXY`, `VSPHERE_SERVER`, ...): an `Inherit` regex such as `"^(HTTPS?_PROXY|NO_PROXY)$"`, or a `Direct` value.
- The Secret variant of git credentials (`GIT_CONFIG_COUNT`, `GIT_CONFIG_KEY_n`, `GIT_CONFIG_VALUE_n`, `CASTER_GIT_TOKEN`): `Inherit__0: "^(GIT_CONFIG_|CASTER_GIT_TOKEN$)"`.

Setting `InheritAll` back to `"true"` restores the old behaviour, except that secrets are still held back.

#### Environment Sets

Environment Sets keep credentials out of Terraform files. Give the API credentials as environment variables whose names match `Terraform__Secrets__Patterns__0` (default `^CASTER_SECRET_`), from a Kubernetes Secret through `existingSecret` or [`extraEnvFrom`](#extra-environment-sources):

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: caster-credentials
stringData:
  CASTER_SECRET_VSPHERE_PASSWORD: "PASSWORD"
  CASTER_SECRET_AWS_SECRET_ACCESS_KEY: "SECRET"
```

```yaml
caster-api:
  extraEnvFrom:
    - secretRef:
        name: caster-credentials
```

A secret never reaches a run through `Inherit` or `InheritAll`. Admins holding `ManageEnvironmentSets` group secrets and plain values into Environment Sets under Administration and assign them to projects or project groups; only a project's sets, and its group's, reach its runs, as environment variables (`VSPHERE_PASSWORD`) or Terraform variables (`TF_VAR_vsphere_password`). Caster never shows a secret's value and masks it in run output.

To ship a set with the deployment, seed it in `env`. A seeded set is created at startup only if no set has its name, is never changed afterwards, and is not assigned to any project:

```yaml
caster-api:
  env:
    SeedData__EnvironmentSets__0__Name: "vSphere"
    SeedData__EnvironmentSets__0__Entries__0__TargetName: "VSPHERE_SERVER"
    SeedData__EnvironmentSets__0__Entries__0__Value: "vcenter.example.com"
    SeedData__EnvironmentSets__0__Entries__1__TargetName: "VSPHERE_PASSWORD"
    SeedData__EnvironmentSets__0__Entries__1__ValueSource: "Secret"
    SeedData__EnvironmentSets__0__Entries__1__SecretName: "CASTER_SECRET_VSPHERE_PASSWORD"
```

Entries default to `Kind: EnvironmentVariable` (use `TerraformVariable` for `TF_VAR_`) and `ValueSource: Plain`. A seed names secret sources, never values. A mistake in any seed stops the API at startup with errors naming the set and entry.

- Anchor every pattern (`^`), and never write one that matches the API's own settings (`ConnectionStrings__*`, `Authorization__*`, `Terraform__GitlabToken`): a pattern decides what admins can hand to projects.
- Every API replica must have the same secrets.
- In Kubernetes job mode the values are plain environment variables in each Job spec. Keep the jobs namespace admin-only.

See [Environment Sets](https://github.com/cmu-sei/Caster.Api/blob/main/docs/EnvironmentSets.md) in Caster.Api for the full security model.

#### Infrastructure Inventory

Caster can list what is on the hypervisors it deploys to (VM templates, content library items, ISOs, networks, datastores and hosts) in each project's Inventory panel. Each hypervisor is a connection under `Infrastructure__Connections__<n>__`, set in `env`, with its credential in a Kubernetes Secret:

```yaml
caster-api:
  env:
    Infrastructure__Connections__0__Name: "lab-vcenter"
    Infrastructure__Connections__0__Provider: "vsphere"
    Infrastructure__Connections__0__Url: "https://vcenter.example.com"
    Infrastructure__Connections__0__Username: "caster@vsphere.local"
    Infrastructure__Connections__0__IsoLocations__0: "[iso-datastore] stock"
    Infrastructure__Connections__0__Datacenters__0: "DC1"
    Infrastructure__Connections__0__Inventory__Enabled: "true"
    # Inventory__RefreshMinutes, and Inventory__Resources__<kind>__Enabled/Locations/Include/Exclude
    # for VmTemplates, Isos, Networks, Datastores, ContentLibraries and Hosts.
  extraEnvFrom:
    - secretRef:
        name: caster-infrastructure # Infrastructure__Connections__0__Password
```

For Proxmox, set `Provider: "proxmox"`, the `Url` with its port (`https://pve.example.com:8006`), and `ApiToken` (`user@realm!tokenid=secret`) in the Secret.

- `Name` is how everything else refers to the connection; renaming it makes those references show as missing.
- Viewing every connection needs `ViewInfrastructure`. A project's members see only the connections assigned to the project or its project group, which needs `ManageInfrastructure` to do.
- Connection settings never reach Terraform runs, whatever `InheritAll` and `Inherit` say. A run gets a connection's settings only through an Environment Set whose entries read them (`ValueSource: Connection`, `ConnectionName`, `ConnectionField`), so the credential is configured once.
- A setting the API can't use (an invalid filter regex, for example) marks that connection as misconfigured and it isn't read; the API still starts.

See [Infrastructure Inventory](https://github.com/cmu-sei/Caster.Api/blob/main/docs/Inventory.md) in Caster.Api for every setting.

#### Kubernetes Jobs

| Setting | Description | Example |
|-----------|-------------|---------|
| `Terraform__KubernetesJobs__Enabled` | Enable Kubernetes job execution | `"false"` |
| `Terraform__KubernetesJobs__Namespace` | Kubernetes jobs namespace | `"default"` |
| `Terraform__KubernetesJobs__Context` | Kubernetes jobs context | `""` |
| `Terraform__KubernetesJobs__RootWorkingDirectory` | K8s jobs root working directory | `"/terraform/root"` |
| `Terraform__KubernetesJobs__ImageRegistry` | K8s jobs image registry | `"https://registry-1.docker.io/"` |
| `Terraform__KubernetesJobs__ImageName` | K8s jobs image name | `"hashicorp/terraform"` |
| `Terraform__KubernetesJobs__ImageTags__0` | Explicit image tag(s); indexed list. Optional — set when not querying tags | `"1.14"` |
| `Terraform__KubernetesJobs__QueryImageTags` | Query image tags | `"true"` |
| `Terraform__KubernetesJobs__QueryImageTagsRegex` | Image tags regex filter | `"^([0-9]\\d*\\.\\d+\\.\\d+)$"` |
| `Terraform__KubernetesJobs__QueryImageTagsMinutes` | Image tags query interval | `"720"` |
| `Terraform__KubernetesJobs__PodReadyTimeoutSeconds` | Max seconds to wait for a job pod to become ready | `"120"` |
| `Terraform__KubernetesJobs__IsolateWorkspaces` | Mount only each job's own workspace folder of the volume. See [Workspace Isolation](#workspace-isolation) | `"true"` (default) |
| `Terraform__KubernetesJobs__PluginCacheDirectory` | The plugin cache inside `VolumeMountPath`, mounted writable into every job; `""` for none | `"/terraform/plugin-cache"` (default) |
| `Terraform__KubernetesJobs__ReadOnlyDirectories__0` | A folder inside `VolumeMountPath` mounted read-only into every job, such as the provider mirror; indexed list | `"/terraform/plugins"` (default) |

The following are optional. By default the chart manages the job volume via a
PersistentVolumeClaim and sets the `PersistentVolumeClaimName`, `VolumeMountPath`,
and `VolumeMountSubPath` values automatically when `Enabled` is `"true"`; override
them only when you need to. Use `UseHostVolume`/`HostVolumePath` instead to back the
job volume with a host path, and `JobTemplateFile`/`JobTemplateYaml` to supply a
custom V1Job spec.

| Setting | Description | Example |
|-----------|-------------|---------|
| `Terraform__KubernetesJobs__UseHostVolume` | Use a hostPath volume instead of the chart-managed PVC | `"false"` |
| `Terraform__KubernetesJobs__HostVolumePath` | Host path mounted when `UseHostVolume` is `"true"` | `"/mnt/data/terraform"` |
| `Terraform__KubernetesJobs__PersistentVolumeClaimName` | PVC name for job storage. Set by chart; override if necessary | `"caster-terraform-data-pvc"` |
| `Terraform__KubernetesJobs__VolumeMountPath` | Mount path inside the job pod. Set by chart; override if necessary | `"/terraform"` |
| `Terraform__KubernetesJobs__VolumeMountSubPath` | Sub-path within the volume. Set by chart; override if necessary | `""` |
| `Terraform__KubernetesJobs__ConfigMaps__0__Name` | Name of a ConfigMap to mount into the job; indexed list | `"caster-certs"` |
| `Terraform__KubernetesJobs__ConfigMaps__0__MountPath` | Mount path for the indexed ConfigMap | `"/usr/local/share/ca-certificates/"` |
| `Terraform__KubernetesJobs__JobTemplateFile` | Path to a V1Job YAML file to use as the job template | `""` |
| `Terraform__KubernetesJobs__JobTemplateYaml` | Inline V1Job YAML string to use as the job template | `""` |

#### Workspace Isolation

With `Terraform__KubernetesJobs__IsolateWorkspaces: "true"` (the default from chart 1.14.0), a job's pod mounts only three kinds of folder from the shared volume. Without this, any project's Terraform could read every other workspace's state and saved plans, and change another workspace's pending plan.

| Folder | Access |
|--------|--------|
| Its own workspace, `RootWorkingDirectory/<workspaceId>`, as its working directory | read-write |
| `PluginCacheDirectory` | read-write |
| Each of `ReadOnlyDirectories`, and `Terraform__PluginDirectory` when it's on the volume | read-only |

Paths stay what they were, so the `terraformrc` value's `plugin_cache_dir` and `filesystem_mirror` (`/terraform/plugin-cache`, `/terraform/plugins/linux_amd64`) work with the defaults. Before upgrading:

- `RootWorkingDirectory`, `PluginCacheDirectory` and `ReadOnlyDirectories` must be inside `VolumeMountPath` (`/terraform`, set by the chart), and no shared folder may hold or be inside the workspaces or the writable cache. Otherwise the API won't start; the error names the setting.
- If your jobs' plugin cache or provider mirror is somewhere else on the volume, set `PluginCacheDirectory` and `ReadOnlyDirectories` to it. Jobs no longer see the rest of the volume.
- A `.terraformrc` kept on the shared volume is no longer visible to jobs. Use the chart's `terraformrc` value, which the chart mounts into jobs from a ConfigMap, or add your own under `Terraform__KubernetesJobs__ConfigMaps`.
- Remove `plugin_cache_may_break_dependency_lock_file` from your `.terraformrc`, and `TF_PLUGIN_CACHE_MAY_BREAK_DEPENDENCY_LOCK_FILE` from the run environment, if you set either. Caster now keeps each workspace's `.terraform.lock.hcl` between runs, which is what lets runs use the cache without that setting, and the setting makes Terraform trust the shared, writable cache without checking it.
- Use job images with Terraform 1.4 or later. Those only use a cached provider that matches the workspace's lock file. Older Terraform uses a cached provider without checking it when the lock file has no checksums for it yet, as at a workspace's first `init`.
- A custom `Terraform__KubernetesJobs__ImageName` must have `/bin/sh`, as `hashicorp/terraform` does: plan jobs run Terraform through a small shell wrapper, so the plan's JSON is written to a file rather than the pod's log.
- A job template's volume that uses the chart's PersistentVolumeClaim, or a host path holding or inside `HostVolumePath`, under another name is left out of the job, and so is a sidecar or init container's mount of the shared volume.

`IsolateWorkspaces: "false"` mounts the whole volume as before, for a layout that can't be changed yet. See [Runs](https://github.com/cmu-sei/Caster.Api/blob/main/docs/Runs.md#workspace-isolation) in Caster.Api.

> **GitLab prerequisites:** create a dedicated group for Caster projects, generate a token with `api` scope, and confirm the token has access to the group.

#### Git Module Sources

In addition to (or instead of) a GitLab group, Caster can discover Terraform modules in any plain git repository listed under `Terraform__ModuleSources`. The GitLab settings and module sources are independent; configuring either, both, or neither is valid, and existing GitLab-only deployments need no changes.

- Module versions come from git tags. Variables and outputs are read from `variables.tf.json` and `outputs.tf.json` in each module root.
- With `Layout: Subdirectories`, modules are addressed as `git::<Url>//<subdir>?ref=<tag>`. A plain tag (`v1.0.0`) versions every module; a tag of the form `<subdir>/<version>` (`network-segment/v1.2.0`) versions only that module, so modules can be released separately.
- https sources authenticate through [`gitcredentials`](#git-credentials). `file://` and public https URLs need no credentials.
- The same credentials cover `terraform init`, which fetches each module from its `git::` address. That includes Kubernetes job pods; see [Git Credentials](#git-credentials).
- A source missing `Name` or `Url` is ignored rather than failing startup.

```yaml
caster-api:
  env:
    Terraform__ModuleSources__0__Name: "crucible-modules"
    Terraform__ModuleSources__0__Url: "https://git.example.com/your-org/terraform-modules.git"
    Terraform__ModuleSources__0__Layout: "Subdirectories"
```

#### Terraform Installation

| Setting | Description | Example |
|---------|-------------|---------|
| `SKIP_TERRAFORM_INSTALLATION` | Skip automatic Terraform download and rely on pre-installed binaries | `true` |

- Default value is `false`. When `false`, Caster downloads Terraform and providers at startup and requires internet access.
- For air-gapped environments, set to `true` and provide binaries via a mounted volume.

#### Terraform RC Configuration

Provide a custom Terraform RC file (e.g., for provider mirrors or caching).

```yaml
caster-api:
  terraformrc:
    enabled: true
    value: |
      plugin_cache_dir = "/terraform/plugin-cache"
      provider_installation {
        filesystem_mirror {
          path = "/terraform/plugins/linux_amd64"
          include = []
        }
        direct {
          include = []
        }
      }
```

When enabling a mirror, set `Terraform__PluginDirectory` to an empty string to avoid conflicting paths.

#### Terraform Providers

The following Terraform Providers are supported if you choose to use them.

##### [Crucible Terraform Provider (cmu-sei/crucible)](https://registry.terraform.io/providers/cmu-sei/crucible/latest)

| Setting | Description | Example |
|---------|-------------|---------|
| `SEI_CRUCIBLE_USERNAME` | Service account username for the provider | `caster-service` |
| `SEI_CRUCIBLE_PASSWORD` | Service account password | `SECRET` |
| `SEI_CRUCIBLE_AUTH_URL` | Authorization endpoint | `https://identity.example.com/connect/authorize` |
| `SEI_CRUCIBLE_TOK_URL` | Token endpoint | `https://identity.example.com/connect/token` |
| `SEI_CRUCIBLE_CLIENT_ID` | OAuth client ID | `player.provider` |
| `SEI_CRUCIBLE_CLIENT_SECRET` | OAuth client secret | `SECRET` |
| `SEI_CRUCIBLE_VM_API_URL` | VM API base URL | `https://vm.example.com/api/` |
| `SEI_CRUCIBLE_PLAYER_API_URL` | Player API base URL | `https://player.example.com/` |

##### [Azure Terraform Provider](https://registry.terraform.io/providers/hashicorp/azurerm/latest)

| Setting | Description | Example |
|---------|-------------|---------|
| `ARM_CLIENT_ID` | Azure service principal client ID | `00000000-0000-0000-0000-000000000000` |
| `ARM_CLIENT_CERTIFICATE_PATH` | Path to service principal certificate mounted in the container | `/certs/azure-client.pem` |
| `ARM_TENANT_ID` | Azure tenant ID | `00000000-0000-0000-0000-000000000000` |
| `ARM_SUBSCRIPTION_ID` | Azure subscription ID | `00000000-0000-0000-0000-000000000000` |
| `ARM_ENVIRONMENT` | Azure environment name | `AzurePublicCloud` |
| `ARM_SKIP_PROVIDER_REGISTRATION` | Skip automatic provider registration (`true` for restricted environments) | `false` |

Use `caster-api.certificateMap` to mount CA certificates required for Azure or other providers.

##### [VMware vSphere Provider](https://registry.terraform.io/providers/vmware/vsphere/latest)

| Setting | Description | Example |
|---------|-------------|---------|
| `VSPHERE_SERVER` | vCenter hostname | `vcenter.example.com` |
| `VSPHERE_USER` | vCenter username | `caster-service@vsphere.local` |
| `VSPHERE_PASSWORD` | vCenter password | `PASSWORD` |
| `VSPHERE_ALLOW_UNVERIFIED_SSL` | Allow self-signed certificates (prefer adding [CA certificates](#certificate-trust)) | `false` |

### Git Credentials

| Setting | Description | Example |
|---------|-------------|---------|
| `gitcredentials` | gitconfig content, mounted at `/app/.git-credentials` and read by git as its system config. Used by every git operation: GitLab, https [module sources](#git-module-sources), and `git::` module sources fetched by `terraform init` | see below |

```yaml
caster-api:
  gitcredentials: |
    [url "https://oauth2:TOKEN@git.example.com/"]
      insteadOf = https://git.example.com/
    [url "https://git-access-token:TOKEN@gitlab.example.com/"]
      insteadOf = https://gitlab.example.com/
```

- When `gitcredentials` is set, the chart sets `GIT_CONFIG_SYSTEM` to `/app/.git-credentials`, so the value must be valid gitconfig. A bare `https://USER:TOKEN@HOST` line, as used by git-credential-store, makes every git command fail with `fatal: bad config line 1`.
- Each `url` section rewrites only the host it names; other hosts are unaffected. Percent-encode reserved characters in the token (`@` as `%40`, `:` as `%3A`, `/` as `%2F`).
- The username is ignored by most token-based hosts but must be non-empty. A token that only clones needs read access to the repositories (GitLab `read_repository`, Forgejo/Gitea `read:repository`); the GitLab source itself still needs `api`.
- The value is stored in a ConfigMap. To keep the token in a Secret instead, leave `gitcredentials` empty and configure git through environment variables in `existingSecret` or [`extraEnvFrom`](#extra-environment-sources). The helper is scoped to one host and reads the token from the environment; see the Secret variant under Kubernetes job mode below for passing it to runs:

  ```yaml
  GIT_CONFIG_COUNT: "1"
  GIT_CONFIG_KEY_0: "credential.https://git.example.com.helper"
  GIT_CONFIG_VALUE_0: '!f() { test "$1" = get && echo username=caster && echo password=$CASTER_GIT_TOKEN; }; f'
  CASTER_GIT_TOKEN: "TOKEN"
  ```

**Kubernetes job mode.** With `Terraform__KubernetesJobs__Enabled: "true"`, `terraform init` runs in the job pod, so it needs the same credentials. The chart adds the `gitcredentials` ConfigMap to `Terraform__KubernetesJobs__ConfigMaps`, mounting it at the same path in the job pod, and passes `GIT_CONFIG_SYSTEM` to runs as `Terraform__EnvironmentVariables__Direct__GIT_CONFIG_SYSTEM`, so nothing else is needed.

- The Secret variant's variables must be inherited explicitly: `Terraform__EnvironmentVariables__Inherit__0: "^(GIT_CONFIG_|CASTER_GIT_TOKEN$)"` (case-sensitive), or `InheritAll: "true"`.
- The job image needs git and `sh`. The default `hashicorp/terraform` images include both.
- A custom `JobTemplateFile` or `JobTemplateYaml` does not need its own git credentials; the chart's ConfigMaps and environment are added to it.

### File Version Management

| Setting | Description | Example |
|---------|-------------|---------|
| `FileVersions__DaysToSaveAllUntaggedVersions` | Number of days to keep every untagged Terraform state version | `7` |
| `FileVersions__DaysToSaveDailyUntaggedVersions` | Number of days to retain daily snapshots of untagged versions | `31` |

### Proxy Settings

For environments with outbound proxies:

```yaml
caster-api:
  env:
    http_proxy: proxy.example.com:9000
    https_proxy: proxy.example.com:9000
    HTTP_PROXY: proxy.example.com:9000
    HTTPS_PROXY: proxy.example.com:9000
    NO_PROXY: .local
```

### Certificate Trust

Trust custom certificate authorities by referencing a Kubernetes ConfigMap that contains the CA bundle.

```yaml
caster-api:
  certificateMap: "custom-ca-certs"
```

### Extra Environment Sources

Inject additional environment variables into the API container from existing Kubernetes Secrets or ConfigMaps using `extraEnvFrom`. This is useful for integrating with external secret managers such as AWS Secrets Manager (via the [External Secrets Operator](https://external-secrets.io/)) or HashiCorp Vault.

```yaml
caster-api:
  extraEnvFrom:
    - secretRef:
        name: my-secret
    - configMapRef:
        name: my-configmap
```

Each entry follows the standard Kubernetes [`envFrom`](https://kubernetes.io/docs/tasks/configure-pod-container/configure-pod-configmap/#configure-all-key-value-pairs-in-a-configmap-as-container-environment-variables) spec and supports both `secretRef` and `configMapRef`.

### Seed Data

Bootstrap initial users and roles at startup:

```yaml
caster-api:
  env:
    SeedData__Roles__0__name: "Rangetech Admin"
    SeedData__Roles__0__allPermissions: false
    SeedData__Roles__0__permissions__0: "CreateProjects"
    SeedData__Roles__0__permissions__1: "ViewProjects"
    SeedData__Roles__0__permissions__2: "EditProjects"
    SeedData__Roles__0__permissions__3: "ManageProjects"
    SeedData__Roles__0__permissions__4: "ImportProjects"
    SeedData__Roles__0__permissions__5: "LockFiles"
    SeedData__Users__0__id: "user-guid-1"
    SeedData__Users__0__name: "Rangetech Admin"
    SeedData__Users__0__role__name: "Rangetech Admin"
```

### Helm Deployment Configuration

#### Health Probes

The deployment configures Kubernetes liveness, readiness, and startup probes against the API's `/api/health/live` and `/api/health/ready` endpoints. Defaults are tuned to tolerate slow startups (e.g. EF Core migrations, cold JIT) while still surfacing failures.

```yaml
caster-api:
  probes:
    livenessProbe:
      enabled: true
      initialDelaySeconds: 30
      periodSeconds: 10
      timeoutSeconds: 15
      failureThreshold: 5
      successThreshold: 1
    readinessProbe:
      enabled: true
      initialDelaySeconds: 5
      periodSeconds: 10
      timeoutSeconds: 15
      failureThreshold: 5
      successThreshold: 1
    startupProbe:
      enabled: true
      initialDelaySeconds: 0
      periodSeconds: 10
      timeoutSeconds: 15
      failureThreshold: 15
      successThreshold: 1
```

Set `enabled: false` on a probe to disable it.

#### Ingress
Configure the ingress to allow connections to the application (typically uses an ingress controller like [ingress-nginx](https://github.com/kubernetes/ingress-nginx)).

```yaml
caster-api:
  ingress:
    enabled: true
    className: "nginx"
    annotations:
      nginx.ingress.kubernetes.io/proxy-read-timeout: "86400"
      nginx.ingress.kubernetes.io/proxy-send-timeout: "86400"
      nginx.ingress.kubernetes.io/use-regex: "true"
    hosts:
      - host: caster.example.com
        paths:
          - path: /(api|swagger|hubs)
            pathType: ImplementationSpecific
```

#### Storage
Configure Caster to use a new Kubernetes Persistent Volume Claim to store uploaded files and application working directories (see the Kubernetes documentation for creating [Persistent Volumes and Persistent Volume Claims](https://kubernetes.io/docs/tasks/configure-pod-container/configure-persistent-volume-storage/)).

```yaml
caster-api:
  storage:
    # Option 1: Use existing PVC
    existing: "caster-storage"

    # Option 2: Create new PVC
    size: "50Gi"
    mode: ReadWriteOnce
    class: "default"
```

- Without storage, an `emptyDir` volume is used and data is lost on restart.

#### Certificate Trust

Mount custom CA certificates to the container trust store:

```yaml
caster-api:
  certificateMap: "custom-ca-certs"
```

Certificates are mounted to `/usr/local/share/ca-certificates`.

### OpenTelemetry

Caster.Api is wired with [Crucible.Common.ServiceDefaults](https://github.com/cmu-sei/crucible-common-dotnet/tree/main/src/Crucible.Common.ServiceDefaults), which auto-enables [OpenTelemetry](https://opentelemetry.io/) logs/traces/metrics. Configure the OTLP exporter endpoint and service name for Caster to send OTLP to an OpenTelemetry Collector (e.g., [Otel Collector](https://opentelemetry.io/docs/collector/) or [Grafana Alloy](https://grafana.com/docs/alloy/latest/)):

```yaml
caster-api:
  env:
    # This can be a kubernetes service address if the collector is running in the cluster
    OTEL_EXPORTER_OTLP_ENDPOINT: http://otel-collector:4317

    # Optional: force HTTP instead of the default gRPC protocol
    # OTEL_EXPORTER_OTLP_PROTOCOL: http/protobuf
    # Optional: override the service name reported to collectors
    # OTEL_SERVICE_NAME: caster-api
```

#### OpenTelemetry Settings

| Setting | Description | Default |
|---------|-------------|---------|
| `OpenTelemetry__AddAlwaysOnTracingSampler` | Always sample every trace (useful for development; not recommended in high-traffic production) | `false` |
| `OpenTelemetry__AddConsoleExporter` | Write traces and metrics to stdout | `false` |
| `OpenTelemetry__AddPrometheusExporter` | Expose a `/metrics` Prometheus scrape endpoint | `false` |
| `OpenTelemetry__IncludeDefaultActivitySources` | Register the default ASP.NET Core / HttpClient activity sources | `true` |
| `OpenTelemetry__IncludeDefaultMeters` | Register the default ASP.NET Core / runtime meters | `true` |

#### Custom metrics from Caster
- Gauges: `caster_projects`, `caster_workspaces`

#### Default metrics from ServiceDefaults
- Instrumentations: ASP.NET Core, HttpClient, Entity Framework Core, .NET runtime, and process resource metrics.
- Built-in meters: `Microsoft.AspNetCore.Hosting`, `Microsoft.AspNetCore.Server.Kestrel`, `System.Net.Http`, `System.Net.NameResolution`, `Microsoft.EntityFrameworkCore`, plus runtime/process meters.
- Resource attribute `service_name` defaults to `caster-api` (or your `OTEL_SERVICE_NAME` override).

## Caster UI Configuration

| Setting | Description | Example |
|---------|-------------|---------|
| `APP_BASEHREF` | Set when hosting the UI from a subpath | `/caster` |

Use `settingsYaml` to configure settings for the Angular UI application. Alternatively, `settings` accepts the same configuration as a pre-serialized JSON string — useful when the values are managed by an external secrets tool or templating layer. When both are provided, `settingsYaml` takes precedence.

| Setting | Description | Example |
|---------|-------------|---------|
| `ApiUrl` | Base URL for the Caster API | `https://caster.example.com` |
| `OIDCSettings.authority` | OIDC authority URL | `https://identity.example.com/` |
| `OIDCSettings.client_id` | OAuth client ID for the Caster UI | `caster-ui` |
| `OIDCSettings.redirect_uri` | Callback URL after login | `https://caster.example.com/auth-callback/` |
| `OIDCSettings.post_logout_redirect_uri` | URL users return to after logout | `https://caster.example.com/` |
| `OIDCSettings.response_type` | OAuth response type | `code` |
| `OIDCSettings.scope` | Space-delimited scopes requested during login | `openid profile email caster-api` |
| `OIDCSettings.automaticSilentRenew` | Enables background token renewal | `true` |
| `OIDCSettings.silent_redirect_uri` | URI for silent token renewal callbacks | `https://caster.example.com/auth-callback-silent.html` |
| `AppTopBarText` | Text displayed in the UI header and browser title | `Caster` |
| `AppTopBarHexColor` | Hex color for the header background | `#E9831C` |
| `AppTopBarHexTextColor` | Hex color for the header text | `#FFFFFF` |
| `AppLightModePrimaryHexColor` | Primary action color in light mode | `#E9831C` |
| `AppLightModePrimaryHexTextColor` | Text color on primary actions in light mode | `#FFFFFF` |
| `AppDarkModePrimaryHexColor` | Primary action color in dark mode | `#E9831C` |
| `AppDarkModePrimaryHexTextColor` | Text color on primary actions in dark mode | `#FFFFFF` |
| `UseLocalAuthStorage` | Persist auth state in browser local storage | `true` |

### Shared Settings ConfigMap

`sharedSettingsConfigMap` mounts a pre-existing Kubernetes ConfigMap as `settings.shared.json` into the Angular app's `assets/config/` directory alongside `settings.json`. This is intended for UI configuration values that are consistent across several Crucible applications, so the values only need to be defined in one place. Any value in the shared file can be overridden per-application using `settingsYaml`.

```yaml
caster-ui:
  sharedSettingsConfigMap: "crucible-shared-ui-settings"
```

The referenced ConfigMap must contain a key named `settings.shared.json`:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: crucible-shared-ui-settings
data:
  settings.shared.json: |
    {
      "HeaderBarSettings": {
        "banner_background_color": "#d40000ff",
        "classification_text": "EXAMPLE // CLASSIFICATION",
        "enabled": true
      }
    }
```

When `sharedSettingsConfigMap` is not set (the default), no shared settings file is mounted and the behavior is unchanged.

### Extra Volumes

Mount additional Kubernetes volumes into the UI container using `extraVolumes` and `extraVolumeMounts`. Both values accept stringified YAML following the standard Kubernetes volume spec.

A common use case is replacing the application favicon with a custom icon stored in a ConfigMap:

```yaml
caster-ui:
  extraVolumes: |
    - name: replacement-icon-vol
      configMap:
        name: replacement-icons

  extraVolumeMounts: |
    - name: replacement-icon-vol
      mountPath: /usr/share/nginx/html/assets/img/caster.ico
      subPath: caster.ico
```

See the [Kubernetes volumes documentation](https://kubernetes.io/docs/concepts/storage/volumes/) for all supported volume types.

### Classification Banner

Caster UI supports an optional classification banner via `HeaderBarSettings`. The banner is enabled by default with empty message values, resulting in no header bar being shown to the user. Configure `classification_text` and `message_text` to display content.

| Setting | Description | Default |
|---------|-------------|---------|
| `HeaderBarSettings.enabled` | Show or hide the classification banner | `true` |
| `HeaderBarSettings.banner_background_color` | Background color of the banner (hex with alpha) | `#d40000ff` |
| `HeaderBarSettings.classification_text` | Classification label displayed in the banner | `""` |
| `HeaderBarSettings.classification_text_color` | Color of the classification label text | `#ffffff` |
| `HeaderBarSettings.classification_text_fontsize` | Font size (px) of the classification label | `"14"` |
| `HeaderBarSettings.message_text` | Secondary message text displayed in the banner | `""` |
| `HeaderBarSettings.message_text_color` | Color of the secondary message text | `#ffffff` |
| `HeaderBarSettings.message_text_fontsize` | Font size (px) of the secondary message text | `"14"` |

Example:

```yaml
caster-ui:
  settingsYaml:
    HeaderBarSettings:
      enabled: true
      banner_background_color: "#d40000ff"
      classification_text: "Example Classification Test"
      classification_text_color: "#ffffff"
      classification_text_fontsize: "14"
      message_text: "Example Message"
      message_text_color: "#ffffff"
      message_text_fontsize: "14"
```

![example classification banner with an example message](img/caster-classification-banner-example.png)

## Troubleshooting

### Terraform Installation Failures
- Confirm outbound internet access when `SKIP_TERRAFORM_INSTALLATION` is `false`.
- Configure proxy variables when operating behind a firewall.
- For air-gapped environments, pre-install Terraform binaries and providers, then set `SKIP_TERRAFORM_INSTALLATION: true`.
- Review pod startup logs for download errors.

### GitLab Connection Issues
- Verify the API endpoint in `Terraform__GitlabApiUrl` is reachable from the pod.
- Test connectivity manually: `curl -H "PRIVATE-TOKEN: $TOKEN" $GITLAB_API_URL/groups/$GROUP_ID`.
- Ensure the GitLab token includes the `api` scope and has access to the target group.
- Confirm `Terraform__GitlabGroupId` matches the GitLab group where projects are created.
- Check that `gitcredentials` is gitconfig content (a `[url "https://user:token@gitlab.example.com/"]` section with `insteadOf`), not a bare credential URL.

### Git Module Source Issues
- Confirm each entry under `Terraform__ModuleSources` has both `Name` and `Url`; incomplete entries are silently skipped.
- Verify the pod can reach the repository: `git ls-remote <Url>` from inside the caster-api container.
- For private https repositories, ensure `gitcredentials` contains an entry for the repository host.
- `fatal: bad config line 1 in file /app/.git-credentials` means `gitcredentials` holds a credential URL rather than gitconfig. Rewrite it as `url`/`insteadOf` sections (see [Git Credentials](#git-credentials)).
- If discovery works but `terraform init` fails to clone in job mode, check that `GIT_CONFIG_SYSTEM` is set in the job pod (see [Kubernetes job mode](#git-credentials)).
- Modules only appear for tagged versions, and only in roots containing `variables.tf.json` or `outputs.tf.json`.
- If git commands are killed before completing on a slow server, raise `Terraform__ModuleSourceTimeoutSeconds`.

### vSphere Connection Failures
- Confirm `VSPHERE_SERVER` is reachable from the pod.
- Test connectivity from a pod: `curl -k https://$VSPHERE_SERVER/sdk`.
- Validate the credentials supplied in `VSPHERE_USER` and `VSPHERE_PASSWORD`.
- For self-signed certificates, set `VSPHERE_ALLOW_UNVERIFIED_SSL: true`.

### Terraform Execution Failures
- Verify the specified Terraform version exists: `terraform version`.
- Ensure required providers are available via direct download or mirrors.
- Inspect Caster API pod logs for execution errors.
- Confirm the storage volume is persistent and writable.
- Validate provider environment variables (e.g., Azure, Crucible) are set correctly.

### Player / VM API Integration Issues
- Verify the URLs provided in `Player__VmApiUrl` (and `Player__VmConsoleUrl`, if used) are reachable.
- Confirm the service account credentials (`Client__*`) are correct and scoped appropriately.
- Ensure the requested scopes include the APIs you intend to call (`player-api`, `vm-api`).

### State File Issues
- Configure persistent storage to avoid data loss (avoid `emptyDir` for production).
- Check GitLab permissions for the token used by Caster.
- Review Terraform backend configuration within designs.

## Air-Gapped Deployment

To operate without external network access:

1. Set `SKIP_TERRAFORM_INSTALLATION: true` and mount pre-installed Terraform binaries and providers.
2. Use `terraformrc` to point to filesystem mirrors for providers and modules.
3. Preload container images and publish them to an internal registry.
4. Provide an internal GitLab instance for state storage and repository cloning.

## References

- [Caster Documentation](https://cmu-sei.github.io/crucible/caster/)
- [Caster API Repository](https://github.com/cmu-sei/Caster.Api)
- [Caster UI Repository](https://github.com/cmu-sei/Caster.Ui)
- [Crucible Terraform Provider](https://registry.terraform.io/providers/cmu-sei/crucible/latest)
