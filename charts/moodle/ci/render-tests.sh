#!/usr/bin/env bash
# Render tests for the Moodle chart: run from anywhere, needs helm and python3 with PyYAML.
set -u
CHART="$(cd "$(dirname "$0")/.." && pwd)"
BASE=(-f "$CHART/ci/default-values.yaml")
fail=0

render() { helm template t "$CHART" "${BASE[@]}" "$@" 2>&1; }
check() { # name, condition exit status
  if [ "$2" -eq 0 ]; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi
}
renders() { local name=$1; shift; render "$@" >/dev/null; check "$name" $?; }
rejects() { local name=$1 msg=$2; shift 2; local out; out=$(render "$@"); [ $? -ne 0 ] && grep -q -- "$msg" <<<"$out"; check "$name" $?; }
count() { grep -c -- "$1" <<<"$2"; }

SP=(--set systemPackages.enabled=true --set 'systemPackages.packages={ghostscript,icu-data-full}'
    --set 'systemPackages.paths={/usr/share/icu,/usr/share/ghostscript,/etc/fonts}')

# systemPackages
out=$(render); [ "$(count system-packages "$out")" = 0 ]; check "systemPackages disabled renders nothing" $?
out=$(render "${SP[@]}")
grep -q 'name: system-packages' <<<"$out" && grep -q 'LD_LIBRARY_PATH' <<<"$out" \
  && [ "$(count 'subPath: root/' "$out")" = 3 ]; check "systemPackages enabled renders init, env and one mount per path" $?
out=$(render --set 'systemPackages.packages={ghostscript}' --set 'systemPackages.paths={/tmp}'); [ $? -eq 0 ] && [ "$(count system-packages "$out")" = 0 ]
check "systemPackages disabled ignores its lists, so enabled=false is a kill switch" $?
rejects "systemPackages empty packages fails" "empty systemPackages.packages" --set systemPackages.enabled=true
rejects "icu data package without /usr/share/icu in paths fails" "does not include /usr/share/icu" --set systemPackages.enabled=true \
  --set 'systemPackages.dataPackages={icu-data-full}' --set 'systemPackages.paths={/usr/share/ghostscript}'
rejects "icu data in packages without /usr/share/icu in paths fails" "does not include /usr/share/icu" --set systemPackages.enabled=true \
  --set 'systemPackages.packages={icu-data-full}' --set 'systemPackages.paths={/etc/fonts}'
rejects "systemPackages relative path fails" "not an absolute path" "${SP[@]}" --set 'systemPackages.paths={usr/share/icu}'
rejects "systemPackages code tree path fails" "lies where the chart mounts" "${SP[@]}" --set 'systemPackages.paths={/var/www/html/x}'
rejects "systemPackages duplicate path fails" "duplicates or nests" "${SP[@]}" --set 'systemPackages.paths={/etc/fonts,/etc/fonts}'
rejects "systemPackages path equal to mountPath fails" "duplicates or nests" "${SP[@]}" --set 'systemPackages.paths={/opt/system-packages}'
rejects "systemPackages bad package name fails" "not an Alpine package name" "${SP[@]}" --set 'systemPackages.packages={a;b}'
rejects "systemPackages LD_LIBRARY_PATH in extraEnvVars fails" "LD_LIBRARY_PATH" "${SP[@]}" \
  --set 'extraEnvVars[0].name=LD_LIBRARY_PATH' --set 'extraEnvVars[0].value=/x'

rejects "systemPackages moodledata path fails" "lies where the chart mounts" "${SP[@]}" --set 'systemPackages.paths={/var/www/moodledata}'
rejects "systemPackages dot component fails" "clean absolute path" "${SP[@]}" --set 'systemPackages.paths={/etc/fonts,/etc/./fonts}'
rejects "systemPackages /tmp fails" "need whole" "${SP[@]}" --set 'systemPackages.paths={/tmp}'
rejects "systemPackages php config path fails" "need whole" "${SP[@]}" --set 'systemPackages.paths={/etc/php83/conf.d}'
rejects "systemPackages other php version config path fails" "need whole" "${SP[@]}" --set 'systemPackages.paths={/etc/php84/conf.d}'
rejects "systemPackages nginx path fails" "need whole" "${SP[@]}" --set 'systemPackages.paths={/etc/nginx/conf.d}'
rejects "systemPackages chart config path fails" "lies where the chart mounts" "${SP[@]}" --set 'systemPackages.paths={/opt/sei/custom-scripts}'
rejects "systemPackages mountPath /usr/bin fails" "need whole" "${SP[@]}" --set systemPackages.mountPath=/usr/bin
rejects "systemPackages path over an extraVolumeMounts mount fails" "overlaps the mount" "${SP[@]}" \
  --set 'extraVolumeMounts[0].name=x' --set 'extraVolumeMounts[0].mountPath=/usr/share/ghostscript'
rejects "systemPackages bad repository fails" "not an http(s) URL" "${SP[@]}" --set 'systemPackages.repositories={ftp://x}'
rejects "systemPackages absolute repository path fails" "not an http(s) URL" "${SP[@]}" --set 'systemPackages.repositories={/mnt/mirror/main}'
rejects "systemPackages /var/run path fails" "need whole" "${SP[@]}" --set 'systemPackages.paths={/var/run}'
rejects "systemPackages path under /run fails" "need whole" "${SP[@]}" --set 'systemPackages.paths={/run/x}'
rejects "systemPackages path under /tmp fails" "need whole" "${SP[@]}" --set 'systemPackages.paths={/tmp/client_temp}'
rejects "systemPackages path over a string extraVolumeMounts mount fails" "overlaps the mount" "${SP[@]}" \
  --set-string 'extraVolumeMounts=- name: x
  mountPath: /usr/share/ghostscript'
renders "systemPackages with only dataPackages renders" --set systemPackages.enabled=true --set 'systemPackages.dataPackages={icu-data-full}' --set 'systemPackages.paths={/usr/share/icu}'
rejects "systemPackages with neither packages nor dataPackages fails" "empty systemPackages.packages and systemPackages.dataPackages" --set systemPackages.enabled=true
out=$(render "${SP[@]}" --set 'systemPackages.extraEnvVars[0].name=HTTPS_PROXY' --set 'systemPackages.extraEnvVars[0].value=http://p:3128' \
  --set 'systemPackages.repositories={https://m.example/alpine/v3.24/main}' --set systemPackages.sizeLimit=2Gi)
grep -q 'HTTPS_PROXY' <<<"$out" && grep -q '/etc/apk/repositories' <<<"$out" && grep -q 'sizeLimit: 2Gi' <<<"$out"
check "systemPackages extraEnvVars, repositories and sizeLimit render" $?
out=$(render "${SP[@]}"); grep -q 'sizeLimit: 1Gi' <<<"$out" && grep -q -- '- ALL' <<<"$out" && grep -q 'RuntimeDefault' <<<"$out"
check "systemPackages init container drops capabilities, sets seccomp and a size limit" $?

# an empty template in extraVolumeMounts, initContainers or sidecars must still render
EMPTY=$(mktemp)
printf '%s\n' 'extraVolumeMounts: |' '  {{- if .Values.foo }}' '  - name: x' '    mountPath: /x' '  {{- end }}' \
  'sidecars: |' '  {{- if .Values.foo }}' '  - name: s' '    image: busybox' '  {{- end }}' > "$EMPTY"
renders "empty extraVolumeMounts and sidecars templates render" -f "$EMPTY"
renders "empty templates render with systemPackages on" -f "$EMPTY" "${SP[@]}"
renders "empty templates render with a shared claim" -f "$EMPTY" --set persistence.moodle.enabled=true --set persistence.moodle.type=persistentVolumeClaim \
  --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=a --set persistence.moodle.size=null --set persistence.moodle.storageClass=null \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=b \
  --set persistence.moodledata.size=null --set persistence.moodledata.storageClass=null
rm -f "$EMPTY"

# progressDeadlineSeconds
out=$(render); [ "$(count progressDeadlineSeconds "$out")" = 0 ]; check "progressDeadlineSeconds unset renders no field" $?
out=$(render --set progressDeadlineSeconds=3900); grep -q 'progressDeadlineSeconds: 3900' <<<"$out"; check "progressDeadlineSeconds set renders" $?
rejects "progressDeadlineSeconds below probe budget fails" "default of 600" --set progressDeadlineSeconds=600
rejects "progressDeadlineSeconds equal to probe budget fails" "not above the startup probe" --set progressDeadlineSeconds=1200
renders "progressDeadlineSeconds above probe budget renders" --set progressDeadlineSeconds=1201

rejects "progressDeadlineSeconds below a custom startup probe fails" "not above the startup probe" --set progressDeadlineSeconds=3900 \
  --set customStartupProbe.periodSeconds=30 --set customStartupProbe.failureThreshold=200 --set customStartupProbe.httpGet.path=/ --set customStartupProbe.httpGet.port=8080
renders "progressDeadlineSeconds above a short custom startup probe renders" --set progressDeadlineSeconds=700 \
  --set customStartupProbe.periodSeconds=10 --set customStartupProbe.failureThreshold=60 --set customStartupProbe.httpGet.path=/ --set customStartupProbe.httpGet.port=8080

# one pod volume per claim; existingClaim refuses the creation settings the defaults carry
NOCREATE=()
for k in moodle moodledata; do NOCREATE+=(--set "persistence.$k.size=null" --set "persistence.$k.storageClass=null"); done
SHARED=(--set persistence.moodle.enabled=true --set persistence.moodle.type=persistentVolumeClaim
        --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=moodlehtml
        --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared
        --set persistence.moodledata.subPath=moodledata "${NOCREATE[@]}")
out=$(render "${SHARED[@]}")
vols=$(python3 -c '
import sys,yaml
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get("kind")=="Deployment"][0]["spec"]["template"]["spec"]
pvc=[v["name"] for v in d["volumes"] if "persistentVolumeClaim" in v]
mounts=[(m["name"],m.get("subPath")) for c in d["containers"] for m in c["volumeMounts"] if m["name"] in pvc]
init=[(m["name"],m.get("subPath")) for c in d.get("initContainers",[]) if c["name"]=="volume-permissions" for m in c["volumeMounts"]]
print(len(pvc), sorted(set(s for _,s in mounts if s)), sorted(set(n for n,_ in mounts)), init)
' <<<"$out")
echo "     shared claim: $vols"
[[ "$vols" == "1 ['moodledata', 'moodlehtml'] ['moodledata'] [('moodledata', 'moodlehtml'), ('moodledata', 'moodledata')]" ]]; check "shared claim renders one volume, both subPaths, volume-permissions on the code subPath" $?
out=$(render --set persistence.moodle.enabled=true --set persistence.moodle.type=persistentVolumeClaim \
  --set persistence.moodle.existingClaim=code --set persistence.moodledata.type=persistentVolumeClaim \
  --set persistence.moodledata.existingClaim=data "${NOCREATE[@]}")
[ "$(count 'persistentVolumeClaim:' "$out")" = 2 ]; check "separate claims still render two volumes" $?
rejects "shared claim without subPaths fails" "sets no subPath" --set persistence.moodle.enabled=true \
  --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared "${NOCREATE[@]}"
rejects "shared claim with one key without a subPath fails" "sets no subPath" --set persistence.moodle.enabled=true \
  --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=data "${NOCREATE[@]}"
out=$(render --set persistence.moodle.enabled=true --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=html \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared "${NOCREATE[@]}")
[ $? -eq 0 ] && [ "$(count 'persistentVolumeClaim:' "$out")" = 1 ] && grep -q 'chown 65534:65534 /shared/moodledata' <<<"$out" \
  && python3 -c '
import yaml,sys
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get("kind")=="Deployment"][0]["spec"]["template"]["spec"]
m=[m for c in d["containers"] for m in c["volumeMounts"] if m["mountPath"]=="/var/www/moodledata"]
sys.exit(0 if m and "subPath" not in m[0] else 1)' <<<"$out"
check "0.4.1 layout: moodledata at the claim root with moodle on a subPath renders" $?
rejects "moodle at the claim root says to move existing files" "must be moved into the new subPath" --set persistence.moodle.enabled=true \
  --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=data "${NOCREATE[@]}"
rejects "two keys at the claim root fail" "same as, or inside" --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared \
  --set persistence.plugincache.enabled=true --set persistence.plugincache.type=persistentVolumeClaim --set persistence.plugincache.existingClaim=shared \
  "${NOCREATE[@]}" --set persistence.plugincache.size=null --set persistence.plugincache.storageClass=null
rejects "shared claim with nested subPaths fails" "same as, or inside" --set persistence.moodle.enabled=true \
  --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=data/html \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=data "${NOCREATE[@]}"
rejects "shared claim with subPath . fails" "not a plain relative path" --set persistence.moodle.enabled=true \
  --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=. \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=data "${NOCREATE[@]}"
rejects "shared claim with a ./ subPath fails" "not a plain relative path" --set persistence.moodle.enabled=true \
  --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=./html/uploads \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=html "${NOCREATE[@]}"
out=$(render --set persistence.moodle.enabled=true --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=html \
  --set persistence.plugincache.enabled=true --set persistence.plugincache.type=persistentVolumeClaim --set persistence.plugincache.existingClaim=shared --set persistence.plugincache.subPath=plugins \
  --set persistence.moodledata.type=emptyDir "${NOCREATE[@]}" --set persistence.plugincache.size=null --set persistence.plugincache.storageClass=null)
grep -q 'mountPath: /shared/plugincache' <<<"$out" && grep -q 'chown 65534:65534 /shared/plugincache' <<<"$out"
check "volume-permissions chowns the other key's directory when the shared volume is named moodle" $?
out=$(render --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=data \
  --set persistence.plugincache.enabled=true --set persistence.plugincache.type=persistentVolumeClaim --set persistence.plugincache.existingClaim=shared --set persistence.plugincache.subPath=plugins \
  "${NOCREATE[@]}" --set persistence.plugincache.size=null --set persistence.plugincache.storageClass=null)
grep -q 'name: volume-permissions' <<<"$out" && grep -q 'chown 65534:65534 /shared/moodledata' <<<"$out" && grep -q 'chown 65534:65534 /shared/plugincache' <<<"$out" && ! grep -q 'chown -R 65534:65534 /var/www/html' <<<"$out"
check "volume-permissions chowns every key's directory on a shared claim that does not include moodle" $?
out=$(render --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=data \
  --set persistence.plugincache.enabled=true --set persistence.plugincache.type=persistentVolumeClaim --set persistence.plugincache.existingClaim=shared --set persistence.plugincache.subPath=plugins \
  --set volumePermissions.enabled=false "${NOCREATE[@]}" --set persistence.plugincache.size=null --set persistence.plugincache.storageClass=null)
! grep -q 'name: volume-permissions' <<<"$out"; check "volumePermissions.enabled=false still turns the shared-claim chown off" $?
renders "a disabled readOnlyDirroot volume does not count as a claim" "${SHARED[@]}" --set readOnlyDirroot.volume.persistentVolumeClaim.claimName=shared
renders "shared claim with a dot-prefixed subPath renders" --set persistence.moodle.enabled=true \
  --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=.moodle \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=data "${NOCREATE[@]}"
rejects "shared claim with a .. subPath fails" "not a plain relative path" --set persistence.moodle.enabled=true \
  --set persistence.moodle.type=persistentVolumeClaim --set persistence.moodle.existingClaim=shared --set persistence.moodle.subPath=a/../b \
  --set persistence.moodledata.type=persistentVolumeClaim --set persistence.moodledata.existingClaim=shared --set persistence.moodledata.subPath=data "${NOCREATE[@]}"
rejects "extraVolumes on a persistence claim fails" "two volumes on one claim" "${SHARED[@]}" \
  --set 'extraVolumes[0].name=backup' --set 'extraVolumes[0].persistentVolumeClaim.claimName=shared'
out=$(render "${SHARED[@]}" --set 'extraVolumeMounts[0].name=moodle' --set 'extraVolumeMounts[0].mountPath=/x')
grep -A1 -- '- mountPath: /x' <<<"$out" | grep -q 'name: moodledata$' ; check "extraVolumeMounts naming a merged key follows the shared volume" $?

out=$(render "${SHARED[@]}" --set 'sidecars[0].name=side' --set 'sidecars[0].image=busybox' \
  --set 'sidecars[0].volumeMounts[0].name=moodle' --set 'sidecars[0].volumeMounts[0].mountPath=/c' \
  --set 'initContainers[0].name=pre' --set 'initContainers[0].image=busybox' \
  --set 'initContainers[0].volumeMounts[0].name=moodle' --set 'initContainers[0].volumeMounts[0].mountPath=/c')
python3 -c '
import sys,yaml
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get("kind")=="Deployment"][0]["spec"]["template"]["spec"]
vols={v["name"] for v in d["volumes"]}
cs=d["containers"]+d.get("initContainers",[])
bad=[(c["name"],m["name"]) for c in cs for m in c.get("volumeMounts",[]) if m["name"] not in vols]
sys.exit(1 if bad or not any(c["name"] in ("side","pre") for c in cs) else 0)' <<<"$out"
check "every container mount, custom ones included, references an emitted volume" $?

# moodle.lockConfig
env_of() { # env var name, rendered manifests -> that Moodle container env entry's value, or its valueFrom as JSON
  python3 -c '
import sys,yaml,json
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get("kind")=="Deployment"][0]["spec"]["template"]["spec"]
e=next((e for c in d["containers"] for e in c.get("env",[]) if e["name"]==sys.argv[1]), {})
print(e["value"] if "value" in e else json.dumps(e.get("valueFrom",""), sort_keys=True))' "$1" <<<"$2"
}
config_php() { python3 -c '
import sys,yaml
print([x for x in yaml.safe_load_all(sys.stdin) if x and x.get("kind")=="Secret" and x["metadata"]["name"].endswith("-config")][0]["stringData"]["config.php"])' <<<"$1"; }
LOCKLINE="if (getenv('MOODLE_LOCKCONFIG_VALUES') !== false || is_file('/tmp/.moodle-lockconfig')) { require '/opt/sei/custom-scripts/lock_config.php'; } // moodle.lockConfig"
LOCKCFG=(--set moodle.lockConfig=true --set moodle.config.core.forcelogin=1 --set moodle.config.mod_customcert.verifyallcertificates=true)
out=$(render); ! grep -q -- '- name: MOODLE_LOCKCONFIG' <<<"$out" && ! grep -q 'moodle\.lockConfig$' <<<"$out"; check "lockConfig unset renders no lock line or lock environment" $?
out=$(render "${LOCKCFG[@]}" --set readOnlyDirroot.enabled=true); cfg=$(config_php "$out")
grep -qxF "    $LOCKLINE" <<<"$cfg" || grep -qxF "$LOCKLINE" <<<"$cfg"; check "lockConfig with readOnlyDirroot renders the guarded require in config.php" $?
awk '/lock_config\.php/{l=NR} /lib\/setup\.php/{s=NR} END{exit !(l && s && l < s)}' <<<"$cfg"; check "the require comes before lib/setup.php" $?
grep -q '^  lock_config.php: ' <<<"$out"; check "lockConfig ships lock_config.php in the scripts ConfigMap" $?
[ "$(env_of MOODLE_LOCKCONFIG_VALUES "$out")" = '{"secretKeyRef": {"key": "config.json", "name": "t-moodle-settings"}}' ] \
  && [ "$(env_of MOODLE_LOCKCONFIG_REFS "$out")" = '[]' ]; check "lockConfig pins the plain values from the settings Secret and an empty reference list" $?
cfgjson=$(python3 -c "
import yaml,sys
print([x for x in yaml.safe_load_all(sys.stdin) if x and x.get('kind')=='Secret' and x['metadata']['name']=='t-moodle-settings'][0]['stringData']['config.json'], end='')" <<<"$out")
[ -n "$cfgjson" ] && [ "$(env_of MOODLE_LOCKCONFIG_SHA256 "$out")" = "$(printf %s "$cfgjson" | sha256sum | cut -d' ' -f1)" ]
check "lockConfig pins the hash of the settings Secret's values in the pod spec" $?
out=$(render "${LOCKCFG[@]}"); post=$(env_of POST_CONFIGURE_COMMANDS "$out"); pre=$(env_of PRE_CONFIGURE_COMMANDS "$out")
grep -qF "/i $LOCKLINE\" /var/www/html/config.php" <<<"$post" && ! grep -q 'removed its line' <<<"$pre"
check "lockConfig with an image config.php renders the insert step and not the delete step" $?
grep -q 'MOODLE_LOCKCONFIG_PREFLIGHT' <<<"$post"; check "lockConfig renders the boot check that config.php loads the lock" $?
out=$(render --set moodle.config.core.forcelogin=1 --set moodle.config.x_y.z.existingSecret=s --set moodle.config.x_y.z.key=k)
grep -q '^  lock_config.php: ' <<<"$out" && ! grep -q -- '- name: MOODLE_LOCKCONFIG' <<<"$out" && ! grep -q 'moodle\.lockConfig"' <<<"$(env_of POST_CONFIGURE_COMMANDS "$out")"
check "lock_config.php is shipped with the lock off, for pods that started with it, and nothing loads it" $?
out=$(render --set moodle.lockConfig=false); pre=$(env_of PRE_CONFIGURE_COMMANDS "$out"); post=$(env_of POST_CONFIGURE_COMMANDS "$out")
grep -q "sed -i '/\\\\/\\\\/ moodle\\\\.lockConfig\$/d' /var/www/html/config.php" <<<"$pre" && ! grep -q 'lock_config\.php\|LOCKCONFIG' <<<"$post"
check "lockConfig=false with an image config.php renders the delete step and no lock step" $?
out=$(render "${LOCKCFG[@]}" --set readOnlyDirroot.enabled=true --set moodle.config.logstore_xapi.password.existingSecret=lrs --set moodle.config.logstore_xapi.password.key=pw)
grep -q 'config-secrets.json: .*MOODLE_CFGSECRET_0' <<<"$out" && grep -q -- '- name: MOODLE_CFGSECRET_0' <<<"$out" \
  && [ "$(env_of MOODLE_LOCKCONFIG_REFS "$out")" = '[{"env":"MOODLE_CFGSECRET_0","key":"pw","name":"password","plugin":"logstore_xapi","secret":"lrs"}]' ]
check "lockConfig with a Secret reference pins its mapping in the environment beside MOODLE_CFGSECRET_0" $?
out=$(render "${LOCKCFG[@]}" --set readOnlyDirroot.enabled=true --set readOnlyDirroot.secret.name=mine); post=$(env_of POST_CONFIGURE_COMMANDS "$out")
grep -q 'MOODLE_LOCKCONFIG_PREFLIGHT' <<<"$post" && grep -qF "$LOCKLINE" <<<"$post"
check "lockConfig with your own config.php checks at boot that it loads the lock, naming the line to add" $?
out=$(render --set readOnlyDirroot.enabled=true --set readOnlyDirroot.secret.name=mine)
! grep -q -- '- name: MOODLE_LOCKCONFIG' <<<"$out" && ! grep -q 'PREFLIGHT' <<<"$(env_of POST_CONFIGURE_COMMANDS "$out")$(env_of PRE_CONFIGURE_COMMANDS "$out")"
check "lockConfig=false with your own config.php renders no lock check, so a leftover line is left inert" $?
out=$(render --set moodle.lockConfig=true --set readOnlyDirroot.enabled=true); [ $? -eq 0 ] && grep -q '^  lock_config.php: ' <<<"$out" \
  && grep -q -- '- name: chart-scripts' <<<"$out" && [ "$(env_of MOODLE_LOCKCONFIG_VALUES "$out")" = '{}' ] && [ "$(env_of MOODLE_LOCKCONFIG_REFS "$out")" = '[]' ] \
  && [ "$(env_of MOODLE_LOCKCONFIG_SHA256 "$out")" = "$(printf %s '{}' | sha256sum | cut -d' ' -f1)" ]
check "lockConfig with an empty moodle.config renders, with the file config.php loads and empty inputs" $?
out=$(render "${LOCKCFG[@]}"); pre=$(env_of PRE_CONFIGURE_COMMANDS "$out"); ! grep -q '^configure_moodle_settings() {$' <<<"$pre"
check "lockConfig without a setting the image writes keeps the image's configure_moodle_settings" $?
out=$(render "${LOCKCFG[@]}" --set moodle.config.core.smtphosts=mail:25 --set moodle.config.core.debug=0); pre=$(env_of PRE_CONFIGURE_COMMANDS "$out")
grep -q '^configure_moodle_settings() {$' <<<"$pre"
check "lockConfig on settings the image writes at boot overrides configure_moodle_settings" $?
out=$(render --set moodle.config.core.smtphosts=mail:25); pre=$(env_of PRE_CONFIGURE_COMMANDS "$out"); ! grep -q '^configure_moodle_settings() {$' <<<"$pre"
check "the same settings without lockConfig leave the image's function alone" $?
OIDCV=(--set moodle.oidc.enabled=true --set moodle.oidc.name=Keycloak --set moodle.oidc.discoveryUrl=https://id.example.com/.well-known/openid-configuration --set moodle.oidc.clientId=c --set moodle.oidc.clientSecret=s)
rejects "lockConfig on a setting the OIDC setup writes is rejected" "locks moodle.config.core.curlsecurityallowedport" "${OIDCV[@]}" \
  --set moodle.lockConfig=true --set moodle.config.core.curlsecurityallowedport=443
renders "the same setting with OIDC and no lock renders" "${OIDCV[@]}" --set moodle.config.core.curlsecurityallowedport=443
rejects "lockConfig on the blocked hosts the OIDC setup clears is rejected" "locks moodle.config.core.curlsecurityblockedhosts" "${OIDCV[@]}" \
  --set moodle.lockConfig=true --set moodle.config.core.curlsecurityblockedhosts=x
renders "locked blocked hosts render when the OIDC setup leaves them alone" "${OIDCV[@]}" --set moodle.oidc.disableCurlSecurityBlockedHosts=false \
  --set moodle.lockConfig=true --set moodle.config.core.curlsecurityblockedhosts=x
rejects "a locked auth without oauth2 under OIDC is rejected" 'locks moodle.config.core.auth to "manual"' "${OIDCV[@]}" --set moodle.lockConfig=true --set moodle.config.core.auth=manual
renders "a locked auth with oauth2 under OIDC renders" "${OIDCV[@]}" --set moodle.lockConfig=true --set 'moodle.config.core.auth=manual\,oauth2'
a=$(render --set moodle.config.core.forcelogin=1 | grep 'checksum/config:'); b=$(render --set moodle.config.core.forcelogin=0 | grep 'checksum/config:')
[ -n "$a" ] && [ -n "$b" ] && [ "$a" != "$b" ]; check "changing a plain moodle.config value rolls the pods, so set_configs applies it" $?
rejects "a locked empty auth under OIDC is rejected" 'locks moodle.config.core.auth to ""' "${OIDCV[@]}" --set moodle.lockConfig=true --set-string moodle.config.core.auth=
rejects "a locked auth from a Secret under OIDC is rejected" "locks moodle.config.core.auth to a Secret reference" "${OIDCV[@]}" --set moodle.lockConfig=true \
  --set moodle.config.core.auth.existingSecret=s --set moodle.config.core.auth.key=k
rejects "locking a setting the chart writes into config.php is rejected" "locks moodle.config.core.wwwroot, which the chart already defines" \
  --set moodle.lockConfig=true --set moodle.config.core.wwwroot=https://x
rejects "locking the web install safeguard is rejected while the chart sets it" "locks moodle.config.core.disableupdateautodeploy" \
  --set moodle.lockConfig=true --set moodle.config.core.disableupdateautodeploy=0
renders "locking it renders when allowWebPluginInstall leaves it to moodle.config" --set moodle.lockConfig=true \
  --set moodle.config.core.disableupdateautodeploy=0 --set moodle.allowWebPluginInstall=true
renders "the same settings without lockConfig render" --set moodle.config.core.wwwroot=https://x --set moodle.config.core.disableupdateautodeploy=0
BIG=$(mktemp); python3 -c 'print("moodle:\n  config:\n    theme_boost:\n      scss: \"" + "a" * 131000 + "\"")' > "$BIG"
rejects "locked plain values over the environment limit are rejected" "Linux refuses an environment entry over 128 KiB" -f "$BIG" --set moodle.lockConfig=true
renders "the same values without lockConfig render" -f "$BIG"
rm -f "$BIG"
REFS=$(mktemp); python3 -c '
print("moodle:\n  config:\n    core:")
for i in range(1000): print("      setting_%04d_%s: {existingSecret: s, key: k}" % (i, "x" * 80))' > "$REFS"
rejects "a locked Secret reference list over the environment limit is rejected" "list of moodle.config's Secret references" -f "$REFS" --set moodle.lockConfig=true
renders "the same references without lockConfig render" -f "$REFS"
rm -f "$REFS"
rejects "locking dbport, which the image writes into config.php, is rejected" "locks moodle.config.core.dbport" \
  --set moodle.lockConfig=true --set moodle.config.core.dbport=5433
renders "a session setting the chart writes only with a Redis database set is left to the boot check" --set moodle.lockConfig=true \
  --set readOnlyDirroot.enabled=true --set moodle.redis.host=redis --set moodle.config.core.session_redis_database=1
renders "dbport, which only the image writes, can be locked with the chart's own config.php" --set moodle.lockConfig=true \
  --set readOnlyDirroot.enabled=true --set moodle.config.core.dbport=5433
renders "with its own config.php the chart leaves those settings to the boot check" --set moodle.lockConfig=true \
  --set readOnlyDirroot.enabled=true --set readOnlyDirroot.secret.name=mine --set moodle.config.core.enableanalytics=1
out=$(render --set 'moodle.plugins[0].name=mod_example' --set 'moodle.plugins[0].path=/opt/plugins/mod_example.zip' --set-string 'moodle.plugins[0].version=2026010100')
grep -qF 'plugins.json: "[{\"name\":\"mod_example\",\"path\":\"/opt/plugins/mod_example.zip\",\"version\":\"2026010100\"}]"' <<<"$out"
check "a plugin with path renders into plugins.json" $?
out=$(render --set readOnlyDirroot.enabled=true --set 'moodle.plugins[0].name=mod_example' --set 'moodle.plugins[0].path=/opt/plugins/mod_example.zip' \
  --set 'extraVolumes[0].name=local-plugins' --set 'extraVolumes[0].configMap.name=plugins' \
  --set 'extraVolumeMounts[0].name=local-plugins' --set 'extraVolumeMounts[0].mountPath=/opt/plugins')
python3 -c "
import yaml,sys
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get('kind')=='Deployment'][0]['spec']['template']['spec']
seed=[c for c in d['initContainers'] if c['name']=='seed-dirroot'][0]
sys.exit(not any(m['mountPath']=='/opt/plugins' for m in seed['volumeMounts']))" <<<"$out"
check "with readOnlyDirroot, a mount outside the code tree reaches seed-dirroot, where path is read" $?
rejects "a plugin with an empty path is rejected" "path is set but empty" --set 'moodle.plugins[0].name=mod_example' --set-string 'moodle.plugins[0].path='
TPLV=$(mktemp); printf '%s\n' 'moodle:' '  plugins:' '    - name: mod_example' "      path: '{{ \"\" }}'" > "$TPLV"
rejects "a plugin whose path renders empty is rejected" "path is set but empty" -f "$TPLV"
printf '%s\n' 'moodle:' '  plugins:' '    - name: mod_example' '      path: /opt/plugins/mod_example.zip' "      url: '{{ \"\" }}'" > "$TPLV"
renders "a path beside a url that renders empty renders, as plugins.json carries no url" -f "$TPLV"
rm -f "$TPLV"
renders "a path with surrounding spaces renders, as place_plugins.php trims it" --set 'moodle.plugins[0].name=mod_example' --set 'moodle.plugins[0].path= /opt/plugins/mod_example.zip'
MOUNTS=$(mktemp); printf '%s\n' 'readOnlyDirroot: {enabled: true}' 'extraVolumes: [{name: local-plugins, configMap: {name: plugins}}]' \
  'extraVolumeMounts: |' '  - name: local-plugins' '    mountPath: /opt/plugins' > "$MOUNTS"
renders "with readOnlyDirroot, extraVolumeMounts as a template string outside the code tree renders" -f "$MOUNTS"
sed -i 's#mountPath: /opt/plugins#mountPath: /var/www/html/local/x#' "$MOUNTS"
rejects "with readOnlyDirroot, extraVolumeMounts as a template string inside the code tree is rejected" "mounts /var/www/html/local/x inside the code tree" -f "$MOUNTS"
rm -f "$MOUNTS"
rejects "a plugin with both path and url is rejected" "sets both path and url" \
  --set 'moodle.plugins[0].name=mod_example' --set 'moodle.plugins[0].path=/opt/plugins/mod_example.zip' --set 'moodle.plugins[0].url=https://example.org/mod_example.zip'
rejects "a plugin with a relative path is rejected" 'path is "plugins/mod_example.zip", not an absolute path' \
  --set 'moodle.plugins[0].name=mod_example' --set 'moodle.plugins[0].path=plugins/mod_example.zip'
rejects "lockConfig as a string is rejected" "moodle.lockConfig is \"yes\", a string" --set-string moodle.lockConfig=yes
rejects "lockConfig as a quoted true is rejected" "must be true or false" --set-string moodle.lockConfig=true

exit $fail
