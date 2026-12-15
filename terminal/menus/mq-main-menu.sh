#!/usr/bin/env bash

: "${BASE_DIR:=${MACOS_SCRIPTS_HOME:-$HOME/macos-scripts}}"

# Checks whether main menu is sourced.
main_menu_is_sourced() {
  if [[ -n "${ZSH_EVAL_CONTEXT:-}" ]]; then
    [[ ":$ZSH_EVAL_CONTEXT:" == *:file:* ]]
    return
  fi

  [[ "${BASH_SOURCE[0]:-}" != "$0" ]]
}

# Runs this menu through the mqlaunch launcher when the file is executed
# directly.
main_menu_direct_entry() {
  local base_dir launcher
  base_dir="${MACOS_SCRIPTS_HOME:-$HOME/macos-scripts}"
  launcher="$base_dir/terminal/launchers/mqlaunch.sh"

  if [[ -x "$launcher" ]]; then
    exec "$launcher" "${1:-menu}"
  elif [[ -f "$launcher" ]]; then
    exec zsh "$launcher" "${1:-menu}"
  fi

  echo "Missing launcher: $launcher" >&2
  exit 1
}

# Prints main menu.
print_main_menu() {
  print_header
  render_main_menu_panel
  # The dashboard header carries the figures and the status this box repeated.
  [[ "${MQ_USE_DASHBOARD_HEADER:-0}" == "1" ]] || render_command_surface
}

# Formats action word for the compact terminal surface.
surface_action_word() {
  local index="$1"
  case $(( index % 10 )) in
    0) printf "routing" ;;
    1) printf "loading" ;;
    2) printf "opening" ;;
    3) printf "mapping" ;;
    4) printf "syncing" ;;
    5) printf "priming" ;;
    6) printf "launching" ;;
    7) printf "resolving" ;;
    8) printf "decoding" ;;
    *) printf "activating" ;;
  esac
}

# Gives selected submenu actions a stable, searchable terminal label.
surface_choice_summary() {
  local context="$1"
  local selected="$2"

  case "$context:$selected" in
    mqobsidian:12|mqobsidian:triage)
      printf "option 12: learning inbox triage"
      ;;
    mqobsidian:13|mqobsidian:views|mqobsidian:regenerate)
      printf "option 13: regenerate memory views"
      ;;
  esac
}

# Formats accept scramble for the compact terminal surface.
surface_accept_scramble() {
  local color="$1"
  local selected="$2"
  local summary="${3:-}"
  local frame start word
  start=$(( RANDOM % 10 ))

  for frame in 1 2 3 4 5 6; do
    word="$(surface_action_word $(( start + frame )))"
    printf "\r\033[2K%b>> %-10s %s%b" "$color" "$word" "$selected" "$C_RESET"
    sleep 0.025
  done

  if [[ -n "$summary" ]]; then
    printf "\r\033[2K%b>> %s%b" "$C_OK" "$summary" "$C_RESET"
  else
    word="$(surface_action_word $(( start + 7 )))"
    printf "\r\033[2K%b>> %-10s %s%b" "$C_OK" "$word" "$selected" "$C_RESET"
  fi
  sleep 0.04
}

# Renders the main menu panel view for terminal output.
render_main_menu_panel() {
  local width panel_color host user git_state mode
  width="$(surface_terminal_width)"

  panel_color="$(surface_panel_color)"

  host="$(hostname -s 2>/dev/null || echo unknown)"
  user="${USER:-unknown}"
  git_state="$(surface_git_state)"
  mode="Main"

  # One colour per section heading so the three groups read apart at a glance.
  # Not OK/WARN/ERR: those mean status, and green CORE would read as "healthy".
  # Each heading hands back to the frame colour so the right border keeps it.
  local c_core="" c_quick="" c_discover=""
  # Defaults assigned outside "${...:-...}": zsh keeps $'...' literal there.
  if [[ -n "${C_RESET:-}" ]]; then
    c_core="${MQ_COLOR_SECTION_CORE:-}"
    [[ -n "$c_core" ]] || c_core=$'\033[1;33m'
    c_quick="${MQ_COLOR_SECTION_QUICK:-}"
    [[ -n "$c_quick" ]] || c_quick=$'\033[1;36m'
    c_discover="${MQ_COLOR_SECTION_DISCOVER:-}"
    [[ -n "$c_discover" ]] || c_discover=$'\033[1;35m'
  fi

  surface_top "Main Menu" "$width" "$panel_color"
  # Under the dashboard header host, user and git state are already on screen.
  if [[ "${MQ_USE_DASHBOARD_HEADER:-0}" != "1" ]]; then
    surface_row "Host: $host   User: $user   Mode: $mode   Git: $git_state" "$width" "$panel_color"
    surface_menu_section "" "$width" "$panel_color"
  fi

  surface_menu_section "${c_core}CORE${C_RESET}${panel_color}" "$width" "$panel_color"
  surface_split_row "1. Workflows" "2. System" "$width" "$panel_color"
  surface_split_row "3. Git" "4. Release" "$width" "$panel_color"
  surface_split_row "5. Dev" "6. Repos" "$width" "$panel_color"
  surface_split_row "7. MQ HAL" "8. Agent" "$width" "$panel_color"
  surface_split_row "9. MQ Obsidian" "10. Recommendations" "$width" "$panel_color"

  surface_row "" "$width" "$panel_color"
  surface_menu_section "${c_quick}QUICK ACCESS${C_RESET}${panel_color}" "$width" "$panel_color"
  surface_split_row "p. Performance" "n. Network" "$width" "$panel_color"
  surface_split_row "h. Health Check" "z. Restart mqlaunch" "$width" "$panel_color"
  surface_split_row "v. VS Code MQ (Keychain)" "f. Full header" "$width" "$panel_color"

  surface_menu_section "" "$width" "$panel_color"
  surface_menu_section "${c_discover}DISCOVER${C_RESET}${panel_color}" "$width" "$panel_color"
  surface_split_row "/  Palette" "?  Help index" "$width" "$panel_color"
  surface_split_row "<command>  Run mqlaunch" "!<command>  Run shell" "$width" "$panel_color"
  surface_split_row "more: mqlaunch help" "x. Exit" "$width" "$panel_color"

  if [[ "${MQ_USE_DASHBOARD_HEADER:-0}" != "1" ]]; then
    surface_menu_section "" "$width" "$panel_color"
    surface_row "Ready: choose number, type command, / palette, ? help" "$width" "$panel_color"
  fi
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Formats dual figure row for the compact terminal surface.
surface_dual_figure_row() {
  local left_art="$1"
  local right_art="$2"
  local right="$3"
  local width="$4"
  local surface_color="$5"
  local left_color="$6"
  local right_color="$7"
  local inner left_width right_width art_width art_col right_pad gap
  inner=$(( width - 4 ))
  left_width=$(( inner / 2 ))
  right_width=$(( inner - left_width - 1 ))
  gap="  "
  art_width=$(( ${#left_art} + ${#gap} + ${#right_art} ))
  art_col=$(( (left_width - art_width) / 2 ))
  (( art_col < 1 )) && art_col=1
  right_pad=$(( left_width - art_col - art_width ))
  (( right_pad < 0 )) && right_pad=0

  printf "%b│ %s%b%s%b%s%b%s%b%s %s │%b\n" \
    "$surface_color" \
    "$(repeat_char "$art_col" " ")" \
    "$left_color" \
    "$left_art" \
    "$surface_color" \
    "$gap" \
    "$right_color" \
    "$right_art" \
    "$surface_color" \
    "$(repeat_char "$right_pad" " ")" \
    "$(surface_pad "$right" "$right_width")" \
    "$C_RESET"
}

# Formats compact dual figure row for the compact terminal surface.
surface_compact_dual_figure_row() {
  local left_art="$1"
  local right_art="$2"
  local width="$3"
  local surface_color="$4"
  local left_color="$5"
  local right_color="$6"
  local inner art_width art_col right_pad gap
  inner=$(( width - 4 ))
  gap="  "
  art_width=$(( ${#left_art} + ${#gap} + ${#right_art} ))
  art_col=$(( (inner - art_width) / 2 ))
  (( art_col < 1 )) && art_col=1
  right_pad=$(( inner - art_col - art_width ))
  (( right_pad < 0 )) && right_pad=0

  printf "%b│ %s%b%s%b%s%b%s%b%s │%b\n" \
    "$surface_color" \
    "$(repeat_char "$art_col" " ")" \
    "$left_color" \
    "$left_art" \
    "$surface_color" \
    "$gap" \
    "$right_color" \
    "$right_art" \
    "$surface_color" \
    "$(repeat_char "$right_pad" " ")" \
    "$C_RESET"
}

# Renders the command surface view for terminal output.
render_command_surface() {
  local USER_NAME HOST_NAME TIME SURFACE_COLOR FIGURE_COLOR ALT_FIGURE_COLOR width git_state tip activity system_state
  USER_NAME="${USER:-$(whoami)}"
  HOST_NAME="$(hostname -s)"
  TIME="$(date '+%Y-%m-%d %H:%M:%S')"
  width="$(surface_terminal_width)"
  MQ_SURFACE_WIDTH="$width"
  git_state="$(surface_git_state)"
  system_state="System: Stable"
  activity="Activity: Monitoring"
  if [[ "$git_state" == Dirty* ]]; then
    tip="Review git changes"
  else
    tip="Run help to see index"
  fi

  SURFACE_COLOR="$(surface_panel_color)"
  if [[ -t 1 ]]; then
    FIGURE_COLOR="$C_OK"
    ALT_FIGURE_COLOR="$C_WARN"
  else
    FIGURE_COLOR=""
    ALT_FIGURE_COLOR=""
  fi

  surface_top "Command Surface v3" "$width" "$SURFACE_COLOR"
  if (( width < 56 )); then
    surface_row "Welcome back ${USER_NAME}!" "$width" "$SURFACE_COLOR"
    if (( width >= 44 )); then
      surface_compact_dual_figure_row "▄▄████▄▄" " ▄▄██▄▄ " "$width" "$SURFACE_COLOR" "$FIGURE_COLOR" "$ALT_FIGURE_COLOR"
      surface_compact_dual_figure_row "████████" "█▀████▀█" "$width" "$SURFACE_COLOR" "$FIGURE_COLOR" "$ALT_FIGURE_COLOR"
      surface_compact_dual_figure_row "██▄██▄██" "██▀██▀██" "$width" "$SURFACE_COLOR" "$FIGURE_COLOR" "$ALT_FIGURE_COLOR"
      surface_compact_dual_figure_row " ▄█▀▀█▄ " " ▀▄██▄▀ " "$width" "$SURFACE_COLOR" "$FIGURE_COLOR" "$ALT_FIGURE_COLOR"
    fi
    surface_row "$system_state | Git: $git_state" "$width" "$SURFACE_COLOR"
    surface_row "$activity" "$width" "$SURFACE_COLOR"
    surface_row "Host: ${HOST_NAME} | User: ${USER_NAME}" "$width" "$SURFACE_COLOR"
    surface_row "Time: ${TIME} | X. Exit launcher" "$width" "$SURFACE_COLOR"
    surface_row "Tip: $tip" "$width" "$SURFACE_COLOR"
  else
    surface_split_row "Welcome back ${USER_NAME}!" "Tips: $tip" "$width" "$SURFACE_COLOR"
    surface_split_row "Mode: Interactive" "Git: $git_state" "$width" "$SURFACE_COLOR"
    surface_menu_section "" "$width" "$SURFACE_COLOR"
    surface_dual_figure_row "▄▄████▄▄" " ▄▄██▄▄ " "" "$width" "$SURFACE_COLOR" "$FIGURE_COLOR" "$ALT_FIGURE_COLOR"
    surface_dual_figure_row "████████" "█▀████▀█" "$system_state" "$width" "$SURFACE_COLOR" "$FIGURE_COLOR" "$ALT_FIGURE_COLOR"
    surface_dual_figure_row "██▄██▄██" "██▀██▀██" "Repo: macos-scripts" "$width" "$SURFACE_COLOR" "$FIGURE_COLOR" "$ALT_FIGURE_COLOR"
    surface_dual_figure_row " ▄█▀▀█▄ " " ▀▄██▄▀ " "$activity" "$width" "$SURFACE_COLOR" "$FIGURE_COLOR" "$ALT_FIGURE_COLOR"
    surface_menu_section "" "$width" "$SURFACE_COLOR"
    surface_split_row "Host: ${HOST_NAME}" "User: ${USER_NAME}" "$width" "$SURFACE_COLOR"
    surface_split_row "Time: ${TIME}" "X. Exit launcher" "$width" "$SURFACE_COLOR"
  fi
  surface_bottom "$width" "$SURFACE_COLOR"
}

# Opens the command palette when available, otherwise falls back to help.
open_command_palette_or_help() {
  if command -v run_command_palette >/dev/null 2>&1; then
    run_command_palette
  elif command -v open_help_center_menu >/dev/null 2>&1; then
    open_help_center_menu
  elif command -v show_command_index >/dev/null 2>&1; then
    show_command_index
  else
    printf 'Command palette not available. Run: mqlaunch help\n' >&2
    pause_enter
    return 1
  fi
}

# Opens the help center when available, otherwise falls back to command help.
open_help_or_index() {
  if command -v open_help_center_menu >/dev/null 2>&1; then
    open_help_center_menu
  elif command -v show_command_index >/dev/null 2>&1; then
    show_command_index
  elif command -v show_help >/dev/null 2>&1; then
    show_help
  else
    printf 'Help is not available. Run: mqlaunch help\n' >&2
    pause_enter
    return 1
  fi
}

# Routes the main menu selection to the matching action.
handle_main_menu_choice() {
  local choice="$1"
  local original normalized

  original="$choice"
  normalized="$(printf '%s' "$choice" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | tr '[:upper:]' '[:lower:]')"

  case "$normalized" in
    # CORE — stable numbering. Do not renumber without migration notes.
    1) run_mqworkflows ;;
    2) open_system_menu ;;
    3) open_git_menu ;;
    4) open_release_menu ;;
    5) open_dev_menu ;;
    6) "$BASE_DIR/bin/mqlaunch" hub ;;
    7)
      # shellcheck source=/dev/null
      source "$BASE_DIR/terminal/bridges/hal-bridge.sh"
      mq_hal_main
      ;;
    8) open_agent_menu ;;
    9) mq_obsidian_menu_main ;;
    10) recommendations_menu_main ;;

    # QUICK ACCESS
    p) open_performance_menu ;;
    n) show_network_info ;;
    h) system_check ;;
    v) bash "$BASE_DIR/tools/scripts/start-vscode-mq.sh" "$PWD"; pause_enter ;;
    z) restart_mqlaunch ;;
    f)
      # Read by mq_header_layout in mq-ui.sh on the next redraw.
      # shellcheck disable=SC2034
      MQ_FULL_HEADER_REQUEST=1
      ;;
    /|/.|/\ palette|/.\ palette) open_command_palette_or_help ;;
    \?|\?.|\?\ help|\?.\ help\ index) open_help_or_index ;;

    # Kept for muscle memory — not shown in the front panel.
    r) "$BASE_DIR/bin/mqlaunch" repl ;;
    a)
      "$BASE_DIR/tools/scripts/hal-terminal-guide.sh"
      if [[ -f "$HOME/.hal_nav" ]]; then
        local _hal_target
        _hal_target="$(cat "$HOME/.hal_nav")"
        rm -f "$HOME/.hal_nav"
        if [[ -d "$_hal_target" ]]; then
          cd "$_hal_target" || true
          printf 'HAL: navigated to %s\n' "$_hal_target"
          sleep 1
        fi
      fi
      ;;
    g) open_agent_menu ;;

    # EXIT
    x)
      echo "Exiting ${APP_TITLE}..."
      exit 0
      ;;

    *)
      if handle_main_prompt_command "$normalized" "$original"; then
        return 0
      fi
      ;;
  esac
}

# Routes main prompt command input to the matching action.
handle_main_prompt_command() {
  local normalized="$1"
  local original="$2"

  [[ -z "${normalized// }" ]] && return 0

  if [[ "$original" == "!"* ]]; then
    local shell_command
    shell_command="$(printf '%s' "${original#!}" | sed 's/^[[:space:]]*//')"

    if [[ -z "$shell_command" ]]; then
      echo "ERROR: shell command required after !"
      pause_enter
      return 2
    fi

    run_main_shell_command "$shell_command"
    return 0
  fi

  case "$normalized" in
    workflows|workflow|wf) run_mqworkflows; return 0 ;;
    system|sys) open_system_menu; return 0 ;;
    git|git-menu|gitmenu) open_git_menu; return 0 ;;
    release|rel) open_release_menu; return 0 ;;
    dev) open_dev_menu; return 0 ;;
    palette|find|/|/.|/\ palette|/.\ palette) open_command_palette_or_help; return 0 ;;
    help|h|\?|\?.|\?\ help|\?.\ help\ index|commands|index) open_help_or_index; return 0 ;;
    perf|performance) open_performance_menu; return 0 ;;
    net|network|ip) show_network_info; return 0 ;;
    check|health|system\ check) system_check; return 0 ;;
    vscode|vs-code|code-mq) bash "$BASE_DIR/tools/scripts/start-vscode-mq.sh" "$PWD"; pause_enter; return 0 ;;
    "hal "*)
      local _hal_args="${original#hal }"
      # shellcheck source=/dev/null
      source "$BASE_DIR/terminal/bridges/hal-bridge.sh"
      mq_hal_main "$_hal_args"
      pause_enter
      return 0
      ;;
    hal)
      # shellcheck source=/dev/null
      source "$BASE_DIR/terminal/bridges/hal-bridge.sh"
      mq_hal_main
      pause_enter
      return 0
      ;;
    apps) "$BASE_DIR/tools/scripts/hal-terminal-guide.sh"; return 0 ;;
    applications) open_applications_folder; return 0 ;;
    repl|r) "$BASE_DIR/bin/mqlaunch" repl; return 0 ;;
    restart|reload|relaunch|z) restart_mqlaunch; return 0 ;;
    agent|mq-agent|g) open_agent_menu; return 0 ;;
    obsidian|mqobsidian|memory-menu|mq-memory) mq_obsidian_menu_main; return 0 ;;
    recommendations|recommend|rec) recommendations_menu_main; return 0 ;;
    agent\ score|score) (cd "$HOME/mq-agent" && env -u VIRTUAL_ENV UV_NO_CONFIG=1 uv --project "$HOME/mq-agent" run mq-agent score .); pause_enter; return 0 ;;
    agent\ signal|signal) (cd "$HOME/mq-agent" && env -u VIRTUAL_ENV UV_NO_CONFIG=1 uv --project "$HOME/mq-agent" run mq-agent signal .); pause_enter; return 0 ;;
    agent\ audit|audit) (cd "$HOME/mq-agent" && env -u VIRTUAL_ENV UV_NO_CONFIG=1 uv --project "$HOME/mq-agent" run mq-agent audit .); pause_enter; return 0 ;;
    agent\ doctor|doctor) (cd "$HOME/mq-agent" && env -u VIRTUAL_ENV UV_NO_CONFIG=1 uv --project "$HOME/mq-agent" run mq-agent doctor); pause_enter; return 0 ;;
    agent\ release-check|release-check) (cd "$HOME/mq-agent" && env -u VIRTUAL_ENV UV_NO_CONFIG=1 uv --project "$HOME/mq-agent" run mq-agent release-check); pause_enter; return 0 ;;
    agent\ mcp-status|mcp-status) (cd "$HOME/mq-agent" && env -u VIRTUAL_ENV UV_NO_CONFIG=1 uv --project "$HOME/mq-agent" run mq-agent mcp status); pause_enter; return 0 ;;
    agent\ mcp-tools|mcp-tools) (cd "$HOME/mq-agent" && env -u VIRTUAL_ENV UV_NO_CONFIG=1 uv --project "$HOME/mq-agent" run mq-agent mcp tools); pause_enter; return 0 ;;
    mcp-start) _mcp_start; pause_enter; return 0 ;;
    mcp-stop) _mcp_stop; pause_enter; return 0 ;;
    docfunc|document-functions|document\ functions|docs|docs-preview) "$BASE_DIR/terminal/menus/mq-tools-menu.sh" docfunc; return 0 ;;
    docwrite|document-functions-write|update-comments|update\ comments) "$BASE_DIR/terminal/menus/mq-tools-menu.sh" docwrite; return 0 ;;
    workspace|snapshots|workspace\ snapshots) run_mqworkflows workspace; return 0 ;;
    clear|cls) clear; return 0 ;;
    version|ver) show_version_info || true; return 0 ;;
    notes|changelog|release\ notes) show_release_notes || true; return 0 ;;
    about|status|dashboard) show_about_dashboard || true; return 0 ;;
    bundle|debug|debug-bundle|support) run_debug_bundle || true; return 0 ;;
    repo|base|macos-scripts) open_base_dir; return 0 ;;
    guide|terminal-guide) open_terminal_guide; return 0 ;;
    ask\ *|/ask\ *)
      local _ask_args="${original#* }"
      "$BASE_DIR/tools/scripts/ask.sh" "$_ask_args"
      pause_enter
      return 0
      ;;
    ask|/ask)
      "$BASE_DIR/tools/scripts/ask.sh"
      pause_enter
      return 0
      ;;
    chat|/chat)
      "$BASE_DIR/tools/scripts/chat.sh"
      return 0
      ;;
    skills|skill|skills\ audit)
      "$BASE_DIR/tools/scripts/mq-skills.py" audit
      pause_enter
      return 0
      ;;
    skills\ validate|skill\ validate)
      "$BASE_DIR/tools/scripts/mq-skills.py" validate
      pause_enter
      return 0
      ;;
    skills\ ecosystem|skill\ ecosystem|skills\ validate\ ecosystem)
      "$BASE_DIR/tools/scripts/mq-skills.py" validate --ecosystem
      pause_enter
      return 0
      ;;
    repos\ list|repo\ list)
      "$BASE_DIR/tools/scripts/mq-repos.py" list
      pause_enter
      return 0
      ;;
    repos\ status|repo\ status)
      "$BASE_DIR/tools/scripts/mq-repos.py" status
      pause_enter
      return 0
      ;;
    repos\ diff|repos\ diff-summary|repo\ diff-summary)
      "$BASE_DIR/tools/scripts/mq-repos.py" diff-summary
      pause_enter
      return 0
      ;;
  esac

  if command -v dispatch_cli_command >/dev/null 2>&1; then
    local command_status
    # zsh-style splitting is intentional when this menu is sourced by mqlaunch.
    # shellcheck disable=SC2086
    dispatch_cli_command ${=normalized}
    command_status=$?
    (( command_status == 0 )) && return 0
    # Dispatch has already said what went wrong — "Unknown command" for a word
    # it does not know, or the command's own error. Reporting it again printed
    # the error twice and called failing known commands unknown.
    pause_enter
    return "$command_status"
  fi

  printf 'ERROR: Unknown command: %s\n' "$original" >&2
  printf 'Run: mqlaunch help\n' >&2
  pause_enter
  return 127
}

# Runs main shell command. Shell execution is explicit: prefix input with !.
run_main_shell_command() {
  local command_line="$1"
  local shell_bin="${SHELL:-/bin/zsh}"

  echo
  printf "%b[shell]%b %s\n" "$C_INFO" "$C_RESET" "$command_line"
  echo
  "$shell_bin" -lc "$command_line"
  pause_enter
}

# Reads main choice from user input or stdin.
read_main_choice() {
  local label="${1:-mqlaunch}"
  local prompt_line prompt_hint prompt_color prompt_width prompt_text summary
  prompt_width="${MQ_SURFACE_WIDTH:-$(surface_terminal_width)}"
  prompt_line="$(repeat_char "$prompt_width" "─")"
  prompt_hint=">> ${2:-option or shown key}"
  prompt_text="${label} > "

  prompt_color="$(surface_panel_color)"

  if [[ -t 0 && -t 1 ]]; then
    printf "%b%s%b\n" "$prompt_color" "$prompt_line" "$C_RESET"
    printf "%b%s%b\n" "$C_TITLE" "$prompt_text" "$C_RESET"
    printf "%b%s%b\n" "$prompt_color" "$prompt_line" "$C_RESET"
    printf "%b%s%b\n" "$C_OK" "$prompt_hint" "$C_RESET"
    printf "\033[3A\r\033[2K%b%s%b" "$C_TITLE" "$prompt_text" "$C_RESET"
    if ! IFS= read -r choice; then
      printf "\033[2B\r"
      return 1
    fi
    printf "\033[2B\r"
  else
    printf "%b%s%b\n" "$prompt_color" "$prompt_line" "$C_RESET"
    printf "%b%s%b" "$C_TITLE" "$prompt_text" "$C_RESET"
    if ! IFS= read -r choice; then
      return 1
    fi
    printf "%b%s%b\n" "$prompt_color" "$prompt_line" "$C_RESET"
    printf "%b%s%b\n" "$C_OK" "$prompt_hint" "$C_RESET"
  fi

  mq_menu_selection_remember "$choice"
  summary="$(surface_choice_summary "$label" "${choice:-menu}")"
  if [[ -n "$choice" ]]; then
    surface_accept_scramble "$C_WARN" "$choice" "$summary"
    printf "\n"
  fi
}

# Shows the main menu and handles choices until the user leaves.
main_loop() {
  local choice

  while true; do
    print_main_menu
    read_main_choice "mqlaunch" "option, command, / palette, ? help, !shell, x exit" || return
    echo
    handle_main_menu_choice "$choice"
  done
}

if ! main_menu_is_sourced; then
  main_menu_direct_entry "$@"
fi
