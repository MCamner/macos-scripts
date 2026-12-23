#!/usr/bin/env bash
# Opt-in LaunchAgent that runs `mq-agent obsidian exports refresh --confirm`
# on an interval, so mqobsidian's canonical export bundle stays younger than
# its consumers' max age (promotion-policy max_manifest_age_seconds, 1 day).
#
# This script owns only the launchd job. mqobsidian builds, validates and
# publishes the bundle and records each attempt; mq-agent decides how to ask.
# A failed rebuild keeps the previous bundle, so a missed or failed run only
# lets the bundle age, it never removes it.
#
# Sleep: per launchd.plist(5), a StartInterval firing that falls while the Mac
# sleeps or while the job still runs is missed, with no catch-up on wake.
# RunAtLoad refreshes once when the job loads (install, enable, login).
#
# disable also sets launchd's persistent "disabled" override, so the kept
# plist is not loaded again at the next login; enable and install clear it.
#
# Nothing here deletes exports, memories or refresh records.
#
# Compatible with /bin/bash 3.2.

set -euo pipefail

LABEL="se.mq.export-refresh"
DEFAULT_INTERVAL=21600
MIN_INTERVAL=3600
MAX_INTERVAL=43200
MQ_AGENT_BIN="${MQ_AGENT_BIN:-$HOME/mq-agent}"
AGENTS_DIR="${MQ_LAUNCH_AGENTS_DIR:-$HOME/Library/LaunchAgents}"
LOG_DIR="${MQ_EXPORT_REFRESH_LOG_DIR:-$HOME/Library/Logs/mq}"
LAUNCHCTL="${MQ_LAUNCHCTL:-launchctl}"
PLIST="$AGENTS_DIR/$LABEL.plist"
DOMAIN="gui/$(id -u)"
TMP_PLIST=""
trap '[ -z "$TMP_PLIST" ] || rm -f "$TMP_PLIST"' EXIT

usage() {
  cat <<EOF
Usage: mqlaunch export-refresh <command>

  status                 Show the LaunchAgent and mq-agent obsidian exports status
  install [--interval N] Install and load the agent (N seconds, $MIN_INTERVAL-$MAX_INTERVAL, default $DEFAULT_INTERVAL)
  enable                 Load an installed agent again
  disable                Unload the agent and keep it off across logins; keeps the plist
  uninstall              Unload and remove the plist
  run                    Refresh once now (mq-agent obsidian exports refresh --confirm)

mqobsidian rebuilds and validates the bundle; a failed rebuild keeps the previous one.
Exports and refresh records are never deleted by these commands.
EOF
}

die() { echo "error: $*" >&2; exit "${2:-2}"; }

agent_exe() {
  local exe="$MQ_AGENT_BIN/.venv/bin/mq-agent"
  [ -x "$exe" ] || die "mq-agent not found at $exe; install mq-agent (uv sync) or set MQ_AGENT_BIN" 1
  printf '%s\n' "$exe"
}

loaded() { "$LAUNCHCTL" print "$DOMAIN/$LABEL" >/dev/null 2>&1; }

plist_interval() { plutil -extract StartInterval raw "$PLIST" 2>/dev/null; }

valid_interval() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  [ "$1" -ge "$MIN_INTERVAL" ] && [ "$1" -le "$MAX_INTERVAL" ]
}

write_plist() {
  local exe="$1" interval="$2" tmp
  mkdir -p "$AGENTS_DIR" "$LOG_DIR"
  tmp="$(mktemp "$AGENTS_DIR/.$LABEL.XXXXXX")"
  TMP_PLIST="$tmp"
  printf '{}' >"$tmp"
  # plutil does the XML escaping of paths.
  plutil -convert xml1 "$tmp"
  plutil -insert Label -string "$LABEL" "$tmp"
  plutil -insert ProgramArguments -array "$tmp"
  plutil -insert ProgramArguments.0 -string "$exe" "$tmp"
  plutil -insert ProgramArguments.1 -string obsidian "$tmp"
  plutil -insert ProgramArguments.2 -string exports "$tmp"
  plutil -insert ProgramArguments.3 -string refresh "$tmp"
  plutil -insert ProgramArguments.4 -string --confirm "$tmp"
  plutil -insert StartInterval -integer "$interval" "$tmp"
  plutil -insert RunAtLoad -bool true "$tmp"
  plutil -insert ProcessType -string Background "$tmp"
  # mq-agent prints one short result per run, including why a refresh failed.
  plutil -insert StandardOutPath -string "$LOG_DIR/export-refresh.log" "$tmp"
  plutil -insert StandardErrorPath -string "$LOG_DIR/export-refresh.log" "$tmp"
  plutil -insert EnvironmentVariables -dictionary "$tmp"
  plutil -insert EnvironmentVariables.PATH -string "/usr/bin:/bin:/usr/sbin:/sbin" "$tmp"
  # launchd does not read shell profiles; keep a non-default vault location.
  if [ -n "${MQ_OBSIDIAN_DIR:-}" ]; then
    plutil -insert EnvironmentVariables.MQ_OBSIDIAN_DIR -string "$MQ_OBSIDIAN_DIR" "$tmp"
  fi
  plutil -lint "$tmp" >/dev/null
  chmod 644 "$tmp"
  mv "$tmp" "$PLIST"
  TMP_PLIST=""
}

load() {
  "$LAUNCHCTL" enable "$DOMAIN/$LABEL" || return 1
  if ! loaded; then
    "$LAUNCHCTL" bootstrap "$DOMAIN" "$PLIST" || return 1
  fi
}

# Back to "not running, not loaded at login" after a failed load.
roll_back_load() {
  if loaded; then "$LAUNCHCTL" bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true; fi
  "$LAUNCHCTL" disable "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
}

unload() {
  # The override keeps launchd from loading the plist again at login.
  "$LAUNCHCTL" disable "$DOMAIN/$LABEL" || die "launchctl disable failed" 1
  if loaded; then
    "$LAUNCHCTL" bootout "$DOMAIN/$LABEL" || die "launchctl bootout failed" 1
  fi
}

cmd_status() {
  local exe
  if [ -f "$PLIST" ]; then
    if loaded; then
      echo "launchd: $LABEL installed and loaded, every $(plist_interval)s"
    else
      echo "launchd: $LABEL installed but not loaded (disabled)"
    fi
  else
    echo "launchd: $LABEL not installed"
  fi
  exe="$(agent_exe)"
  "$exe" obsidian exports status
}

cmd_install() {
  local interval="$DEFAULT_INTERVAL" exe
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --interval) interval="${2:-}"; shift 2 || shift ;;
      --interval=*) interval="${1#--interval=}"; shift ;;
      -h|--help) usage; return 0 ;;
      *) die "unknown option: $1" ;;
    esac
  done
  valid_interval "$interval" || die "--interval must be $MIN_INTERVAL-$MAX_INTERVAL seconds"
  [ -e "$PLIST" ] && die "already installed: $PLIST; use enable, disable or uninstall"
  if loaded; then
    die "$LABEL is loaded in launchd without a plist; run: launchctl bootout $DOMAIN/$LABEL" 1
  fi
  exe="$(agent_exe)"
  write_plist "$exe" "$interval"
  if ! load; then
    roll_back_load
    rm -f "$PLIST"
    "$LAUNCHCTL" enable "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
    die "launchctl bootstrap failed; nothing installed" 1
  fi
  echo "installed $LABEL: refreshes mqobsidian exports now and every ${interval}s"
  echo "results are logged to $LOG_DIR/export-refresh.log"
}

cmd_enable() {
  local interval
  [ -f "$PLIST" ] || die "not installed; use install"
  interval="$(plist_interval)" || die "cannot read StartInterval from $PLIST" 1
  if ! load; then
    roll_back_load
    die "enable failed (launchctl); the job is left unloaded and disabled" 1
  fi
  echo "enabled $LABEL: every ${interval}s"
}

cmd_disable() {
  [ -f "$PLIST" ] || echo "note: $LABEL is not installed"
  unload
  echo "disabled $LABEL; plist and exports are kept"
}

cmd_uninstall() {
  unload
  rm -f "$PLIST"
  # No plist is left to load; drop the override so a later install starts clean.
  "$LAUNCHCTL" enable "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
  echo "uninstalled $LABEL; exports, refresh records and the log are kept"
}

cmd_run() {
  local exe
  exe="$(agent_exe)"
  "$exe" obsidian exports refresh --confirm "$@"
}

main() {
  local sub="${1:-status}"
  [ "$#" -gt 0 ] && shift
  case "$sub" in
    status) cmd_status ;;
    install) cmd_install "$@" ;;
    enable) cmd_enable ;;
    disable) cmd_disable ;;
    uninstall) cmd_uninstall ;;
    run) cmd_run "$@" ;;
    help|-h|--help) usage ;;
    *) usage >&2; return 2 ;;
  esac
}

main "$@"
