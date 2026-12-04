#!/usr/bin/env bash
set -euo pipefail

# cleanup.sh counted ~/.Trash and old ~/Downloads files with `find | wc -l`
# under `set -euo pipefail`. When the directory could not be listed — macOS
# denies ~/.Trash to a terminal without Full Disk Access — find failed, the
# assignment failed with it, and the script exited 1 with no message. From the
# menu, option 1 closed the whole tool.
#
# The fix skips an unreadable directory with a warning and exit 0. These checks
# pin that, and that nothing inside the directory is touched. A fake HOME with
# mode 000 directories stands in for the TCC denial; root ignores mode bits, so
# the check skips there instead of passing vacuously.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/tools/scripts/cleanup.sh"

echo "SMOKE: cleanup unreadable directories"

if [[ "$(id -u)" -eq 0 ]]; then
  echo "SKIP: running as root, mode 000 does not deny reads"
  exit 0
fi

fake_home="$(mktemp -d)"
cleanup_fake_home() {
  chmod -R u+rwx "$fake_home" 2>/dev/null || true
  rm -rf "$fake_home"
}
trap cleanup_fake_home EXIT

mkdir -p "$fake_home/.Trash" "$fake_home/Downloads"
touch "$fake_home/.Trash/keep-me"
touch -t 202001010000 "$fake_home/Downloads/old-file"
chmod 000 "$fake_home/.Trash" "$fake_home/Downloads"

run_cleanup() {
  printf 'y\n' | HOME="$fake_home" MACOS_SCRIPTS_HOME="$ROOT" NO_COLOR=1 \
    bash "$SCRIPT" "$1" 2>&1
}

echo "[1/2] trash: unreadable ~/.Trash warns and exits 0"
out="$(run_cleanup trash)" || { echo "FAIL: trash exited non-zero"; echo "$out"; exit 1; }
grep -q "Cannot read" <<<"$out" || { echo "FAIL: no warning for trash"; echo "$out"; exit 1; }
chmod u+rwx "$fake_home/.Trash"
test -e "$fake_home/.Trash/keep-me" || { echo "FAIL: trash contents were removed"; exit 1; }

echo "[2/2] downloads: unreadable ~/Downloads warns and exits 0"
out="$(run_cleanup downloads)" || { echo "FAIL: downloads exited non-zero"; echo "$out"; exit 1; }
grep -q "Cannot read" <<<"$out" || { echo "FAIL: no warning for downloads"; echo "$out"; exit 1; }
chmod u+rwx "$fake_home/Downloads"
test -e "$fake_home/Downloads/old-file" || { echo "FAIL: downloads contents were removed"; exit 1; }

echo "PASS: cleanup unreadable directories"
