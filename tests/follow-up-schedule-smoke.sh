#!/usr/bin/env bash
set -euo pipefail

# The follow-up LaunchAgent installer, against a fake launchctl and a fake
# mq-agent so the real launchd and the real follow-up store are never touched.
# Runs under /bin/bash (3.2) as well as any newer bash on PATH.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/automation/follow-up/follow-up-schedule.sh"

echo "SMOKE: follow-up schedule"

# plutil, BSD stat and launchd exist only on macOS; CI runs on Linux.
if [ "$(uname -s)" != "Darwin" ] || ! command -v plutil >/dev/null 2>&1; then
  echo "SKIP: follow-up schedule needs macOS (plutil, launchd)"
  exit 0
fi

fail() { echo "FAIL: $*" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
agents="$work/LaunchAgents"
logs="$work/Logs"
agent_repo="$work/mq-agent"
mkdir -p "$agent_repo/.venv/bin" "$work/bin"
calls="$work/calls.log"
: >"$calls"

# Fake mq-agent: records its arguments; can be told to fail `scheduler register`.
cat >"$agent_repo/.venv/bin/mq-agent" <<EOF
#!/bin/sh
echo "mq-agent \$*" >>"$calls"
if [ "\$1 \$2 \$3" = "follow-up scheduler register" ] && [ -f "$work/fail-register" ]; then
  exit 2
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

plist="$agents/se.mq.follow-up.plist"

for shell in $shells; do
  rm -rf "$agents" "$logs" "$work/loaded" "$work/disabled" "$work"/fail-*
  : >"$calls"

  run() {
    HOME="$work" MQ_AGENT_BIN="$agent_repo" MQ_LAUNCH_AGENTS_DIR="$agents" \
      MQ_FOLLOW_UP_LOG_DIR="$logs" MQ_LAUNCHCTL="$work/bin/launchctl" NO_COLOR=1 \
      "$shell" "$SCRIPT" "$@" </dev/null 2>&1
  }

  # What launchd does at the next login: load every plist that is not disabled.
  login() {
    [ -f "$plist" ] && [ ! -f "$work/disabled" ] && touch "$work/loaded"
    return 0
  }

  echo "[$shell 1/13] status before install is read-only and says not installed"
  out="$(run status)" || fail "status exited non-zero: $out"
  grep -q "not installed" <<<"$out" || fail "status did not say not installed: $out"
  grep -q "mq-agent follow-up doctor" "$calls" || fail "status did not ask mq-agent doctor"
  grep -q "bootstrap\|register" "$calls" && fail "status changed something: $(cat "$calls")"
  [ -e "$plist" ] && fail "status wrote a plist"

  echo "[$shell 2/13] install rejects a bad interval without writing anything"
  if out="$(run install --interval 30)"; then fail "accepted interval 30"; fi
  [ -e "$plist" ] && fail "plist written for a rejected interval"

  echo "[$shell 3/13] install writes a valid plist, loads it, then registers"
  : >"$calls"
  out="$(run install --interval 300)" || fail "install failed: $out"
  plutil -lint "$plist" >/dev/null || fail "plist does not lint"
  [ "$(plutil -extract Label raw "$plist")" = "se.mq.follow-up" ] || fail "label"
  [ "$(plutil -extract StartInterval raw "$plist")" = "300" ] || fail "interval"
  [ "$(plutil -extract RunAtLoad raw "$plist")" = "false" ] || fail "RunAtLoad must be false"
  [ "$(plutil -extract ProgramArguments.0 raw "$plist")" = "$agent_repo/.venv/bin/mq-agent" ] \
    || fail "program path"
  [ "$(plutil -extract ProgramArguments.1 raw "$plist")" = "follow-up" ] || fail "arg 1"
  [ "$(plutil -extract ProgramArguments.2 raw "$plist")" = "run" ] || fail "arg 2"
  [ "$(plutil -extract StandardOutPath raw "$plist")" = "/dev/null" ] || fail "stdout"
  case "$(stat -f '%Lp' "$plist")" in 600|644) ;; *) fail "plist mode";; esac
  order="$(grep -n "bootstrap\|scheduler register" "$calls" | cut -d: -f1 | tr '\n' ' ')"
  set -- $order
  [ "$#" -eq 2 ] && [ "$1" -lt "$2" ] || fail "bootstrap must precede register: $(cat "$calls")"
  grep -q "scheduler register --interval 300" "$calls" || fail "register interval"
  grep -q "bootstrap gui/$(id -u) $plist" "$calls" || fail "bootstrap target"

  echo "[$shell 4/13] a second install refuses and points to enable/uninstall"
  if out="$(run install)"; then fail "second install succeeded"; fi
  grep -q "already installed" <<<"$out" || fail "no clear refusal: $out"

  echo "[$shell 5/13] disable unloads first, then unregisters, and keeps the plist"
  : >"$calls"
  out="$(run disable)" || fail "disable failed: $out"
  [ -e "$plist" ] || fail "disable removed the plist"
  order="$(grep -n "bootout\|scheduler unregister" "$calls" | cut -d: -f1 | tr '\n' ' ')"
  set -- $order
  [ "$#" -eq 2 ] && [ "$1" -lt "$2" ] || fail "bootout must precede unregister: $(cat "$calls")"
  rm -f "$work/loaded"; login
  [ -e "$work/loaded" ] && fail "disable did not survive a login: launchd loaded the job again"

  echo "[$shell 6/13] enable reloads and registers the interval from the plist"
  : >"$calls"
  out="$(run enable)" || fail "enable failed: $out"
  grep -q "scheduler register --interval 300" "$calls" || fail "enable interval: $(cat "$calls")"
  [ -e "$work/loaded" ] || fail "enable did not load the job"
  [ -e "$work/disabled" ] && fail "enable left the disabled override"

  echo "[$shell 7/13] uninstall unloads, unregisters, removes only the plist"
  : >"$calls"
  out="$(run uninstall)" || fail "uninstall failed: $out"
  [ -e "$plist" ] && fail "plist still present"
  grep -q "scheduler unregister" "$calls" || fail "uninstall did not unregister"
  grep -qE "mq-agent follow-up (cancel|delete|purge)" "$calls" && fail "uninstall touched tasks"
  grep -q "kept" <<<"$out" || fail "uninstall must say tasks and reports are kept: $out"

  echo "[$shell 8/13] a failed bootstrap leaves nothing behind and registers nothing"
  : >"$calls"; touch "$work/fail-bootstrap"
  if out="$(run install)"; then fail "install succeeded although bootstrap failed"; fi
  rm -f "$work/fail-bootstrap"
  [ -e "$plist" ] && fail "plist left after failed bootstrap"
  grep -q "scheduler register" "$calls" && fail "registered after failed bootstrap"

  echo "[$shell 9/13] a failed register rolls the job back; missing mq-agent refuses"
  : >"$calls"; touch "$work/fail-register"
  if out="$(run install)"; then fail "install succeeded although register failed"; fi
  rm -f "$work/fail-register"
  [ -e "$plist" ] && fail "plist left after failed register"
  [ -e "$work/loaded" ] && fail "job still loaded after failed register"
  mv "$agent_repo/.venv/bin/mq-agent" "$work/mq-agent.off"
  if out="$(run install)"; then fail "install succeeded without mq-agent"; fi
  grep -q "mq-agent" <<<"$out" || fail "no hint about mq-agent: $out"
  mv "$work/mq-agent.off" "$agent_repo/.venv/bin/mq-agent"

  echo "[$shell 10/13] a failed register during enable leaves the job unloaded and disabled"
  out="$(run install)" || fail "install failed: $out"
  out="$(run disable)" || fail "disable failed: $out"
  touch "$work/fail-register"
  if out="$(run enable)"; then fail "enable succeeded although register failed"; fi
  rm -f "$work/fail-register"
  [ -e "$work/loaded" ] && fail "job still loaded after failed enable"
  login
  [ -e "$work/loaded" ] && fail "job comes back at login after failed enable"

  echo "[$shell 11/13] uninstall without mq-agent still removes the job, and says so"
  out="$(run enable)" || fail "enable failed: $out"
  mv "$agent_repo/.venv/bin/mq-agent" "$work/mq-agent.off"
  if out="$(run uninstall)"; then fail "uninstall reported success without unregistering"; fi
  mv "$work/mq-agent.off" "$agent_repo/.venv/bin/mq-agent"
  [ -e "$plist" ] && fail "plist kept because mq-agent was missing"
  [ -e "$work/loaded" ] && fail "job still loaded after uninstall"
  grep -q "scheduler unregister" <<<"$out" || fail "no hint to unregister by hand: $out"

  echo "[$shell 12/13] install refuses when the job is loaded but its plist is gone"
  touch "$work/loaded"; : >"$calls"
  if out="$(run install)"; then fail "install succeeded over a loaded orphan job"; fi
  grep -q "scheduler register" "$calls" && fail "registered over a loaded orphan job"
  [ -e "$plist" ] && fail "plist written over a loaded orphan job"
  rm -f "$work/loaded"

  echo "[$shell 13/13] a failed plist write leaves no temp file in LaunchAgents"
  mkdir -p "$work/badbin"
  printf '#!/bin/sh\nexit 1\n' >"$work/badbin/plutil"; chmod +x "$work/badbin/plutil"
  if PATH="$work/badbin:$PATH" run install >/dev/null; then fail "install succeeded with broken plutil"; fi
  leftovers="$(find "$agents" -name '.se.mq.follow-up.*' 2>/dev/null)"
  [ -z "$leftovers" ] || fail "temp plist left behind: $leftovers"
done

echo "PASS: follow-up schedule"
