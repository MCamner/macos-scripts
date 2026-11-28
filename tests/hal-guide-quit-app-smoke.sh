#!/usr/bin/env bash
set -euo pipefail

# The HAL apps menu (`mqlaunch apps`, `a` on the main menu) could open its six
# apps but not close them. It now marks the ones that run and quits one with
# q<N> or "quit <app>", after the same y/N as every other guide action.
#
# pgrep and osascript are stubs: Safari and Spotify "run", and osascript only
# logs what it was asked to do, so nothing on this machine is quit.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "SMOKE: HAL guide quits running apps"

run_dir="$(mktemp -d)"
trap 'rm -rf "$run_dir"' EXIT

stubs="$run_dir/stubs"
mkdir -p "$stubs" "$run_dir/home"
cat >"$stubs/pgrep" <<'EOF'
#!/usr/bin/env bash
name="${*: -1}"
[[ "$name" == "Safari" || "$name" == "Spotify" ]]
EOF
cat >"$stubs/osascript" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$run_dir/osascript.log"
EOF
chmod +x "$stubs/pgrep" "$stubs/osascript"

# hal <stdin> <args>...
hal() {
  local input="$1"; shift
  rm -f "$run_dir/osascript.log"
  printf '%s' "$input" | env -i HOME="$run_dir/home" PATH="$stubs:$PATH" MACOS_SCRIPTS_HOME="$ROOT" \
    bash "$ROOT/tools/scripts/hal-terminal-guide.sh" "$@" 2>&1 || true
}
osa_log() { cat "$run_dir/osascript.log" 2>/dev/null || true; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

echo "[1/5] the menu marks running apps and names the quit keys"
out="$(hal $'q\n' menu)"
grep -q "2. Safari (running)" <<<"$out" || fail "Safari not marked: $out"
grep -q "4. Spotify (running)" <<<"$out" || fail "Spotify not marked: $out"
! grep -q "Xcode (running)" <<<"$out" || fail "Xcode marked although stopped"
grep -q "q2-q6" <<<"$out" || fail "quit keys not shown: $out"
echo "  ok"

echo "[2/5] q4 quits Spotify after y"
out="$(hal $'y\n' ask q4)"
[[ "$(osa_log)" == '-e tell application "Spotify" to quit' ]] || fail "no quit sent: $(osa_log) / $out"
echo "  ok"

echo "[3/5] 'stäng av safari' quits Safari; N cancels"
hal $'y\n' ask "stäng av safari" >/dev/null
[[ "$(osa_log)" == '-e tell application "Safari" to quit' ]] || fail "Swedish phrase ignored: $(osa_log)"
out="$(hal $'n\n' ask "quit spotify")"
[[ -z "$(osa_log)" ]] || fail "quit sent although cancelled: $(osa_log)"
grep -q "Cancelled." <<<"$out" || fail "no cancel message: $out"
echo "  ok"

echo "[4/5] a stopped app is not asked to quit (that would launch it)"
out="$(hal $'y\n' ask q5)"
[[ -z "$(osa_log)" ]] || fail "osascript called for a stopped app: $(osa_log)"
grep -q "Xcode is not running" <<<"$out" || fail "no not-running message: $out"
echo "  ok"

echo "[5/5] Finder is not quit; 13 restarts it"
out="$(hal $'y\n' ask q1)"
[[ -z "$(osa_log)" ]] || fail "Finder was asked to quit: $(osa_log)"
grep -q "13" <<<"$out" || fail "no pointer to 13: $out"
echo "  ok"

echo "OK: HAL guide quits running apps"
