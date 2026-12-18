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
IMAGE="${IMAGE:-erseco/alpine-moodle:v5.2.6}"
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

# moodle.lockConfig: the rendered boot steps, on the image as nobody
lockstep() { # first line, last line, helm args... -> that block of POST_CONFIGURE or PRE_CONFIGURE, as rendered
  local start=$1 end=$2; shift 2
  helm template t "$CHART" -f "$CHART/ci/default-values.yaml" "$@" | python3 -c "
import yaml,sys
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get('kind')=='Deployment'][0]['spec']['template']['spec']
env={e['name']:e.get('value','') for e in d['containers'][0]['env']}
lines=(env.get('POST_CONFIGURE_COMMANDS','')+'\n'+env['PRE_CONFIGURE_COMMANDS']).splitlines()
i=next(n for n,l in enumerate(lines) if l.startswith(sys.argv[1]))
j=next(n for n in range(i,len(lines)) if lines[n]==sys.argv[2])
print('\n'.join(lines[i:j+1]))" "$start" "$end"
}
LOCKON=(--set moodle.lockConfig=true --set moodle.config.core.forcelogin=1)
lockstep "sed -i -e '/\/\/ moodle" "chmod 0444 /var/www/html/config.php" "${LOCKON[@]}" > "$WORK/lock-insert.sh"
lockstep "if [ -f /var/www/html/config.php ] && grep -q '// moodle" fi > "$WORK/lock-delete.sh"
lockstep "php -d max_input_vars=10000 -r 'define(\"CLI_SCRIPT\", true); define(\"ABORT_AFTER_CONFIG\"" "touch /tmp/.moodle-lockconfig" "${LOCKON[@]}" > "$WORK/lock-post.sh"
lockstep "if [ -f /var/www/html/config.php ] && grep -q 'lock_config" fi "${LOCKON[@]}" > "$WORK/lock-pre.sh"
GUARD=$(helm template t "$CHART" -f "$CHART/ci/default-values.yaml" "${LOCKON[@]}" --set readOnlyDirroot.enabled=true |
  sed -n "s/^ *\(if (getenv('MOODLE_LOCKCONFIG_VALUES').*\/\/ moodle\.lockConfig\)$/\1/p")
chmod a+rx "$WORK" # the steps run as nobody, as in the pod
grep -q 'sed -i' "$WORK/lock-insert.sh" && grep -q 'sed -i' "$WORK/lock-delete.sh" && grep -q 'PREFLIGHT' "$WORK/lock-post.sh" \
  && grep -q 'PREFLIGHT' "$WORK/lock-pre.sh" && [ -n "$GUARD" ]; check "lockConfig boot steps and the config.php line were extracted" $?
printf '%s\n' '<?php  // Moodle configuration file' '' 'unset($CFG);' 'global $CFG;' '$CFG = new stdClass();' '' \
  "\$CFG->wwwroot   = 'https://moodle.example.com';" "require_once(__DIR__ . '/lib/setup.php');" '' > "$WORK/config.php"
lockrun() { # steps... -> where the line sits in config.php after running them on a copy of $WORK/config.php
  docker run --rm --user 65534:65534 --entrypoint sh -v "$WORK":/w:ro "$IMAGE" -c '
    set -e; cp /w/config.php /var/www/html/config.php; chmod 0444 /var/www/html/config.php
    for s in "$@"; do sh "/w/$s"; done
    c=/var/www/html/config.php
    echo "count=$(grep -c "moodle\.lockConfig" $c) next=$(grep -A1 "moodle\.lockConfig" $c | sed -n 2p | cut -c1-12) mode=$(stat -c %a $c)"' sh "$@"
}
out=$(lockrun lock-insert.sh lock-insert.sh); echo "     insert twice: $out"
[ "$out" = "count=1 next=require_once mode=444" ]; check "the lockConfig insert run twice leaves one line, just before lib/setup.php, at 0444" $?
out=$(lockrun lock-insert.sh lock-delete.sh | tail -1); echo "     insert then delete: $out"
[ "$out" = "count=0 next= mode=444" ]; check "the lockConfig delete removes the line and keeps 0444" $?
out=$(lockrun lock-delete.sh); [ "$out" = "count=0 next= mode=444" ]; check "the lockConfig delete leaves a config.php without the line alone" $?
printf '%s\n' '<?php' 'global $CFG;' '$CFG = new stdClass();' "$GUARD" '$CFG->added_later = 1;' "require_once(__DIR__ . '/lib/setup.php');" > "$WORK/config.php"
out=$(lockrun lock-insert.sh); [ "$out" = "count=1 next=require_once mode=444" ]
check "the lockConfig insert moves the line below a key added after it on an earlier boot" $?
printf '%s\n' '<?php' '$CFG = new stdClass();' > "$WORK/config.php"
out=$(docker run --rm --user 65534:65534 --entrypoint sh -v "$WORK":/w:ro "$IMAGE" -c 'cp /w/config.php /var/www/html/config.php && sh /w/lock-insert.sh' 2>&1)
[ $? -ne 0 ] && grep -q 'has no require_once of lib/setup.php' <<<"$out"; check "the lockConfig insert fails the boot on a config.php without lib/setup.php" $?

# The boot preflights, against a config.php whose lib/setup.php is a stub doing what Moodle's does
# first: record config_php_settings, then for ABORT_AFTER_CONFIG turn error display off and stop.
mkdir -p "$WORK/lib"; printf '%s\n' '<?php' '$CFG->config_php_settings = (array)$CFG;' \
  'if (defined("ABORT_AFTER_CONFIG")) { error_reporting(0); ini_set("display_errors", "0"); return; }' 'echo "past setup\n";' > "$WORK/lib/setup.php"
chmod -R a+rX "$WORK"
cfgwith() { printf '%s\n' '<?php' 'global $CFG;' '$CFG = new stdClass();' "$@" > "$WORK/config.php"; }
SETUP="require_once(__DIR__ . '/lib/setup.php');"
withsha() { # docker args -> SHAARGS: the same, plus the MOODLE_LOCKCONFIG_SHA256 the chart renders beside a
  # MOODLE_LOCKCONFIG_VALUES among them, unless the args give their own
  SHAARGS=("$@"); local a
  for a in "$@"; do case $a in MOODLE_LOCKCONFIG_SHA256|MOODLE_LOCKCONFIG_SHA256=*) return;; esac; done
  for a in "$@"; do case $a in MOODLE_LOCKCONFIG_VALUES=*)
    SHAARGS+=(-e "MOODLE_LOCKCONFIG_SHA256=$(printf %s "${a#MOODLE_LOCKCONFIG_VALUES=}" | sha256sum | cut -d' ' -f1)");; esac; done
}
preflight() { # step, docker -e args... -> step output, then rc= and marker=
  local step=$1; shift; withsha "$@"
  docker run --rm --user 65534:65534 --entrypoint sh "${SHAARGS[@]}" -v "$WORK":/w:ro \
    -v "$CHART/files/lock_config.php":/opt/sei/custom-scripts/lock_config.php:ro "$IMAGE" -c '
    cp /w/config.php /var/www/html/config.php; cp -r /w/lib /var/www/html/; sh "/w/$0" 2>&1; echo "rc=$?"
    [ -f /tmp/.moodle-lockconfig ] && echo marker=yes || echo marker=no' "$step"
}
LE=(-e 'MOODLE_LOCKCONFIG_VALUES={"core":{"forcelogin":true}}' -e 'MOODLE_LOCKCONFIG_REFS=[]')
cfgwith "$GUARD" "$SETUP"; out=$(preflight lock-post.sh "${LE[@]}")
grep -q 'lockConfig: 1 moodle.config settings' <<<"$out" && grep -q '^rc=0$' <<<"$out" && grep -q '^marker=yes$' <<<"$out"
check "the POST preflight passes a config.php that loads the lock first, and marks the container" $?
cfgwith "$SETUP"; out=$(preflight lock-post.sh "${LE[@]}")
grep -q 'does not load the lock' <<<"$out" && grep -qF "$GUARD" <<<"$out" && grep -q '^rc=1$' <<<"$out" && grep -q '^marker=no$' <<<"$out" \
  && ! grep -q 'past setup' <<<"$out"
check "the POST preflight fails a config.php without the line, naming the line to add, and stops at the config stage" $?
cfgwith "$SETUP" "$GUARD"; out=$(preflight lock-post.sh "${LE[@]}")
grep -q 'loaded after lib/setup.php' <<<"$out" && grep -q 'see the error above' <<<"$out" && grep -q '^rc=1$' <<<"$out"
check "the POST preflight fails a config.php that loads the lock after lib/setup.php" $?
cfgwith "\$CFG->wwwroot = 'x';" "$GUARD" "$SETUP"; out=$(preflight lock-pre.sh -e 'MOODLE_LOCKCONFIG_VALUES={"core":{"wwwroot":"y"}}' -e 'MOODLE_LOCKCONFIG_REFS=[]')
[ "$(grep -c 'core/wwwroot is already defined' <<<"$out")" = 1 ] && grep -q 'see the error above' <<<"$out" && grep -q '^rc=1$' <<<"$out"
check "the PRE preflight stops the boot on a value the lock refuses, before the image's own PHP steps" $?
cfgwith "ini_set('display_errors', '0'); ini_set('log_errors', '0');" "\$CFG->wwwroot = 'x';" "$GUARD" "$SETUP"
out=$(preflight lock-post.sh -e 'MOODLE_LOCKCONFIG_VALUES={"core":{"wwwroot":"y"}}' -e 'MOODLE_LOCKCONFIG_REFS=[]')
[ "$(grep -c 'core/wwwroot is already defined' <<<"$out")" = 1 ] && grep -q '^rc=1$' <<<"$out"
check "the POST preflight shows the lock's error once, from a config.php that hides PHP's errors" $?
cfgwith "$GUARD" "$SETUP"; out=$(preflight lock-pre.sh "${LE[@]}"); grep -q '^rc=0$' <<<"$out" && ! grep -q 'past setup' <<<"$out"
check "the PRE preflight passes a good config.php without reaching past lib/setup.php's config stage" $?
cfgwith "$SETUP"; out=$(preflight lock-pre.sh "${LE[@]}"); grep -q '^rc=0$' <<<"$out" && ! grep -q 'past setup\|ERROR' <<<"$out"
check "the PRE preflight leaves a config.php that does not mention the lock to the POST check" $?
cfgwith "// lock_config.php is loaded below" "$SETUP"; out=$(preflight lock-pre.sh "${LE[@]}"); grep -q '^rc=0$' <<<"$out" && ! grep -q 'past setup\|ERROR' <<<"$out"
check "the PRE preflight runs a config.php that only names the lock, and stops at the config stage" $?
# Moodle's own lib/setup.php, which hides errors on the ABORT_AFTER_CONFIG path; no database needed.
printf '%s\n' '<?php' 'unset($CFG);' 'global $CFG;' '$CFG = new stdClass();' "\$CFG->wwwroot = 'http://x';" "\$CFG->dataroot = '/tmp/md';" \
  "\$CFG->dbtype = 'pgsql';" "\$CFG->dbhost = 'nowhere';" "require_once('/var/www/html/lib/setup.php');" "$GUARD" > "$WORK/real-after.php"
out=$(docker run --rm --user 65534:65534 --entrypoint sh "${LE[@]}" -v "$WORK":/w:ro \
  -v "$CHART/files/lock_config.php":/opt/sei/custom-scripts/lock_config.php:ro "$IMAGE" -c '
  mkdir -p /tmp/md; cp /w/real-after.php /var/www/html/config.php; sh /w/lock-post.sh 2>&1; echo "rc=$?"')
grep -q 'loaded after lib/setup.php' <<<"$out" && grep -q '^rc=1$' <<<"$out"
check "on Moodle's real lib/setup.php, the POST preflight shows why a line after setup fails" $?

# moodle.lockConfig on settings the image writes with cfg.php at boot: the rendered override skips
# exactly the locked ones. php is stubbed: a cfg.php --set call prints the setting it would write, and
# a read of pathtogs prints $SAVED_PATHTOGS, empty unless a case sets it, as for an unset setting.
lock_cfg_writes() { # extra helm args -> sorted settings written; the run's output is left in $WORK/lock-cfg.out
  # DOCKER_ENV, if set, is extra docker run arguments, such as -e to empty an image env default.
  helm template t "$CHART" -f "$CHART/ci/default-values.yaml" --set moodle.lockConfig=true "$@" | python3 -c "
import yaml,sys
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get('kind')=='Deployment'][0]['spec']['template']['spec']
pre=[e['value'] for e in d['containers'][0]['env'] if e['name']=='PRE_CONFIGURE_COMMANDS'][0].splitlines()
i=next(n for n,l in enumerate(pre) if l.startswith('cfg_unless_locked() {'))
j=next(n for n,l in enumerate(pre) if l.startswith('configure_moodle_settings() {'))
k=next(n for n in range(j,len(pre)) if pre[n]=='}')
print('php() { case \"\$*\" in *--set=*) echo \"wrote \${4#--name=}\";; *--name=pathtogs*) printf %s \"\${SAVED_PATHTOGS:-}\";; esac; }')
print('\n'.join(pre[i:k+1]))
print('configure_moodle_settings')" > "$WORK/lock-cfg.sh"
  docker run --rm --user 65534:65534 ${DOCKER_ENV:-} --entrypoint sh -v "$WORK":/w:ro "$IMAGE" /w/lock-cfg.sh >"$WORK/lock-cfg.out" 2>&1
  sed -n 's/^wrote //p' "$WORK/lock-cfg.out" | sort | tr '\n' ' '
}
# Images from 5.2.6 ship gs, and only on those does the override fill pathtogs.
gs=""; gslocks=0; docker run --rm --entrypoint test "$IMAGE" -x /usr/bin/gs && { gs="pathtogs "; gslocks=1; }
wrote=$(lock_cfg_writes --set moodle.config.core.smtphosts=mail:25 --set moodle.config.core.debug=0)
echo "     image settings written: $wrote"
[ "$wrote" = "debugdisplay emailsubjectprefix enableblogs noreplyaddress pathtodu ${gs}pathtophp smtppass smtpsecure smtpuser " ] \
  && [ "$(grep -c 'is locked by moodle.lockConfig' "$WORK/lock-cfg.out")" = 2 ]
check "the configure_moodle_settings override skips the locked settings and writes the rest" $?
wrote=$(lock_cfg_writes --set moodle.config.core.pathtogs=/opt/system-packages/bin/gs)
echo "     image settings written: $wrote"
[ "$wrote" = "debug debugdisplay emailsubjectprefix enableblogs noreplyaddress pathtodu pathtophp smtphosts smtppass smtpsecure smtpuser " ] \
  && [ "$(grep -c 'pathtogs is locked by moodle.lockConfig' "$WORK/lock-cfg.out")" = "$gslocks" ]
check "a locked pathtogs is left out of the override's fill-if-empty write" $?
# With the mail variables empty, as an empty existingSecretHostKey leaves SMTP_HOST, the override
# leaves the saved mail settings alone and says why, as the image's function does.
wrote=$(DOCKER_ENV="-e SMTP_HOST= -e MOODLE_MAIL_NOREPLY_ADDRESS= -e MOODLE_MAIL_PREFIX=" lock_cfg_writes --set moodle.config.core.debug=0)
echo "     image settings written: $wrote"
[ "$wrote" = "debugdisplay enableblogs pathtodu ${gs}pathtophp " ] && grep -q 'SMTP_HOST is empty' "$WORK/lock-cfg.out"
check "with the mail variables empty the override writes no mail settings" $?
# A pathtogs already saved in Moodle is kept: the read returns it, so the fill-if-empty write is skipped.
wrote=$(DOCKER_ENV="-e SAVED_PATHTOGS=/opt/custom/gs" lock_cfg_writes --set moodle.config.core.debug=0)
echo "     image settings written: $wrote"
[ "$wrote" = "debugdisplay emailsubjectprefix enableblogs noreplyaddress pathtodu pathtophp smtphosts smtppass smtpsecure smtpuser " ]
check "a pathtogs already saved in Moodle is not overwritten" $?

# lock_config.php under the image's PHP: exact values, and every way it must refuse to serve
lockphp() { # docker -e args..., then the PHP code -> its output, then rc=; the loader sits where the chart mounts it
  local code=${@: -1}; set -- "${@:1:$#-1}"; withsha "$@"
  docker run --rm --user 65534:65534 --entrypoint sh "${SHAARGS[@]}" \
    -v "$CHART/files/lock_config.php":/opt/sei/custom-scripts/lock_config.php:ro "$IMAGE" -c 'php -r "$0" 2>&1; echo "rc=$?"' "$code"
}
refuses() { # name, message, lockphp args... -> ok when PHP fails with that message
  local name=$1 msg=$2; shift 2; local out; out=$(lockphp "$@")
  grep -qF -- "$msg" <<<"$out" && ! grep -q '^rc=0$' <<<"$out"; check "$name" $?
}
LV=(-e 'MOODLE_LOCKCONFIG_VALUES={"core":{"forcelogin":true,"maxbytes":0},"mod_x":{"a":"b"}}'
    -e 'MOODLE_LOCKCONFIG_REFS=[{"env":"MOODLE_CFGSECRET_0","plugin":"core","name":"smtppass"},{"env":"MOODLE_CFGSECRET_1","plugin":"logstore_xapi","name":"password"}]'
    -e MOODLE_CFGSECRET_0=s0 -e MOODLE_CFGSECRET_1=s1)
LOAD='global $CFG; $CFG = new stdClass();'
REQ="require '/opt/sei/custom-scripts/lock_config.php';"
DUMP='echo json_encode([$CFG->forcelogin, $CFG->maxbytes, $CFG->smtppass, $CFG->forced_plugin_settings]), "\n";'
FORCED='["1","0","s0",{"mod_x":{"a":"b"},"logstore_xapi":{"password":"s1"}}]'
out=$(lockphp "${LV[@]}" "$LOAD $REQ $REQ $DUMP"); [ "$(head -1 <<<"$out")" = "$FORCED" ] && grep -q '^rc=0$' <<<"$out"
check "lock_config.php defines core, plugin and Secret values as strings, and a second require changes nothing" $?
out=$(lockphp "${LV[@]}" "$LOAD $GUARD
$DUMP"); [ "$(head -1 <<<"$out")" = "$FORCED" ]; check "the config.php line loads the lock where its environment is set" $?
out=$(lockphp "${LV[@]}" "$LOAD define('MOODLE_LOCKCONFIG_PREFLIGHT', true); $REQ echo 'after';")
[ "$(head -1 <<<"$out")" = "lockConfig: 5 moodle.config settings defined in config.php" ] && grep -q '^rc=0$' <<<"$out"
check "the preflight reports and stops before lib/setup.php would run" $?
refuses "missing plain values fail the loader" 'MOODLE_LOCKCONFIG_VALUES is not set' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD $REQ"
refuses "plain values the settings Secret changed after the pod started fail the request" "does not match this pod's MOODLE_LOCKCONFIG_SHA256" \
  -e 'MOODLE_LOCKCONFIG_VALUES={"core":{"forcelogin":"0"}}' -e "MOODLE_LOCKCONFIG_SHA256=$(printf %s '{"core":{"forcelogin":"1"}}' | sha256sum | cut -d' ' -f1)" \
  -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD $REQ"
refuses "plain values without their hash fail the request" 'MOODLE_LOCKCONFIG_SHA256 is not set' \
  -e 'MOODLE_LOCKCONFIG_VALUES={}' -e 'MOODLE_LOCKCONFIG_SHA256' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD $REQ"
refuses "a Secret reference without its variable fails the request" 'MOODLE_CFGSECRET_0 is not set' \
  -e 'MOODLE_LOCKCONFIG_VALUES={}' -e 'MOODLE_LOCKCONFIG_REFS=[{"env":"MOODLE_CFGSECRET_0","plugin":"core","name":"x"}]' "$LOAD $REQ"
refuses "a non-scalar value fails the request" 'core/a is not a scalar' -e 'MOODLE_LOCKCONFIG_VALUES={"core":{"a":[1]}}' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD $REQ"
refuses "plain values that are not an object of components fail the request" 'is not an object of components' \
  -e 'MOODLE_LOCKCONFIG_VALUES={"core":"forcelogin"}' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD $REQ"
refuses "a component that is not an object of settings fails the request" 'MOODLE_LOCKCONFIG_VALUES.core is not an object of settings' \
  -e 'MOODLE_LOCKCONFIG_VALUES={"core":["forcelogin"]}' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD $REQ"
refuses "a malformed reference fails the request" 'is not a list of references' \
  -e 'MOODLE_LOCKCONFIG_VALUES={}' -e 'MOODLE_LOCKCONFIG_REFS=[{"env":"MOODLE_CFGSECRET_0"}]' "$LOAD $REQ"
refuses "a core setting config.php already defines is refused, not overridden" 'core/disableupdateautodeploy is already defined in config.php' \
  -e 'MOODLE_LOCKCONFIG_VALUES={"core":{"disableupdateautodeploy":"0"}}' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD \$CFG->disableupdateautodeploy = true; $REQ"
refuses "a plugin setting config.php already forces is refused, not overridden" 'mod_x/a is already defined in config.php' \
  -e 'MOODLE_LOCKCONFIG_VALUES={"mod_x":{"a":"b"}}' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD \$CFG->forced_plugin_settings = ['mod_x' => ['a' => 'c']]; $REQ"
refuses "loading after lib/setup.php fails the request" 'loaded after lib/setup.php' \
  -e 'MOODLE_LOCKCONFIG_VALUES={}' -e 'MOODLE_LOCKCONFIG_REFS=[]' "$LOAD \$CFG->config_php_settings = []; $REQ"
out=$(docker run --rm --user 65534:65534 --entrypoint php "$IMAGE" -r "$LOAD $GUARD
echo 'served';" 2>&1); [ "$out" = served ]
check "the config.php line is inert in a pod without the lock, with no loader mounted" $?
out=$(docker run --rm --user 65534:65534 --entrypoint sh -v "$CHART/files/lock_config.php":/opt/sei/custom-scripts/lock_config.php:ro "$IMAGE" \
  -c 'touch /tmp/.moodle-lockconfig; php -r "$0" 2>&1; echo "rc=$?"' "$LOAD $GUARD
echo 'served';")
grep -q 'MOODLE_LOCKCONFIG_VALUES is not set' <<<"$out" && ! grep -q '^served$\|^rc=0$' <<<"$out"
check "in a container the boot marked as locked, the line fails a process that lost the environment" $?

# set_configs writes the database from the inputs the lock forces: with the lock's variables set it
# takes them over the mounted files, which a rollout refreshes under an old pod; without, the files.
mkdir -p "$WORK/se/lib" "$WORK/se/course"
cat > "$WORK/se/config.php" <<'PHP'
<?php
$CFG = new stdClass(); $CFG->libdir = '/w/se/lib'; $CFG->dirroot = '/w/se';
PHP
cat > "$WORK/se/lib/clilib.php" <<'PHP'
<?php
function cli_get_params($o) { global $argv; foreach (array_slice($argv, 1) as $a) { if (preg_match('/^--([^=]+)=(.*)$/', $a, $m)) { $o[$m[1]] = $m[2]; } } return [$o, []]; }
function cli_error($m) { fwrite(STDERR, "$m\n"); exit(1); }
function set_config($name, $value, $plugin = null) { echo 'SET ' . ($plugin ?? 'core') . "/$name=$value\n"; }
PHP
: > "$WORK/se/course/lib.php"
echo '{"core":{"forcelogin":"0"}}' > "$WORK/se/plain.json"
echo '[{"env":"OLD_VAR","plugin":"core","name":"smtppass","secret":"old"}]' > "$WORK/se/refs.json"
setcfg() { # docker -e args... -> the set_config calls, sorted
  docker run --rm --user 65534:65534 -e OLD_VAR=oldpw -e NEW_VAR=newpw "$@" -v "$WORK":/w:ro \
    -v "$WORK/se/config.php":/var/www/html/config.php:ro -v "$CHART/files/setup_environment.php":/s.php:ro \
    --entrypoint sh "$IMAGE" -c 'php /s.php --step=set_configs --file=/w/se/plain.json --secretsfile=/w/se/refs.json 2>&1; echo "rc=$?"' |
    grep '^SET \|^rc=' | LC_ALL=C sort
}
out=$(setcfg -e 'MOODLE_LOCKCONFIG_VALUES={"core":{"forcelogin":"1"},"mod_x":{"a":true}}' \
  -e 'MOODLE_LOCKCONFIG_REFS=[{"env":"NEW_VAR","plugin":"core","name":"smtppass","secret":"new"}]')
[ "$out" = "$(printf 'SET core/forcelogin=1\nSET core/smtppass=newpw\nSET mod_x/a=1\nrc=0')" ]
check "with the lock, set_configs writes the pinned values and references, not the mounted files" $?
out=$(setcfg)
[ "$out" = "$(printf 'SET core/forcelogin=0\nSET core/smtppass=oldpw\nrc=0')" ]
check "without the lock, set_configs writes the mounted files as before" $?

# A marker on a /tmp that outlives the container must not carry over: the boot clears it before
# any lock check, so only this boot's POST preflight can mark the container.
pre=$(helm template t "$CHART" -f "$CHART/ci/default-values.yaml" --set moodle.lockConfig=true --set moodle.config.core.forcelogin=1 |
  python3 -c "
import yaml,sys
d=[x for x in yaml.safe_load_all(sys.stdin) if x and x.get('kind')=='Deployment'][0]
c=[c for c in d['spec']['template']['spec']['containers'] if c['name']=='moodle'][0]
print([e['value'] for e in c['env'] if e['name']=='PRE_CONFIGURE_COMMANDS'][0])")
printf '%s\n' "$pre" | grep -m1 -B0 'moodle-lockconfig' > "$WORK/marker.sh"
out=$(docker run --rm --user 65534:65534 --entrypoint sh -v "$WORK":/w:ro "$IMAGE" -c 'touch /tmp/.moodle-lockconfig && sh /w/marker.sh && test ! -e /tmp/.moodle-lockconfig && echo cleared' 2>&1)
[ "$out" = cleared ] && [ "$(printf '%s\n' "$pre" | grep -n 'moodle-lockconfig\|MOODLE_LOCKCONFIG_PREFLIGHT' | head -1 | grep -c 'rm -f')" = 1 ]
check "the boot clears a marker left by an earlier container before any lock check" $?

exit $fail
