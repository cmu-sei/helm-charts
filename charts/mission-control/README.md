# Mission Control Helm Chart

[Mission Control](https://github.com/cmu-sei/rangerai) designs exercise scenarios with an assistant, runs them on the range through GraySpace, and publishes them to Chronicle.

This chart deploys its two images: `cmusei/mission-control-api`, which keeps the scenarios in a SQLite file on a volume, and `cmusei/mission-control-ui`, nginx serving the pages and the assistant.

## Prerequisites

- Kubernetes 1.19+ and Helm 3.1+
- A persistent volume for the API's `/data` (ReadWriteOnce block storage; SQLite doesn't suit NFS)
- An ingress controller: the UI calls the API under `api/` at its own address, so both must share one origin
- Chronicle, to publish scenarios to
- AWS Bedrock or a model server you run (Ollama, or anything else with an OpenAI-compatible API), for the assistant
- Optional: Keycloak, for sign-in through the Crucible realm (`mission-control.ui` and `mission-control.service` clients)
- Optional: GraySpace, to run scenarios. An administrator connects it in Mission Control with its address and service token.

## Installation

```bash
kubectl create secret generic mission-control-secrets \
  --from-literal=Authorization__Local__AdminPassword='...'

helm repo add sei https://cmu-sei.github.io/helm-charts
helm install mission-control sei/mission-control --set api.existingSecret=mission-control-secrets -f values.yaml
```

Sign-in is `Local` by default: Mission Control keeps its own users, and makes the first administrator (`admin`) with that password while there are none. The chart stops without the password, unless `Authorization__Mode` is `Keycloak`. `None` has no sign-in, and everyone who reaches Mission Control is an administrator: the chart refuses it with the ingress on unless `allowAnonymous: true`.

A release named `mission-control` gives the Services `mission-control-api` and `mission-control-ui`, each on port 8080.

The images default to the chart's appVersion (`cmusei/mission-control-api:0.1.0`, `cmusei/mission-control-ui:0.1.0`). `master`, the latest build of the main branch, is published too: set `api.image.tag` and `ui.image.tag` to `master`, with `pullPolicy: Always`, to follow it.

## Address

Mission Control either has a host of its own or shares one with other apps, under a path. `pathBase` is that path, and sets three things that must agree: the API's `PathBase`, the UI's `APP_BASEHREF`, and the prefix of the ingress's paths. The ingress keeps the prefix (no rewrite).

```yaml
pathBase: /mission-control
ingress:
  enabled: true
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-read-timeout: "1800"
    nginx.ingress.kubernetes.io/proxy-send-timeout: "1800"
    nginx.ingress.kubernetes.io/proxy-buffering: "off"
    nginx.ingress.kubernetes.io/proxy-body-size: "25m"
    nginx.ingress.kubernetes.io/proxy-buffer-size: "16k"
  hosts:
    - host: crucible.example.com
  tls:
    - secretName: crucible-tls
      hosts: [crucible.example.com]
```

This sends `/mission-control/api` to the API and the rest of `/mission-control` to the UI. The annotations matter: the assistant's answers stream through the API for as long as the model takes, and a scenario's source files are up to 20 MB.

## Settings

`api.env` holds the API's settings as environment variables; values are templated. A setting left out keeps the image's default. The [Signing In](https://github.com/cmu-sei/rangerai/blob/master/docs/authentication.md) and [Container Images](https://github.com/cmu-sei/rangerai/blob/master/docs/containers.md) pages describe them all.

| Setting | Description | Default |
|---------|-------------|---------|
| `Authorization__Mode` | `Local` (its own users), `Keycloak`, or `None` (everyone is an administrator; refused with the ingress on unless `allowAnonymous: true`) | `Local` |
| `Authorization__Authority` | Keycloak: the realm's address | unset |
| `Authorization__ClientId`, `__Audience` | Keycloak: the browser's client and the audience a token must carry | `mission-control.ui`, `mission-control` |
| `Authorization__Local__AdminUsername`, `__AdminPassword` | Local: the first administrator | `admin`, none |
| `Chronicle__Url` | Chronicle's API as this pod reaches it, with Chronicle's `pathBase` | a development address |
| `Chronicle__UiUrl` | Chronicle as people open it | a development address |
| `Chronicle__Token__ClientId`, `__ClientSecret`, `__TokenUrl` | With Chronicle on Keycloak: the service account Mission Control calls it with | unset |
| `Chronicle__Token__ApiKey` | Or one of Chronicle's `Authorization__ApiKeys` | unset |
| `Model__Method` | How the assistant's model is reached: `bedrock` (AWS Bedrock, called directly) or `local` (a model server you run) | `local` |
| `Model__Bedrock__AccessKey`, `__SecretKey` | Bedrock: the two AWS keys. Secrets: set both in `api.existingSecret`, not in values. With neither, the pod's own AWS identity is used: give it one with `serviceAccount.annotations` (a role's `eks.amazonaws.com/role-arn`, for example) | unset |
| `Model__Bedrock__Region`, `__Model` | Bedrock: the region and the model's id | `us-east-1`, `us.anthropic.claude-sonnet-5-5` |
| `Model__Bedrock__ContextWindow`, `__MaxTokens` | Bedrock: the model's context window, and the least a reply may run to (a request for more gets more) | `200000`, `16000` |
| `Model__Local__Url`, `__Model`, `__ContextWindow`, `__ApiKey` | Local: Ollama's address (or any OpenAI-compatible server's), the model, its context window, and the server's key if it wants one | a development address, `gemma4:26b`, `32768`, none |
| `Model__TimeoutMinutes` | How long an answer may take | `30` |
| `Enclave__Ghosts__ApiUrl`, `__ClientUrl` | What the range's machines are told about GHOSTS: where NPC clients report, and where to fetch the client | `ghosts-api.range.local` |
| `Apps__N__Id`, `__Name`, `__Url` | The header's app switcher. The image lists four apps at development addresses: set all of 0 to 3 | development addresses |

The browser asks through Mission Control's API, so only the API's pod needs to reach the model.

The earlier `ModelServers__*` and `Chronicle__AgentModel` settings are no longer read. The chart stops when `api.env` still has them, but it can't see inside `api.existingSecret`: remove them from that Secret too, along with the `LITELLM_KEY` variable, which nothing uses now.

### Secrets

`api.existingSecret` names a Secret whose keys are settings, and any other variables the API should have, so secrets needn't be in values. Its keys override `api.env`'s.

```bash
kubectl create secret generic mission-control-secrets \
  --from-literal=Chronicle__Token__ClientSecret=... \
  --from-literal=Model__Bedrock__AccessKey=... \
  --from-literal=Model__Bedrock__SecretKey=...
```

### Keycloak

In the realm: a public client `mission-control.ui` (standard flow, PKCE `S256`) with the redirect URI `https://<host><pathBase>/api/auth/callback` and the post-logout redirect URI `https://<host><pathBase>/*`; a client scope `mission-control` with an Audience mapper adding `mission-control`, as a default scope of that client; a confidential client `mission-control.service` with a service account, the `chronicle` client scope and the `Integration` realm role, for calling Chronicle; and the realm roles `Administrator`, `Content Developer`, `Range Operator` and `Integration`. `certificateMap` names a ConfigMap of CA certificates when Keycloak's isn't a public one.

## Storage

`api.storage` is the volume at `/data`: the scenarios (`mission-control.db`), GraySpace's address and token once connected, and the keys that sign people's sessions. The chart's claim is kept on `helm uninstall` (`api.storage.keep`). The API runs as one copy: several don't share a SQLite file.

## Values

| Value | Description | Default |
|-------|-------------|---------|
| `pathBase` | The path Mission Control is served under | `""` |
| `allowAnonymous` | Allow `Authorization__Mode` `None` with the ingress on | `false` |
| `ingress.enabled`, `.className`, `.annotations`, `.hosts`, `.tls` | The ingress for both containers | off |
| `ingress.apiPaths` | The API's paths, under `pathBase` | `/api`, `/swagger`, `/openapi` |
| `certificateMap` | A ConfigMap of CA certificates for the API to trust | `""` |
| `api.image.repository`, `.tag` | The API's image | `cmusei/mission-control-api`, the chart's appVersion |
| `api.env` | The API's settings | see above |
| `api.existingSecret` | A Secret of settings, over `api.env` | `""` |
| `api.extraEnv`, `api.extraEnvFrom` | More variables for the API's container | `[]` |
| `api.storage.existing`, `.size`, `.class`, `.mode`, `.keep` | The volume at `/data` | a 5Gi claim, kept |
| `api.podSecurityContext` | The API runs as user 1654; `fsGroup` lets it write to the volume | `fsGroup: 1654` |
| `ui.image.repository`, `.tag` | The UI's image | `cmusei/mission-control-ui`, the chart's appVersion |
| `ui.replicas` | Copies of the UI | `1` |
| `api.resources`, `ui.resources`, `nodeSelector`, `tolerations`, `affinity`, `probes` | The usual, for each container | |
