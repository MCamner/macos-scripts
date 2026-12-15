#!/usr/bin/env bash
# Local menu-session IPC. A child requests exit with a private marker, never by
# signalling a PID. Only the shell that created a session removes its files.
_mq_menu_session_valid() {
  [[ "${MQ_MENU_SESSION_OWNER:-}" =~ ^[0-9]+$ ]] || return 1
  [[ -n "${MQ_MENU_SESSION_DIR:-}" && -d "$MQ_MENU_SESSION_DIR" \
     && -O "$MQ_MENU_SESSION_DIR" && -f "$MQ_MENU_SESSION_DIR/owner" ]] || return 1
  [[ "$(cat "$MQ_MENU_SESSION_DIR/owner" 2>/dev/null)" == "$MQ_MENU_SESSION_OWNER" ]]
}

mq_menu_session_cleanup() {
  [[ "${MQ_MENU_SESSION_OWNER:-}" == "$$" \
     && "${BASH_SUBSHELL:-0}" == 0 && "${ZSH_SUBSHELL:-0}" == 0 ]] || return 0
  # Avoid command substitutions during Zsh shutdown; the creator already owns
  # this private directory, and cleanup never recursively removes content.
  [[ -d "${MQ_MENU_SESSION_DIR:-}" && -O "$MQ_MENU_SESSION_DIR" \
     && "${MQ_MENU_SESSION_DIR##*/}" == mqlaunch-menu.* ]] || return 0
  rm -f -- "$MQ_MENU_SESSION_DIR/exit" "$MQ_MENU_SESSION_DIR/back" "$MQ_MENU_SESSION_DIR/owner"
  rmdir -- "$MQ_MENU_SESSION_DIR" 2>/dev/null || true
}

mq_menu_session_start() {
  _mq_menu_session_valid && return 0
  local menu_temp_root="${TMPDIR:-/tmp}" menu_session_dir
  menu_session_dir="$(mktemp -d "$menu_temp_root/mqlaunch-menu.XXXXXX")" || return 1
  MQ_MENU_SESSION_DIR="$menu_session_dir"
  MQ_MENU_SESSION_OWNER="$$"
  export MQ_MENU_SESSION_DIR MQ_MENU_SESSION_OWNER
  printf '%s\n' "$MQ_MENU_SESSION_OWNER" > "$MQ_MENU_SESSION_DIR/owner"
  if [[ -n "${ZSH_VERSION:-}" ]]; then
    # Zsh EXIT traps set in a function run on function return; use its global hook.
    # shellcheck disable=SC2034
    typeset -ga zshexit_functions
    zshexit_functions+=(mq_menu_session_cleanup)
  else
    trap 'mq_menu_session_cleanup' EXIT
  fi
}

mq_menu_check_exit() {
  if _mq_menu_session_valid && [[ -f "$MQ_MENU_SESSION_DIR/exit" ]]; then
    exit 0
  fi
  return 0
}

mq_menu_exit() {
  if _mq_menu_session_valid; then
    : > "$MQ_MENU_SESSION_DIR/exit"
  fi
  exit 0
}

# Only a child needs a Back marker, to skip its caller's return pause. Same-shell
# menus simply return/break normally. The next redraw clears an unconsumed Back.
mq_menu_back() {
  if _mq_menu_session_valid && [[ "$MQ_MENU_SESSION_OWNER" != "$$" \
     || "${BASH_SUBSHELL:-0}" != 0 || "${ZSH_SUBSHELL:-0}" != 0 ]]; then
    : > "$MQ_MENU_SESSION_DIR/back"
  fi
  return 0
}

# A distinct bottom row, used only by submenus; Main Menu keeps its own layout.
surface_menu_navigation() {
  if mq_has_interactive_tty; then
    mq_menu_session_start || return 1
  fi
  surface_row "" "$1" "$2"
  surface_split_row "b. Back" "x. Exit mqlaunch" "$1" "$2"
}
