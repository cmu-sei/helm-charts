{{/*
Expand the name of the chart.
*/}}
{{- define "moodle.name" -}}
{{- $global := .Values.global | default dict -}}
{{- default .Chart.Name $global.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "moodle.fullname" -}}
{{- $global := .Values.global | default dict -}}
{{- if $global.fullnameOverride }}
{{- $global.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name $global.nameOverride }}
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
{{- define "moodle.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "moodle.labels" -}}
helm.sh/chart: {{ include "moodle.chart" . }}
{{ include "moodle.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- with .Values.commonLabels }}
{{ include "moodle.tplvalues.render" (dict "value" . "context" $) }}
{{- end }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "moodle.selectorLabels" -}}
app.kubernetes.io/name: {{ include "moodle.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Service account name
*/}}
{{- define "moodle.serviceAccountName" -}}
{{- $serviceAccount := .Values.serviceAccount | default dict -}}
{{- if $serviceAccount.create }}
{{- default (include "moodle.fullname" .) $serviceAccount.name }}
{{- else }}
{{- default "default" $serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Service name
*/}}
{{- define "moodle.serviceName" -}}
{{- include "moodle.fullname" . }}
{{- end }}

{{/*
Admin secret name
*/}}
{{- define "moodle.admin.secretName" -}}
{{- printf "%s-admin" (include "moodle.fullname" .) }}
{{- end }}

{{/*
SMTP secret name
*/}}
{{- define "moodle.smtp.secretName" -}}
{{- $moodle := .Values.moodle | default dict -}}
{{- $admin := $moodle.admin | default dict -}}
{{- if $admin.existingSecret }}
{{- printf "%s-smtp" (include "moodle.fullname" .) }}
{{- else }}
{{- include "moodle.admin.secretName" . }}
{{- end }}
{{- end }}

{{/*
Database secret name
*/}}
{{- define "moodle.database.secretName" -}}
{{- printf "%s-database" (include "moodle.fullname" .) }}
{{- end }}

{{/*
OIDC client secret name
*/}}
{{- define "moodle.oidc.secretName" -}}
{{- printf "%s-oidc" (include "moodle.fullname" .) }}
{{- end }}

{{/*
Secret holding moodle.config.
*/}}
{{- define "moodle.settings.secretName" -}}
{{- printf "%s-settings" (include "moodle.fullname" .) }}
{{- end }}

{{/*
ConfigMap holding the chart's scripts and the manifests they read.
*/}}
{{- define "moodle.scripts.configMapName" -}}
{{- printf "%s-scripts" (include "moodle.fullname" .) }}
{{- end }}

{{/*
(Placeholder — reserved for future OIDC helpers)
*/}}

{{/*
Return the proper Moodle image name with digest support
*/}}
{{- define "moodle.image" -}}
{{- $registry := .Values.image.registry | default "" -}}
{{- $repository := .Values.image.repository -}}
{{- $tag := .Values.image.tag | default .Chart.AppVersion -}}
{{- $digest := .Values.image.digest | default "" -}}
{{- if $registry }}
{{- $repository = printf "%s/%s" $registry $repository -}}
{{- end }}
{{- if $digest }}
{{- printf "%s@%s" $repository $digest -}}
{{- else }}
{{- printf "%s:%s" $repository $tag -}}
{{- end }}
{{- end }}

{{/*
Return the proper image pull policy
*/}}
{{- define "moodle.imagePullPolicy" -}}
{{- .Values.image.pullPolicy | default "IfNotPresent" }}
{{- end }}

{{/*
Return the web root for the image tag, which moved under public/ in Moodle 5.1
*/}}
{{- define "moodle.webRoot" -}}
{{- $tag := .Values.image.tag | default .Chart.AppVersion -}}
{{- $version := $tag | trimPrefix "v" | splitList "-" | first -}}
{{- if and (regexMatch "^[0-9]+\\.[0-9]+\\.[0-9]+$" $version) (semverCompare "<5.1.0" $version) -}}
/var/www/html
{{- else -}}
/var/www/html/public
{{- end }}
{{- end }}

{{/*
Return resource preset configuration
*/}}
{{- define "moodle.resources.preset" -}}
{{- $preset := .type -}}
{{- if eq $preset "nano" }}
requests:
  cpu: 50m
  memory: 64Mi
limits:
  cpu: 100m
  memory: 128Mi
{{- else if eq $preset "micro" }}
requests:
  cpu: 100m
  memory: 128Mi
limits:
  cpu: 200m
  memory: 256Mi
{{- else if eq $preset "small" }}
requests:
  cpu: 250m
  memory: 256Mi
limits:
  cpu: 500m
  memory: 512Mi
{{- else if eq $preset "medium" }}
requests:
  cpu: 500m
  memory: 512Mi
limits:
  cpu: 1000m
  memory: 1Gi
{{- else if eq $preset "large" }}
requests:
  cpu: 1000m
  memory: 1Gi
limits:
  cpu: 2000m
  memory: 2Gi
{{- else if eq $preset "xlarge" }}
requests:
  cpu: 2000m
  memory: 2Gi
limits:
  cpu: 4000m
  memory: 4Gi
{{- else if eq $preset "2xlarge" }}
requests:
  cpu: 4000m
  memory: 4Gi
limits:
  cpu: 8000m
  memory: 8Gi
{{- end }}
{{- end }}

{{/*
Return pod affinity preset based on type
*/}}
{{- define "moodle.affinities.pods" -}}
{{- $type := .type -}}
{{- $customLabels := .customLabels -}}
{{- $context := .context -}}
{{- if eq $type "soft" }}
preferredDuringSchedulingIgnoredDuringExecution:
  - weight: 100
    podAffinityTerm:
      labelSelector:
        matchLabels: {{- include "moodle.selectorLabels" $context | nindent 10 }}
      topologyKey: kubernetes.io/hostname
{{- else if eq $type "hard" }}
requiredDuringSchedulingIgnoredDuringExecution:
  - labelSelector:
      matchLabels: {{- include "moodle.selectorLabels" $context | nindent 8 }}
    topologyKey: kubernetes.io/hostname
{{- end }}
{{- end }}

{{/*
Return pod anti-affinity preset based on type
*/}}
{{- define "moodle.affinities.antiPods" -}}
{{- $type := .type -}}
{{- $customLabels := .customLabels -}}
{{- $context := .context -}}
{{- if eq $type "soft" }}
preferredDuringSchedulingIgnoredDuringExecution:
  - weight: 100
    podAffinityTerm:
      labelSelector:
        matchLabels: {{- include "moodle.selectorLabels" $context | nindent 10 }}
      topologyKey: kubernetes.io/hostname
{{- else if eq $type "hard" }}
requiredDuringSchedulingIgnoredDuringExecution:
  - labelSelector:
      matchLabels: {{- include "moodle.selectorLabels" $context | nindent 8 }}
    topologyKey: kubernetes.io/hostname
{{- end }}
{{- end }}

{{/*
Return node affinity preset based on type
*/}}
{{- define "moodle.affinities.nodes" -}}
{{- $type := .type -}}
{{- $key := .key -}}
{{- $values := .values -}}
{{- if and $type $key (gt (len $values) 0) }}
{{- if eq $type "soft" }}
preferredDuringSchedulingIgnoredDuringExecution:
  - weight: 100
    preference:
      matchExpressions:
        - key: {{ $key }}
          operator: In
          values:
            {{- range $values }}
            - {{ . | quote }}
            {{- end }}
{{- else if eq $type "hard" }}
requiredDuringSchedulingIgnoredDuringExecution:
  nodeSelectorTerms:
    - matchExpressions:
        - key: {{ $key }}
          operator: In
          values:
            {{- range $values }}
            - {{ . | quote }}
            {{- end }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Validate required values for Moodle deployment
*/}}
{{- define "moodle.validateValues" -}}
{{- $moodle := .Values.moodle | default dict -}}
{{- $admin := $moodle.admin | default dict -}}
{{- $site := $moodle.site | default dict -}}
{{- $proxy := $moodle.proxy | default dict -}}
{{- $database := $moodle.database | default dict -}}
{{- $secrets := .Values.secrets | default dict -}}
{{- $persistence := .Values.persistence | default dict -}}
{{- $ingress := .Values.ingress | default dict -}}

{{/* Validate Persistence Shape */}}
{{- range $name, $config := $persistence }}
{{- if not (kindIs "map" $config) }}
{{- fail (printf "ERROR: persistence.%s is not a volume. persistence is a map of named volumes and each one carries its own enabled flag, so there is no top level persistence.%s to set.\n  Either:\n  1. Set persistence.moodledata.enabled=false to run with no dataroot volume at all\n  2. Set persistence.moodledata.type=emptyDir for a volume that does not outlive the pod" $name $name) }}
{{- end }}
{{- end }}

{{/* Validate Web Plugin Installation */}}
{{- if $moodle.allowWebPluginInstall }}
{{- $rod := .Values.readOnlyDirroot | default dict -}}
{{- $auto := .Values.autoscaling | default dict -}}
{{- if $rod.enabled }}
{{- fail "ERROR: moodle.allowWebPluginInstall=true with readOnlyDirroot.enabled=true. The code tree is mounted readOnly, so Moodle cannot write a plugin into it and the installer fails partway, after it has already written the database rows.\n  Either:\n  1. Declare the plugin in moodle.plugins, which is how a read-only tree takes new code\n  2. Set readOnlyDirroot.enabled=false and run one pod" }}
{{- end }}
{{- if or (gt (.Values.replicaCount | default 1 | int) 1) $auto.enabled }}
{{- fail "ERROR: moodle.allowWebPluginInstall=true with more than one pod. Each pod holds its own code tree, so an install through the web reaches the one pod that served the request. The database then reports a plugin the other pods cannot find, and they answer with a missing-plugin error while that one works.\n  Either:\n  1. Declare the plugin in moodle.plugins, which every pod installs on boot\n  2. Set replicaCount=1 and disable autoscaling" }}
{{- end }}
{{- end }}

{{/* Validate Config Lock */}}
{{- if and (hasKey $moodle "lockConfig") (not (kindIs "bool" $moodle.lockConfig)) }}
{{- fail (printf "ERROR: moodle.lockConfig is %q, a %s, and must be true or false. A quoted \"true\" or a word like yes is not a bool, and the chart will not guess which you meant.\n  Either:\n  1. Set moodle.lockConfig=true to define every moodle.config setting in config.php, read-only in the admin pages\n  2. Set moodle.lockConfig=false, or remove it, to leave the settings editable" (toString $moodle.lockConfig) (kindOf $moodle.lockConfig)) }}
{{- end }}
{{- if and $moodle.lockConfig $moodle.config }}
{{- $lockSplit := fromYaml (include "moodle.config.split" .) }}
{{- $plainJson := toJson $lockSplit.plain }}
{{- $refsJson := toJson ($lockSplit.refs | default list) }}
{{- if gt (len $plainJson) 130000 }}
{{- fail (printf "ERROR: moodle.lockConfig=true passes moodle.config's plain values to the pod in one environment variable, and they come to %d bytes. Linux refuses an environment entry over 128 KiB, so the container would never start.\n  Either:\n  1. Move the largest values, such as theme SCSS, out of moodle.config\n  2. Give them as Secret references ({existingSecret, key}), which travel in their own variables\n  3. Set moodle.lockConfig=false" (len $plainJson)) }}
{{- end }}
{{- if gt (len $refsJson) 130000 }}
{{- fail (printf "ERROR: moodle.lockConfig=true passes the list of moodle.config's Secret references, which variable carries which setting, to the pod in one environment variable, and it comes to %d bytes. Linux refuses an environment entry over 128 KiB, so the container would never start.\n  Either:\n  1. Give fewer settings as Secret references, as plain values or outside moodle.config\n  2. Set moodle.lockConfig=false" (len $refsJson)) }}
{{- end }}
{{/* Settings the chart or the image always writes into config.php, which win over moodle.config without the lock too.
     The ones it writes only in some setups, such as the session_redis_* settings, are left to lock_config.php's
     check at boot, as is a config.php from readOnlyDirroot.secret.name, which is the site's own. */}}
{{- if not ((.Values.readOnlyDirroot | default dict).secret | default dict).name }}
{{- $owned := list "wwwroot" "dataroot" "admin" "dbtype" "dblibrary" "dbhost" "dbname" "dbuser" "dbpass" "prefix" "dboptions" "directorypermissions" "reverseproxy" "sslproxy" "preventexecpath" "alternative_component_cache" "uninstallclionly" "enableanalytics" }}
{{- if not (.Values.readOnlyDirroot | default dict).enabled }}{{- $owned = append $owned "dbport" }}{{- end }}
{{- if not $moodle.allowWebPluginInstall }}{{- $owned = append $owned "disableupdateautodeploy" }}{{- end }}
{{- range $name := fromJsonArray (include "moodle.config.lockedCore" .) }}
{{- if has $name $owned }}
{{- fail (printf "ERROR: moodle.lockConfig=true locks moodle.config.core.%s, which the chart already defines in config.php. config.php wins over moodle.config with or without the lock, and the lock refuses to replace it, so every pod would fail at boot.\n  Either:\n  1. Remove %s from moodle.config.core and set it through the chart's own value for it\n  2. Set moodle.lockConfig=false" $name $name) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- $oidcCfg := $moodle.oidc | default dict -}}
{{- if and $moodle.lockConfig $oidcCfg.enabled }}
{{- $lockedCore := fromJsonArray (include "moodle.config.lockedCore" .) }}
{{- $oidcWrites := list "curlsecurityallowedport" "siteadmins" }}
{{- if $oidcCfg.disableCurlSecurityBlockedHosts }}{{- $oidcWrites = append $oidcWrites "curlsecurityblockedhosts" }}{{- end }}
{{- range $name := $oidcWrites }}
{{- if has $name $lockedCore }}
{{- fail (printf "ERROR: moodle.lockConfig=true locks moodle.config.core.%s, and moodle.oidc.enabled=true writes that setting at boot (configure_oidc.sh, through admin/cli/cfg.php). cfg.php refuses to change a setting defined in config.php, so the OIDC step and the pod would fail on every boot.\n  Either:\n  1. Remove %s from moodle.config.core and let the OIDC setup manage it\n  2. Set moodle.lockConfig=false\n  3. Set moodle.oidc.enabled=false" $name $name) }}
{{- end }}
{{- end }}
{{- $lockCore := (index (fromYaml (tpl (toYaml ($moodle.config | default dict)) .)) "core") | default dict }}
{{- if hasKey $lockCore "auth" }}
{{- $auth := index $lockCore "auth" }}
{{- if or (kindIs "map" $auth) (not (has "oauth2" (splitList "," (toString $auth)))) }}
{{- fail (printf "ERROR: moodle.lockConfig=true locks moodle.config.core.auth to %s, and moodle.oidc.enabled=true. The OIDC setup enables oauth2 in the database, but the locked value wins, so unless it includes oauth2 the site shows no OIDC login while every pod stays Ready. The chart cannot read a value from a Secret to check it.\n  Either:\n  1. Set moodle.config.core.auth to a plain list that includes oauth2\n  2. Remove auth from moodle.config.core and let the OIDC setup manage it\n  3. Set moodle.lockConfig=false" (ternary "a Secret reference" (printf "%q" (toString $auth)) (kindIs "map" $auth))) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate Removed OIDC CA Certificate */}}
{{- if ($moodle.oidc | default dict).caCert }}
{{- fail "ERROR: moodle.oidc.caCert was removed in chart 0.4.0. It reached only the OIDC setup script. Plugin downloads, and plugins that verify TLS such as the Crucible ones, read /etc/ssl/certs/ca-certificates.crt and never trusted it.\n  Either:\n  1. Put the provider's CA in a ConfigMap or Secret, name it in caBundle, and remove moodle.oidc.caCert. The chart adds it to the image's bundle\n  2. Remove moodle.oidc.caCert if the provider's certificate already chains to a public root" }}
{{- end }}

{{/* Validate Preset Source */}}
{{- $preset := $moodle.preset | default dict -}}
{{- if not (kindIs "map" $preset) }}
{{- fail (printf "ERROR: moodle.preset is a map, not a %s. Name the source of the preset.\n  Either:\n  1. Set moodle.preset.name to a preset already on the site (starter, full)\n  2. Set moodle.preset.xml to the preset XML itself\n  3. Set moodle.preset.existingConfigMap to a ConfigMap holding it" (kindOf $preset)) }}
{{- end }}
{{- $presetKnown := list "name" "xml" "existingConfigMap" "key" -}}
{{- range $k, $v := $preset }}
{{- if not (has $k $presetKnown) }}
{{- fail (printf "ERROR: moodle.preset.%s is not a preset key, so it would be ignored and no preset applied.\n  Either:\n  1. Use moodle.preset.name, moodle.preset.xml or moodle.preset.existingConfigMap to name the source\n  2. Use moodle.preset.key to name the key inside that ConfigMap" $k) }}
{{- end }}
{{- end }}
{{- $presetSources := list -}}
{{- range $k := list "name" "xml" "existingConfigMap" }}
{{- if get $preset $k }}
{{- $presetSources = append $presetSources $k }}
{{- end }}
{{- end }}
{{- if and $preset (eq (len $presetSources) 0) }}
{{- fail "ERROR: moodle.preset is set but names no preset, so none would be applied. A .Files.Get reading a path outside the chart returns empty, which lands here.\n  Either:\n  1. Set moodle.preset.name to a preset already on the site (starter, full)\n  2. Set moodle.preset.xml to the preset XML, or pass it with --set-file moodle.preset.xml=<path>\n  3. Set moodle.preset.existingConfigMap to a ConfigMap holding it" }}
{{- end }}
{{- if gt (len $presetSources) 1 }}
{{- fail (printf "ERROR: moodle.preset takes one source, but %s are set. The chart cannot tell which one you meant.\n  Either:\n  1. Keep moodle.preset.name for a preset already on the site\n  2. Keep moodle.preset.xml to ship the XML in the release\n  3. Keep moodle.preset.existingConfigMap to read it from a ConfigMap" (join ", " $presetSources)) }}
{{- end }}
{{- if and $preset.key (not $preset.existingConfigMap) }}
{{- fail "ERROR: moodle.preset.key names a key inside moodle.preset.existingConfigMap, and none is set.\n  Either:\n  1. Set moodle.preset.existingConfigMap to the ConfigMap holding the preset\n  2. Remove moodle.preset.key" }}
{{- end }}

{{/* Validate SITE_URL is set */}}
{{- if not $site.url }}
{{- fail "ERROR: moodle.site.url is required. Please set it to your actual Moodle URL (e.g., https://moodle.example.com)" }}
{{- end }}

{{/* Validate SSL Proxy */}}
{{- if and (ternary $proxy.sslProxy true (hasKey $proxy "sslProxy")) (hasPrefix "http://" (tpl ($site.url | default "") .)) }}
{{- fail "ERROR: moodle.proxy.sslProxy=true requires an https moodle.site.url. Moodle answers every page with 'Must use https address in wwwroot when ssl proxy enabled!' while the pod stays Ready.\n  Either:\n  1. Set moodle.site.url to an https URL\n  2. Set moodle.proxy.sslProxy=false" }}
{{- end }}

{{/* Validate Reverse Proxy */}}
{{- if and $proxy.reverseProxy $ingress.enabled }}
{{- fail "ERROR: moodle.proxy.reverseProxy=true with ingress.enabled=true. The chart's ingress passes the original Host header through, so Moodle sees no proxy hop, answers reverseproxyabused on every page and leaves every pod Ready.\n  Either:\n  1. Set moodle.proxy.reverseProxy=false and keep this chart's ingress\n  2. Set ingress.enabled=false and send traffic to the service from the proxy you run yourself" }}
{{- end }}

{{/* Validate Site Url Port */}}
{{- if not $proxy.reverseProxy }}
{{- $siteHost := (urlParse (tpl (($moodle.site).url | default "") $)).host }}
{{- if regexMatch ":[0-9]+$" $siteHost }}
{{- fail (printf "ERROR: moodle.site.url names the port in %s and moodle.proxy.reverseProxy is false.\n  Moodle compares the port in wwwroot against the port the request arrived on (lib/setuplib.php, initialise_fullme), and requests reach this container on 8080 whatever port the client used. The ports never match, so every page answers 303 to itself and a browser gives up on the redirect loop. The pod stays Ready throughout, because a 303 satisfies the probe, and helm reports the release deployed.\n  Either:\n  1. Remove the port from moodle.site.url and publish the site on 80 or 443\n  2. Set moodle.proxy.reverseProxy=true with ingress.enabled=false, which is the one case Moodle skips the comparison" $siteHost) }}
{{- end }}
{{- end }}

{{/* Validate Database Host */}}
{{- if not $database.host }}
{{- fail "ERROR: moodle.database.host is required. Please set it to your database service name or hostname." }}
{{- end }}

{{/* Validate Database Name */}}
{{- if not $database.name }}
{{- fail "ERROR: moodle.database.name is required. Please set it to your database name." }}
{{- end }}

{{/* Validate Database User */}}
{{- if not $database.user }}
{{- fail "ERROR: moodle.database.user is required. Please set it to your database username." }}
{{- end }}

{{/* Validate Database Password is configured */}}
{{- if and (not $database.existingSecret) (not $database.password) }}
{{- fail "ERROR: Database password must be configured.\n  Either:\n  1. Set moodle.database.password (insecure, for dev/testing)\n  2. Set moodle.database.existingSecret (recommended for production)" }}
{{- end }}

{{/* Validate Database Password Is Read */}}
{{- if and $database.existingSecret $database.password }}
{{- fail (printf "ERROR: moodle.database.password is set while moodle.database.existingSecret is %s, so the password is never read.\n  The chart passes DB_PASS from the secret, and moodle.database.password is silently ignored. The pod then answers 'We could not connect to the database you specified' with credentials the values never mention. moodle.database.existingSecret is not empty by default, so setting only the password reaches this.\n  Either:\n  1. Set moodle.database.existingSecret to \"\" to use moodle.database.password\n  2. Remove moodle.database.password and keep the secret" (quote $database.existingSecret)) }}
{{- end }}

{{/* Admin Username - use default if not provided */}}
{{/* Username validation happens in deployment where default is applied */}}

{{/* Admin Email - use default if not provided */}}
{{/* Email validation happens in deployment where default is applied */}}

{{/* Validate Localcache Is Node-Local */}}
{{- $lc := $persistence.localcache | default dict }}
{{- $lcMultiPod := or (gt (.Values.replicaCount | default 1 | int) 1) (.Values.autoscaling | default dict).enabled }}
{{- if and $lc.enabled $lcMultiPod (or (eq ($lc.type | default "emptyDir") "persistentVolumeClaim") (eq ($lc.accessMode | default "") "ReadWriteMany")) }}
{{- fail "ERROR: persistence.localcache must stay node-local above one pod.\n  Moodle intends localcachedir for local node caching, and a claim shared between pods corrupts it.\n  Either:\n  1. Leave persistence.localcache unset, so the chart mounts a per-pod emptyDir\n  2. Set persistence.localcache.type=emptyDir" }}
{{- end }}
{{- if and $lc.enabled $lc.mountPath (ne $lc.mountPath "/var/www/moodledata/localcache") }}
{{- fail "ERROR: persistence.localcache.mountPath must be /var/www/moodledata/localcache.\n  The chart renders $CFG->localcachedir there and does not read this value." }}
{{- end }}

{{/* Validate PVC configuration consistency */}}
{{- range $name, $config := $persistence }}
{{- if and $config.enabled (eq $config.type "persistentVolumeClaim") }}
{{- if and $config.existingClaim (or $config.size $config.storageClass) }}
{{- fail (printf "ERROR: persistence.%s has both 'existingClaim' and PVC creation settings (size/storageClass).\n  When using existingClaim, remove: size and storageClass settings.\n  These settings are ignored when existingClaim is specified." $name) }}
{{- end }}
{{- if and (not $config.existingClaim) (not $config.size) }}
{{- fail (printf "ERROR: persistence.%s requires 'size' when creating a new PVC.\n  Either:\n  1. Set persistence.%s.size (e.g., '20Gi')\n  2. Use persistence.%s.existingClaim to reference an existing PVC" $name $name $name) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate SMTP configuration consistency */}}
{{- $smtp := $moodle.smtp | default dict }}
{{- $smtpConfigured := or $smtp.host $smtp.port $smtp.user $smtp.password $smtp.existingSecret $smtp.protocol }}
{{- if and $smtpConfigured (not $smtp.host) (not (and $smtp.existingSecret $smtp.existingSecretHostKey)) }}
{{- fail "ERROR: moodle.smtp.host is required when any other moodle.smtp setting is configured.\n  Either:\n  1. Set moodle.smtp.host to the relay hostname\n  2. Set moodle.smtp.existingSecret and moodle.smtp.existingSecretHostKey to read it from a Secret\n  3. Remove every moodle.smtp setting to leave email unconfigured" }}
{{- end }}
{{- if and (or $smtp.password $smtp.existingSecret) (not $smtp.user) (not (and $smtp.existingSecret $smtp.existingSecretUserKey)) }}
{{- fail "ERROR: moodle.smtp.user is required when moodle.smtp.password or moodle.smtp.existingSecret is set.\n  Either:\n  1. Set moodle.smtp.user to the account the relay authenticates\n  2. Set moodle.smtp.existingSecretUserKey to read it from the same Secret\n  3. Remove the password settings, for a relay that authenticates by address" }}
{{- end }}

{{/* Validate ingress configuration */}}
{{- if $ingress.enabled }}
{{- if not $ingress.hostname }}
{{- fail "ERROR: ingress.hostname is required when ingress.enabled=true.\n  Set ingress.hostname to your domain (e.g., 'moodle.example.com')" }}
{{- end }}
{{- end }}

{{/* Validate persistence types */}}
{{- range $name, $config := $persistence }}
{{- if $config.enabled }}
{{- $type := $config.type | default "persistentVolumeClaim" }}
{{- $validTypes := list "persistentVolumeClaim" "emptyDir" "configMap" "secret" }}
{{- if not (has $type $validTypes) }}
{{- fail (printf "ERROR: persistence.%s.type '%s' is invalid.\n  Valid types: %s" $name $type (join ", " $validTypes)) }}
{{- end }}
{{- if eq $type "configMap" }}
{{- if not $config.name }}
{{- fail (printf "ERROR: persistence.%s.name is required when type is 'configMap'" $name) }}
{{- end }}
{{- end }}
{{- if eq $type "secret" }}
{{- if not $config.name }}
{{- fail (printf "ERROR: persistence.%s.name is required when type is 'secret'" $name) }}
{{- end }}
{{- end }}
{{- $knownKeys := list "moodledata" "moodle" "localcache" "plugincache" }}
{{- if and (not $config.mountPath) (not (has $name $knownKeys)) }}
{{- fail (printf "ERROR: persistence.%s.mountPath is required for custom volume names.\n  Standard volumes (moodledata, moodle, localcache, plugincache) have default mount paths." $name) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate autoscaling configuration */}}
{{- $autoscaling := .Values.autoscaling | default dict }}
{{- if $autoscaling.enabled }}
{{- if not (or $autoscaling.targetCPU $autoscaling.targetMemory) }}
{{- fail "ERROR: autoscaling.enabled=true requires at least one of: targetCPU or targetMemory" }}
{{- end }}
{{- if and $autoscaling.minReplicas $autoscaling.maxReplicas }}
{{- if gt ($autoscaling.minReplicas | int) ($autoscaling.maxReplicas | int) }}
{{- fail (printf "ERROR: autoscaling.minReplicas (%d) cannot be greater than autoscaling.maxReplicas (%d)" ($autoscaling.minReplicas | int) ($autoscaling.maxReplicas | int)) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate PDB configuration */}}
{{- $pdb := .Values.pdb | default dict }}
{{- if $pdb.create }}
{{- if and $pdb.minAvailable $pdb.maxUnavailable }}
{{- fail "ERROR: pdb.minAvailable and pdb.maxUnavailable are mutually exclusive. Specify only one." }}
{{- end }}
{{- if not (or $pdb.minAvailable $pdb.maxUnavailable) }}
{{- fail "ERROR: pdb.create=true requires either pdb.minAvailable or pdb.maxUnavailable to be set" }}
{{- end }}
{{- end }}


{{/* Validate Image Digest */}}
{{- $image := .Values.image | default dict }}
{{- if and $image.digest (not $image.tag) }}
{{- fail "ERROR: image.digest is set and image.tag is empty. The chart reads the Moodle 5.0 and 5.1 public directory split from image.tag, and a digest carries no version, so the web root renders for the wrong layout and every page answers 404.\n  Set image.tag to the version the digest names. The digest still selects the image." }}
{{- end }}

{{/* Validate readOnlyDirroot configuration */}}
{{- $readOnlyDirroot := .Values.readOnlyDirroot | default dict }}
{{- $volume := $readOnlyDirroot.volume | default dict }}
{{- $perPodDirroot := or (not $volume) (hasKey $volume "emptyDir") (hasKey $volume "ephemeral") }}
{{- $multiPod := or (gt (.Values.replicaCount | default 1 | int) 1) $autoscaling.enabled }}
{{- $moodledata := $persistence.moodledata | default dict }}
{{- $updateStrategy := .Values.updateStrategy | default dict }}
{{- if $readOnlyDirroot.enabled }}

{{/* Validate Ephemeral Volume */}}
{{- if hasKey $volume "ephemeral" }}
{{- if not $volume.ephemeral.volumeClaimTemplate }}
{{- fail "ERROR: readOnlyDirroot.volume.ephemeral.volumeClaimTemplate is required when using ephemeral volumes.\n  Example:\n    volume:\n      ephemeral:\n        volumeClaimTemplate:\n          spec:\n            accessModes: [\"ReadWriteOnce\"]\n            storageClassName: \"gp3\"\n            resources:\n              requests:\n                storage: \"5Gi\"" }}
{{- end }}
{{- if not $volume.ephemeral.volumeClaimTemplate.spec }}
{{- fail "ERROR: readOnlyDirroot.volume.ephemeral.volumeClaimTemplate.spec is required.\n  See: https://kubernetes.io/docs/concepts/storage/ephemeral-volumes/#generic-ephemeral-volumes" }}
{{- end }}
{{- $spec := $volume.ephemeral.volumeClaimTemplate.spec }}
{{- if not $spec.accessModes }}
{{- fail "ERROR: readOnlyDirroot.volume.ephemeral.volumeClaimTemplate.spec.accessModes is required.\n  Example: accessModes: [\"ReadWriteOnce\"]" }}
{{- end }}
{{- if not $spec.resources }}
{{- fail "ERROR: readOnlyDirroot.volume.ephemeral.volumeClaimTemplate.spec.resources is required.\n  Example:\n    resources:\n      requests:\n        storage: \"5Gi\"" }}
{{- end }}
{{- if not $spec.resources.requests }}
{{- fail "ERROR: readOnlyDirroot.volume.ephemeral.volumeClaimTemplate.spec.resources.requests is required.\n  Example:\n    requests:\n      storage: \"5Gi\"" }}
{{- end }}
{{- if not $spec.resources.requests.storage }}
{{- fail "ERROR: readOnlyDirroot.volume.ephemeral.volumeClaimTemplate.spec.resources.requests.storage is required.\n  Example: storage: \"5Gi\"" }}
{{- end }}
{{- end }}

{{- end }}

{{/* Validate Shared Dataroot */}}
{{- if and $multiPod (not $moodledata.enabled) }}
{{- fail "ERROR: replicaCount > 1 (or autoscaling.enabled) with persistence.moodledata.enabled=false.\n  dataroot then lands on each pod's own container layer, so no replica shares it and every replica installs the schema at once.\n  Example: persistence.moodledata.type=persistentVolumeClaim with accessMode ReadWriteMany." }}
{{- end }}
{{- if and $multiPod $moodledata.enabled }}
{{- if eq ($moodledata.type | default "persistentVolumeClaim") "emptyDir" }}
{{- fail "ERROR: replicaCount > 1 (or autoscaling.enabled) with persistence.moodledata.type=emptyDir.\n  Moodle requires dataroot to be a shared directory that every cluster node accesses directly.\n  cachedir, tempdir and backuptempdir default inside it and must be shared too.\n  Example: persistence.moodledata.type=persistentVolumeClaim with accessMode ReadWriteMany." }}
{{- end }}
{{- if eq ($moodledata.accessMode | default "") "ReadWriteOnce" }}
{{- fail "ERROR: replicaCount > 1 with persistence.moodledata.accessMode=ReadWriteOnce. dataroot must be shared; use ReadWriteMany." }}
{{- end }}
{{- end }}
{{- $pluginCacheVol := $persistence.plugincache | default dict }}
{{- if and $multiPod $pluginCacheVol.enabled (eq ($pluginCacheVol.type | default "persistentVolumeClaim") "persistentVolumeClaim") (ne ($pluginCacheVol.accessMode | default "ReadWriteOnce") "ReadWriteMany") }}
{{- fail "ERROR: replicaCount > 1 (or autoscaling.enabled) with persistence.plugincache on a ReadWriteOnce claim.\n  Every pod mounts the plugin cache, and a ReadWriteOnce claim attaches to one node, so pods scheduled elsewhere never start.\n  Either:\n  1. Set persistence.plugincache.accessMode=ReadWriteMany\n  2. Set persistence.plugincache.enabled=false to keep the cache inside the shared dataroot" }}
{{- end }}

{{/* Validate Rollout Dataroot */}}
{{- if and (eq ($updateStrategy.type | default "RollingUpdate") "RollingUpdate") (not $multiPod) }}
{{- if not $moodledata.enabled }}
{{- fail "ERROR: updateStrategy.type=RollingUpdate with persistence.moodledata.enabled=false.\n  A rollout overlaps a second pod, and dataroot on each pod's own container layer is not shared between them.\n  Moodle enables maintenance mode by writing climaintenance.html into dataroot, so the pod still serving never sees it and keeps taking writes while the schema is upgraded.\n  Either:\n  1. Set updateStrategy.type=Recreate, which replaces the one pod instead of overlapping two.\n     A release already on RollingUpdate needs the strategy Kubernetes defaulted in cleared in the same patch:\n     kubectl patch deploy RELEASE-moodle -p '{\"spec\":{\"strategy\":{\"type\":\"Recreate\",\"rollingUpdate\":null}}}'\n  2. Set persistence.moodledata.type=persistentVolumeClaim, so both pods share dataroot" }}
{{- end }}
{{- if eq ($moodledata.type | default "persistentVolumeClaim") "emptyDir" }}
{{- fail "ERROR: updateStrategy.type=RollingUpdate with persistence.moodledata.type=emptyDir.\n  A rollout overlaps a second pod, and an emptyDir gives each of them its own dataroot.\n  Moodle enables maintenance mode by writing climaintenance.html into dataroot, so the pod still serving never sees it and keeps answering 200 and taking writes while the schema is upgraded.\n  Either:\n  1. Set updateStrategy.type=Recreate, which replaces the one pod instead of overlapping two.\n     A release already on RollingUpdate needs the strategy Kubernetes defaulted in cleared in the same patch:\n     kubectl patch deploy RELEASE-moodle -p '{\"spec\":{\"strategy\":{\"type\":\"Recreate\",\"rollingUpdate\":null}}}'\n  2. Set persistence.moodledata.type=persistentVolumeClaim, so both pods share dataroot" }}
{{- end }}
{{- end }}

{{/* Validate Dataroot Mount Path */}}
{{- if and $moodledata.enabled $moodledata.mountPath (ne $moodledata.mountPath "/var/www/moodledata") }}
{{- fail "ERROR: persistence.moodledata.mountPath is outside /var/www/moodledata, which is where dataroot is fixed.\n  The chart renders config.php with dataroot /var/www/moodledata, so the claim mounts where Moodle never reads, dataroot falls back to each pod's container layer, and every uploaded file and install record goes with the pod.\n  Set persistence.moodledata.mountPath to /var/www/moodledata." }}
{{- end }}

{{/* Validate Per-Pod Dirroot */}}
{{- if and $readOnlyDirroot.enabled (not $perPodDirroot) }}
{{- if $multiPod }}
{{- fail "ERROR: readOnlyDirroot.volume is a shared volume and more than one pod is requested.\n  Moodle recommends a local dirroot per node, and a shared one buys nothing here: every pod seeds the same tree, so on an image change several pods run a full rsync --delete over one another concurrently. Measured: two of three pods each re-synced the whole tree. It also forces updateStrategy.type=Recreate, giving up rolling updates, because a surge pod would re-seed the tree the live pod is serving from.\n  A per-pod dirroot avoids all of it and cannot diverge, since every pod seeds from the same image.\n  Either:\n  1. Set readOnlyDirroot.volume to {} for a per-pod emptyDir\n  2. Set readOnlyDirroot.volume.ephemeral.volumeClaimTemplate for a per-pod PVC" }}
{{- end }}
{{- if ne ($updateStrategy.type | default "RollingUpdate") "Recreate" }}
{{- fail "ERROR: readOnlyDirroot.volume is a shared volume and requires updateStrategy.type=Recreate.\n  With RollingUpdate the surge pod re-seeds the tree the live pod is serving from. Measured here: the live pod stopped serving login and began redirecting to /login/install.php, offering to install over a database that already holds the site, and it never recovered. The surge pod cannot finish either, because the live pod holds the files it is trying to replace open.\n  Either:\n  1. Set updateStrategy.type=Recreate\n  2. Set readOnlyDirroot.volume.ephemeral.volumeClaimTemplate for a per-pod PVC" }}
{{- end }}
{{- end }}

{{/* Validate Redis For Multiple Pods */}}
{{- if and $multiPod (not ($moodle.redis | default dict).host) }}
{{- fail "ERROR: replicaCount > 1 (or autoscaling.enabled) with no moodle.redis.host.\n  Moodle then keeps sessions as files in the shared dataroot, and PHP locks each session file while it is in use. Concurrent requests for one session across pods then serialise on that lock: measured here, 21 of 30 such requests stalled to the 60 second proxy timeout and were served as 404, against 30 of 30 answering 200 once Redis was configured. The site looks intermittently broken under load and the cause is not visible in the response.\n  Either:\n  1. Set moodle.redis.host to a Redis reachable from every pod\n  2. Run a single replica" }}
{{- end }}

{{/* Validate Supplied Config Is Read */}}
{{- if and (not $readOnlyDirroot.enabled) ($readOnlyDirroot.secret | default dict).name }}
{{- fail "ERROR: readOnlyDirroot.secret.name supplies a config.php, and with readOnlyDirroot.enabled=false the chart never mounts it: the image generates its own config.php instead, so your file is silently ignored.\n  Either:\n  1. Set readOnlyDirroot.enabled=true, where the chart mounts the file you supply\n  2. Unset readOnlyDirroot.secret.name and configure the site through the values below it" }}
{{- end }}

{{/* Validate Redis Password */}}
{{- if and (not $readOnlyDirroot.enabled) ($moodle.redis | default dict).password (or (regexMatch "['\\\\&|;]" (($moodle.redis | default dict).password | toString)) (hasPrefix "[" (($moodle.redis | default dict).password | toString)) (has (($moodle.redis | default dict).password | toString) (list "true" "false"))) }}
{{- fail "ERROR: moodle.redis.password contains a character the image cannot write into config.php. At readOnlyDirroot.enabled=false it is written with sed, so a quote breaks the file on the first boot and a backslash, an ampersand, a pipe or a semicolon rewrites or truncates the password on the next one; a leading [ and the literal true or false are written unquoted and change type.\n  Either:\n  1. Set moodle.redis.password to a value with none of ' \\ & | ; a leading [ or the words true and false\n  2. Set readOnlyDirroot.enabled=true, where the chart writes the password as getenv and never through sed" }}
{{- end }}

{{/* Validate Redis Port */}}
{{- $redis := $moodle.redis | default dict }}
{{- if and $redis.port (ne ($redis.port | toString) "6379") }}
{{- fail "ERROR: moodle.redis.port is not 6379. The image's configure_redis.php hardcodes 6379 and reads no REDIS_PORT, so any other value is accepted here and then fails the boot.\n  Either:\n  1. Set moodle.redis.port to 6379, or leave it unset\n  2. Publish your Redis on 6379, for example through a Service that maps 6379 to the real port" }}
{{- end }}

{{/* Validate Dirroot Ownership */}}
{{- if $readOnlyDirroot.enabled }}
{{- range $n := list "dirroot" "moodle" }}
{{- if (index $persistence $n | default dict).enabled }}
{{- fail (printf "ERROR: persistence.%s cannot be used with readOnlyDirroot.enabled=true - it collides with the chart's dirroot volume and mount path. Configure the code volume with readOnlyDirroot.volume instead." $n) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate Shared Code Tree */}}
{{- if and $multiPod (not $readOnlyDirroot.enabled) }}
{{- range $index, $mount := (.Values.extraVolumeMounts | default list) }}
{{- $mountPath := $mount.mountPath | default "" }}
{{- if or (eq $mountPath "/var/www/html") (hasPrefix "/var/www/html/" $mountPath) }}
{{- range $vol := ($.Values.extraVolumes | default list) }}
{{- if eq ($vol.name | default "") ($mount.name | default "") }}
{{- if not (or (hasKey $vol "emptyDir") (hasKey $vol "ephemeral")) }}
{{- fail (printf "ERROR: extraVolumeMounts[%d] mounts %s at the code tree from a volume every pod shares, with more than one pod.\n  Moodle keeps dirroot per node: the same path on every node, never the same directory. One directory serving several pods swaps a running pod's code mid-request, and the plugin and component caches then describe a tree that no single pod has.\n  This is the same rule readOnlyDirroot enforces, and it does not depend on it.\n  Either:\n  1. Give the volume a per-pod source, ephemeral.volumeClaimTemplate or emptyDir\n  2. Run one pod\n  3. Set readOnlyDirroot.enabled=true and build the tree from the image instead" $index $mountPath) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate Code Tree Mounts */}}
{{- if $readOnlyDirroot.enabled }}
{{- $roDirrootMessage := "ERROR: %s mounts %s inside the code tree with readOnlyDirroot.enabled=true.\n  A mount there hides every file the image ships under it whether or not it sets readOnly, and at a path the image does not ship the container cannot start at all.\n  Either:\n  1. Declare the code in moodle.plugins with its own url, which accepts any url and not only the Moodle plugins directory, or with a path to a zip archive mounted outside the code tree\n  2. Build an image from the Moodle image with the code already in the tree\n  3. Add an entry to initContainers that mounts the dirroot volume at /seed and writes the code there" }}
{{/* Judged as rendered, since extraVolumeMounts may be a template string. */}}
{{- $roMounts := list }}
{{- if .Values.extraVolumeMounts }}
{{- $roMounts = include "moodle.tplvalues.render" (dict "value" .Values.extraVolumeMounts "context" $) | fromYamlArray }}
{{- end }}
{{- range $index, $mount := $roMounts }}
{{- $mountPath := "" }}
{{- if kindIs "map" $mount }}{{- $mountPath = $mount.mountPath | default "" }}{{- end }}
{{- if or (eq $mountPath "/var/www/html") (hasPrefix "/var/www/html/" $mountPath) }}
{{- fail (printf $roDirrootMessage (printf "extraVolumeMounts[%d]" $index) $mountPath) }}
{{- end }}
{{- end }}
{{- range $name, $config := $persistence }}
{{- $mountPath := $config.mountPath | default (ternary "/var/www/html" "" (eq $name "moodle")) }}
{{- if and $config.enabled (or (eq $mountPath "/var/www/html") (hasPrefix "/var/www/html/" $mountPath)) }}
{{- fail (printf $roDirrootMessage (printf "persistence.%s" $name) $mountPath) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate Progress Deadline */}}
{{- $startup := .Values.startupProbe | default dict }}
{{- $custom := .Values.customStartupProbe | default dict }}
{{- if and .Values.progressDeadlineSeconds (or $custom $startup.enabled) }}
{{- $budget := 0 }}
{{- if $custom }}
{{- $budget = add ($custom.initialDelaySeconds | default 0 | int) (mul ($custom.failureThreshold | default 3 | int) ($custom.periodSeconds | default 10 | int)) }}
{{- else }}
{{- $budget = add ($startup.initialDelaySeconds | default 0 | int) (mul ($startup.failureThreshold | default 120 | int) ($startup.periodSeconds | default 10 | int)) }}
{{- end }}
{{- if le (.Values.progressDeadlineSeconds | int) $budget }}
{{- fail (printf "ERROR: progressDeadlineSeconds=%v is not above the startup probe's total budget of %v seconds (initialDelaySeconds + failureThreshold x periodSeconds).\n  The Deployment would report ProgressDeadlineExceeded while Moodle is still installing or upgrading. The budget is a lower bound: image pulls, init containers (volume-permissions, seed-dirroot, system-packages) and the readiness probe count toward the deadline too, so leave margin above it.\n  Leaving it empty gives Kubernetes' default of 600 seconds, which is also below the budget when it exceeds 600; the point of this setting is to cover a slow install or upgrade.\n  Either:\n  1. Raise progressDeadlineSeconds above %v, with margin\n  2. Lower the startup probe's failureThreshold or periodSeconds if it allows longer than your upgrades take\n  3. Leave it empty for Kubernetes' default" .Values.progressDeadlineSeconds $budget $budget) }}
{{- end }}
{{- end }}

{{/* Validate System Packages. With enabled=false the lists are ignored, so enabled works as a kill switch. */}}
{{- $sysPkgs := .Values.systemPackages | default dict }}
{{- if $sysPkgs.enabled }}
{{- if not (or $sysPkgs.packages $sysPkgs.dataPackages) }}
{{- fail "ERROR: systemPackages.enabled=true with empty systemPackages.packages and systemPackages.dataPackages lists.\n  Either:\n  1. List the Alpine packages to install in packages, or data-only packages to unpack in dataPackages, for example dataPackages: [icu-data-full]\n  2. Set systemPackages.enabled=false" }}
{{- end }}
{{- range $pkg := (concat ($sysPkgs.packages | default list) ($sysPkgs.dataPackages | default list)) }}
{{- if not (regexMatch "^[A-Za-z0-9][A-Za-z0-9._+~<>=-]*$" ($pkg | toString)) }}
{{- fail (printf "ERROR: systemPackages entry %q is not an Alpine package name; it may hold letters, digits and . _ + ~ < > = -, and a version constraint such as ghostscript>=10." ($pkg | toString)) }}
{{- end }}
{{- end }}
{{- range $repo := ($sysPkgs.repositories | default list) }}
{{- if not (regexMatch "^https?://[A-Za-z0-9._~:/@%+=-]+$" ($repo | toString)) }}
{{- fail (printf "ERROR: systemPackages.repositories entry %q is not an http(s) URL. The init container has no volume to hold a local repository." ($repo | toString)) }}
{{- end }}
{{- end }}
{{- $sysMount := $sysPkgs.mountPath | default "/opt/system-packages" }}
{{- $sysDirs := dict "systemPackages.mountPath" $sysMount }}
{{- range $i, $path := ($sysPkgs.paths | default list) }}
{{- $_ := set $sysDirs (printf "systemPackages.paths[%d]" $i) $path }}
{{- end }}
{{/* Directories the chart or the image needs whole, or that its entrypoint rewrites at startup (PHP and nginx
     configuration): a read-only mount over them would hide or break what is there. */}}
{{- $sysDeny := list "/" "/bin" "/dev" "/etc" "/etc/ssl" "/etc/ssl/certs" "/home" "/lib" "/opt" "/proc" "/root" "/run" "/sbin" "/sys" "/tmp" "/usr" "/usr/bin" "/usr/lib" "/usr/local" "/usr/sbin" "/usr/share" "/var" }}
{{/* Mount points the chart or the user already uses. */}}
{{- $sysTaken := list }}
{{- range $name, $config := ($.Values.persistence | default dict) }}
{{- if and $config.enabled $config.mountPath }}{{- $sysTaken = append $sysTaken $config.mountPath }}{{- end }}
{{- end }}
{{- if $.Values.extraVolumeMounts }}
{{- range $m := (include "moodle.tplvalues.render" (dict "value" $.Values.extraVolumeMounts "context" $) | fromYamlArray) }}{{- if $m.mountPath }}{{- $sysTaken = append $sysTaken $m.mountPath }}{{- end }}{{- end }}
{{- end }}
{{- range $name, $path := $sysDirs }}
{{- if not (regexMatch "^/[A-Za-z0-9._/-]+$" ($path | toString)) }}
{{- fail (printf "ERROR: %s=%q is not an absolute path.\n  Use a directory such as /usr/share/icu, with no trailing slash." $name ($path | toString)) }}
{{- end }}
{{- if or (hasSuffix "/" $path) (hasSuffix "/." $path) (contains "/./" $path) (contains ".." $path) (contains "//" $path) }}
{{- fail (printf "ERROR: %s=%q must be a clean absolute path, with no trailing slash and no //, . or .. components." $name $path) }}
{{- end }}
{{- if or (has $path $sysDeny) (regexMatch "^/(run|tmp|proc|sys|dev)(/|$)" $path) (regexMatch "^/var/(run|tmp)(/|$)" $path) (regexMatch "^/etc/php[0-9]*(/|$)" $path) (eq $path "/etc/nginx") (hasPrefix "/etc/nginx/" $path) }}
{{- fail (printf "ERROR: %s=%q is a directory the image and the chart need whole, or that the image's entrypoint rewrites at startup (PHP and nginx configuration under /etc/php* and /etc/nginx), or the runtime directories php-fpm and nginx write to (/run, /var/run, /tmp, /var/tmp and below), and a read-only mount over it would break Moodle or hide the image's own files.\n  Name the specific subdirectory the packages install into, for example /usr/share/icu." $name $path) }}
{{- end }}
{{- if or (eq $path "/var/www") (hasPrefix "/var/www/" $path) (hasPrefix "/etc/ssl/certs/" $path) (eq $path "/opt/sei") (hasPrefix "/opt/sei/" $path) }}
{{- fail (printf "ERROR: %s=%q lies where the chart mounts the code tree, moodledata, the plugin cache, the local cache, the CA bundle, or its own scripts, settings and presets (/opt/sei).\n  A mount there collides with those and hides what the image ships under it." $name $path) }}
{{- end }}
{{- range $taken := $sysTaken }}
{{- if or (eq $path $taken) (hasPrefix (printf "%s/" $taken) $path) (hasPrefix (printf "%s/" $path) $taken) }}
{{- fail (printf "ERROR: %s=%q overlaps the mount at %s, which persistence or extraVolumeMounts already defines." $name $path $taken) }}
{{- end }}
{{- end }}
{{- end }}
{{- range $name, $path := $sysDirs }}
{{- range $other, $otherPath := $sysDirs }}
{{- if and (ne $name $other) (or (eq $path $otherPath) (hasPrefix (printf "%s/" $otherPath) $path)) }}
{{- fail (printf "ERROR: %s=%q duplicates or nests inside %s=%q.\n  Each systemPackages path and the mountPath need a directory of their own." $name $path $other $otherPath) }}
{{- end }}
{{- end }}
{{- end }}
{{- $envVars := list }}
{{- if .Values.extraEnvVars }}{{- $envVars = include "moodle.tplvalues.render" (dict "value" .Values.extraEnvVars "context" .) | fromYamlArray }}{{- end }}
{{- range $env := $envVars }}
{{- if eq ($env.name | default "") "LD_LIBRARY_PATH" }}
{{- fail "ERROR: extraEnvVars sets LD_LIBRARY_PATH while systemPackages.enabled=true, and the chart sets it to systemPackages.mountPath/lib.\n  Remove it from extraEnvVars, or add its directories to a package's lib/ instead." }}
{{- end }}
{{- end }}
{{- range $pkg := (concat ($sysPkgs.packages | default list) ($sysPkgs.dataPackages | default list)) }}
{{- if and (hasPrefix "icu-data" ($pkg | toString)) (not (has "/usr/share/icu" ($sysPkgs.paths | default list))) }}
{{- fail (printf "ERROR: systemPackages lists %s but systemPackages.paths does not include /usr/share/icu.\n  The package's data file would be installed where Moodle never sees it, so intl keeps the image's English-only data and nothing reports it, even with required=true.\n  Add /usr/share/icu to systemPackages.paths." ($pkg | toString)) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate Install Arguments */}}
{{- if not $readOnlyDirroot.enabled }}
{{- $installArgs := dict "moodle.site.url" (tpl ($site.url | default "") .) "moodle.site.language" ($site.language | default "en") "moodle.admin.username" (tpl ($admin.username | default "admin") .) "moodle.admin.email" (tpl ($admin.email | default "admin@example.com") .) "moodle.admin.password" ($admin.password | default "") "moodle.database.type" ($database.type | default "pgsql") "moodle.database.host" (tpl ($database.host | default "") .) "moodle.database.port" ($database.port | default "5432") "moodle.database.name" (tpl ($database.name | default "") .) "moodle.database.user" (tpl ($database.user | default "") .) "moodle.database.prefix" (tpl ($database.prefix | default "mdl_") .) "moodle.database.password" ($database.password | default "") }}
{{- range $path, $value := $installArgs }}
{{- if regexMatch "\\s" ($value | toString) }}
{{- fail (printf "ERROR: %s must not contain whitespace unless readOnlyDirroot.enabled=true.\n  The image generates config.php with an unquoted install.php argument list, so the value splits and the cold install aborts with 'Unrecognised options:' and CrashLoops the pod. With readOnlyDirroot enabled the chart owns config.php and the image never runs install.php.\n  Either:\n  1. Set readOnlyDirroot.enabled=true\n  2. Set %s to a value with no whitespace" $path $path) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate Site Name */}}
{{- if and (not $readOnlyDirroot.enabled) (regexMatch "\\s" ($site.name | default "Moodle")) }}
{{- fail "ERROR: moodle.site.name must not contain whitespace unless readOnlyDirroot.enabled=true.\n  The image generates config.php with --fullname=$MOODLE_SITENAME unquoted, so a space aborts the cold install with 'Unrecognised options:' and CrashLoops the pod. With readOnlyDirroot enabled the chart owns config.php and quotes it.\n  This value reaches install.php and nothing else, so on a database that already holds a site it is never applied: the name you see is the one in the database, and the chart cannot tell the two cases apart before it renders. Adopting an existing site is therefore the case where this refusal costs the most and buys the least.\n  Either:\n  1. Set readOnlyDirroot.enabled=true\n  2. Put a single token here. On an existing site the real name stays in the database untouched, and on a new one set the full name afterwards from moodle.postConfigureCommands, with update_course from course/lib.php on SITEID"  }}
{{- end }}

{{/* Validate that PRE/POST_CONFIGURE_COMMANDS are not in extraEnvVars */}}
{{- range .Values.extraEnvVars }}
  {{- if eq .name "PRE_CONFIGURE_COMMANDS" }}
    {{- fail "ERROR: Do not set PRE_CONFIGURE_COMMANDS in extraEnvVars.\n  This variable is managed by the chart.\n  To add your own pre-configure commands, use: moodle.preConfigureCommands" }}
  {{- end }}
  {{- if eq .name "POST_CONFIGURE_COMMANDS" }}
    {{- fail "ERROR: Do not set POST_CONFIGURE_COMMANDS in extraEnvVars.\n  This variable is managed by the chart.\n  To add your own post-configure commands, use: moodle.postConfigureCommands" }}
  {{- end }}
{{- end }}

{{/* Validate Plugin Versions */}}
{{- range $index, $plugin := ($moodle.plugins | default list) }}
{{- $version := ternary (printf "%.15g" ($plugin.version | float64)) ($plugin.version | toString) (kindIs "float64" $plugin.version) }}
{{- if and $plugin.version (not (regexMatch "^[0-9]+$" $version)) }}
{{- fail (printf "ERROR: moodle.plugins[%d].version '%s' is not a Moodle version stamp, and the plugins directory resolves an unrecognised one to the oldest release it has.\n  Example: version: 2026042006" $index $version) }}
{{- end }}
{{- if and (hasKey $plugin "optional") (not (kindIs "bool" $plugin.optional)) }}
{{- fail (printf "ERROR: moodle.plugins[%d].optional is %s, not a boolean, and a quoted \"false\" would read as true.\n  Example: optional: true" $index ($plugin.optional | toString)) }}
{{- end }}
{{- if hasKey $plugin "path" }}
{{/* Judged as rendered and trimmed, the way plugins.json carries them and place_plugins.php reads them. */}}
{{- $pluginPath := trim (tpl (toString ($plugin.path | default "")) $) }}
{{- $pluginUrl := trim (tpl (toString ($plugin.url | default "")) $) }}
{{- if not $pluginPath }}
{{- fail (printf "ERROR: moodle.plugins[%d].path is set but empty, and an empty path would send the plugin to the Moodle plugins directory instead.\n  Either:\n  1. Give the absolute path where extraVolumeMounts puts the archive, such as /opt/plugins/%s.zip\n  2. Remove path to download the plugin" $index (toString $plugin.name)) }}
{{- end }}
{{- if $pluginUrl }}
{{- fail (printf "ERROR: moodle.plugins[%d] sets both path and url. path places the plugin from a zip archive inside the pod and url downloads one, and the chart will not guess which you meant.\n  Either:\n  1. Remove url to place the plugin from %s\n  2. Remove path to download it from the url" $index $pluginPath) }}
{{- end }}
{{- if not (hasPrefix "/" $pluginPath) }}
{{- fail (printf "ERROR: moodle.plugins[%d].path is %q, not an absolute path. It is read inside the pod, where a relative path has no directory to resolve against.\n  Either:\n  1. Give the full path where extraVolumeMounts puts the archive, such as /opt/plugins/%s.zip\n  2. Remove path to download the plugin instead" $index $pluginPath (toString $plugin.name)) }}
{{- end }}
{{- end }}
{{- end }}

{{/* Validate Plugin Registration */}}
{{- if and $moodle.plugins (not (ternary $moodle.autoUpdateMoodle true (hasKey $moodle "autoUpdateMoodle"))) }}
{{- fail "ERROR: moodle.plugins is set with moodle.autoUpdateMoodle=false. The plugin code lands in dirroot and nothing registers it, so versiondb stays null, Moodle suspends cron for the whole site, and the pod stays Ready while the site answers 200.\n  Either:\n  1. Set moodle.autoUpdateMoodle=true\n  2. Remove moodle.plugins and ship the plugins in an image built from the Moodle image" }}
{{- end }}

{{/* Validate OIDC configuration */}}
{{- $oidc := $moodle.oidc | default dict }}
{{- if $oidc.enabled }}
  {{- if not ($oidc.discoveryUrl | default "") }}
    {{- fail "ERROR: moodle.oidc.discoveryUrl is required when moodle.oidc.enabled=true.\n  Set this to your provider's .well-known/openid-configuration URL.\n  e.g., 'https://keycloak.example.com/realms/my-realm/.well-known/openid-configuration'" }}
  {{- end }}
  {{- if not (hasPrefix "https://" (tpl ($oidc.discoveryUrl | default "") .)) }}
    {{- fail "ERROR: moodle.oidc.discoveryUrl must be an https URL. Moodle refuses every OAuth2 issuer base URL that is not https, so the chart installs the schema and then the provider step fails and the pod CrashLoops.\n  Example: discoveryUrl: 'https://keycloak.example.com/realms/my-realm/.well-known/openid-configuration'" }}
  {{- end }}
  {{- if not $oidc.clientId }}
    {{- fail "ERROR: moodle.oidc.clientId is required when moodle.oidc.enabled=true" }}
  {{- end }}
  {{- if and (not $oidc.existingSecret) (not $oidc.clientSecret) }}
    {{- fail "ERROR: OIDC client secret must be configured.\n  Either:\n  1. Set moodle.oidc.clientSecret (for dev/testing)\n  2. Set moodle.oidc.existingSecret (recommended for production)" }}
  {{- end }}
  {{- if not $oidc.name }}
    {{- fail "ERROR: moodle.oidc.name is required when moodle.oidc.enabled=true.\n  It is the provider name shown on the Moodle login page, e.g., 'Keycloak'" }}
  {{- end }}
  {{- if not $oidc.userFieldMappings }}
    {{- fail "ERROR: moodle.oidc.userFieldMappings is required when moodle.oidc.enabled=true.\n  At minimum, set: userFieldMappings: [\"sub:idnumber\"]" }}
  {{- end }}
{{- end }}

{{- end }}

{{/*
Redis session key prefix. Moodle namespaces cache *values* by siteidentifier, but session keys are
raw: the handler only sets Redis OPT_PREFIX when one is configured, and it stores a hash per user at
user_<userid>. User ids are small integers, so two releases on one Redis share user_2. Default to a
value derived from the release; changing it resets sessions.
*/}}
{{- define "moodle.redis.sessionPrefix" -}}
{{- $redis := (.Values.moodle | default dict).redis | default dict -}}
{{- if $redis.sessionPrefix -}}
{{- tpl $redis.sessionPrefix . -}}
{{- else -}}
{{- printf "%s-%s-" .Release.Namespace .Release.Name -}}
{{- end -}}
{{- end -}}

{{/*
Redis MUC store key prefix. cachestore_redis purges by unlinking the whole definition hash, and that
hash is md5("mode component area") with nothing site specific in it, so a purge on one release drops
another release's entries. Moodle permits at most 5 characters here, so derive a short digest rather
than a name.
*/}}
{{- define "moodle.redis.cachePrefix" -}}
{{- $redis := (.Values.moodle | default dict).redis | default dict -}}
{{- if $redis.cachePrefix -}}
{{- tpl $redis.cachePrefix . -}}
{{- else -}}
{{- printf "%s/%s" .Release.Namespace .Release.Name | sha256sum | trunc 5 -}}
{{- end -}}
{{- end -}}

{{/*
Render a value that may contain template syntax.
Free-form values -- annotations, labels, env vars, volumes, scheduling -- are written by the
operator, and an umbrella chart usually wants {{ .Values.global.* }} in them. Every such block
goes through here so they all behave the same way, whichever object they land on.
Usage: {{ include "moodle.tplvalues.render" (dict "value" .Values.podLabels "context" $) }}
*/}}
{{- define "moodle.tplvalues.render" -}}
{{- if typeIs "string" .value }}
{{- tpl .value .context }}
{{- else }}
{{- tpl (.value | toYaml) .context }}
{{- end }}
{{- end -}}

{{/*
Split moodle.config into literal values and values that name a Secret.
A value that is a map is a reference and must carry exactly existingSecret and key.
Map iteration in Helm is key-sorted, so the generated variable names are stable across renders.
Returns {plain: <config without references>, refs: [{plugin,name,secret,key,env}]}
*/}}
{{- define "moodle.config.split" -}}
{{- $cfg := fromYaml (tpl (toYaml .Values.moodle.config) $) -}}
{{- $plain := dict -}}
{{- $refs := list -}}
{{- $i := 0 -}}
{{- range $plugin, $settings := $cfg }}
  {{- $keep := dict -}}
  {{- range $name, $value := $settings }}
    {{- if kindIs "map" $value }}
      {{- if not (and (hasKey $value "existingSecret") (hasKey $value "key")) }}
        {{- fail (printf "ERROR: moodle.config.%s.%s is a map, so it must name a Secret with existingSecret and key.\n  Either:\n  1. Set existingSecret and key to read the value from a Secret\n  2. Give a plain value" $plugin $name) }}
      {{- end }}
      {{- range $k, $v := $value }}
        {{- if not (has $k (list "existingSecret" "key")) }}
          {{- fail (printf "ERROR: moodle.config.%s.%s has an unknown field %q. A Secret reference takes existingSecret and key only." $plugin $name $k) }}
        {{- end }}
      {{- end }}
      {{- if not $value.existingSecret }}
        {{- fail (printf "ERROR: moodle.config.%s.%s has an empty existingSecret. Name the Secret holding the value." $plugin $name) }}
      {{- end }}
      {{- if not $value.key }}
        {{- fail (printf "ERROR: moodle.config.%s.%s has an empty key. Name the key inside %s." $plugin $name $value.existingSecret) }}
      {{- end }}
      {{- $refs = append $refs (dict "plugin" $plugin "name" $name "secret" $value.existingSecret "key" $value.key "env" (printf "MOODLE_CFGSECRET_%d" $i)) -}}
      {{- $i = add1 $i -}}
    {{- else }}
      {{- $_ := set $keep $name $value -}}
    {{- end }}
  {{- end }}
  {{- if $keep }}{{- $_ := set $plain $plugin $keep -}}{{- end }}
{{- end }}
{{- toYaml (dict "plain" $plain "refs" $refs) -}}
{{- end -}}

{{/*
The line config.php carries to load moodle.lockConfig, in every mode. It loads the lock where the
lock's environment is set, or where the boot's check left its marker in this container, and does
nothing in a pod started without the lock (an older chart, or the lock turned off).
*/}}
{{- define "moodle.lockConfig.line" -}}
if (getenv('MOODLE_LOCKCONFIG_VALUES') !== false || is_file('/tmp/.moodle-lockconfig')) { require '/opt/sei/custom-scripts/lock_config.php'; } // moodle.lockConfig
{{- end -}}

{{/*
The core settings moodle.lockConfig defines in config.php, plain values and Secret references
alike, as a sorted JSON list. Empty while the lock is off.
*/}}
{{- define "moodle.config.lockedCore" -}}
{{- $names := list -}}
{{- $moodle := .Values.moodle | default dict -}}
{{- if and $moodle.lockConfig $moodle.config -}}
{{- $cfg := fromYaml (tpl (toYaml $moodle.config) .) -}}
{{- $names = keys ((index $cfg "core") | default dict) -}}
{{- end -}}
{{- toJson ($names | sortAlpha) -}}
{{- end -}}

{{/*
The pod volume each persistence key mounts, as a map of key to volume name. Keys that resolve
to one PersistentVolumeClaim share one pod volume, named after the first of them (moodledata,
then the rest alphabetically): a pod with two volumes on one claim hangs kubelet's volume setup
on some node versions, while one volume with several subPath mounts starts at once. A key
renders its own volume exactly when it maps to itself.
Takes: root, persistence, codeVolume.
*/}}
{{- define "moodle.persistence.volumeNames" -}}
{{- $names := dict }}
{{- $groups := dict }}
{{- $keys := without (keys .persistence | sortAlpha) "moodledata" }}
{{- if hasKey .persistence "moodledata" }}{{- $keys = concat (list "moodledata") $keys }}{{- end }}
{{- range $key := $keys }}
{{- $value := index $.persistence $key | default dict }}
{{- $names = set $names $key $key }}
{{- $skipped := and $.codeVolume (or (eq $key "dirroot") (eq $key "moodle")) }}
{{- if and $value.enabled (not $skipped) (eq ($value.type | default "persistentVolumeClaim") "persistentVolumeClaim") }}
{{- $claim := tpl ($value.existingClaim | default (printf "%s-%s" (include "moodle.fullname" $.root) $key)) $.root }}
{{- $group := (index $groups $claim) | default list }}
{{- $groups = set $groups $claim (append $group $key) }}
{{- end }}
{{- end }}
{{- range $claim, $group := $groups }}
{{- range $key := $group }}{{- $names = set $names $key (first $group) }}{{- end }}
{{- if gt (len $group) 1 }}
{{/* Keys sharing a claim are split by subPath: one with none owns the claim root, and the image's code sync (rsync --delete into the code tree) would delete the others' directories under it. */}}
{{- range $key := $group }}
{{- $rawSub := ((index $.persistence $key).subPath | default "" | toString) }}
{{- if and $rawSub (or (not (regexMatch "^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$" $rawSub)) (has "." (splitList "/" $rawSub)) (has ".." (splitList "/" $rawSub))) }}
{{- fail (printf "ERROR: persistence.%s.subPath %q on the shared claim %s is not a plain relative path.\n  Use directory names (a leading dot, as in .moodle, is fine) separated by single slashes, with no . or .. component, no empty component and no leading or trailing slash, so the chart can tell the directories apart: a subPath of . is the claim root, and ./a/b hides that it is inside a." $key $rawSub $claim) }}
{{- end }}
{{- if and (not $rawSub) (eq $key "moodle") }}
{{- fail (printf "ERROR: persistence.moodle shares the claim %s with persistence.%s and sets no subPath, so it mounts the claim root and the other directories sit inside it.\n  Moodle's code sync deletes what it does not ship from the code tree, which would delete them.\n  Either:\n  1. Set persistence.moodle.subPath. Files already at the claim root, such as an existing code tree, must be moved into the new subPath directory first, or the code tree starts empty.\n  2. Point them at separate claims\n  (A key other than persistence.moodle, such as moodledata, may keep the claim root.)" $claim (without $group $key | join ", persistence.") ) }}
{{- end }}
{{- end }}
{{- range $i, $key := $group }}
{{- range $j, $other := $group }}
{{- $sp := trim (trimAll "/" ((index $.persistence $key).subPath | toString)) }}
{{- $osp := trim (trimAll "/" ((index $.persistence $other).subPath | toString)) }}
{{- if and (lt $i $j) (or (eq $sp $osp) (hasPrefix (printf "%s/" $sp) $osp) (hasPrefix (printf "%s/" $osp) $sp)) }}
{{- fail (printf "ERROR: persistence.%s (subPath %s) and persistence.%s (subPath %s) share the claim %s and one subPath is the same as, or inside, the other.\n  Give each key a directory of its own on the claim." $key $sp $other $osp $claim) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{/* Two pod volumes on one claim hang kubelet on some node versions; extraVolumes and the code volume are rendered as given, so refuse a claim they share with a persistence key. */}}
{{- $extra := list }}
{{- if .root.Values.extraVolumes }}{{- $extra = include "moodle.tplvalues.render" (dict "value" .root.Values.extraVolumes "context" .root) | fromYamlArray }}{{- end }}
{{- $ro := ((.root.Values.readOnlyDirroot | default dict).volume | default dict) }}
{{- if and $ro.persistentVolumeClaim (.root.Values.readOnlyDirroot | default dict).enabled }}{{- $extra = append $extra (dict "name" "readOnlyDirroot.volume" "persistentVolumeClaim" $ro.persistentVolumeClaim) }}{{- end }}
{{- range $vol := $extra }}
{{- $claimName := (($vol.persistentVolumeClaim | default dict).claimName | default "") }}
{{- if and $claimName (hasKey $groups $claimName) }}
{{- fail (printf "ERROR: %s names the claim %s, which persistence.%s already mounts, so the pod would get two volumes on one claim (kubelet hangs on that on some node versions).\n  Either:\n  1. Mount the claim through the persistence key, with extraVolumeMounts naming that key for any extra mount\n  2. Point the volume at a different claim" ($vol.name | default "an extraVolumes entry") $claimName (first (index $groups $claimName)) ) }}
{{- end }}
{{- end }}
{{- toYaml $names }}
{{- end }}

{{/*
Whether any persistence key was merged into another key's pod volume.
Takes: names (from moodle.persistence.volumeNames).
*/}}
{{- define "moodle.persistence.remapped" -}}
{{- $remap := false }}
{{- range $key, $name := .names }}{{- if ne $key $name }}{{- $remap = true }}{{- end }}{{- end }}
{{- if $remap }}true{{- end }}
{{- end }}

{{/*
extraVolumeMounts, with any mount that names a merged persistence key pointed at that key's pod
volume. Rendered untouched when no key was merged; emits nothing for an empty list.
Takes: root, names (from moodle.persistence.volumeNames).
*/}}
{{- define "moodle.extraVolumeMounts" -}}
{{- $rendered := include "moodle.tplvalues.render" (dict "value" .root.Values.extraVolumeMounts "context" .root) }}
{{- if not (include "moodle.persistence.remapped" (dict "names" .names)) }}
{{- $rendered }}
{{- else }}
{{- $out := list }}
{{- range $mount := ($rendered | fromYamlArray) }}
{{- if hasKey $.names ($mount.name | default "") }}
{{- $_ := set $mount "name" (index $.names $mount.name) }}
{{- end }}
{{- $out = append $out $mount }}
{{- end }}
{{- if $out }}{{- toYaml $out }}{{- end }}
{{- end }}
{{- end }}

{{/*
User-supplied containers (initContainers, sidecars), with any volumeMount that names a merged
persistence key pointed at that key's pod volume. Rendered untouched when no key was merged;
emits nothing for an empty list.
Takes: root, value, names (from moodle.persistence.volumeNames).
*/}}
{{- define "moodle.containers" -}}
{{- $rendered := include "moodle.tplvalues.render" (dict "value" .value "context" .root) }}
{{- if not (include "moodle.persistence.remapped" (dict "names" .names)) }}
{{- $rendered }}
{{- else }}
{{- $out := list }}
{{- range $c := ($rendered | fromYamlArray) }}
{{- range $m := ($c.volumeMounts | default list) }}
{{- if hasKey $.names ($m.name | default "") }}{{- $_ := set $m "name" (index $.names $m.name) }}{{- end }}
{{- end }}
{{- $out = append $out $c }}
{{- end }}
{{- if $out }}{{- toYaml $out }}{{- end }}
{{- end }}
{{- end }}
