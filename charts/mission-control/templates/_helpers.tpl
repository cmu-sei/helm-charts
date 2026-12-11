{{/*
Expand the name of the chart.
*/}}
{{- define "mission-control.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 59 chars so that the component suffixes (-api, -ui) fit in the 63 some Kubernetes
name fields are limited to (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "mission-control.fullname" -}}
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
{{- define "mission-control.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels. Takes a dict: root (the chart's context) and component (api or ui; optional).
*/}}
{{- define "mission-control.labels" -}}
helm.sh/chart: {{ include "mission-control.chart" .root }}
{{ include "mission-control.selectorLabels" . }}
{{- if .root.Chart.AppVersion }}
app.kubernetes.io/version: {{ .root.Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
{{- end }}

{{/*
Selector labels. Takes a dict: root and component (optional).
*/}}
{{- define "mission-control.selectorLabels" -}}
app.kubernetes.io/name: {{ include "mission-control.name" .root }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
{{- with .component }}
app.kubernetes.io/component: {{ . }}
{{- end }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "mission-control.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "mission-control.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
An image, defaulting its tag to the chart's appVersion. Takes a dict: root and image.
*/}}
{{- define "mission-control.image" -}}
{{- printf "%s:%s" .image.repository (.image.tag | default .root.Chart.AppVersion) }}
{{- end }}

{{/*
pathBase as the apps want it: empty at the root of a host, else one leading slash and no trailing
one, however it was written (mission-control, /mission-control and /mission-control/ are the same).
*/}}
{{- define "mission-control.pathBase" -}}
{{- $path := tpl (.Values.pathBase | default "") . | trimAll "/" }}
{{- if $path }}/{{ $path }}{{ end }}
{{- end }}

{{/*
An env value as text.
*/}}
{{- define "mission-control.envValue" -}}
{{- /* Helm reads numbers as float64, which toString prints in exponent form from 1e6 (1e+06) */ -}}
{{- if kindIs "float64" . }}{{ toJson . }}{{ else }}{{ toString . }}{{ end }}
{{- end }}

{{/*
The API's settings, as the data of its Secret: api.env, templated, with PathBase from pathBase
unless api.env sets it. A setting left null is left out.
*/}}
{{- define "mission-control.apiEnv" -}}
{{- $root := . }}
{{- $env := dict }}
{{- with include "mission-control.pathBase" . }}
{{- $_ := set $env "PathBase" . }}
{{- end }}
{{- range $key, $value := .Values.api.env }}
{{- if not (kindIs "invalid" $value) }}
{{- $_ := set $env $key (tpl (include "mission-control.envValue" $value) $root) }}
{{- end }}
{{- end }}
{{- toYaml $env }}
{{- end }}

{{/*
Stops the install when sign-in is set so that everyone is let in, or no one can be.
*/}}
{{- define "mission-control.checkSignIn" -}}
{{- $mode := index .Values.api.env "Authorization__Mode" | default "" | toString | lower }}
{{- if and (eq $mode "none") .Values.ingress.enabled (not .Values.allowAnonymous) }}
{{- fail "Authorization__Mode is None and the ingress is on: everyone who reaches Mission Control would be an administrator. Set api.env.Authorization__Mode to Local or Keycloak, or, to try the chart out, allowAnonymous: true." }}
{{- end }}
{{- if and (eq $mode "local") (not .Values.api.existingSecret) (not (index .Values.api.env "Authorization__Local__AdminPassword")) }}
{{- fail "Authorization__Mode is Local, which needs the first administrator's password: give Authorization__Local__AdminPassword in the Secret api.existingSecret names (or in api.env), or set api.env.Authorization__Mode to Keycloak." }}
{{- end }}
{{- end }}

{{/*
Stops the install when api.env still has the model settings Mission Control no longer reads, which would
otherwise leave it on the image's development model without a word.
*/}}
{{- define "mission-control.checkModel" -}}
{{- range $key, $value := .Values.api.env }}
{{- if and (not (kindIs "invalid" $value)) (or (hasPrefix "ModelServers__" $key) (eq $key "Chronicle__AgentModel")) }}
{{- fail (printf "api.env.%s is no longer read (ModelServers__* and Chronicle__AgentModel are gone). Set Model__Method to bedrock or local, with Model__Bedrock__* or Model__Local__*: see the chart's README." $key) }}
{{- end }}
{{- end }}
{{- end }}
