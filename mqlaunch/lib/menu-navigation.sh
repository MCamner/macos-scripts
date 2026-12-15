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

# Gitlaunch shares this protocol without loading the complete terminal UI.
mq_menu_selection_interactive() {
  if command -v mq_has_interactive_tty >/dev/null 2>&1; then
    mq_has_interactive_tty
  else
    [[ -z "${MQ_NO_TUI:-}" && -t 0 && -t 1 ]]
  fi
}

# Selection history is process-local and keyed by the panel's canonical title.
# Only visible action keys can replace it; Back/Exit and invalid input cannot.
mq_menu_selection_begin() {
  [[ "$1" != "Command Surface v3" ]] || return 0
  MQ_MENU_SELECTION_PANEL=""
  MQ_MENU_SELECTION_KEYS="|"
  MQ_MENU_SELECTION_LAST=""
  case "$1" in
    "Main Menu"|"MQlaunch / "*) MQ_MENU_SELECTION_PANEL="$1" ;;
    *) return 0 ;;
  esac
  local panel key
  while IFS=$'\t' read -r panel key; do
    if [[ "$panel" == "$1" ]]; then MQ_MENU_SELECTION_LAST="$key"; break; fi
  done <<< "${MQ_MENU_SELECTION_HISTORY:-}"
}

# Replacing the dot keeps every number, column and frame at its original width.
mq_menu_selection_row() {
  MQ_MENU_SELECTION_TEXT="$1"
  [[ -n "${MQ_MENU_SELECTION_PANEL:-}" ]] && mq_menu_selection_interactive || return 0
  local plain key esc prefix restore
  esc="$(printf '\033')"
  plain="$(printf '%s' "$1" | sed "s/${esc}\\[[0-9;]*m//g")"
  key="${plain%%.*}"
  [[ "$plain" == "$key. "* && "$key" =~ ^([0-9]+|[a-zA-Z])$ ]] || return 0
  prefix="${1%%"$key."*}"
  case "$key" in b|B|x|X|q|Q|0) return 0 ;; esac
  key="$(printf '%s' "$key" | tr '[:upper:]' '[:lower:]')"
  MQ_MENU_SELECTION_KEYS="${MQ_MENU_SELECTION_KEYS:-|}${key}|"
  [[ "$key" == "${MQ_MENU_SELECTION_LAST:-}" ]] || return 0
  restore="${prefix:-$2}"
  # Consumed by the shared surface renderers in mq-ui.sh.
  # shellcheck disable=SC2034
  MQ_MENU_SELECTION_TEXT="${1/./${C_TITLE:-}▸${C_RESET:-}${restore}}"
}

mq_menu_selection_remember() {
  [[ -n "${MQ_MENU_SELECTION_PANEL:-}" ]] && mq_menu_selection_interactive || return 0
  local selected panel key history=""
  selected="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  [[ "${MQ_MENU_SELECTION_KEYS:-|}" == *"|$selected|"* ]] || return 0
  [[ -n "$selected" ]] || return 0
  while IFS=$'\t' read -r panel key; do
    [[ -n "$panel" && "$panel" != "$MQ_MENU_SELECTION_PANEL" ]] || continue
    history+="$panel"$'\t'"$key"$'\n'
  done <<< "${MQ_MENU_SELECTION_HISTORY:-}"
  MQ_MENU_SELECTION_HISTORY="${history}${MQ_MENU_SELECTION_PANEL}"$'\t'"$selected"$'\n'
}
