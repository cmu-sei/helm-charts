#!/usr/bin/env bash
# Runs files/place_plugins.php on the real Moodle image under Docker, with no network, against a
# minimal fake Moodle tree (version.php with $branch, lib/components.json) and small plugin zips,
# and checks plugins declared with a local path: placement, the content-hash rule, the version
# pin, a bad archive, a missing file with and without the plugin cache, and that an entry
# without path still takes its old branch. Needs docker and python3; lint-charts.sh runs it, and
# it skips without docker.
set -u
CHART="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${IMAGE:-erseco/alpine-moodle:v5.2.4}"
command -v docker >/dev/null && docker info >/dev/null 2>&1 || { echo "skip: docker is not available"; exit 0; }
command -v python3 >/dev/null || { echo "skip: python3 is not available to build the test archives"; exit 0; }
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
fail=0
check() { if [ "$2" -eq 0 ]; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

fresh() { # an empty fake Moodle 5.2 tree and plugin cache
  rm -rf "$WORK/tree" "$WORK/cache"; mkdir -p "$WORK/tree/lib" "$WORK/tree/mod" "$WORK/cache"
  printf '%s\n' '<?php' '$version = 2025100600.04;' "\$branch = '502';" > "$WORK/tree/version.php"
  echo '{"plugintypes":{"mod":"mod","local":"local"}}' > "$WORK/tree/lib/components.json"
}
mkzip() { # zip file, declared component, version, marker text -> a plugin archive with one top-level directory
  python3 - "$@" <<'PY'
import sys, zipfile
out, component, version, text = sys.argv[1:5]
short = component.split('_', 1)[1]
with zipfile.ZipFile(out, 'w') as z:
    z.writestr(f'{short}/version.php', "<?php\ndefined('MOODLE_INTERNAL') || die();\n"
               f"$plugin->component = '{component}';\n$plugin->version = {version};\n")
    z.writestr(f'{short}/content.txt', text + '\n')
PY
}
place() { # plugins.json text -> the script's output, then rc=
  printf '%s\n' "$1" > "$WORK/plugins.json"
  docker run --rm --network none --user "$(id -u):$(id -g)" -v "$WORK":/w \
    -v "$CHART/files/place_plugins.php":/p.php:ro --entrypoint sh "$IMAGE" \
    -c 'php /p.php --root=/w/tree --file=/w/plugins.json --cache=/w/cache 2>&1; echo "rc=$?"'
}
marker() { cat "$WORK/tree/mod/example/.moodle-plugin-source" 2>/dev/null; }
sha() { sha256sum "$1" | cut -d' ' -f1; }
content() { cat "$WORK/tree/mod/example/content.txt" 2>/dev/null; }
EX='[{"name":"mod_example","path":"/w/src/mod_example.zip"}]'
mkdir -p "$WORK/src"

fresh; mkzip "$WORK/src/mod_example.zip" mod_example 2026010100 first
out=$(place "$EX")
grep -q '^rc=0$' <<<"$out" && [ "$(content)" = first ] \
  && grep -qF "mod_example <- /w/src/mod_example.zip (sha256 $(sha "$WORK/src/mod_example.zip" | cut -c1-12))" <<<"$out" \
  && python3 -c "import json,sys; m=json.loads(sys.argv[1]); sys.exit(not (m['path']=='/w/src/mod_example.zip' and m['sha256']==sys.argv[2] and m['version']=='2026010100'))" "$(marker)" "$(sha "$WORK/src/mod_example.zip")"
check "a plugin from path is placed, and its marker records the path and sha256" $?

out=$(place "$EX"); grep -q '^rc=0$' <<<"$out" && grep -q 'mod_example already on disk from /w/src/mod_example.zip' <<<"$out"
check "a second run with the same file skips" $?

mkzip "$WORK/src/mod_example.zip" mod_example 2026010100 second
out=$(place "$EX"); grep -q '^rc=0$' <<<"$out" && [ "$(content)" = second ] && grep -q 'mod_example <- /w/src' <<<"$out"
check "a file whose content changed at the same version replaces the tree" $?

fresh; out=$(place '[{"name":"mod_example","path":"/w/src/mod_example.zip","version":"2026010100"}]')
grep -q '^rc=0$' <<<"$out" && [ "$(content)" = second ]
check "a declared version the archive matches is placed" $?
fresh; out=$(place '[{"name":"mod_example","path":"/w/src/mod_example.zip","version":"2026020200"}]')
grep -q '^rc=1$' <<<"$out" && grep -q 'declares version 2026020200 and the archive is 2026010100' <<<"$out"
check "a declared version the archive does not match fails" $?
fresh; mkzip "$WORK/src/pin.zip" mod_example 2026010100 pinned
place '[{"name":"mod_example","path":"/w/src/pin.zip","version":"2026010100"}]' >/dev/null; before=$(marker)
python3 -c "import json,sys; m=json.loads(sys.argv[1]); sys.exit(not (m['path']=='/w/src/pin.zip' and m['version']=='2026010100' and m['sha256']==sys.argv[2]))" "$before" "$(sha "$WORK/src/pin.zip")"
check "a pinned path plugin records its path, version and sha256 before the mismatch below" $?
mkzip "$WORK/src/pin.zip" mod_example 2026020200 newer
out=$(place '[{"name":"mod_example","path":"/w/src/pin.zip","version":"2026010100"}]')
grep -q '^rc=1$' <<<"$out" && grep -q 'declares version 2026010100 and the archive is 2026020200' <<<"$out" \
  && [ "$(content)" = pinned ] && [ "$(marker)" = "$before" ]
check "an archive that fails its version pin leaves the working tree and its marker in place" $?

fresh; mkzip "$WORK/src/other.zip" mod_other 2026010100 x
out=$(place '[{"name":"mod_example","path":"/w/src/other.zip","optional":true}]')
grep -q '^rc=1$' <<<"$out" && grep -q "the archive declares component 'mod_other'" <<<"$out"
check "an archive declaring another component fails, even with optional: true" $?

fresh; out=$(place '[{"name":"mod_example","path":"/w/src/missing.zip"}]')
grep -q '^rc=1$' <<<"$out" && grep -q '/w/src/missing.zip does not exist or is not a readable file, and there is no cached copy' <<<"$out"
check "a missing file with nothing cached fails, naming the path" $?
fresh; out=$(place '[{"name":"mod_example","path":"/w/src/missing.zip","optional":true}]')
grep -q '^rc=0$' <<<"$out" && [ ! -d "$WORK/tree/mod/example" ] && [ "$(cat "$WORK/tree/.chart-plugins-skipped.json")" = '["mod_example"]' ]
check "a missing optional file is skipped and listed as skipped" $?

fresh; cp "$WORK/src/mod_example.zip" "$WORK/src/gone.zip"
place '[{"name":"mod_example","path":"/w/src/gone.zip"}]' >/dev/null
rm -rf "$WORK/tree/mod/example" "$WORK/src/gone.zip"
out=$(place '[{"name":"mod_example","path":"/w/src/gone.zip"}]')
grep -q '^rc=0$' <<<"$out" && grep -q 'placing the cached copy' <<<"$out" && [ "$(content)" = second ]
check "a missing file whose archive an earlier run cached is placed from the cache" $?

fresh; cp "$WORK/src/mod_example.zip" "$WORK/src/old.zip"
place '[{"name":"mod_example","path":"/w/src/old.zip"}]' >/dev/null
mv "$WORK/src/old.zip" "$WORK/src/moved.zip"
out=$(place '[{"name":"mod_example","path":"/w/src/moved.zip"}]')
grep -q '^rc=0$' <<<"$out" && grep -q 'mod_example <- /w/src/moved.zip' <<<"$out" && grep -qF '"path":"\/w\/src\/moved.zip"' <<<"$(marker)"
check "an unchanged file moved to another path is placed again, and its marker records the new path" $?
rm "$WORK/src/moved.zip"; rm -rf "$WORK/tree/mod/example"
out=$(place '[{"name":"mod_example","path":"/w/src/moved.zip"}]')
grep -q '^rc=0$' <<<"$out" && grep -q 'placing the cached copy' <<<"$out" && [ "$(content)" = second ]
check "after the move, the cache covers the new path" $?

# Two builds cached from one path: with the file gone, the newest intact one comes back, ordered by
# a stored time finer than a second, and a damaged newest one is passed over for the next.
CP='[{"name":"mod_example","path":"/w/src/c.zip"}]'
fresh; mkzip "$WORK/src/c.zip" mod_example 2026010100 one; s1=$(sha "$WORK/src/c.zip"); place "$CP" >/dev/null
mkzip "$WORK/src/c.zip" mod_example 2026010100 two; s2=$(sha "$WORK/src/c.zip"); place "$CP" >/dev/null
python3 - "$WORK/cache" <<'PY'
import glob, json, sys
stored = [json.load(open(f))['stored'] for f in glob.glob(sys.argv[1] + '/*.json')]
# A write can land on a whole second, so one fractional time of the two is enough.
sys.exit(not (len(stored) == 2 and any(isinstance(t, float) and t != int(t) for t in stored)))
PY
check "the cache records when it stored an archive to a fraction of a second" $?
stored() { # sha, stored time -> sets it on the cache entry holding that archive; prints the entry's zip
  python3 - "$WORK/cache" "$1" "$2" <<'PY'
import glob, json, sys
for f in glob.glob(sys.argv[1] + '/*.json'):
    m = json.load(open(f))
    if m.get('sha256') == sys.argv[2]:
        m['stored'] = float(sys.argv[3]); json.dump(m, open(f, 'w')); print(f[:-5] + '.zip')
PY
}
gone() { rm -f "$WORK/src/c.zip"; rm -rf "$WORK/tree/mod/example"; place "$CP"; }
stored "$s1" 5000.7 >/dev/null; stored "$s2" 5000.2 >/dev/null; out=$(gone)
grep -q '^rc=0$' <<<"$out" && [ "$(content)" = one ]; r1=$?
stored "$s1" 6000.2 >/dev/null; stored "$s2" 6000.7 >/dev/null; out=$(gone)
grep -q '^rc=0$' <<<"$out" && [ "$(content)" = two ] && [ $r1 -eq 0 ]
check "with the file gone, the cache restores the archive stored last, within the same second" $?
z2=$(stored "$s2" 7000.9); printf 'damage' >> "$z2"; stored "$s1" 7000.1 >/dev/null; out=$(gone)
grep -q '^rc=0$' <<<"$out" && grep -q 'does not match its checksum' <<<"$out" && [ "$(content)" = one ]
check "a damaged newest cached archive is passed over for the one before it" $?

fresh; cp "$WORK/src/mod_example.zip" "$WORK/src/gone.zip"
place '[{"name":"mod_example","path":"/w/src/gone.zip"}]' >/dev/null
rm -rf "$WORK/cache"/* "$WORK/src/gone.zip"
out=$(place '[{"name":"mod_example","path":"/w/src/gone.zip"}]')
grep -q '^rc=1$' <<<"$out" && ! grep -q 'keeping version' <<<"$out"
check "a path entry without a version never floats: a missing file does not keep the tree on disk" $?

fresh; place "$EX" >/dev/null; out=$(place '[{"name":"mod_example"}]')
grep -q '^rc=1$' <<<"$out" && ! grep -q 'keeping version' <<<"$out"
check "a tree placed from a path does not satisfy a floating entry when the plugins directory is down" $?
grep -q 'the tree on disk was placed from /w/src/mod_example.zip' <<<"$out"; check "  ...and says the tree on disk came from a path it no longer names" $?
fresh; place "$EX" >/dev/null; out=$(place '[{"name":"mod_example","optional":true}]')
grep -q '^rc=1$' <<<"$out" && grep -q 'the tree on disk was placed from /w/src/mod_example.zip' <<<"$out" \
  && [ "$(content)" = second ] && ! grep -q 'skipped this boot' <<<"$out"
check "an optional entry that no longer names a path stops the boot, rather than skip and leave the local build running" $?

# A url entry whose archive is cached is restored over a local build when the url is down, as before.
UE='[{"name":"mod_example","url":"https://example.org/mod_example.zip","version":"2026010100"}]'
fresh; mkzip "$WORK/src/url.zip" mod_example 2026010100 fromurl
ukey=$(docker run --rm --network none --entrypoint php "$IMAGE" -r 'echo "mod_example-" . substr(hash("sha256", json_encode([$argv[1], $argv[2], ""])), 0, 16);' https://example.org/mod_example.zip 2026010100)
cp "$WORK/src/url.zip" "$WORK/cache/$ukey.zip"
printf '{"component":"mod_example","url":"https://example.org/mod_example.zip","version":"2026010100","sha256":"%s","stored":1000.5}\n' "$(sha "$WORK/src/url.zip")" > "$WORK/cache/$ukey.json"
place "$EX" >/dev/null; [ "$(content)" = second ]; r=$?
out=$(place "$UE")
grep -q '^rc=0$' <<<"$out" && grep -q 'placing the cached copy' <<<"$out" && [ "$(content)" = fromurl ] && [ $r -eq 0 ]
check "a url entry, after a path, is restored from its own cached archive over the local build while the url is down" $?

# A local build whose version.php the installer cannot parse is still known by its marker.
fresh; mkzip "$WORK/src/odd.zip" mod_example "(int) '2026010100'" odd
place '[{"name":"mod_example","path":"/w/src/odd.zip"}]' >/dev/null; out=$(place '[{"name":"mod_example","optional":true}]')
grep -q '^rc=1$' <<<"$out" && grep -q 'the tree on disk was placed from /w/src/odd.zip' <<<"$out" && [ "$(content)" = odd ]
check "a local build with a version the installer cannot parse still stops an optional entry that no longer names its path" $?

fresh; out=$(place '[{"name":"mod_example","path":""}]')
grep -q '^rc=1$' <<<"$out" && grep -q 'path is set but empty' <<<"$out" && ! grep -q 'pluginfo' <<<"$out"
check "an empty path fails instead of falling through to the plugins directory" $?
fresh; out=$(place '[{"name":"mod_example","path":"/w/src/mod_example.zip","url":"https://example.org/x.zip"}]')
grep -q '^rc=1$' <<<"$out" && grep -q 'path and url are both set' <<<"$out"
check "path and url together fail" $?
out=$(place '[{"name":"mod_example","path":"src/mod_example.zip"}]')
grep -q '^rc=1$' <<<"$out" && grep -q "path 'src/mod_example.zip' is not an absolute path" <<<"$out"
check "a relative path fails" $?

fresh; mkdir -p "$WORK/tree/mod/example"
printf '%s\n' '<?php' "\$plugin->component = 'mod_example';" '$plugin->version = 2026010100;' > "$WORK/tree/mod/example/version.php"
echo url > "$WORK/tree/mod/example/content.txt"
echo '{"url":"https://example.org/mod_example.zip","version":"2026010100"}' > "$WORK/tree/mod/example/.moodle-plugin-source"
out=$(place '[{"name":"mod_example","path":"/w/src/mod_example.zip","version":"2026010100"}]')
grep -q '^rc=0$' <<<"$out" && [ "$(content)" = second ]
check "a tree placed from a url, now declared with path, is replaced" $?

# Entries without path behave as before: an old-format marker still satisfies its pin, and a
# path-placed tree does not satisfy a pin that names no path.
echo '{"url":"","version":"2026010100"}' > "$WORK/tree/mod/example/.moodle-plugin-source"
out=$(place '[{"name":"mod_example","version":"2026010100"}]')
grep -q '^rc=0$' <<<"$out" && grep -q 'mod_example already on disk at 2026010100, skipping' <<<"$out"
check "an old-format marker still satisfies a version pin without path" $?
place "$EX" >/dev/null
out=$(place '[{"name":"mod_example","version":"2026010100"}]')
grep -q 'is on disk at 2026010100 but its source changed, replacing' <<<"$out" && grep -q 'pluginfo.php?plugin=mod_example%402026010100' <<<"$out"
check "a tree placed from a path does not satisfy a pin without path" $?
fresh; out=$(place '[{"name":"mod_example"}]')
grep -q '^rc=1$' <<<"$out" && grep -q 'pluginfo.php?plugin=mod_example&branch=5.2&minversion=0' <<<"$out"
check "an entry without url or path still floats on the plugins directory" $?

exit $fail
