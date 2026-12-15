#!/usr/bin/env bash
# Runs the system-packages init script, as the chart renders it, on the real Moodle image under
# Docker with the init container's capabilities, and checks the paths that matter: install,
# fallback to the image's files, required=true, a package the install upgrades, and a path that is
# a file, and a data package whose ICU version differs from the image's. Needs docker, helm and
# python3 with PyYAML, and the Alpine mirror; lint-charts.sh runs it, and it skips without docker.
# It also runs the moodle.lockConfig steps that edit the image-generated config.php, as rendered,
# against a config.php of the shape the image's install.php writes, the configure_moodle_settings
# override that skips locked settings, and lock_config.php itself under the image's PHP.
set -u
CHART="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${IMAGE:-erseco/alpine-moodle:v5.2.4}"
command -v docker >/dev/null && docker info >/dev/null 2>&1 || { echo "skip: docker is not available"; exit 0; }
WORK=$(mktemp -d); trap 'rm -rf "$WORK"; docker volume rm -f sp-test-vol >/dev/null 2>&1' EXIT
fail=0
check() { if [ "$2" -eq 0 ]; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

render() { # extra helm args -> script on stdout
  helm template t "$CHART" -f "$CHART/ci/default-values.yaml" --set systemPackages.enabled=true \
    --set 'systemPackages.paths={/usr/share/icu,/usr/share/ghostscript,/usr/share/fontconfig,/etc/fonts}' "$@" |
  python3 -c "
import yaml,sys
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get('kind')=='Deployment'][0]
print([c for c in d['spec']['template']['spec']['initContainers'] if c['name']=='system-packages'][0]['args'][0])"
}
run() { # script file -> exit code; volume sp-test-vol holds /pkgroot
  docker volume rm -f sp-test-vol >/dev/null; docker volume create sp-test-vol >/dev/null
  docker run --rm --user 0 --cap-drop ALL --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER \
    --cap-add FSETID --cap-add SETFCAP --security-opt no-new-privileges --entrypoint sh \
    -v sp-test-vol:/pkgroot -v "$1":/init.sh:ro "$IMAGE" /init.sh >"$1.log" 2>&1
}
vol() { docker run --rm --entrypoint sh -v sp-test-vol:/p:ro "$IMAGE" -c "$1"; }

render --set 'systemPackages.packages={ghostscript}' --set 'systemPackages.dataPackages={icu-data-full}' > "$WORK/good.sh"
run "$WORK/good.sh"; check "install succeeds" $?
vol 'test -x /p/bin/gs && test -d /p/root/usr/share/icu && ! test -e /p/.orig'; check "install exports gs and the icu path, and removes the pristine copy" $?
vol 'ls -l /p/root/usr/share/icu/*/icudt*.dat | awk "{ if (\$5 < 20000000) exit 1 }"'; check "the unpacked data package replaced the small en-only data file" $?

# a data package from a newer patch release unpacks into a directory ICU does not read; the data
# must still land in the image's own directory, and a different major must fail
sed 's#^for f in /tmp/dl/\*\.apk; do apk extract.*#&; for d in /tmp/data/usr/share/icu/*; do mv "$d" "${d%/*}/99.9"; done#' "$WORK/good.sh" > "$WORK/patch.sh"
grep -q '/99\.9' "$WORK/patch.sh"; check "newer-patch script was built" $?
run "$WORK/patch.sh"; check "data from a newer ICU patch release installs" $?
vol 'for f in /p/root/usr/share/icu/*/icudt*.dat; do case "$f" in */99.9/*) ;; *) test "$(stat -c %s "$f")" -gt 20000000 || exit 1 ;; esac; done'; check "the image's own ICU directory got the full data" $?
sed 's#^for f in /tmp/dl/\*\.apk; do apk extract.*#&; for f in /tmp/data/usr/share/icu/*/icudt*.dat; do mv "$f" "${f%/*}/icudt99l.dat"; done#' "$WORK/good.sh" > "$WORK/major.sh"
grep -q 'icudt99l' "$WORK/major.sh"; check "other-major script was built" $?
run "$WORK/major.sh"; check "data of another ICU major falls back with required=false" $?
grep -q "was not replaced" "$WORK/major.sh.log"; check "it says the image's data file was not replaced" $?
vol 'test -f /p/root/usr/share/icu/*/icudt*.dat && ! test -e /p/.orig'; check "the fallback keeps the image's ICU data" $?

render --set 'systemPackages.packages={no-such-pkg-xyz}' > "$WORK/bad.sh"
run "$WORK/bad.sh"; check "bogus package with required=false exits 0" $?
vol 'test -f /p/root/usr/share/icu/*/icudt*.dat && ! test -e /p/bin/gs && ! test -e /p/.orig'; check "fallback leaves the image's own icu data and no gs" $?

render --set 'systemPackages.packages={no-such-pkg-xyz}' --set systemPackages.required=true > "$WORK/req.sh"
run "$WORK/req.sh"; [ $? -ne 0 ]; check "bogus package with required=true fails" $?

# a failure after the install, in the export step, must also fall back
sed 's#^comm -13 /tmp/before.v /tmp/after.v | sed#false; comm -13 /tmp/before.v /tmp/after.v | sed#' "$WORK/good.sh" > "$WORK/post.sh"
grep -q '^ *false; comm' "$WORK/post.sh"; check "post-install failure script was built" $?
run "$WORK/post.sh"; check "failure after the install exits 0 with required=false" $?
vol 'test -f /p/root/usr/share/icu/*/icudt*.dat && ! test -e /p/bin/gs && ! test -e /p/.orig'; check "failure after the install restores the image's files" $?

# a package the image already has is exported as is, so mountPath/bin and lib hold it on any image
render --set 'systemPackages.packages={libxml2}' > "$WORK/have.sh"
run "$WORK/have.sh"; check "asking for a package the image has succeeds" $?
grep -q "libxml2 is already in the image" "$WORK/have.sh.log"; check "it says the package is already in the image" $?
vol 'ls /p/lib/libxml2.so* >/dev/null 2>&1'; check "it exports that package's libraries" $?

# a failing apk info must not leave an empty list that makes every image package look new
sed 's#^apk info | sort > /tmp/before$#false | sort > /tmp/before#' "$WORK/good.sh" > "$WORK/pipe.sh"
grep -q '^false | sort' "$WORK/pipe.sh"; check "pipefail script was built" $?
run "$WORK/pipe.sh"; check "a failing apk info falls back with required=false" $?
vol '! test -e /p/bin/gs && ! test -e /p/.orig && test -z "$(ls /p/lib)"'; check "a failing apk info exports nothing" $?

# an image package the install upgrades must be refused
sed 's#^apk info -v | sort > /tmp/before.v#apk info -v | sort | sed "s/^busybox-1.*/busybox-0.9-r0/" > /tmp/before.v#' "$WORK/good.sh" > "$WORK/upg.sh"
run "$WORK/upg.sh"; grep -q "upgraded packages the image already has" "$WORK/upg.sh.log"; check "an upgraded image package is detected" $?
vol '! test -e /p/bin/gs'; check "an upgraded image package triggers the fallback" $?

render --set 'systemPackages.packages={ghostscript}' --set 'systemPackages.paths={/etc/hostname}' > "$WORK/file.sh"
run "$WORK/file.sh"; [ $? -ne 0 ] && grep -q "is a file in the image" "$WORK/file.sh.log"; check "a path that is a file in the image is refused" $?

# moodle.lockConfig: the POST_CONFIGURE insert and the PRE_CONFIGURE delete, on the image as nobody
lockstep() { # helm args, then the line the block starts with -> that block, up to its closing fi
  local start=$1; shift
  helm template t "$CHART" -f "$CHART/ci/default-values.yaml" "$@" | python3 -c "
import yaml,sys
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get('kind')=='Deployment'][0]['spec']['template']['spec']
env={e['name']:e.get('value','') for e in d['containers'][0]['env']}
lines=(env['POST_CONFIGURE_COMMANDS']+'\n'+env['PRE_CONFIGURE_COMMANDS']).splitlines()
i=next(n for n,l in enumerate(lines) if l.startswith(sys.argv[1]))
j=next(n for n in range(i,len(lines)) if lines[n]=='fi')
print('\n'.join(lines[i:j+1]))" "$start"
}
lockstep "if ! grep -q '// moodle" --set moodle.lockConfig=true > "$WORK/lock-insert.sh"
lockstep "if [ -f /var/www/html/config.php ] && grep -q '// moodle" > "$WORK/lock-delete.sh"
chmod a+rx "$WORK" # the steps run as nobody, as in the pod
grep -q 'sed -i' "$WORK/lock-insert.sh" && grep -q 'sed -i' "$WORK/lock-delete.sh"; check "lockConfig insert and delete steps were extracted" $?
printf '%s\n' '<?php  // Moodle configuration file' '' 'unset($CFG);' 'global $CFG;' '$CFG = new stdClass();' '' \
  "\$CFG->wwwroot   = 'https://moodle.example.com';" "require_once(__DIR__ . '/lib/setup.php');" '' > "$WORK/config.php"
lockrun() { # script, steps... -> output of the last step's checks
  docker run --rm --user 65534:65534 --entrypoint sh -v "$WORK":/w:ro "$IMAGE" -c '
    set -e; cp /w/config.php /var/www/html/config.php; chmod 0444 /var/www/html/config.php
    for s in "$@"; do sh "/w/$s"; done
    c=/var/www/html/config.php
    echo "count=$(grep -c "moodle\.lockConfig" $c) before=$(awk "/lock_config\.php/{l=NR} /lib\/setup\.php/{s=NR} END{print (l && l < s) ? 1 : 0}" $c) mode=$(stat -c %a $c)"' sh "$@"
}
out=$(lockrun lock-insert.sh lock-insert.sh); echo "     insert twice: $out"
[ "$out" = "count=1 before=1 mode=444" ]; check "the lockConfig insert run twice leaves one line, before lib/setup.php, at 0444" $?
out=$(lockrun lock-insert.sh lock-delete.sh | tail -1); echo "     insert then delete: $out"
[ "$out" = "count=0 before=0 mode=444" ]; check "the lockConfig delete removes the line and keeps 0444" $?
out=$(lockrun lock-delete.sh); [ "$out" = "count=0 before=0 mode=444" ]; check "the lockConfig delete leaves a config.php without the line alone" $?
printf '%s\n' '<?php' '$CFG = new stdClass();' > "$WORK/config.php"
out=$(docker run --rm --user 65534:65534 --entrypoint sh -v "$WORK":/w:ro "$IMAGE" -c 'cp /w/config.php /var/www/html/config.php && sh /w/lock-insert.sh' 2>&1)
[ $? -ne 0 ] && grep -q 'has no require_once of lib/setup.php' <<<"$out"; check "the lockConfig insert fails the boot on a config.php without lib/setup.php" $?

# moodle.lockConfig on settings the image writes with cfg.php at boot: the rendered override skips
# exactly the locked ones. php is stubbed, so this checks which writes the override would make.
helm template t "$CHART" -f "$CHART/ci/default-values.yaml" --set moodle.lockConfig=true \
  --set moodle.config.core.smtphosts=mail:25 --set moodle.config.core.debug=0 | python3 -c "
import yaml,sys
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get('kind')=='Deployment'][0]['spec']['template']['spec']
pre=[e['value'] for e in d['containers'][0]['env'] if e['name']=='PRE_CONFIGURE_COMMANDS'][0].splitlines()
i=next(n for n,l in enumerate(pre) if l.startswith('cfg_unless_locked() {'))
j=next(n for n,l in enumerate(pre) if l.startswith('configure_moodle_settings() {'))
k=next(n for n in range(j,len(pre)) if pre[n]=='}')
print('php() { echo \"wrote \${4#--name=}\"; }')
print('\n'.join(pre[i:k+1]))
print('configure_moodle_settings')" > "$WORK/lock-cfg.sh"
out=$(docker run --rm --user 65534:65534 --entrypoint sh -v "$WORK":/w:ro "$IMAGE" /w/lock-cfg.sh 2>&1)
wrote=$(sed -n 's/^wrote //p' <<<"$out" | sort | tr '\n' ' ')
echo "     image settings written: $wrote"
[ "$wrote" = "debugdisplay emailsubjectprefix enableblogs noreplyaddress pathtodu pathtophp smtppass smtpsecure smtpuser " ] \
  && [ "$(grep -c 'is locked by moodle.lockConfig' <<<"$out")" = 2 ]
check "the configure_moodle_settings override skips the locked settings and writes the rest" $?

# lock_config.php under the image's PHP: exact values, and every way it must refuse to serve
lockphp() { # docker -e args..., then the PHP code -> its output; the loader sits where the chart mounts it
  local code=${@: -1}; set -- "${@:1:$#-1}"
  docker run --rm --user 65534:65534 --entrypoint php "$@" \
    -v "$CHART/files/lock_config.php":/opt/sei/custom-scripts/lock_config.php:ro "$IMAGE" -r "$code" 2>&1
}
LV=(-e 'MOODLE_LOCKCONFIG_VALUES={"core":{"forcelogin":true,"maxbytes":0},"mod_x":{"a":"b"}}'
    -e 'MOODLE_LOCKCONFIG_REFS=[{"env":"MOODLE_CFGSECRET_0","plugin":"core","name":"smtppass"},{"env":"MOODLE_CFGSECRET_1","plugin":"logstore_xapi","name":"password"}]'
    -e MOODLE_CFGSECRET_0=s0 -e MOODLE_CFGSECRET_1=s1)
LOAD='global $CFG; $CFG = new stdClass();'
REQ="require '/opt/sei/custom-scripts/lock_config.php';"
DUMP='echo json_encode([$CFG->forcelogin, $CFG->maxbytes, $CFG->smtppass, $CFG->forced_plugin_settings]);'
out=$(lockphp "${LV[@]}" "$LOAD $REQ $REQ $DUMP")
[ "$out" = '["1","0","s0",{"mod_x":{"a":"b"},"logstore_xapi":{"password":"s1"}}]' ]
check "lock_config.php defines core, plugin and Secret values as strings, and a second require changes nothing" $?
out=$(lockphp "${LV[@]}" "$LOAD define('MOODLE_LOCKCONFIG_PREFLIGHT', true); $REQ echo 'after';")
[ "$out" = "lockConfig: 5 moodle.config settings defined in config.php" ]; check "the preflight reports and stops before lib/setup.php would run" $?
lockphp -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD $REQ" | grep -q 'MOODLE_LOCKCONFIG_VALUES is not set'; check "missing plain values fail the request" $?
lockphp -e 'MOODLE_LOCKCONFIG_VALUES={}' -e 'MOODLE_LOCKCONFIG_REFS=[{"env":"MOODLE_CFGSECRET_0","plugin":"core","name":"x"}]' "$LOAD $REQ" \
  | grep -q 'MOODLE_CFGSECRET_0 is not set'; check "a Secret reference without its variable fails the request" $?
lockphp -e 'MOODLE_LOCKCONFIG_VALUES={"core":{"a":[1]}}' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD $REQ" | grep -q 'core/a is not a scalar'
check "a non-scalar value fails the request" $?
lockphp -e 'MOODLE_LOCKCONFIG_VALUES={"core":{"disableupdateautodeploy":"0"}}' -e 'MOODLE_LOCKCONFIG_REFS=[]' \
  "$LOAD \$CFG->disableupdateautodeploy = true; $REQ" | grep -q 'core/disableupdateautodeploy is already defined in config.php'
check "a core setting config.php already defines is refused, not overridden" $?
lockphp -e 'MOODLE_LOCKCONFIG_VALUES={"mod_x":{"a":"b"}}' -e 'MOODLE_LOCKCONFIG_REFS=[]' \
  "$LOAD \$CFG->forced_plugin_settings = ['mod_x' => ['a' => 'c']]; $REQ" | grep -q 'mod_x/a is already defined in config.php'
check "a plugin setting config.php already forces is refused, not overridden" $?
lockphp -e 'MOODLE_LOCKCONFIG_VALUES={}' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD \$CFG->config_php_settings = []; $REQ" | grep -q 'loaded after lib/setup.php'
check "loading after lib/setup.php fails the request" $?
GUARD=$(sed -n "s/^ *\(if (getenv('MOODLE_LOCKCONFIG_VALUES').*\)$/\1/p" "$CHART/templates/secret-config.yaml")
out=$(docker run --rm --user 65534:65534 --entrypoint php "$IMAGE" -r "$LOAD $GUARD
echo 'served';" 2>&1); [ "$out" = served ]
check "the config.php line is inert in a pod without the lock, with no loader mounted" $?

exit $fail
