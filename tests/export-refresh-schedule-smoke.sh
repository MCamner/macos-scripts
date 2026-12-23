#!/usr/bin/env bash
set -euo pipefail

# The export-refresh LaunchAgent installer, against a fake launchctl and a fake
# mq-agent so the real launchd and the real mqobsidian exports are never touched.
# Runs under /bin/bash (3.2) as well as any newer bash on PATH.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/automation/export-refresh/export-refresh-schedule.sh"

echo "SMOKE: export-refresh schedule"

# plutil, BSD stat and launchd exist only on macOS; CI runs on Linux.
if [ "$(uname -s)" != "Darwin" ] || ! command -v plutil >/dev/null 2>&1; then
  echo "SKIP: export-refresh schedule needs macOS (plutil, launchd)"
  exit 0
fi

fail() { echo "FAIL: $*" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
agents="$work/LaunchAgents"
logs="$work/Logs"
agent_repo="$work/mq-agent"
vault="$work/vault"
mkdir -p "$agent_repo/.venv/bin" "$work/bin" "$vault/exports"
echo '{}' >"$vault/exports/index.json"
calls="$work/calls.log"
: >"$calls"

# Fake mq-agent: records its arguments; can be told to fail the refresh.
cat >"$agent_repo/.venv/bin/mq-agent" <<EOF
#!/bin/sh
echo "mq-agent \$*" >>"$calls"
if [ "\$1 \$2 \$3" = "obsidian exports refresh" ] && [ -f "$work/fail-refresh" ]; then
  exit 1
fi
exit 0
EOF
chmod +x "$agent_repo/.venv/bin/mq-agent"

# Fake launchctl: a marker file stands for "loaded", another for the persistent
# "disabled" override that launchd keeps across logins.
cat >"$work/bin/launchctl" <<EOF
#!/bin/sh
echo "launchctl \$*" >>"$calls"
case "\$1" in
  bootstrap)
    [ -f "$work/fail-bootstrap" ] && exit 5
    [ -f "$work/disabled" ] && { echo "Bootstrap failed: 5: Input/output error" >&2; exit 5; }
    touch "$work/loaded"; exit 0 ;;
  disable) touch "$work/disabled"; exit 0 ;;
  enable) rm -f "$work/disabled"; exit 0 ;;
  bootout)
    [ -f "$work/loaded" ] || { echo "Boot-out failed: 3: No such process" >&2; exit 3; }
    rm -f "$work/loaded"; exit 0 ;;
  print)
    [ -f "$work/loaded" ] && { echo "state = waiting"; exit 0; }
    exit 113 ;;
esac
exit 0
EOF
chmod +x "$work/bin/launchctl"

shells="/bin/bash"
newer="$(command -v bash)"
[ "$newer" != "/bin/bash" ] && shells="$shells $newer"

plist="$agents/se.mq.export-refresh.plist"

for shell in $shells; do
  rm -rf "$agents" "$logs" "$work/loaded" "$work/disabled" "$work"/fail-*
  : >"$calls"

  run() {
    HOME="$work" MQ_AGENT_BIN="$agent_repo" MQ_LAUNCH_AGENTS_DIR="$agents" \
      MQ_EXPORT_REFRESH_LOG_DIR="$logs" MQ_LAUNCHCTL="$work/bin/launchctl" \
      MQ_OBSIDIAN_DIR="$vault" NO_COLOR=1 \
      "$shell" "$SCRIPT" "$@" </dev/null 2>&1
  }

  # What launchd does at the next login: load every plist that is not disabled.
  login() {
    [ -f "$plist" ] && [ ! -f "$work/disabled" ] && touch "$work/loaded"
    return 0
  }

  echo "[$shell 1/12] status before install is read-only and says not installed"
  out="$(run status)" || fail "status exited non-zero: $out"
  grep -q "not installed" <<<"$out" || fail "status did not say not installed: $out"
  grep -q "mq-agent obsidian exports status" "$calls" || fail "status did not ask mq-agent"
  grep -q "bootstrap\|refresh" "$calls" && fail "status changed something: $(cat "$calls")"
  [ -e "$plist" ] && fail "status wrote a plist"

  echo "[$shell 2/12] install rejects intervals outside 1-12 hours without writing"
  for bad in 600 86400 abc; do
    if out="$(run install --interval "$bad")"; then fail "accepted interval $bad"; fi
  done
  [ -e "$plist" ] && fail "plist written for a rejected interval"

  echo "[$shell 3/12] install writes a valid plist that refreshes and loads it"
  : >"$calls"
  out="$(run install)" || fail "install failed: $out"
  plutil -lint "$plist" >/dev/null || fail "plist does not lint"
  [ "$(plutil -extract Label raw "$plist")" = "se.mq.export-refresh" ] || fail "label"
  [ "$(plutil -extract StartInterval raw "$plist")" = "21600" ] || fail "default interval"
  [ "$(plutil -extract RunAtLoad raw "$plist")" = "true" ] || fail "RunAtLoad must be true"
  [ "$(plutil -extract ProgramArguments.0 raw "$plist")" = "$agent_repo/.venv/bin/mq-agent" ] \
    || fail "program path"
  args="$(for i in 1 2 3 4; do plutil -extract "ProgramArguments.$i" raw "$plist"; done | tr '\n' ' ')"
  [ "$args" = "obsidian exports refresh --confirm " ] || fail "arguments: $args"
  [ "$(plutil -extract StandardOutPath raw "$plist")" = "$logs/export-refresh.log" ] || fail "stdout"
  [ "$(plutil -extract StandardErrorPath raw "$plist")" = "$logs/export-refresh.log" ] || fail "stderr"
  [ "$(plutil -extract EnvironmentVariables.MQ_OBSIDIAN_DIR raw "$plist")" = "$vault" ] \
    || fail "vault not passed to the job"
  case "$(stat -f '%Lp' "$plist")" in 600|644) ;; *) fail "plist mode";; esac
  grep -q "bootstrap gui/$(id -u) $plist" "$calls" || fail "bootstrap target"
  grep -q "mq-agent obsidian exports refresh" "$calls" && fail "install ran a refresh itself"

  echo "[$shell 4/12] a second install refuses and points to enable/uninstall"
  if out="$(run install --interval 7200)"; then fail "second install succeeded"; fi
  grep -q "already installed" <<<"$out" || fail "no clear refusal: $out"
  [ "$(plutil -extract StartInterval raw "$plist")" = "21600" ] || fail "second install changed the plist"

  echo "[$shell 5/12] disable unloads and keeps the plist off across logins"
  out="$(run disable)" || fail "disable failed: $out"
  [ -e "$plist" ] || fail "disable removed the plist"
  [ -e "$work/loaded" ] && fail "disable left the job loaded"
  login
  [ -e "$work/loaded" ] && fail "disable did not survive a login: launchd loaded the job again"

  echo "[$shell 6/12] enable reloads the installed plist"
  out="$(run enable)" || fail "enable failed: $out"
  [ -e "$work/loaded" ] || fail "enable did not load the job"
  [ -e "$work/disabled" ] && fail "enable left the disabled override"

  echo "[$shell 7/12] uninstall unloads and removes only the plist"
  out="$(run uninstall)" || fail "uninstall failed: $out"
  [ -e "$plist" ] && fail "plist still present"
  [ -e "$work/loaded" ] && fail "job still loaded"
  [ -f "$vault/exports/index.json" ] || fail "uninstall touched the exports"
  grep -q "kept" <<<"$out" || fail "uninstall must say the exports are kept: $out"

  echo "[$shell 8/12] a failed bootstrap leaves nothing behind"
  touch "$work/fail-bootstrap"
  if out="$(run install)"; then fail "install succeeded although bootstrap failed"; fi
  rm -f "$work/fail-bootstrap"
  [ -e "$plist" ] && fail "plist left after failed bootstrap"

  echo "[$shell 9/12] install without mq-agent refuses with a hint"
  mv "$agent_repo/.venv/bin/mq-agent" "$work/mq-agent.off"
  if out="$(run install)"; then fail "install succeeded without mq-agent"; fi
  mv "$work/mq-agent.off" "$agent_repo/.venv/bin/mq-agent"
  grep -q "mq-agent" <<<"$out" || fail "no hint about mq-agent: $out"
  [ -e "$plist" ] && fail "plist written without mq-agent"

  echo "[$shell 10/12] install refuses when the job is loaded but its plist is gone"
  touch "$work/loaded"
  if out="$(run install)"; then fail "install succeeded over a loaded orphan job"; fi
  [ -e "$plist" ] && fail "plist written over a loaded orphan job"
  rm -f "$work/loaded"

  echo "[$shell 11/12] run refreshes once and returns mq-agent's exit status"
  : >"$calls"
  out="$(run run)" || fail "run failed: $out"
  [ "$(grep -c "mq-agent obsidian exports refresh --confirm" "$calls")" = "1" ] \
    || fail "run did not refresh exactly once: $(cat "$calls")"
  touch "$work/fail-refresh"
  if out="$(run run)"; then fail "run hid a failed refresh"; fi
  rm -f "$work/fail-refresh"

  echo "[$shell 12/12] a failed plist write leaves no temp file in LaunchAgents"
  mkdir -p "$work/badbin"
  printf '#!/bin/sh\nexit 1\n' >"$work/badbin/plutil"; chmod +x "$work/badbin/plutil"
  if PATH="$work/badbin:$PATH" run install >/dev/null; then fail "install succeeded with broken plutil"; fi
  leftovers="$(find "$agents" -name '.se.mq.export-refresh.*' 2>/dev/null)"
  [ -z "$leftovers" ] || fail "temp plist left behind: $leftovers"
done

echo "PASS: export-refresh schedule"
