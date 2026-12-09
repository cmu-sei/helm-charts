# GraySpace Helm Chart

[GraySpace](https://github.com/cmu-sei/grayspace) simulates the internet for cyber ranges: tiers of internet service providers peering over BGP and OSPF, with the internet services and customer networks they connect, on Proxmox. Admins define Proxmox and Crucible connections, and users create deployments on them, which GraySpace builds with Terraform and Ansible.

This chart deploys GraySpace's single image, `cmusei/grayspace`. In it, nginx serves the UI and proxies to the control plane, which runs one backend per deployment and their Terraform and Ansible jobs.

## Prerequisites

- Kubernetes 1.19+ and Helm 3.1+
- A persistent volume for `/data` (ReadWriteOnce is enough)
- **Network reach from the pod.** GraySpace reaches each Proxmox cluster's API (port 8006) and SSH, and the guests on the management network over SSH (Ansible). Pod networking often routes neither, so check that the pod's node can reach them, or route the management network to the cluster.
- Optional: Keycloak, for sign-in through the Crucible realm (`grayspace.ui` and `grayspace.api` clients)

## Installation

```bash
helm repo add sei https://cmu-sei.github.io/helm-charts
helm install grayspace sei/grayspace -f values.yaml
```

Then follow the notes Helm prints:

- Sign in as `GRAYSPACE_BOOTSTRAP_ADMIN` (default `admin`) with the one-time password in the pod's log:
  `kubectl logs deploy/grayspace | grep "bootstrap admin"`
- Add Proxmox and Crucible connections in Admin > Platform, or seed them (below), then create deployments.

## How it is configured

GraySpace reads a shell-format site environment file at `/config/environment`, and every deployment's environment file sources it. The chart writes that file from `env` into its Secret. GraySpace's [container/environment.template](https://github.com/cmu-sei/grayspace/blob/main/container/environment.template) describes every setting. Values are templated (`{{ .Release.Namespace }}`), except `GRAYSPACE_API_TOKEN`, and each is single-quoted for the shell. Keep secrets in `existingSecret` (below), whose values aren't templated, so a `{{` in one stays as it is.

A setting left out of `env` is unset, and one set to `""` is set empty. These aren't always the same: an unset `TF_VAR_proxy` means guests use the container's proxy, while an empty one means no proxy. Quote values that YAML would read as something else, such as `off`, `yes`, `0755` or `1.10`.

| Setting | Description | Default |
|---------|-------------|---------|
| `GRAYSPACE_API_TOKEN` | The service token for scripts, GHOSTS (`TerrainProvider__Token`) and the control plane's calls to its workers. Empty: the chart generates one (see below) | `""` |
| `GRAYSPACE_BOOTSTRAP_ADMIN` | The first admin account, made on first start | `admin` |
| `GRAYSPACE_PUBLIC_URL` | The address people open GraySpace at; Keycloak sign-in needs it. With `basePath`, the origin alone is enough | unset |
| `GRAYSPACE_CORS_ORIGINS` | Other browser origins allowed to call the API, comma-separated | unset |
| `GRAYSPACE_APPS` | The header's app switcher, as JSON | unset |
| `GRAYSPACE_AUTH_PROVIDERS` | `local`, `oidc` or both, comma-separated | `local` |
| `GRAYSPACE_SESSION_TTL` | Seconds a session lasts unused | `43200` |
| `GRAYSPACE_OIDC_*` | Keycloak: `AUTHORITY`, `CLIENT_ID`, `SWAGGER_CLIENT_ID`, `AUDIENCE`, `ROLE_MAP`, `DEFAULT_ROLE`, ... | unset |
| `TF_VAR_proxy`, `TF_VAR_no_proxy` | The proxy guests install packages through | the container's |
| `TF_VAR_alpine_image_url`, `TF_VAR_alpine_image_transfer` | Where GraySpace's Alpine image comes from, and who fetches it | GraySpace's release |

### Secrets

`existingSecret` names a Secret whose keys are settings, such as `GRAYSPACE_API_TOKEN` and `GRAYSPACE_OIDC_CLIENT_SECRET`, so they needn't be in values. Its keys override `env`'s. The pod copies them when it starts, as the server reads its settings only then. `helm upgrade` restarts the pod when the Secret has changed; after changing it without one, run `kubectl rollout restart deploy/<release>-grayspace`. The same goes for `platformSeed.existingSecret` and `certificateMap`.

```bash
kubectl create secret generic grayspace-secrets \
  --from-literal=GRAYSPACE_API_TOKEN="$(openssl rand -hex 32)" \
  --from-literal=GRAYSPACE_OIDC_CLIENT_SECRET=...
```

When neither `env` nor `existingSecret` sets `GRAYSPACE_API_TOKEN`, the chart generates a token and keeps it across upgrades, in its Secret's `api-token` key. Keeping it depends on Helm's `lookup`. Tools that render the chart without a cluster, such as `helm template` and Argo CD, would generate a new token on every render, so set the token yourself there. `helm uninstall` deletes the generated token with the chart's Secret, even when it keeps the volume, so a reinstall generates a new one: set your own token if GHOSTS or scripts must keep working across a reinstall.

### Seeding connections

Admins can define connections in Admin > Platform, or the chart can have GraySpace make them on start. `platformSeed.connections` takes the content of GraySpace's [examples/platform-seed.yaml](https://github.com/cmu-sei/grayspace/blob/main/examples/platform-seed.yaml), and `platformSeed.secrets` takes the content of [examples/platform-seed-secrets.yaml](https://github.com/cmu-sei/grayspace/blob/main/examples/platform-seed-secrets.yaml). To keep the tokens and passwords out of values, use `platformSeed.existingSecret` instead: a Secret with a `platform-seed.yaml` key and, optionally, a `platform-seed-secrets.yaml` key.

```yaml
platformSeed:
  connections:
    default_proxmox: lab
    proxmox:
      - id: lab
        name: Lab cluster
        host: pve1.example.com
        auth: token
        ssh_username: root
        nodes:
          - name: pve1
        management_sources: [10.0.0.2]
        ghosts_api: ["192.0.2.20:5000"]
  secrets:
    proxmox:
      lab:
        api_token: "terraform@pve!grayspace=..."
```

GraySpace makes each connection once, with the same checks as the UI. After that the connection is the admins' to change, and one they delete stays deleted, so later changes to the seed don't reach existing connections. A seed GraySpace refuses, such as one with an unknown key, stops the pod; the log names the key without quoting its value. GHOSTS is covered by a Proxmox connection's `ghosts_api`.

### Custom CA certificates

`certificateMap` names a ConfigMap of CA certificates (PEM; a key may hold several), such as crucible-infra's `crucible-ca-cert`. GraySpace's tools then trust them on top of the image's own: Terraform reaching Proxmox, Ansible's downloads, and the control plane reaching Keycloak and Proxmox. An init container builds the bundle, and the chart points `SSL_CERT_FILE` and `REQUESTS_CA_BUNDLE` at it.

### The container's own proxy

`extraEnv` and `extraEnvFrom` set variables for the container's processes rather than the site file. Use them for the proxy the server itself goes through (`HTTP_PROXY`, `HTTPS_PROXY`, `NO_PROXY` and their lowercase forms), for example when Terraform fetches its providers.

## Storage

`/data` holds every deployment's Terraform state, SSH keys and router passwords, plus the accounts, the platform connections and the audit log. **Back it up.** Losing it leaves the networks running on Proxmox with nothing that can manage them.

| Setting | Description | Default |
|---------|-------------|---------|
| `storage.existing` | A PersistentVolumeClaim to use instead of the chart's | `""` |
| `storage.size` | The chart's claim's size. Empty (with no existing claim) means an emptyDir, only for trying the chart out | `20Gi` |
| `storage.mode` | Its access mode | `ReadWriteOnce` |
| `storage.class` | Its storage class; empty for the cluster's default | `""` |
| `storage.keep` | Keep the chart's claim on `helm uninstall` | `true` |

The server runs as one pod (`replicas: 1`, `strategy: Recreate`): its state is files on one volume, guarded by file locks.

## Ingress

The job log stream and the events websockets stay open as long as a job runs, so the default ingress annotations raise ingress-nginx's timeouts to a day. Set the equivalent for another ingress controller.

```yaml
ingress:
  enabled: true
  className: nginx
  hosts:
    - host: grayspace.example.com
      paths:
        - path: /
          pathType: ImplementationSpecific
  tls:
    - secretName: grayspace-tls
      hosts:
        - grayspace.example.com
env:
  GRAYSPACE_PUBLIC_URL: "https://grayspace.example.com"
```

### On a host shared with other apps

`basePath` serves GraySpace under a path, such as `https://crucible.example.com/grayspace/`, beside other apps on the same host (GraySpace 1.2.0 and later; its [docs/install.md](https://github.com/cmu-sei/grayspace/blob/main/docs/install.md#serving-under-a-path), Serving under a path). The container's nginx strips the path itself, so the ingress routes it to GraySpace unchanged, with no rewrite annotation. The UI, the API, the websockets and both Swagger pages are under it, and the probes stay at `/health`. Keycloak's `grayspace.ui` and `grayspace.api` redirect URIs are under it too: `https://crucible.example.com/grayspace/*` and `https://crucible.example.com/grayspace/control/docs/*`.

```yaml
basePath: /grayspace
ingress:
  enabled: true
  className: nginx
  hosts:
    - host: crucible.example.com
      paths:
        - path: /grayspace
          pathType: Prefix
  tls:
    - secretName: crucible-tls
      hosts:
        - crucible.example.com
env:
  # The origin alone: GraySpace adds the base path
  GRAYSPACE_PUBLIC_URL: "https://crucible.example.com"
```

The chart refuses, when it renders, a `basePath` that isn't a plain path (letters, digits, `.`, `_`, `~` and `-` between slashes) or that starts with one of GraySpace's own paths, in any case (`/api`, `/deployments`, `/ws`, `/control`, `/static`, `/health`, and the UI's root files `/index.html`, `/favicon.svg`, `/novnc.js` and `/asset-manifest.json`), and an ingress path outside `basePath`; a trailing slash is dropped. Set `basePath` rather than `GRAYSPACE_BASE_PATH`: the chart refuses it in `env` and `extraEnv`, and ignores an `existingSecret` key of that name. With Keycloak sign-in on, GraySpace refuses to start with a `GRAYSPACE_PUBLIC_URL` whose path isn't `basePath`; the pod's log says why. Apps on one host share an origin, and with it the browser's storage, GraySpace's session included; a host of its own keeps it apart.

## Operating

Tasks run in the pod: a deployment's in its tree, the server's in the image's.

```bash
kubectl exec deploy/grayspace -- sh -c 'cd /data/deployments/<id>/work && task plan'
kubectl exec deploy/grayspace -- sh -c 'cd /opt/grayspace && task user:create NAME=<name> ROLE=builder'
```

The pod has `terminationGracePeriodSeconds` (default 60) to stop. Stopping interrupts a running Terraform or Ansible job, so that Terraform can save its state; the job is then listed as failed, to retry from the stage it reached. GraySpace fits all of this in 55 seconds, so keep the grace period at 60 or more, and upgrade or drain the node while no jobs run where you can.

## Other values

| Setting | Description | Default |
|---------|-------------|---------|
| `basePath` | The path GraySpace is served under on a shared host ([above](#on-a-host-shared-with-other-apps)); empty for the root | `""` |
| `image.repository`, `image.tag` | The image; the tag defaults to the chart's appVersion | `cmusei/grayspace` |
| `serviceAccount.automountToken` | Mount a Kubernetes API token in the pod; GraySpace doesn't use one | `false` |
| `probes.*` | Liveness, readiness and startup probes on `/health`. The startup probe allows 10 minutes, for refreshing every deployment's work tree after an upgrade | enabled |
| `resources`, `nodeSelector`, `tolerations`, `affinity`, `podAnnotations` | The usual pod settings | empty |

GraySpace runs as root in its container (nginx on port 80, and SSH keys in `/root/.ssh`), so `podSecurityContext` and `securityContext` can't make it non-root.
