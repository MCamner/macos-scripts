#!/usr/bin/env bash
set -euo pipefail

# Two env-snap defects, both invisible where Homebrew bash 5 is first on PATH:
#
# - main was called as `main "${1:-}"`, so `env-snap view <file>`,
#   `env-snap diff <a> <b>` and `env-snap capture <label>` lost every argument
#   after the subcommand: view and diff reported "File not found: ", and capture
#   always wrote the default label.
# - pick_snap filled its list with mapfile, which is bash 4. /bin/bash on macOS
#   is 3.2, so menu options 3 and 4 died with "mapfile: command not found" for
#   anyone whose `bash` is the system one.
#
# The picker is exercised under every bash this machine has, /bin/bash included,
# by sourcing the functions without the trailing main call.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/tools/scripts/env-snap.sh"

echo "SMOKE: env-snap"

fail() { echo "FAIL: $*" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
snap_dir="$work/.local/share/mq-env-snap"
mkdir -p "$snap_dir"
printf '# label: older\nA=1\n' > "$snap_dir/older_20250101_000000.env"
printf '# label: newer\nA=2\n' > "$snap_dir/newer_20250102_000000.env"
touch -t 202501010000 "$snap_dir/older_20250101_000000.env"
touch -t 202501020000 "$snap_dir/newer_20250102_000000.env"

run() {
  HOME="$work" MACOS_SCRIPTS_HOME="$ROOT" NO_COLOR=1 bash "$SCRIPT" "$@" </dev/null 2>&1
}

echo "[1/4] view receives its file argument"
out="$(run view "$snap_dir/older_20250101_000000.env")" \
  || fail "view exited non-zero: $out"
grep -q '=== older_20250101_000000.env ===' <<<"$out" || fail "view did not show the file: $out"
grep -q 'A=1' <<<"$out" || fail "view did not print the contents: $out"

echo "[2/4] diff receives both file arguments"
out="$(run diff "$snap_dir/older_20250101_000000.env" "$snap_dir/newer_20250102_000000.env")" \
  || fail "diff exited non-zero: $out"
grep -q '\[DIFF\] older_20250101_000000.env vs newer_20250102_000000.env' <<<"$out" \
  || fail "diff did not compare the two files: $out"

echo "[3/4] capture receives its label and writes every section"
# `ps | sort | head -10` under pipefail killed capture with SIGPIPE (141) as
# soon as head closed the pipe: DISK, NETWORK and GIT were never written.
run capture smoke-label >/dev/null || fail "capture exited non-zero ($?)"
captured="$(compgen -G "$snap_dir/smoke-label_*.env" || true)"
[[ -n "$captured" ]] || fail "capture ignored the label"
for section in PATH 'ENV VARS' SHELL 'TOP PROCESSES' DISK NETWORK GIT; do
  grep -q "^## $section" "$captured" || fail "snapshot is missing ## $section"
done

echo "[4/4] the snapshot picker works under every bash present, /bin/bash included"
# Everything but the final `main` line, written to a file: `source <(...)` is
# unreliable on bash 3.2.
sed '/^main "/d' "$SCRIPT" > "$work/env-snap-functions.sh"
shells=("$(command -v bash)")
[[ -x /bin/bash && "$(command -v bash)" != /bin/bash ]] && shells+=(/bin/bash)
for sh in "${shells[@]}"; do
  picked="$(HOME="$work" MACOS_SCRIPTS_HOME="$ROOT" NO_COLOR=1 "$sh" -c '
    set -euo pipefail
    source "$1"
    PICKED_SNAP=""
    pick_snap "Pick" >/dev/null 2>&1
    printf "%s" "$PICKED_SNAP"
  ' _ "$work/env-snap-functions.sh" <<<"2" 2>&1)" \
    || fail "pick_snap failed under $sh ($("$sh" -c 'echo $BASH_VERSION')): $picked"
  # ls -t lists newest first: the capture from step 3, then newer, then older.
  [[ "$picked" == "$snap_dir/newer_20250102_000000.env" ]] \
    || fail "pick_snap under $sh picked '$picked'"
  echo "  ok: $sh ($("$sh" -c 'echo $BASH_VERSION'))"
done

echo "PASS: env-snap"
