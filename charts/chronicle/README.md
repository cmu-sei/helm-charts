# Chronicle Helm Chart

[Chronicle](https://github.com/cmu-sei/rangerai) keeps the record of an exercise: what was planned, what ran and what happened. Mission Control publishes scenarios to it, GHOSTS matches what NPCs do against it, and its agents read the record with a language model.

This chart deploys Chronicle's two images: `cmusei/chronicle-api`, which keeps the records in a SQLite file on a volume, and `cmusei/chronicle-ui`, nginx serving the pages.

## Prerequisites

- Kubernetes 1.19+ and Helm 3.1+
- A persistent volume for the API's `/data` (ReadWriteOnce block storage; SQLite doesn't suit NFS)
- An ingress controller: the UI calls the API under `api/` at its own address, so both must share one origin
- Optional: Keycloak, for sign-in through the Crucible realm (`chronicle.ui` client)
- Optional: AWS Bedrock or an Ollama server, for Chronicle's agents

## Installation

```bash
kubectl create secret generic chronicle-secrets \
  --from-literal=Authorization__Local__AdminPassword='...'

helm repo add sei https://cmu-sei.github.io/helm-charts
helm install chronicle sei/chronicle --set api.existingSecret=chronicle-secrets -f values.yaml
```

Sign-in is `Local` by default: Chronicle keeps its own users, and makes the first administrator (`admin`) with that password while there are none. The chart stops without the password, unless `Authorization__Mode` is `Keycloak`. `None` has no sign-in, and everyone who reaches Chronicle is an administrator: the chart refuses it with the ingress on unless `allowAnonymous: true`.

A release named `chronicle` gives the Services `chronicle-api` and `chronicle-ui`, each on port 8080.

The images default to the chart's appVersion (`cmusei/chronicle-api:0.1.0`, `cmusei/chronicle-ui:0.1.0`). `master`, the latest build of the main branch, is published too: set `api.image.tag` and `ui.image.tag` to `master`, with `pullPolicy: Always`, to follow it.

## Address

Chronicle either has a host of its own or shares one with other apps, under a path. `pathBase` is that path, and sets three things that must agree: the API's `PathBase`, the UI's `APP_BASEHREF`, and the prefix of the ingress's paths. The ingress keeps the prefix (no rewrite).

```yaml
pathBase: /chronicle
ingress:
  enabled: true
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-read-timeout: "86400"
    nginx.ingress.kubernetes.io/proxy-send-timeout: "86400"
    nginx.ingress.kubernetes.io/proxy-buffering: "off"
    nginx.ingress.kubernetes.io/proxy-body-size: "30m"
    nginx.ingress.kubernetes.io/proxy-buffer-size: "16k"
  hosts:
    - host: crucible.example.com
  tls:
    - secretName: crucible-tls
      hosts: [crucible.example.com]
```

This sends `/chronicle/api` to the API and the rest of `/chronicle` to the UI. The annotations matter: Chronicle's live view is a websocket and its streams are server-sent events, which stay open and mustn't be buffered, and a whole record is sent in one request.

## Settings

`api.env` holds the API's settings as environment variables; values are templated. A setting left out keeps the image's default. Chronicle's [Signing In](https://github.com/cmu-sei/rangerai/blob/master/docs/authentication.md) and [Container Images](https://github.com/cmu-sei/rangerai/blob/master/docs/containers.md) pages describe them all.

| Setting | Description | Default |
|---------|-------------|---------|
| `Authorization__Mode` | `Local` (Chronicle's own users), `Keycloak`, or `None` (everyone is an administrator; refused with the ingress on unless `allowAnonymous: true`) | `Local` |
| `Authorization__Authority` | Keycloak: the realm's address | unset |
| `Authorization__ClientId`, `__Audience` | Keycloak: the browser's client and the audience a token must carry | `chronicle.ui`, `chronicle` |
| `Authorization__ApiKeys__N__Name`, `__Key`, `__Roles__M` | Keys for apps that call Chronicle as themselves (Mission Control, GHOSTS), each 16 characters or more | none |
| `Authorization__Local__AdminUsername`, `__AdminPassword` | Local: the first administrator | `admin`, none |
| `Apps__N__Id`, `__Name`, `__Url` | The header's app switcher. The image lists four apps at development addresses: set all of 0 to 3 | development addresses |
| `Model__Method` | How the agents' model is reached: `bedrock` (AWS Bedrock, called directly) or `local` (an Ollama server you run) | `local` |
| `Model__Bedrock__AccessKey`, `__SecretKey` | Bedrock: the two AWS keys. Secrets: set both in `api.existingSecret`, not in values. With neither, the pod's own AWS identity is used: give it one with `serviceAccount.annotations` (a role's `eks.amazonaws.com/role-arn`, for example) | unset |
| `Model__Bedrock__Region`, `__Model` | Bedrock: the region and the model's id | `us-east-1`, `us.anthropic.claude-sonnet-5-5` |
| `Model__Bedrock__MaxTokens` | Bedrock: the least a reply may run to, whatever an agent's own limit or `Model__MaxTokens` | `4000` |
| `Model__Local__Url`, `__Model` | Local: Ollama's address and the model | a development address, `gemma4:26b-32k` |
| `Model__MaxTokens` | How much an agent may write when it sets no limit of its own (on Bedrock, no less than `Model__Bedrock__MaxTokens`) | `400` |

Every agent writes with this one model, whatever model its subscriber names.

The earlier `Agents__*` settings are no longer read. The chart stops when `api.env` still has them, but it can't see inside `api.existingSecret`: remove them from that Secret too.

### Secrets

`api.existingSecret` names a Secret whose keys are settings, so secrets needn't be in values. Its keys override `api.env`'s.

```bash
kubectl create secret generic chronicle-secrets \
  --from-literal=Authorization__ApiKeys__0__Name=mission-control \
  --from-literal=Authorization__ApiKeys__0__Key="$(openssl rand -hex 32)" \
  --from-literal=Authorization__ApiKeys__0__Roles__0=Integration \
  --from-literal=Model__Bedrock__AccessKey=... \
  --from-literal=Model__Bedrock__SecretKey=...
```

### Keycloak

In the realm: a public client `chronicle.ui` (standard flow, PKCE `S256`) with the redirect URI `https://<host><pathBase>/api/auth/callback` and the post-logout redirect URI `https://<host><pathBase>/*`; a client scope `chronicle` with an Audience mapper adding `chronicle`, as a default scope of that client and of every service account that calls Chronicle; and the realm roles `Administrator`, `Content Developer`, `Range Operator` and `Integration`. `certificateMap` names a ConfigMap of CA certificates when Keycloak's isn't a public one.

## Storage

`api.storage` is the volume at `/data`: the records (`chronicle.db`) and the keys that sign people's sessions. The chart's claim is kept on `helm uninstall` (`api.storage.keep`). The API runs as one copy: several don't share a SQLite file.

## Values

| Value | Description | Default |
|-------|-------------|---------|
| `pathBase` | The path Chronicle is served under | `""` |
| `allowAnonymous` | Allow `Authorization__Mode` `None` with the ingress on | `false` |
| `ingress.enabled`, `.className`, `.annotations`, `.hosts`, `.tls` | The ingress for both containers | off |
| `ingress.apiPaths` | The API's paths, under `pathBase` | `/api`, `/swagger`, `/openapi` |
| `certificateMap` | A ConfigMap of CA certificates for the API to trust | `""` |
| `api.image.repository`, `.tag` | The API's image | `cmusei/chronicle-api`, the chart's appVersion |
| `api.env` | The API's settings | see above |
| `api.existingSecret` | A Secret of settings, over `api.env` | `""` |
| `api.extraEnv`, `api.extraEnvFrom` | More variables for the API's container | `[]` |
| `api.storage.existing`, `.size`, `.class`, `.mode`, `.keep` | The volume at `/data` | a 5Gi claim, kept |
| `api.podSecurityContext` | The API runs as user 1654; `fsGroup` lets it write to the volume | `fsGroup: 1654` |
| `ui.image.repository`, `.tag` | The UI's image | `cmusei/chronicle-ui`, the chart's appVersion |
| `ui.replicas` | Copies of the UI | `1` |
| `api.resources`, `ui.resources`, `nodeSelector`, `tolerations`, `affinity`, `probes` | The usual, for each container | |
