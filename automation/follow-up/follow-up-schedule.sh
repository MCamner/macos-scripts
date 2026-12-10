#!/usr/bin/env bash
# Opt-in LaunchAgent that runs `mq-agent follow-up run` on an interval.
#
# This script owns only the launchd job. It decides nothing about tasks:
# mq-agent owns follow-up state, judges scheduler health from its own
# heartbeat, and is told about the job with
# `mq-agent follow-up scheduler register|unregister`.
#
# Sleep: per launchd.plist(5), a StartInterval firing that falls while the Mac
# sleeps or while the job still runs is missed. There is no catch-up burst and
# no immediate run on wake; the next run comes at the next interval.
#
# disable also sets launchd's persistent "disabled" override, so the kept
# plist is not loaded again at the next login; enable and install clear it.
#
# Nothing here deletes follow-up tasks, journals, reports or deliveries.
#
# Compatible with /bin/bash 3.2.

set -euo pipefail

LABEL="se.mq.follow-up"
DEFAULT_INTERVAL=300
MQ_AGENT_BIN="${MQ_AGENT_BIN:-$HOME/mq-agent}"
AGENTS_DIR="${MQ_LAUNCH_AGENTS_DIR:-$HOME/Library/LaunchAgents}"
LOG_DIR="${MQ_FOLLOW_UP_LOG_DIR:-$HOME/Library/Logs/mq}"
LAUNCHCTL="${MQ_LAUNCHCTL:-launchctl}"
PLIST="$AGENTS_DIR/$LABEL.plist"
DOMAIN="gui/$(id -u)"
TMP_PLIST=""
trap '[ -z "$TMP_PLIST" ] || rm -f "$TMP_PLIST"' EXIT

usage() {
  cat <<EOF
Usage: mqlaunch follow-up <command>

  status                 Show the LaunchAgent and run mq-agent follow-up doctor
  install [--interval N] Install and load the agent (N seconds, 60-3600, default $DEFAULT_INTERVAL)
  enable                 Load an installed agent again and register it
  disable                Unload the agent and unregister it; keeps the plist
  uninstall              Unload, unregister and remove the plist
  run                    Run one follow-up cycle now (mq-agent follow-up run)

Tasks, reports and deliveries are never deleted by these commands.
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
  [ "$1" -ge 60 ] && [ "$1" -le 3600 ]
}

write_plist() {
  local exe="$1" interval="$2" tmp path_env gh_path
  mkdir -p "$AGENTS_DIR" "$LOG_DIR"
  path_env="/usr/bin:/bin:/usr/sbin:/sbin"
  gh_path="$(command -v gh 2>/dev/null || true)"
  if [ -n "$gh_path" ]; then
    path_env="$(dirname "$gh_path"):$path_env"
  else
    echo "warning: gh not on PATH; follow-ups will stop with gh_unavailable" >&2
  fi
  tmp="$(mktemp "$AGENTS_DIR/.$LABEL.XXXXXX")"
  TMP_PLIST="$tmp"
  printf '{}' >"$tmp"
  # plutil does the XML escaping of paths.
  plutil -convert xml1 "$tmp"
  plutil -insert Label -string "$LABEL" "$tmp"
  plutil -insert ProgramArguments -array "$tmp"
  plutil -insert ProgramArguments.0 -string "$exe" "$tmp"
  plutil -insert ProgramArguments.1 -string follow-up "$tmp"
  plutil -insert ProgramArguments.2 -string run "$tmp"
  plutil -insert StartInterval -integer "$interval" "$tmp"
  plutil -insert RunAtLoad -bool false "$tmp"
  plutil -insert ProcessType -string Background "$tmp"
  plutil -insert StandardOutPath -string /dev/null "$tmp"
  plutil -insert StandardErrorPath -string "$LOG_DIR/follow-up.err.log" "$tmp"
  plutil -insert EnvironmentVariables -dictionary "$tmp"
  plutil -insert EnvironmentVariables.PATH -string "$path_env" "$tmp"
  plutil -lint "$tmp" >/dev/null
  chmod 644 "$tmp"
  mv "$tmp" "$PLIST"
  TMP_PLIST=""
}

load_and_register() {
  local exe="$1" interval="$2"
  "$LAUNCHCTL" enable "$DOMAIN/$LABEL" || return 10
  if ! loaded; then
    "$LAUNCHCTL" bootstrap "$DOMAIN" "$PLIST" || return 10
  fi
  "$exe" follow-up scheduler register --interval "$interval" || return 11
}

# Back to "not running, not loaded at login" after a failed load_and_register.
roll_back_load() {
  if loaded; then "$LAUNCHCTL" bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true; fi
  "$LAUNCHCTL" disable "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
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
  "$exe" follow-up doctor
}

cmd_install() {
  local interval="$DEFAULT_INTERVAL" exe status
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --interval) interval="${2:-}"; shift 2 || shift ;;
      --interval=*) interval="${1#--interval=}"; shift ;;
      -h|--help) usage; return 0 ;;
      *) die "unknown option: $1" ;;
    esac
  done
  valid_interval "$interval" || die "--interval must be 60-3600 seconds"
  [ -e "$PLIST" ] && die "already installed: $PLIST; use enable, disable or uninstall"
  if loaded; then
    die "$LABEL is loaded in launchd without a plist; run: launchctl bootout $DOMAIN/$LABEL" 1
  fi
  exe="$(agent_exe)"
  write_plist "$exe" "$interval"
  status=0
  load_and_register "$exe" "$interval" || status=$?
  if [ "$status" -ne 0 ]; then
    # Roll back so launchd and mq-agent never disagree about the job.
    roll_back_load
    rm -f "$PLIST"
    "$LAUNCHCTL" enable "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
    if [ "$status" -eq 10 ]; then die "launchctl bootstrap failed; nothing installed" 1; fi
    die "mq-agent did not accept the registration; job removed again" 1
  fi
  echo "installed $LABEL: mq-agent follow-up run every ${interval}s"
  echo "errors are logged to $LOG_DIR/follow-up.err.log"
}

cmd_enable() {
  local exe interval
  [ -f "$PLIST" ] || die "not installed; use install"
  interval="$(plist_interval)" || die "cannot read StartInterval from $PLIST" 1
  exe="$(agent_exe)"
  if ! load_and_register "$exe" "$interval"; then
    roll_back_load
    die "enable failed (launchctl or mq-agent); the job is left unloaded and disabled" 1
  fi
  echo "enabled $LABEL: every ${interval}s"
}

# Returns 1 when launchd is done but mq-agent could not be told.
unload_and_unregister() {
  local exe="$MQ_AGENT_BIN/.venv/bin/mq-agent"
  # Unload first: a job that still runs must never be reported as disabled.
  # The override keeps launchd from loading the plist again at login.
  "$LAUNCHCTL" disable "$DOMAIN/$LABEL" || die "launchctl disable failed; still registered" 1
  if loaded; then
    "$LAUNCHCTL" bootout "$DOMAIN/$LABEL" || die "launchctl bootout failed; still registered" 1
  fi
  if [ ! -x "$exe" ]; then
    echo "error: mq-agent not found at $exe; the job is unloaded but mq-agent" \
      "still counts it as registered. Run: mq-agent follow-up scheduler unregister" >&2
    return 1
  fi
  "$exe" follow-up scheduler unregister || {
    echo "error: mq-agent follow-up scheduler unregister failed; the job is unloaded" >&2
    return 1
  }
}

cmd_disable() {
  [ -f "$PLIST" ] || echo "note: $LABEL is not installed"
  unload_and_unregister || exit 1
  echo "disabled $LABEL; plist kept, tasks and reports are kept"
}

cmd_uninstall() {
  local status=0
  unload_and_unregister || status=1
  rm -f "$PLIST"
  # No plist is left to load; drop the override so a later install starts clean.
  "$LAUNCHCTL" enable "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
  [ "$status" -eq 0 ] || exit 1
  echo "uninstalled $LABEL; tasks, reports and the error log are kept"
}

cmd_run() {
  local exe
  exe="$(agent_exe)"
  "$exe" follow-up run "$@"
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
