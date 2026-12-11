# GHOSTS Helm Chart

[GHOSTS](https://github.com/cmu-sei/GHOSTS) simulates people on a cyber range: NPCs that browse, write, mail and post from the range's machines, which report to the GHOSTS API.

This chart deploys GHOSTS's API (`cmusei/ghosts-api`) and UI (`cmusei/ghosts-ui`). The services GHOSTS's docker compose runs beside them are each off until enabled:

| Component | What it is for | Served at |
|-----------|----------------|-----------|
| `n8n` | Runs GHOSTS's workflows (NPCs' posts, mail, chat, beliefs), which the API starts and schedules | A host of its own |
| `grafana` | GHOSTS's dashboards, which the UI's assessment pages embed | A path on GHOSTS's host |
| `pandora` | The range's pretend social network or website | A host of its own |
| `baserow` | Tables for GHOSTS's experimental workflows only | A host of its own |

The chart doesn't run PostgreSQL, Qdrant (used by one workflow that ships inactive) or GHOSTS's MCP tool (which has no published image).

## Prerequisites

- Kubernetes 1.19+ and Helm 3.1+
- PostgreSQL, with a database and a user that can create tables in it
- An ingress controller: the UI calls the API under `api/` at its own address, so both must share one origin
- **Network reach from the range.** NPC clients on the range's machines report to the API's `/api/client*` paths and its `clientHub` websocket without signing in, so those machines must reach GHOSTS's address.
- Optional: Keycloak, for sign-in through the Crucible realm (`ghosts.ui` client)
- Optional: GraySpace, Chronicle, and AWS Bedrock or Ollama for the features that use them

## Installation

```bash
kubectl create secret generic ghosts-secrets \
  --from-literal=ConnectionStrings__DefaultConnection='Host=postgres;Port=5432;Database=ghosts;User Id=ghosts;Password=...;' \
  --from-literal=Authorization__Local__AdminPassword='...'

helm repo add sei https://cmu-sei.github.io/helm-charts
helm install ghosts sei/ghosts --set api.existingSecret=ghosts-secrets -f values.yaml
```

Sign-in is `Local` by default: GHOSTS keeps its own users, and makes the first administrator (`admin`) with that password while there are none. The chart stops without the password, unless `Authorization__Mode` is `Keycloak`. `None` has no sign-in, and everyone who reaches GHOSTS is an administrator: the chart refuses it with the ingress on unless `allowAnonymous: true`. The NPC clients' paths stay open in every mode; n8n and Pandora call the API with a key (`Authorization__ApiKeys`).

A release named `ghosts` gives the Services `ghosts-api` (port 5000) and `ghosts-ui` (port 80).

The images default to the chart's appVersion (`cmusei/ghosts-api:9.8.1`, `cmusei/ghosts-ui:9.8.1`). `master`, the latest build of the main branch, is published too: set `api.image.tag` and `ui.image.tag` to `master`, with `pullPolicy: Always`, to follow it.

## Address

GHOSTS either has a host of its own or shares one with other apps, under a path. `pathBase` is that path, and sets three things that must agree: the API's `PathBase`, the UI's `APP_BASEHREF`, and the prefix of the ingress's paths. The ingress keeps the prefix (no rewrite).

```yaml
pathBase: /ghosts
ingress:
  enabled: true
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-read-timeout: "86400"
    nginx.ingress.kubernetes.io/proxy-send-timeout: "86400"
    nginx.ingress.kubernetes.io/proxy-body-size: "30m"
    nginx.ingress.kubernetes.io/proxy-buffer-size: "16k"
  hosts:
    - host: crucible.example.com
  tls:
    - secretName: crucible-tls
      hosts: [crucible.example.com]
```

This sends `/ghosts/api`, `/ghosts/server`, `/ghosts/swagger` and `/ghosts/clientHub` to the API and the rest of `/ghosts` to the UI. NPC clients then use `https://crucible.example.com/ghosts/api` as their `ApiRootUrl`.

## Settings

`api.env` holds the API's settings as environment variables; values are templated. A setting left out keeps the image's default, and one set to `null` is left out. GHOSTS's [API](https://github.com/cmu-sei/GHOSTS/blob/master/docs/core/api.md) and [Sign-in, Roles and API Keys](https://github.com/cmu-sei/GHOSTS/blob/master/docs/core/authentication.md) pages describe them.

| Setting | Description | Default |
|---------|-------------|---------|
| `ConnectionStrings__DefaultConnection` | PostgreSQL, in Npgsql's form. Give it in `api.existingSecret` | docker compose's |
| `ASPNETCORE_ENVIRONMENT` | The image's own `DEVELOPMENT` shows callers its errors in full | `Production` |
| `ApplicationSettings__SeedDemoData` | Load demonstration scenarios, machines and NPCs into an empty database | `false` |
| `Authorization__Mode` | `Local` (GHOSTS's own users), `Keycloak`, or `None` (everyone is an administrator; refused with the ingress on unless `allowAnonymous: true`) | `Local` |
| `Authorization__Authority` | Keycloak: the realm's address | unset |
| `Authorization__ClientId`, `__SwaggerClientId`, `__Audience` | Keycloak: the browser's client, Swagger's, and the audience a token must carry | `ghosts.ui`, `ghosts.api`, `ghosts` |
| `Authorization__ApiKeys__N__Name`, `__Key`, `__Roles__M` | Keys for apps that call GHOSTS as themselves (Pandora, n8n) | none |
| `TerrainProvider__BaseUrl`, `__Token` | GraySpace's address and service token | unset: no terrain |
| `TerrainProvider__GhostsApiUrl`, `__ClientUrl` | What the range's machines are told: where to report, and where to fetch the NPC client. Neither GHOSTS image serves the client's archive | unset |
| `Chronicle__Url`, `__ApiKey` | Chronicle's API as this pod reaches it, and one of its API keys | unset: off |
| `ScenarioAuthoring__Region`, `__Model` | The AWS Bedrock model that matches and drafts for Chronicle | `us-east-1`, a Claude model |
| `NpcChat__ContentEngine__Source`, `__Model`, `__AwsRegion`, `__Host` | NPC chat's model: `bedrock`, or `ollama` at `Host` | `ollama`, at an address only docker has |
| `N8N_API_URL`, `N8N_API_KEY` | n8n's workflows and its API key. The chart sets the address when `n8n.enabled` | unset |
| `PANDORA_HOST` | Where NPCs post. The chart sets it when `pandora.enabled` | unset |

**AWS Bedrock.** The API reads `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` when both are set (long-lived keys: a session token isn't read with them). With neither, it uses AWS's usual sources, such as a role given to the pod (`serviceAccount.annotations`).

### Secrets

`api.existingSecret` names a Secret whose keys are settings, so secrets needn't be in values: the connection string, `Authorization__ApiKeys__N__Key`, `TerrainProvider__Token`, `Chronicle__ApiKey`, `N8N_API_KEY`, and AWS keys. Its keys override `api.env`'s. `n8n`, `grafana`, `pandora` and `baserow` each have an `existingSecret` of their own.

### Keycloak

In the realm: a public client `ghosts.ui` (standard flow, PKCE `S256`) with the redirect URI `https://<host><pathBase>/api/auth/callback`, the post-logout redirect URI `https://<host><pathBase>/api/auth/signed-out` and the web origin `https://<host>`; a public client `ghosts.api` for Swagger with the redirect URI `https://<host><pathBase>/swagger/oauth2-redirect.html`; a client scope `ghosts` with an Audience mapper adding `ghosts`, as a default scope of both; and the realm roles `Administrator`, `Content Developer`, `Range Operator` and `Integration`. `certificateMap` names a ConfigMap of CA certificates when Keycloak's isn't a public one.

## n8n

```yaml
n8n:
  enabled: true
  publicUrl: https://n8n.example.com
  ingress:
    enabled: true
    hosts:
      - host: n8n.example.com
  provision:
    owner:
      email: admin@example.com
      passwordSecret:
        name: ghosts-n8n-owner   # key N8N_OWNER_PASSWORD
  existingSecret: ghosts-n8n-secrets   # GHOSTS_API_KEY: one of the API's Authorization__ApiKeys
```

n8n needs a host of its own: GHOSTS's API and UI build its webhook and workflow addresses from the host alone. The chart carries GHOSTS's workflows and its provisioner (`files/n8n`, from GHOSTS's `configuration/`), which runs beside n8n. On the first start it makes the owner account, imports and activates the workflows, and makes an API key for the GHOSTS API. On later starts it brings workflows that changed in the chart up to date.

**Give the API the key.** The provisioner keeps it on n8n's volume; the notes Helm prints show how to read it. Put it in `api.existingSecret` as `N8N_API_KEY` and restart the API.

**Workflows that ask a model aren't activated.** `GHOSTS NPC Chat`, `GHOSTS Post to Social Media` and `GHOSTS Preferences` use an n8n credential named `Ollama account`, and `GHOSTS Real-time Chat` uses Qdrant. Make those credentials in n8n, then activate the workflows there.

The workflows read the container's variables, so anyone who may edit a workflow may read them all. Keep n8n's ingress where only its operators reach it.

## Grafana

```yaml
grafana:
  enabled: true
  rootUrl: https://crucible.example.com/ghosts/grafana
  database:
    host: postgres
    user: ghosts_reader
    passwordSecret:
      name: ghosts-grafana-database   # key password
```

Grafana is served on GHOSTS's hosts under the path of `rootUrl` (when `rootUrl` has no path, the chart's ingress leaves Grafana out, and it needs an ingress of its own), with GHOSTS's dashboards (`files/grafana`) and its database as the data source. The UI embeds panels without signing in, so anyone who reaches Grafana may look (`GF_AUTH_ANONYMOUS_ORG_ROLE: Viewer`; GHOSTS's docker compose makes them `Admin`). Give Grafana a database user that can only read.

## Pandora

Pandora has no sign-in and takes uploads from anyone: give its ingress a host the range reaches and the world doesn't. `pandora.env` sets what it pretends to be (`MODE_TYPE`, `DEFAULT_THEME`, `SITE_TYPE`). For several sites, install the chart again with only Pandora wanted, or run more Pandoras outside it. With `Authorization__Mode` `Local` or `Keycloak`, give Pandora one of the API's keys as `GHOSTS_API_KEY` in `pandora.existingSecret`.

## Values

| Value | Description | Default |
|-------|-------------|---------|
| `pathBase` | The path GHOSTS is served under | `""` |
| `allowAnonymous` | Allow `Authorization__Mode` `None` with the ingress on | `false` |
| `ingress.enabled`, `.className`, `.annotations`, `.hosts`, `.tls` | The ingress for the API, the UI and Grafana | off |
| `ingress.apiPaths` | The API's paths, under `pathBase` | `/api`, `/server`, `/swagger`, `/clientHub` |
| `certificateMap` | A ConfigMap of CA certificates for the API to trust | `""` |
| `serviceAccount.annotations` | For example a role for AWS Bedrock | `{}` |
| `api.image.repository`, `.tag` | The API's image | `cmusei/ghosts-api`, the chart's appVersion |
| `api.env`, `api.existingSecret`, `api.extraEnv`, `api.extraEnvFrom` | The API's settings | see above |
| `api.storage.existing`, `.size`, `.class`, `.mode`, `.keep` | The volume at `/data`, for the keys that sign sessions | a 1Gi claim, kept |
| `ui.image.repository`, `.tag` | The UI's image | `cmusei/ghosts-ui`, the chart's appVersion |
| `ui.env` | The UI's settings: `API_URL`, `N8N_API_URL`, `GRAFANA_URL` | worked out |
| `n8n.enabled`, `.image`, `.publicUrl`, `.ingress`, `.provision`, `.env`, `.existingSecret`, `.storage` | n8n | off; a 5Gi claim |
| `grafana.enabled`, `.image`, `.rootUrl`, `.database`, `.env`, `.existingSecret`, `.storage` | Grafana | off; no claim |
| `pandora.enabled`, `.image`, `.ingress`, `.env`, `.existingSecret`, `.storage` | Pandora | off; a 10Gi claim |
| `baserow.enabled`, `.image`, `.publicUrl`, `.ingress`, `.env`, `.existingSecret`, `.storage` | Baserow | off; a 10Gi claim |
| `<component>.resources`, `.nodeSelector`, `.tolerations`, `.affinity`, `.probes`, `.podSecurityContext` | The usual, for each component | |
