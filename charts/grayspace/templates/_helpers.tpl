{{/*
Expand the name of the chart.
*/}}
{{- define "grayspace.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "grayspace.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "grayspace.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "grayspace.labels" -}}
helm.sh/chart: {{ include "grayspace.chart" . }}
{{ include "grayspace.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "grayspace.selectorLabels" -}}
app.kubernetes.io/name: {{ include "grayspace.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "grayspace.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "grayspace.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
The image, defaulting its tag to the chart's appVersion.
*/}}
{{- define "grayspace.image" -}}
{{- printf "%s:%s" .Values.image.repository (.Values.image.tag | default .Chart.AppVersion) }}
{{- end }}

{{/*
The service token (GRAYSPACE_API_TOKEN): env's if set (not templated, so that a random token's
braces stay as they are), else the one this chart generated before (kept across upgrades), else a
new random one.
*/}}
{{- define "grayspace.apiToken" -}}
{{- if .Values.env.GRAYSPACE_API_TOKEN }}
{{- include "grayspace.envValue" .Values.env.GRAYSPACE_API_TOKEN }}
{{- else }}
{{- $secret := lookup "v1" "Secret" .Release.Namespace (include "grayspace.fullname" .) }}
{{- $data := ($secret | default dict).data | default dict }}
{{- if hasKey $data "api-token" }}
{{- index $data "api-token" | b64dec }}
{{- else }}
{{- randAlphaNum 64 }}
{{- end }}
{{- end }}
{{- end }}

{{/*
An env value as text.
*/}}
{{- define "grayspace.envValue" -}}
{{- /* Helm reads numbers as float64, which toString prints in exponent form from 1e6 (1e+06) */ -}}
{{- if kindIs "float64" . }}{{ toJson . }}{{ else }}{{ toString . }}{{ end }}
{{- end }}

{{/*
A value quoted for the shell: single quotes, with each single quote closed, escaped and reopened.
*/}}
{{- define "grayspace.shellQuote" -}}
'{{ . | replace "'" "'\\''" }}'
{{- end }}

{{/*
Where the seed files come from: the chart's Secret (platformSeed.connections and .secrets), or
platformSeed.existingSecret. Empty when there is no seed.
*/}}
{{- define "grayspace.seedSource" -}}
{{- $seed := .Values.platformSeed }}
{{- if and $seed.existingSecret (or $seed.connections $seed.secrets) }}
{{- fail "platformSeed: give existingSecret, or connections (and secrets), not both" }}
{{- end }}
{{- if and $seed.secrets (not $seed.connections) (not $seed.existingSecret) }}
{{- fail "platformSeed.secrets needs platformSeed.connections" }}
{{- end }}
{{- if .Values.platformSeed.existingSecret }}existing
{{- else if .Values.platformSeed.connections }}chart
{{- end }}
{{- end }}

{{/*
basePath, normalized: "" for the root, else /a/b (no trailing slash). Refused here rather than at the pod's
start: a path that isn't letters, digits, '.', '_', '~' and '-' between slashes, one starting with one of the
paths GraySpace serves at its root (GraySpace's base_path.py refuses them too), GRAYSPACE_BASE_PATH in env or
extraEnv, and an ingress path outside it.
*/}}
{{- define "grayspace.basePath" -}}
{{- $raw := trim (tpl (.Values.basePath | default "" | toString) .) }}
{{- $path := trimSuffix "/" $raw }}
{{- if $path }}
{{- if not (regexMatch "^(/[A-Za-z0-9._~-]+)+$" $path) }}
{{- fail (printf "basePath is '%s': a path such as /grayspace (letters, digits, '.', '_', '~' and '-' between slashes)" $raw) }}
{{- end }}
{{- range (splitList "/" $path) }}
{{- if or (eq . ".") (eq . "..") }}
{{- fail (printf "basePath is '%s': no '.' or '..' segments" $raw) }}
{{- end }}
{{- end }}
{{- $first := index (splitList "/" $path) 1 | lower }}
{{- if has $first (list "api" "deployments" "ws" "control" "static" "health" "index.html" "favicon.svg" "novnc.js" "asset-manifest.json") }}
{{- fail (printf "basePath is '%s', which starts with one of GraySpace's own paths: choose another, such as /grayspace" $raw) }}
{{- end }}
{{- end }}
{{- if not (kindIs "invalid" (index .Values.env "GRAYSPACE_BASE_PATH")) }}
{{- fail "env.GRAYSPACE_BASE_PATH: set basePath instead" }}
{{- end }}
{{- range (.Values.extraEnv | default list) }}
{{- if eq (toString .name) "GRAYSPACE_BASE_PATH" }}
{{- fail "extraEnv: GRAYSPACE_BASE_PATH: set basePath instead" }}
{{- end }}
{{- end }}
{{- if and $path .Values.ingress.enabled }}
{{- range .Values.ingress.hosts }}
{{- range .paths }}
{{- /* A regex path's escapes dropped: /grayspace\.v2(/|$)(.*) is under /grayspace.v2 */}}
{{- $p := toString (.path | default "") | replace "\\" "" }}
{{- if not (or (eq $p $path) (hasPrefix (printf "%s/" $path) $p) (hasPrefix (printf "%s(" $path) $p)) }}
{{- fail (printf "ingress path '%s' is outside basePath %s: route %s (pathType Prefix) to GraySpace" (toString (.path | default "")) $path $path) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- $path }}
{{- end }}

{{/*
The site environment file, /config/environment (GraySpace's container/environment.template).
Deployments' environment files source it too, so everything here reaches their jobs.
Takes a dict: root (the chart's context) and token (the service token).
*/}}
{{- define "grayspace.environment" -}}
{{- $root := .root -}}
#!/bin/bash
# Written by the grayspace Helm chart from its values (env, platformSeed, existingSecret).
# GraySpace's container/environment.template describes each setting.
{{- with include "grayspace.basePath" $root }}
export GRAYSPACE_BASE_PATH={{ include "grayspace.shellQuote" . }}
{{- else }}
# basePath is empty: the root, whatever the container's own environment says
unset GRAYSPACE_BASE_PATH
{{- end }}
{{- if include "grayspace.seedSource" $root }}
export GRAYSPACE_PLATFORM_SEED=/config/platform-seed.yaml
if [ -f /config/platform-seed-secrets.yaml ]; then
    export GRAYSPACE_PLATFORM_SEED_SECRETS=/config/platform-seed-secrets.yaml
fi
{{- end }}
{{- range $key, $value := $root.Values.env }}
{{- if not (regexMatch "^[A-Za-z_][A-Za-z0-9_]*$" $key) }}
{{- fail (printf "env: %q isn't a shell variable name" $key) }}
{{- end }}
{{- if and (ne $key "GRAYSPACE_API_TOKEN") (not (kindIs "invalid" $value)) }}
export {{ $key }}={{ include "grayspace.shellQuote" (tpl (include "grayspace.envValue" $value) $root) }}
{{- end }}
{{- end }}
export GRAYSPACE_API_TOKEN={{ include "grayspace.shellQuote" .token }}
{{- if $root.Values.existingSecret }}
# existingSecret's keys, each a variable, over the values above (copied at the pod's start). Not
# GRAYSPACE_BASE_PATH, which is basePath's alone
for _grayspace_f in /etc/grayspace/env/*; do
    _grayspace_name=${_grayspace_f##*/}
    case $_grayspace_name in
        ''|[0-9]*|*[!A-Za-z0-9_]*|GRAYSPACE_BASE_PATH) continue ;;
    esac
    [ -f "$_grayspace_f" ] && export "$_grayspace_name=$(cat "$_grayspace_f")"
done
unset _grayspace_f _grayspace_name
{{- end }}
{{- end }}

{{/*
The pod's checksum/config: the values its settings come from, and the data of the Secrets and
ConfigMap they name, which Helm can read on install and upgrade (lookup), not with helm template.
*/}}
{{- define "grayspace.configChecksum" -}}
{{- $refs := dict "values" (pick .Values "env" "platformSeed" "existingSecret" "certificateMap") "basePath" (include "grayspace.basePath" .) }}
{{- with .Values.existingSecret }}
{{- $_ := set $refs "existingSecret" ((lookup "v1" "Secret" $.Release.Namespace (tpl . $)).data | default dict) }}
{{- end }}
{{- with .Values.platformSeed.existingSecret }}
{{- $_ := set $refs "seedSecret" ((lookup "v1" "Secret" $.Release.Namespace (tpl . $)).data | default dict) }}
{{- end }}
{{- with .Values.certificateMap }}
{{- $_ := set $refs "certificateMap" ((lookup "v1" "ConfigMap" $.Release.Namespace (tpl . $)).data | default dict) }}
{{- end }}
{{- toYaml $refs | sha256sum }}
{{- end }}

{{/*
The Secret with the management tunnel's path prefix: mgmtTunnel.existingSecret, else the chart's.
*/}}
{{- define "grayspace.mgmtTunnelSecret" -}}
{{- if .Values.mgmtTunnel.existingSecret }}
{{- tpl .Values.mgmtTunnel.existingSecret . }}
{{- else }}
{{- include "grayspace.fullname" . }}-mgmt-tunnel
{{- end }}
{{- end }}
