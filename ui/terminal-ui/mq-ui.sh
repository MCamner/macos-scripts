#!/usr/bin/env bash

# Shared terminal UI helpers for macos-scripts
# Intended to be sourced from bash or zsh scripts.

# ------------------------------------------------------------
# Defaults
# ------------------------------------------------------------
: "${APP_TITLE:=MQLaunch}"
: "${APP_SUBTITLE:=Terminal Utility}"
: "${APP_AUTHOR:=Author Mattias Camner}"
: "${BOX_INNER:=88}"
: "${MQ_THEME_FILE:=$HOME/.mq-theme}"

# ------------------------------------------------------------
# Optional theme file
# ------------------------------------------------------------
if [[ -f "$MQ_THEME_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$MQ_THEME_FILE"
fi

# ------------------------------------------------------------
# ANSI colors
# ------------------------------------------------------------
# Honour NO_COLOR (https://no-color.org): any non-empty value disables color,
# even on a TTY. Colors stay off when stdout is not a terminal.
#
# MQ_DASHBOARD_FORCE_COLOR is the exception, and it exists because
# print_dashboard_header captures the dashboard with `$( )`. Inside a command
# substitution stdout is a pipe, so `-t 1` alone was false here — this block
# then reset every colour to empty *after* the dashboard had set its own, and
# the READY banner printed with no escape at all while the panel under it was
# white. The two guards have to agree, so this one accepts the same flag.
if [[ ( -t 1 || "${MQ_DASHBOARD_FORCE_COLOR:-0}" == "1" ) && -z "${NO_COLOR:-}" ]]; then
  _MQ_DEFAULT_RESET=$'\033[0m'
  _MQ_DEFAULT_TITLE=$'\033[1;33m'
  _MQ_DEFAULT_ERR=$'\033[0;31m'
  _MQ_DEFAULT_OK=$'\033[0;32m'
  _MQ_DEFAULT_WARN=$'\033[0;33m'
  _MQ_DEFAULT_INFO=$'\033[0;34m'
  _MQ_DEFAULT_BOLD=$'\033[1m'
  # White, spelled so the terminal cannot reinterpret it.
  #
  # This started at 0;37 — normal-intensity white, which terminals render grey —
  # then moved to 1;97. Both are palette indices, and a profile is free to map
  # them to whatever it likes; on this machine the border still read as dim.
  # 38;2;255;255;255 names the colour outright and skips the palette.
  #
  # 97 is emitted first for terminals that do not do truecolor: they apply
  # bright white and ignore the sequence they do not understand, rather than
  # falling through to the default foreground.
  _MQ_DEFAULT_PANEL=$'\033[97m\033[38;2;255;255;255m'
  # The stack disagreed about what white meant: 1;97 in gitlaunch, the zsh theme
  # and the prompt preview, but 37 — grey — in both dashboards, which is what
  # drew the READY banner. One answer, and it is the same one the panel uses.
  _MQ_DEFAULT_WHITE=$'\033[97m\033[38;2;255;255;255m'

  C_RESET="${MQ_COLOR_RESET:-$_MQ_DEFAULT_RESET}"
  C_TITLE="${MQ_COLOR_TITLE:-$_MQ_DEFAULT_TITLE}"
  C_ERR="${MQ_COLOR_ERR:-$_MQ_DEFAULT_ERR}"
  C_OK="${MQ_COLOR_OK:-$_MQ_DEFAULT_OK}"
  C_WARN="${MQ_COLOR_WARN:-$_MQ_DEFAULT_WARN}"
  C_INFO="${MQ_COLOR_INFO:-$_MQ_DEFAULT_INFO}"
  C_BOLD="${MQ_COLOR_BOLD:-$_MQ_DEFAULT_BOLD}"
  C_PANEL="${MQ_COLOR_PANEL:-$_MQ_DEFAULT_PANEL}"
  # shellcheck disable=SC2034  # read by the dashboards, which source this file
  C_WHITE="${MQ_COLOR_WHITE:-$_MQ_DEFAULT_WHITE}"
else
  C_RESET=''
  C_TITLE=''
  C_ERR=''
  C_OK=''
  C_WARN=''
  C_INFO=''
  C_BOLD=''
  C_PANEL=''
  # shellcheck disable=SC2034  # read by the dashboards, which source this file
  C_WHITE=''
fi

# ------------------------------------------------------------
# Command Surface (v3) styling
# ------------------------------------------------------------
# surface_terminal_width lives in terminal-width.sh so the zsh gitlaunch
# launcher can reach the same definition; it used to be duplicated there.
#
# BASH_SOURCE is unset under zsh, and mqlaunch.sh — which sources this file —
# is zsh; $0 carries the sourced path there. Written with `-` rather than `:-`
# so it survives a caller running under `set -u`.
_mq_ui_self="${BASH_SOURCE[0]-}"
[ -n "$_mq_ui_self" ] || _mq_ui_self="$0"
# shellcheck source=ui/terminal-ui/terminal-width.sh
source "${_mq_ui_self%/*}/terminal-width.sh"
# shellcheck source=../../mqlaunch/lib/menu-navigation.sh
source "${_mq_ui_self%/*}/../../mqlaunch/lib/menu-navigation.sh"
source "${_mq_ui_self%/*}/../../mqlaunch/lib/panel-menu.sh"
_MQ_UI_PROGRESS_LIB="${_mq_ui_self%/*}/mq-progress.sh"
unset _mq_ui_self

# Prints the visible length of the text, ignoring ANSI escapes.
surface_visible_len() {
  local esc stripped
  esc="$(printf '\033')"
  stripped="$(printf '%s' "$1" | sed "s/${esc}\[[0-9;]*[mKHJsu]//g")"
  printf '%d' "${#stripped}"
}

# Pads text with spaces to a visible width.
surface_pad() {
  local text="$1"
  local width="$2"
  local visible pad
  visible="$(surface_visible_len "$text")"
  pad=$(( width - visible ))
  (( pad < 0 )) && pad=0
  printf "%s%*s" "$text" "$pad" ""
}

# Buffer only breadcrumb menu panels. Other surfaces (Main Menu, ASCII headers,
# result panels) stream exactly as before. Each physical row records whether it
# is required, a section heading, or an optional decorative gap.
_surface_menu_emit() {
  if [[ "${MQ_MENU_BUFFER_ACTIVE:-0}" != 1 ]]; then
    printf '%s\n' "$1"
    return 0
  fi
  local line kind="${MQ_MENU_ROW_KIND:-b}"
  while IFS= read -r line; do
    MQ_MENU_BUFFER+="${kind}${line}"$'\n'
    case "$kind" in
      h) MQ_MENU_HEADING_ROWS=$(( MQ_MENU_HEADING_ROWS + 1 )) ;;
      g) MQ_MENU_GAP_ROWS=$(( MQ_MENU_GAP_ROWS + 1 )) ;;
      *) MQ_MENU_BASE_ROWS=$(( MQ_MENU_BASE_ROWS + 1 )) ;;
    esac
  done <<< "$1"
}

# Choose from the actual rendered rows, including wrapped content. Preserve
# required gaps/actions; try all headings, then decorative gaps if they fit.
_surface_menu_flush() {
  local buffer="$MQ_MENU_BUFFER" lines header_rows prompt_rows=7
  local show_headings=1 show_gaps=1 record
  lines="$(mq_terminal_lines)"
  header_rows="${MQ_MENU_HEADER_ROWS:-0}"
  # Expanded menus add a blank line after the panel, before the six-row prompt.
  surface_menu_compact && prompt_rows=4
  if (( lines > 0 )); then
    if (( MQ_MENU_BASE_ROWS + MQ_MENU_HEADING_ROWS + header_rows + prompt_rows > lines )); then
      show_headings=0
      show_gaps=0
    elif (( MQ_MENU_BASE_ROWS + MQ_MENU_HEADING_ROWS + MQ_MENU_GAP_ROWS + header_rows + prompt_rows > lines )); then
      show_gaps=0
    fi
  fi
  MQ_MENU_BUFFER_ACTIVE=0
  MQ_MENU_BUFFER=""
  while IFS= read -r record; do
    [[ -n "$record" ]] || continue
    case "${record:0:1}" in
      h) (( show_headings )) || continue ;;
      g) (( show_gaps )) || continue ;;
    esac
    printf '%s\n' "${record:1}"
  done <<< "$buffer"
}

# Draws the top border of a surface box with a title.
surface_top() {
  mq_menu_selection_begin "$1"
  local title="$1"
  local width="$2"
  local color="$3"
  local fill=$(( width - 5 - ${#title} ))
  (( fill < 0 )) && fill=0
  if [[ "$title" == "MQlaunch / "* && "${MQ_MENU_BUFFER_ACTIVE:-0}" != 1 ]]; then
    MQ_MENU_BUFFER_ACTIVE=1
    MQ_MENU_BUFFER=""
    MQ_MENU_BASE_ROWS=0
    MQ_MENU_HEADING_ROWS=0
    MQ_MENU_GAP_ROWS=0
  fi
  _surface_menu_emit "$(printf "%b┌─ %s %s┐%b" "$color" "$title" "$(repeat_char "$fill" "─")" "$C_RESET")"
}

# Draws the bottom border and completes a buffered menu panel.
surface_bottom() {
  local width="$1"
  local color="$2"
  _surface_menu_emit "$(printf "%b└%s┘%b" "$color" "$(repeat_char $(( width - 2 )) "─")" "$C_RESET")"
  [[ "${MQ_MENU_BUFFER_ACTIVE:-0}" != 1 ]] || _surface_menu_flush
}

# Draws one surface row of text.
surface_row() {
  local text="$1"
  local width="$2"
  local color="$3"
  local inner=$(( width - 4 ))
  mq_menu_selection_row "$text" "$color"
  text="$MQ_MENU_SELECTION_TEXT"
  # Keep complete paths and labels: overflow wraps instead of moving the border.
  if (( $(surface_visible_len "$text") > inner )); then
    local esc
    esc="$(printf '\033')"
    text="$(printf '%s' "$text" | sed "s/${esc}\\[[0-9;]*m//g")"
    while (( ${#text} > inner )); do
      _surface_menu_emit "$(printf "%b│ %s │%b" "$color" "${text:0:$inner}" "$C_RESET")"
      text="${text:$inner}"
    done
  fi
  _surface_menu_emit "$(printf "%b│ %s │%b" "$color" "$(surface_pad "$text" "$inner")" "$C_RESET")"
}

# Draws one surface row with two half-width columns.
surface_split_row() {
  local left="$1"
  local right="$2"
  local width="$3"
  local color="$4"
  mq_menu_selection_row "$left" "$color"
  left="$MQ_MENU_SELECTION_TEXT"
  mq_menu_selection_row "$right" "$color"
  right="$MQ_MENU_SELECTION_TEXT"
  local inner left_width right_width
  inner=$(( width - 4 ))
  left_width=$(( inner / 2 ))
  right_width=$(( inner - left_width - 1 ))
  if (( $(surface_visible_len "$left") > left_width || $(surface_visible_len "$right") > right_width )); then
    surface_row "$left" "$width" "$color"
    [[ -z "$right" ]] || surface_row "$right" "$width" "$color"
    return 0
  fi
  _surface_menu_emit "$(printf "%b│ %s %s │%b" \
    "$color" \
    "$(surface_pad "$left" "$left_width")" \
    "$(surface_pad "$right" "$right_width")" \
    "$C_RESET")"
}


# Returns the canonical Git status snapshot used by mqlaunch surfaces.
# Format: staged|unstaged|untracked|changes|state|severity|next_action
mq_git_status_snapshot() {
  local repo="${1:-.}"
  local porcelain staged unstaged untracked changes state severity next_action

  if ! git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf '0|0|0|0|NO_REPO|UNKNOWN|Open a Git repository'
    return 0
  fi

  porcelain="$(git -C "$repo" status --porcelain=v1 --untracked-files=normal 2>/dev/null || true)"
  staged="$(printf '%s\n' "$porcelain" | awk 'length($0) >= 2 && substr($0, 1, 1) != " " && substr($0, 1, 1) != "?" {count++} END {print count + 0}')"
  unstaged="$(printf '%s\n' "$porcelain" | awk 'length($0) >= 2 && substr($0, 1, 2) != "??" && substr($0, 2, 1) != " " {count++} END {print count + 0}')"
  untracked="$(printf '%s\n' "$porcelain" | awk 'substr($0, 1, 2) == "??" {count++} END {print count + 0}')"
  changes="$(printf '%s\n' "$porcelain" | awk 'length($0) >= 2 {count++} END {print count + 0}')"

  if (( changes == 0 )); then
    state="CLEAN"
    severity="STABLE"
    next_action="Nothing to commit"
  else
    state="DIRTY"
    if (( changes <= 2 )); then
      severity="LOW"
    elif (( changes <= 6 )); then
      severity="MEDIUM"
    elif (( changes <= 12 )); then
      severity="HIGH"
    else
      severity="CRITICAL"
    fi

    if (( unstaged > 0 || untracked > 0 )); then
      next_action="Review diff, then stage selected files"
    elif (( staged > 0 )); then
      next_action="Commit staged changes"
    else
      next_action="Review git status"
    fi
  fi

  printf '%s|%s|%s|%s|%s|%s|%s' \
    "$staged" "$unstaged" "$untracked" "$changes" "$state" "$severity" "$next_action"
}

# Returns the repo_state token reported by `mqlaunch status`, the dashboard and
# `mqlaunch version`: clean | dirty | not-a-git-repo.
#
# One derivation, because three surfaces answering "is this tree clean" three
# ways is the defect (#66). They used to ask `git diff --quiet HEAD`, which sees
# tracked changes only — so a checkout holding nothing but untracked files read
# as `clean` from `mqlaunch status` while `mqlaunch git`, which has always gated
# on `git status --porcelain`, treated the same tree as having changes.
#
# The snapshot above already counts untracked files and already distinguishes a
# non-checkout. This maps its vocabulary onto the reported one rather than
# deriving the answer a fourth time.
#
# `not-a-git-repo` also covers git being unavailable: without it there is no way
# to tell a checkout from any other directory, and the caller's options are the
# same either way.
mq_repo_state() {
  local repo="${1:-.}" state

  if ! command -v git >/dev/null 2>&1; then
    printf 'not-a-git-repo'
    return 0
  fi

  state="$(mq_git_status_snapshot "$repo" | cut -d'|' -f5)"
  case "$state" in
    CLEAN) printf 'clean' ;;
    DIRTY) printf 'dirty' ;;
    *) printf 'not-a-git-repo' ;;
  esac
}

# Handles surface git state.
# The repo argument is exercised by tests/git-status-contract-smoke.sh, which
# passes a temp checkout. ShellCheck only sees callers in this file, all of
# which take the default, so it reads the parameter as unused (SC2120).
# shellcheck disable=SC2120
surface_git_state() {
  local repo="${1:-.}"
  local snapshot count state
  snapshot="$(mq_git_status_snapshot "$repo")"
  count="$(printf '%s' "$snapshot" | cut -d'|' -f4)"
  state="$(printf '%s' "$snapshot" | cut -d'|' -f5)"

  if [[ "$state" == "CLEAN" ]]; then
    printf "Clean"
  elif [[ "$state" == "NO_REPO" ]]; then
    printf "No Git"
  else
    printf "Dirty (%s)" "$count"
  fi
}

# The mtime of a file as epoch seconds, or 0.
#
# GNU `stat -c` first, BSD `stat -f` second — not the other way round: on GNU
# stat, `-f` is "filesystem status" and succeeds, printing a mount report where
# a number was expected. The order is the whole point of the helper.
surface_file_mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0
}

# Where the last complete Pulse document lives.
#
# The same slot mqlaunch/lib/pulse/cache.sh writes — MQ_PULSE_CACHE wins,
# otherwise one file per checkout keyed on BASE_DIR. Duplicated here rather than
# sourced because this library is loaded under both bash and zsh and by every
# menu; pulling in the Pulse libraries for one path would be the wrong weight.
surface_pulse_cache_path() {
  if [[ -n "${MQ_PULSE_CACHE:-}" ]]; then
    printf '%s' "$MQ_PULSE_CACHE"
    return 0
  fi
  local key
  key="$(printf '%s' "${BASE_DIR:-${MACOS_SCRIPTS_HOME:-unknown}}" | cksum | cut -d" " -f1)"
  printf '%s/macos-scripts/pulse-%s.json' "${XDG_CACHE_HOME:-$HOME/.cache}" "$key"
}

# The overall state of the last Pulse run, when there is one worth showing.
#
# Prints PASS, WARN, FAIL or INCOMPLETE — the top-level `status` of the cached
# `mq.pulse.v1` document — or nothing when no document exists, it is older than
# MQ_HEALTH_MAX_AGE seconds (default one hour), or it carries no status. It
# reads a file; it runs no collector. A menu redraws on every keypress and
# cannot afford Pulse's four seconds, and a state it computed itself would be a
# second health engine next to the one docs/PULSE_CONTRACT.md already owns.
#
# Nothing rather than PASS when the document is missing or stale: absent is not
# healthy, and the frame falling back to its theme colour is the honest render.
#
# `cache_path` and `verdict`, not `path` and `status`: this file is sourced by
# the zsh launcher, and in zsh `path` is the array tied to PATH and `status` is
# the read-only alias of `$?`. `local path` emptied PATH for the rest of the
# call — `cksum` and `cut` in surface_pulse_cache_path went missing — and
# `local status` would have aborted the function outright.
surface_health_state() {
  local cache_path mtime now max_age verdict
  cache_path="$(surface_pulse_cache_path)"
  [[ -f "$cache_path" ]] || return 0

  max_age="${MQ_HEALTH_MAX_AGE:-3600}"
  mtime="$(surface_file_mtime "$cache_path")"
  now="$(date +%s)"
  (( now - mtime > max_age )) && return 0

  # The first `status` in the document is the overall one: document.sh emits it
  # right after `schema`, before any section holds an item of its own. `head`
  # as well as `-m1`: -m1 stops at the first matching line, but -o prints every
  # match on it, and a document on one line holds an item's status too.
  verdict="$(grep -o '"status": *"[A-Z]*"' "$cache_path" 2>/dev/null | head -n 1 | sed -E 's/.*"([A-Z]+)"$/\1/')"
  case "$verdict" in
    PASS|WARN|FAIL|INCOMPLETE) printf '%s' "$verdict" ;;
  esac
}

# The colour a health state tints the frame with, or nothing for a state that
# leaves the theme colour alone. FAIL is the error colour, WARN and INCOMPLETE
# the warning colour; PASS and unknown print nothing.
surface_health_color() {
  case "${1:-}" in
    FAIL) printf '%s' "${C_ERR:-}" ;;
    WARN|INCOMPLETE) printf '%s' "${C_WARN:-}" ;;
  esac
}

# Handles surface panel color.
#
# The frame is the health indicator: when the last Pulse run reported WARN or
# FAIL the panel border takes that colour, so the state reads in the corner of
# the eye before any row is read. Otherwise — PASS, no run, a stale run, or
# MQ_PANEL_HEALTH_TINT=0 — it is the theme's panel colour.
surface_panel_color() {
  # Was a hardcoded `\033[0;37m`, which made the panel the one surface element
  # a theme could not reach. C_PANEL is already empty when stdout is not a
  # terminal or NO_COLOR is set, so the tty guard lives in one place now.
  local tint
  if [[ -n "${C_PANEL:-}" && "${MQ_PANEL_HEALTH_TINT:-1}" != "0" ]]; then
    tint="$(surface_health_color "$(surface_health_state)")"
    if [[ -n "$tint" ]]; then
      printf '%s' "$tint"
      return 0
    fi
  fi
  printf '%s' "${C_PANEL:-}"
}

# Draws a panel's top border and, without the dashboard header, a
# host/user/mode/git row.
surface_panel_header() {
  local title="$1"
  local mode="${2:-$1}"
  local width="$3"
  local color="$4"
  local host user git_state

  host="$(hostname -s 2>/dev/null || echo unknown)"
  user="${USER:-unknown}"
  git_state="$(surface_git_state)"

  surface_top "$title" "$width" "$color"
  # The dashboard header above already shows host, user and git state.
  [[ "${MQ_USE_DASHBOARD_HEADER:-0}" == "1" ]] && return 0
  surface_row "Host: $host   User: $user   Mode: $mode   Git: $git_state" "$width" "$color"
  surface_row "" "$width" "$color"
}

# ------------------------------------------------------------
# Helpers
# ------------------------------------------------------------
repeat_char() {
  local count="$1"
  local char="$2"
  local i out=""
  # Build by concatenation, not `tr`: tr is byte-based, so under a non-UTF-8
  # locale it splits a multibyte box glyph (─ = E2 94 80) into lone bytes that
  # render as vertical replacement marks. Appending the char preserves it.
  (( count < 0 )) && count=0
  for (( i = 0; i < count; i++ )); do
    out+="$char"
  done
  printf '%s' "$out"
}

# Prints a dashed rule as wide as the menu box.
border() {
  printf '%s\n' "$(repeat_char "$BOX_INNER" "-")"
}

# Handles row.
#
# The padding exists so the box borders line up. Off a terminal there is no box,
# so it is trailing whitespace on every line — and the precision that comes with
# it truncates at BOX_INNER, which silently cuts long paths out of piped output.
row() {
  local text="$1"
  if mq_wants_plain_output; then
    printf '%s\n' "$text"
    return
  fi
  printf "%-*.*s\n" "$BOX_INNER" "$BOX_INNER" "$text"
}

# Prints a bold row, plain when plain output is wanted.
row_bold() {
  local text="$1"
  if mq_wants_plain_output; then
    printf '%s\n' "$text"
    return
  fi
  printf "${C_BOLD}%-*.*s${C_RESET}\n" "$BOX_INNER" "$BOX_INNER" "$text"
}

# Prints a bold menu title on a terminal, a plain row otherwise.
row_menu_title() {
  local text="$1"
  if [[ -t 1 ]]; then
    printf "\033[1m%-*.*s\033[0m\n" "$BOX_INNER" "$BOX_INNER" "$text"
  else
    row "$text"
  fi
}

# Prints a row with two 40-column cells.
row2() {
  local c1="$1"
  local c2="$2"
  row "$(printf '%-40s %-40s' "$c1" "$c2")"
}

# Prints a row with three 26-column cells.
row3() {
  local c1="$1"
  local c2="$2"
  local c3="$3"
  row "$(printf '%-26s %-26s %-26s' "$c1" "$c2" "$c3")"
}

# Prints a blank row.
empty_row() {
  printf '\n'
}

# Prints a left and a right-aligned value on one line.
header_dual_row() {
  local left="$1"
  local right="$2"
  local width left_width
  width="$(surface_terminal_width)"
  left_width=$(( width - 18 ))
  printf "%s %17s\n" "$(surface_pad "${left:0:$left_width}" "$left_width")" "$right"
}

# Waits for Enter, except when output is not interactive or MQ_NO_TUI is set.
pause_enter() {
  mq_menu_check_exit
  if _mq_menu_session_valid && [[ -f "$MQ_MENU_SESSION_DIR/back" ]]; then
    rm -f -- "$MQ_MENU_SESSION_DIR/back"
    return 0
  fi
  if [[ "${MQ_DEFER_MENU_PAUSE:-0}" == 1 || -n "${MQ_NO_TUI:-}" || ! -t 0 || ! -t 1 ]]; then
    return 0
  fi
  echo
  printf 'Press Enter to continue...'
  read -r _
}

# Wrap one completed menu action; CLI/JSON output remains byte-for-byte raw.
ui_run_with_result() {
  local label="$1" next="$2"
  shift 2
  local arg result_code=0 started ended elapsed result_kind
  if ! mq_has_interactive_tty; then
    "$@"
    return $?
  fi
  for arg in "$@"; do
    case "$arg" in --json|--json=*) "$@"; return $? ;; esac
  done
  if ! command -v ui_result_panel >/dev/null 2>&1; then
    # shellcheck source=ui/terminal-ui/mq-progress.sh
    source "$_MQ_UI_PROGRESS_LIB"
  fi
  # Wall clock: Python's monotonic clock starts near zero in each new process on
  # macOS, so two separate readings cannot be subtracted.
  started="$(/usr/bin/python3 -c 'import time; print(time.time_ns() // 1000000)' 2>/dev/null)" || started=""
  if "$@"; then result_code=0; else result_code=$?; fi
  ended="$(/usr/bin/python3 -c 'import time; print(time.time_ns() // 1000000)' 2>/dev/null)" || ended=""
  mq_menu_check_exit
  # Back from an interactive child returns directly to its caller's menu.
  if _mq_menu_session_valid && [[ -f "$MQ_MENU_SESSION_DIR/back" ]]; then
    return "$result_code"
  fi
  elapsed="unavailable"
  if [[ "$started" =~ ^[0-9]+$ && "$ended" =~ ^[0-9]+$ ]] && (( ended >= started )); then
    elapsed="$(LC_ALL=C awk -v ms="$(( ended - started ))" 'BEGIN { printf "%.1f s", ms / 1000 }')"
  fi
  result_kind=PASS
  (( result_code == 0 )) || result_kind=FAIL
  # Exit success means completion, not a claim that every reported check passed.
  ui_result_panel "$result_kind" "$result_kind · $label" \
    "Exit: $result_code" "Time: $elapsed" "Next: $next"
  return "$result_code"
}

# Reads a line into REPLY, with line editing under zsh on a terminal.
read_prompt() {
  local color_prompt="$1"
  local plain_prompt="${2:-$1}"

  REPLY=""
  if [[ -n "${ZSH_VERSION:-}" && -t 0 && -t 1 ]]; then
    vared -p "$plain_prompt" -c REPLY
  else
    printf "%b" "$color_prompt"
    IFS= read -r REPLY
  fi
}

# True when there is a terminal a human can answer a prompt on.
#
# The single definition of "interactive" for the whole surface. It used to be
# spelled out at each prompt, which is how the fzf pickers came to check that
# fzf was installed but never that anyone was there to use it — they blocked on
# their own stdin instead of exiting (#73).
mq_has_interactive_tty() {
  [[ -z "${MQ_NO_TUI:-}" && -t 0 && -t 1 ]]
}

# True when stdout is being read by something other than a terminal.
#
# Rendering and interactivity are separate axes, so this is deliberately not
# MQ_NO_TUI. MQ_NO_TUI answers "can I prompt?" and takes stdin into account;
# this answers "will anyone see box drawing?" and looks only at stdout. A human
# running `mqlaunch status | less` still has a terminal on stdin — but the
# banner is going into a pipe, and that is what decides how to render (#67).
mq_wants_plain_output() {
  [[ ! -t 1 ]]
}

# Draws the separator prompt and reads the menu choice into REPLY; fails without
# a terminal.
read_menu_choice() {
  mq_menu_check_exit
  local label="${2:-mqlaunch}"
  local hint="${3:-option or shown key}"
  local sep_width sep sep_color

  sep_width="$(surface_terminal_width)"
  sep="$(repeat_char "$sep_width" "─")"
  sep_color="$(surface_panel_color)"

  surface_menu_compact || printf '\n'
  printf "%b%s%b\n" "$sep_color" "$sep" "${C_RESET:-}"
  printf "%b%s > %b\n" "${C_TITLE:-}" "$label" "${C_RESET:-}"
  printf "%b%s%b\n" "$sep_color" "$sep" "${C_RESET:-}"
  printf "%b>> %s%b\n" "${C_DIM:-}" "$hint" "${C_RESET:-}"
  if [[ -t 0 && -t 1 ]]; then
    printf "\033[3A\r"
    printf "%b%s > %b" "${C_TITLE:-}" "$label" "${C_RESET:-}"
  fi

  REPLY=""
  mq_has_interactive_tty || return 1
  IFS= read -r REPLY || return 1
  mq_menu_selection_remember "$REPLY"
  if [[ -t 0 && -t 1 ]]; then
    printf "\033[2B\r\n"
  fi
}

# Sets terminal title.
set_terminal_title() {
  printf '\033]0;%s — %s\007' "$APP_TITLE" "$APP_SUBTITLE"
}

# Handles clear screen.
#
# Clearing a pipe is meaningless, and the escape sequence that would do it lands
# in the consumer's data as a cursor-control code. Same for the title sequence.
clear_screen() {
  mq_wants_plain_output && return 0

  if command -v tput >/dev/null 2>&1 && [[ -n "${TERM:-}" ]]; then
    tput clear 2>/dev/null || printf '\033[H\033[2J'
  else
    printf '\033[H\033[2J'
  fi
  set_terminal_title
}

# Prints the short host name.
short_host() {
  hostname -s 2>/dev/null || hostname
}

# Gets nickname.
get_nickname() {
  if [[ -f "$HOME/.mqlaunch_nickname" ]]; then
    cat "$HOME/.mqlaunch_nickname"
  else
    echo "${USER:-Användare}"
  fi
}

# Prints header.
# Cached dashboard header state. Rapid menu transitions — returning from a
# sub-menu (Back) or re-rendering after invalid input — would otherwise re-fork
# the dashboard subprocess (pmset + several git calls) on every loop tick. The
# cache reuses the last render within a short TTL so only genuinely fresh ticks
# pay the cost.
MQ_DASHBOARD_CACHE_OUTPUT=""
MQ_DASHBOARD_CACHE_KEY=""
MQ_DASHBOARD_CACHE_TS=0

# Invalidates the cached dashboard header. Call after an action that changes
# what the header reports (e.g. a commit) so the next render recomputes.
mq_dashboard_cache_invalidate() {
  MQ_DASHBOARD_CACHE_OUTPUT=""
  MQ_DASHBOARD_CACHE_KEY=""
  MQ_DASHBOARD_CACHE_TS=0
}

# Renders the dashboard header, reusing a cached render within MQ_DASHBOARD_CACHE_TTL
# seconds (default 5; set to 0 to disable caching). The cache key includes the
# working directory because the dashboard's git status depends on it.
print_dashboard_header() {
  local dashboard="$1"
  local layout="${2:-full}"
  local ttl now key force_color
  ttl="${MQ_DASHBOARD_CACHE_TTL:-5}"
  now="$(date +%s)"
  key="${APP_TITLE}|${APP_SUBTITLE}|${PWD}|${layout}"
  force_color=0
  if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    force_color=1
  fi

  if [[ "$ttl" != "0" \
        && -n "$MQ_DASHBOARD_CACHE_OUTPUT" \
        && "$MQ_DASHBOARD_CACHE_KEY" == "$key" \
        && $(( now - MQ_DASHBOARD_CACHE_TS )) -lt "$ttl" ]]; then
    printf '%s\n' "$MQ_DASHBOARD_CACHE_OUTPUT"
    return
  fi

  MQ_DASHBOARD_CACHE_OUTPUT="$(MQ_DASHBOARD_FORCE_COLOR="$force_color" MQ_DASHBOARD_LAYOUT="$layout" bash "$dashboard" "$APP_TITLE" "$APP_SUBTITLE" "ONLINE")"
  MQ_DASHBOARD_CACHE_KEY="$key"
  MQ_DASHBOARD_CACHE_TS="$now"
  printf '%s\n' "$MQ_DASHBOARD_CACHE_OUTPUT"
}

# Prints the terminal height, or 0 when it cannot be read. MQ_TERM_LINES
# overrides it, for tests and for terminals that misreport.
mq_terminal_lines() {
  local lines="${MQ_TERM_LINES:-}"
  [[ -n "$lines" ]] || lines="$(tput lines 2>/dev/null || true)"
  [[ "$lines" =~ ^[0-9]+$ ]] || lines=0
  printf '%s' "$lines"
}

# Compact spacing for headers, prompts and Main Menu. Breadcrumb submenu
# headings use the measured panel budget instead of this shared height cutoff.
surface_menu_compact() {
  local lines
  lines="$(mq_terminal_lines)"
  (( lines > 0 && lines <= 30 ))
}

surface_menu_section() {
  if [[ "${MQ_MENU_BUFFER_ACTIVE:-0}" == 1 ]]; then
    local MQ_MENU_ROW_KIND=h
    if [[ -z "$1" ]]; then
      MQ_MENU_ROW_KIND=g
      surface_row "$@"
    else
      surface_row "${C_TITLE:-}$1${C_RESET:-}$3" "$2" "$3"
    fi
    return 0
  fi
  # Main Menu retains its existing section behaviour and colours.
  surface_menu_compact && return 0
  surface_row "$@"
}

# Answers which dashboard header to draw: "full" or "compact".
#
# The full header is 38 lines. Drawn on every redraw it pushed the menu off a
# normal terminal, so it is shown once — on the first draw, when the window is
# tall enough to hold it and a menu — and again only on request (f in the main
# menu). An unknown height counts as tall: that keeps the old behaviour where
# nothing can be measured.
mq_header_layout() {
  local lines
  if [[ "${MQ_FULL_HEADER_REQUEST:-0}" == "1" ]]; then
    printf 'full'
    return
  fi
  if [[ "${MQ_HEADER_FULL_SHOWN:-0}" == "1" ]]; then
    printf 'compact'
    return
  fi
  lines="$(mq_terminal_lines)"
  if (( lines == 0 || lines >= ${MQ_FULL_HEADER_MIN_LINES:-45} )); then
    printf 'full'
  else
    printf 'compact'
  fi
}

# Records that the first header has been drawn. Exported so menus that run as
# child processes (workflows, tools) do not draw the full header again.
mq_header_mark_shown() {
  export MQ_HEADER_FULL_SHOWN=1
  MQ_FULL_HEADER_REQUEST=0
}

# Prints header.
#
# The banner, the logo and the dashboard panels are the product's face on a
# terminal and noise everywhere else. Suppressed as a whole rather than per
# element: a caller piping `mqlaunch status` wants the status, and 5.8 KB of box
# drawing ahead of it is what made the plain path unusable from a script (#67).
# The rows that follow are content and still print.
print_header() {
  mq_menu_check_exit
  if _mq_menu_session_valid; then
    rm -f -- "$MQ_MENU_SESSION_DIR/back"
  fi
  local dashboard nickname
  local BOX_INNER
  BOX_INNER="$(surface_terminal_width)"
  MQ_MENU_HEADER_ROWS=0

  mq_wants_plain_output && return 0

  if [[ "${MQ_USE_DASHBOARD_HEADER:-0}" == "1" ]]; then
    dashboard="${MACOS_SCRIPTS_HOME:-$HOME/macos-scripts}/ui/ascii/mqlaunch-dashboard-v7.1.sh"
    if [[ -f "$dashboard" ]]; then
      local layout
      layout="$(mq_header_layout)"
      print_dashboard_header "$dashboard" "$layout"
      mq_header_mark_shown
      MQ_MENU_HEADER_ROWS="$(printf '%s\n' "$MQ_DASHBOARD_CACHE_OUTPUT" | wc -l | tr -d ' ')"
      if ! surface_menu_compact; then
        printf '\n'
        MQ_MENU_HEADER_ROWS=$(( MQ_MENU_HEADER_ROWS + 1 ))
      fi
      return
    fi
  fi

  nickname="$(get_nickname)"

  clear_screen
  border
  header_dual_row "$APP_TITLE" "        .-."
  header_dual_row "$APP_SUBTITLE" "       (o o)"
  header_dual_row "$APP_AUTHOR" "       | O \\"
  header_dual_row "Hej, $nickname!" "        \\   \\"
  header_dual_row "" "         \`~~~'"
  border
  MQ_MENU_HEADER_ROWS=7
}

# Prints footer.
#
# Host, user and wall-clock time are screen furniture, not results, and the
# timestamp makes otherwise identical piped output differ on every run.
print_footer() {
  local now host user_name

  mq_wants_plain_output && return 0

  now="$(date '+%Y-%m-%d %H:%M:%S')"
  host="$(short_host)"
  user_name="${USER:-unknown}"

  printf '\n'
  row "Host: ${host}   User: ${user_name}"
  row "Time: ${now}"
}

# Prints main footer.
print_main_footer() {
  local now host user_name
  now="$(date '+%Y-%m-%d %H:%M:%S')"
  host="$(short_host)"
  user_name="${USER:-unknown}"

  printf '\n'
  row "Host: ${host}   User: ${user_name}"
  row "Time: ${now}"
  row "X. Exit launcher"
  border
}

# Diagnostic logger for observability. Silent unless MQ_DEBUG is set to a
# non-empty, non-"0"/"false"/"no"/"off" value. Writes to stderr so it never
# corrupts rendered stdout, and always returns 0 — so it is safe as an
# `... || mq_debug "why"` tail on a best-effort command without changing that
# command's (non-fatal) control flow. Use it instead of swallowing an
# *unexpected* failure with `2>/dev/null || true`. Expected-empty results
# (no upstream, no tags) should stay silent.
mq_debug() {
  case "${MQ_DEBUG:-}" in
    ''|0|false|no|off) return 0 ;;
  esac
  printf '%b[mq-debug %s]%b %s\n' "${C_DIM:-}" "$(date '+%H:%M:%S')" "${C_RESET:-}" "$*" >&2
  return 0
}

# Prints a line in the OK colour.
ui_ok() {
  printf "%b%s%b\n" "$C_OK" "$1" "$C_RESET"
}

# Prints a line in the warning colour.
ui_warn() {
  printf "%b%s%b\n" "$C_WARN" "$1" "$C_RESET"
}

# Prints a line in the error colour to stderr.
ui_err() {
  printf "%b%s%b\n" "$C_ERR" "$1" "$C_RESET" >&2
}

# Prints a line in the info colour.
ui_info() {
  printf "%b%s%b\n" "$C_INFO" "$1" "$C_RESET"
}

# Braille frames, deliberately the same set rich uses on the mq-agent side, so
# `mqlaunch mq-agent 4` and a shell menu waiting on gh look like one tool.
MQ_SPINNER_FRAMES=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)

# Runs a command and animates a spinner while it works.
#
#   ui_spinner "Reading pull requests" gh pr list --state open
#
# The shell surface had no progress primitive at all: every menu that shelled
# out to gh (~0.75s per call), ollama (tens of seconds) or a test run simply
# went quiet, and a quiet terminal reads as a hang. mq-agent has had
# console.status for this since it grew rich panels; this is the same idea for
# the half of the stack written in shell.
#
# Three promises, locked by tests/ui-spinner-smoke.sh:
#
#   * the wrapped command's exit status is returned unchanged, so this composes
#     with the delegated-exit-code contract instead of fighting it
#   * stdout and stderr pass through untouched — frames go to /dev/tty, never
#     into a pipe (the same rule the banner follows, docs/RUNTIME_AUTHORITY.md),
#     so `repos="$(ui_spinner 'Fetching' gh repo list)"` animates *and* captures
#   * nothing is drawn unless there is a terminal to draw on
#
# Two limits come from running the command in the background, and both are
# deliberate: it cannot wrap something that prompts on stdin, and variables it
# sets do not reach the caller. Wrap the slow, silent, non-interactive part —
# that is the part you are waiting on anyway.
#
# The cursor is left visible on purpose. Hiding it means restoring it, and the
# only reliable restore is an INT/TERM trap — which gitlaunch and the git menu
# already use to put a repo back on its base branch. A spinner that clobbers
# that trap trades a cosmetic win for a real one, and a terminal left without a
# cursor is worse than one that kept it.
ui_spinner() {
  local label="$1"
  shift

  if [[ $# -eq 0 ]]; then
    ui_err "ui_spinner: no command given"
    return 2
  fi

  # What a spinner needs is a terminal to draw *on*, which is not the same as a
  # terminal on stdout — the whole point is that `out="$(ui_spinner … )"` still
  # animates while the caller keeps the output. So this gates on /dev/tty, not
  # on mq_wants_plain_output. No controlling terminal (CI, a hook, a pipeline
  # with no tty at all) means no audience, and then no animation.
  if [[ -n "${MQ_NO_SPINNER:-}" || -n "${MQ_NO_TUI:-}" ]] || ! { true >/dev/tty; } 2>/dev/null; then
    "$@"
    return $?
  fi

  # zsh in monitor mode announces every background job ("[1] 12345"). The menus
  # run as scripts, where monitor is already off, but mq-ui.sh is sourceable.
  if [[ -n "${ZSH_VERSION:-}" ]]; then
    setopt local_options no_monitor
  fi

  local width max_label
  width="$(surface_terminal_width)"
  max_label=$((width - 4))
  if ((max_label > 0)) && ((${#label} > max_label)); then
    label="${label:0:$((max_label - 1))}…"
  fi

  "$@" &
  local pid=$!
  local frame rc=0

  while kill -0 "$pid" 2>/dev/null; do
    for frame in "${MQ_SPINNER_FRAMES[@]}"; do
      kill -0 "$pid" 2>/dev/null || break
      printf '\r%b%s%b %s\033[K' "${C_INFO:-}" "$frame" "${C_RESET:-}" "$label" >/dev/tty
      sleep "${MQ_SPINNER_INTERVAL:-0.08}"
    done
  done

  # `|| rc=$?` because a caller under `set -e` must not die on the wrapped
  # command's failure before we have had a chance to clean the line.
  wait "$pid" || rc=$?
  printf '\r\033[K' >/dev/tty
  return "$rc"
}
