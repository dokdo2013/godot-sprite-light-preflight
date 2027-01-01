#!/usr/bin/env bash
# Runs the headless CLI over tests/fixtures and asserts the reported codes per fixture.
# Usage: tests/run_tests.sh /path/to/godot
set -u
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAILED=0

run_case() {
  local file="$1" expected="$2" expected_exit="$3"
  local out
  out=$(mktemp)
  "$GODOT" --headless --path "$ROOT" \
    --script res://addons/sprite_light_preflight/cli.gd -- \
    "res://tests/fixtures/$file" --format json --out "$out" >/dev/null 2>&1
  local ec=$?
  true
  local codes
  codes=$(python3 - "$out" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(','.join(sorted(x['code'] for x in d['issues'])))
PY
)
  local ok_and="yes"
  [ "$ec" != "$expected_exit" ] && ok_and="no"
  [ "$codes" != "$expected" ] && ok_and="no"
  if [ "$ok_and" = "yes" ]; then
    echo "PASS $file ($codes, exit $ec)"
  else
    echo "FAIL $file: codes=[$codes] exit=$ec (expected [$expected] exit=$expected_exit)"
    FAILED=1
  fi
  rm -f "$out"
}

run_case bad_atlas_canvas.tscn "canvas_atlas_region_ignored,canvas_layer_size_mismatch" 1
run_case bad_size_mismatch.tscn "canvas_layer_size_mismatch" 1
run_case bad_region_bounds.tscn "atlas_region_out_of_bounds" 1
run_case good_scene.tscn "" 0
run_case good_atlas_masked.tscn "canvas_atlas_region_ignored_masked" 0

# whole-directory scan
out=$(mktemp)
"$GODOT" --headless --path "$ROOT" --script res://addons/sprite_light_preflight/cli.gd -- res://tests/fixtures --format json --out "$out" >/dev/null 2>&1
codes=$(python3 - "$out" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(d['summary']['files_scanned'], d['summary']['errors'], d['summary']['infos'])
PY
)
[ "$codes" = "5 4 1" ] && echo "PASS directory scan ($codes)" || { echo "FAIL directory scan: $codes"; FAILED=1; }
rm -f "$out"

exit $FAILED
