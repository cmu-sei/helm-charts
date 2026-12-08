{{/*
Expand the name of the chart.
*/}}
{{- define "ghosts.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 59 chars so that the component suffixes (-api, -ui) fit in the 63 some Kubernetes
name fields are limited to (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "ghosts.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 59 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 59 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 59 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "ghosts.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels. Takes a dict: root (the chart's context) and component (api or ui; optional).
*/}}
{{- define "ghosts.labels" -}}
helm.sh/chart: {{ include "ghosts.chart" .root }}
{{ include "ghosts.selectorLabels" . }}
{{- if .root.Chart.AppVersion }}
app.kubernetes.io/version: {{ .root.Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
{{- end }}

{{/*
Selector labels. Takes a dict: root and component (optional).
*/}}
{{- define "ghosts.selectorLabels" -}}
app.kubernetes.io/name: {{ include "ghosts.name" .root }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
{{- with .component }}
app.kubernetes.io/component: {{ . }}
{{- end }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "ghosts.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "ghosts.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
An image, defaulting its tag to the chart's appVersion. Takes a dict: root and image.
*/}}
{{- define "ghosts.image" -}}
{{- printf "%s:%s" .image.repository (.image.tag | default .root.Chart.AppVersion) }}
{{- end }}

{{/*
pathBase as the apps want it: empty at the root of a host, else one leading slash and no trailing
one, however it was written (ghosts, /ghosts and /ghosts/ are the same).
*/}}
{{- define "ghosts.pathBase" -}}
{{- $path := tpl (.Values.pathBase | default "") . | trimAll "/" }}
{{- if $path }}/{{ $path }}{{ end }}
{{- end }}

{{/*
An env value as text.
*/}}
{{- define "ghosts.envValue" -}}
{{- /* Helm reads numbers as float64, which toString prints in exponent form from 1e6 (1e+06) */ -}}
{{- if kindIs "float64" . }}{{ toJson . }}{{ else }}{{ toString . }}{{ end }}
{{- end }}

{{/*
The API's address inside the cluster, without and with pathBase.
*/}}
{{- define "ghosts.apiService" -}}
http://{{ include "ghosts.fullname" . }}-api:{{ .Values.api.service.port }}
{{- end }}

{{/*
The path Grafana is served under (the path of grafana.rootUrl), without a trailing slash.
*/}}
{{- define "ghosts.grafanaPath" -}}
{{- $url := tpl (required "grafana.rootUrl is needed when grafana.enabled: the address people open Grafana at, e.g. https://crucible.example.com/ghosts/grafana" .Values.grafana.rootUrl) . }}
{{- (urlParse $url).path | trimSuffix "/" }}
{{- end }}

{{/*
A component's settings as text: its env map, templated, over the defaults given. A setting left null
is left out. Takes a dict: root, env (the values' map) and defaults (a dict).
*/}}
{{- define "ghosts.mergeEnv" -}}
{{- $root := .root }}
{{- $env := deepCopy (.defaults | default dict) }}
{{- range $key, $value := .env }}
{{- if kindIs "invalid" $value }}
{{- $_ := unset $env $key }}
{{- else }}
{{- $_ := set $env $key (tpl (include "ghosts.envValue" $value) $root) }}
{{- end }}
{{- end }}
{{- toYaml $env }}
{{- end }}

{{/*
The API's settings, as the data of its Secret: api.env over what the chart works out (PathBase, and
where n8n and Pandora are when the chart runs them).
*/}}
{{- define "ghosts.apiEnv" -}}
{{- $defaults := dict }}
{{- with include "ghosts.pathBase" . }}
{{- $_ := set $defaults "PathBase" . }}
{{- end }}
{{- if .Values.n8n.enabled }}
{{- $_ := set $defaults "N8N_API_URL" (printf "http://%s-n8n:%v/api/v1/workflows" (include "ghosts.fullname" .) .Values.n8n.service.port) }}
{{- end }}
{{- if .Values.pandora.enabled }}
{{- $_ := set $defaults "PANDORA_HOST" (printf "http://%s-pandora:%v" (include "ghosts.fullname" .) .Values.pandora.service.port) }}
{{- end }}
{{- include "ghosts.mergeEnv" (dict "root" . "env" .Values.api.env "defaults" $defaults) }}
{{- end }}

{{/*
The UI's settings: ui.env over what the chart works out (where the browser finds n8n and Grafana).
*/}}
{{- define "ghosts.uiEnv" -}}
{{- $defaults := dict "APP_BASEHREF" (include "ghosts.pathBase" .) }}
{{- if and .Values.n8n.enabled .Values.n8n.publicUrl }}
{{- $_ := set $defaults "N8N_API_URL" (tpl .Values.n8n.publicUrl . | trimSuffix "/") }}
{{- end }}
{{- if .Values.grafana.enabled }}
{{- $_ := set $defaults "GRAFANA_URL" (tpl .Values.grafana.rootUrl . | trimSuffix "/") }}
{{- end }}
{{- include "ghosts.mergeEnv" (dict "root" . "env" .Values.ui.env "defaults" $defaults) }}
{{- end }}

{{/*
A map of settings as a container's env list. Takes the map as YAML text.
*/}}
{{- define "ghosts.envList" -}}
{{- range $key, $value := . | fromYaml }}
- name: {{ $key }}
  value: {{ $value | quote }}
{{- end }}
{{- end }}

{{/*
A component's volume at the name "data": an existing claim, the chart's, or an emptyDir.
Takes a dict: root, component and storage.
*/}}
{{- define "ghosts.dataVolume" -}}
- name: data
{{- if .storage.existing }}
  persistentVolumeClaim:
    claimName: {{ tpl .storage.existing .root }}
{{- else if .storage.size }}
  persistentVolumeClaim:
    claimName: {{ include "ghosts.fullname" .root }}-{{ .component }}
{{- else }}
  emptyDir: {}
{{- end }}
{{- end }}

{{/*
The pod settings every component shares. Takes a dict: root and values (the component's).
*/}}
{{- define "ghosts.podSpec" -}}
{{- with .root.Values.imagePullSecrets }}
imagePullSecrets:
  {{- toYaml . | nindent 2 }}
{{- end }}
serviceAccountName: {{ include "ghosts.serviceAccountName" .root }}
automountServiceAccountToken: {{ .root.Values.serviceAccount.automountToken }}
securityContext:
  {{- toYaml .values.podSecurityContext | nindent 2 }}
{{- with .values.nodeSelector }}
nodeSelector:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .values.affinity }}
affinity:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .values.tolerations }}
tolerations:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{/*
A container's probes, all on one path, or on the port alone when there is no path. Takes a dict:
probes and path.
*/}}
{{- define "ghosts.probes" -}}
{{- $path := .path }}
{{- range $name, $probe := .probes }}
{{- if $probe.enabled }}
{{ $name }}:
  {{- if $path }}
  httpGet:
    path: {{ $path }}
    port: http
  {{- else }}
  tcpSocket:
    port: http
  {{- end }}
  initialDelaySeconds: {{ $probe.initialDelaySeconds }}
  periodSeconds: {{ $probe.periodSeconds }}
  timeoutSeconds: {{ $probe.timeoutSeconds }}
  failureThreshold: {{ $probe.failureThreshold }}
  successThreshold: {{ $probe.successThreshold }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Stops the install when sign-in is set so that everyone is let in, or no one can be.
*/}}
{{- define "ghosts.checkSignIn" -}}
{{- $mode := index .Values.api.env "Authorization__Mode" | default "" | toString | lower }}
{{- if and (eq $mode "none") .Values.ingress.enabled (not .Values.allowAnonymous) }}
{{- fail "Authorization__Mode is None and the ingress is on: everyone who reaches GHOSTS would be an administrator. Set api.env.Authorization__Mode to Local or Keycloak, or, to try the chart out, allowAnonymous: true." }}
{{- end }}
{{- if and (eq $mode "local") (not .Values.api.existingSecret) (not (index .Values.api.env "Authorization__Local__AdminPassword")) }}
{{- fail "Authorization__Mode is Local, which needs the first administrator's password: give Authorization__Local__AdminPassword in the Secret api.existingSecret names (or in api.env), or set api.env.Authorization__Mode to Keycloak." }}
{{- end }}
{{- end }}
