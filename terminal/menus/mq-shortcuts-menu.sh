#!/usr/bin/env bash

BASE_DIR="${MACOS_SCRIPTS_HOME:-${HOME}/macos-scripts}"
UI_LIB="$BASE_DIR/ui/terminal-ui/mq-ui.sh"
SHORTCUTS_SCRIPT="$BASE_DIR/automation/shortcuts/mqshortcuts.sh"

# Read by ui/terminal-ui/mq-ui.sh, which this script sources below.
# ShellCheck cannot follow a source, so it sees assignments nothing reads.
# shellcheck disable=SC2034
APP_TITLE="MQ Shortcuts"
# shellcheck disable=SC2034
APP_SUBTITLE="macOS Shortcuts Workspace"
# shellcheck disable=SC2034
APP_AUTHOR="Author Mattias Camner"
# shellcheck disable=SC2034
BOX_INNER=88

if [[ -f "$UI_LIB" ]]; then
  # shellcheck disable=SC1090
  source "$UI_LIB"
else
  echo "Missing UI library: $UI_LIB" >&2
  exit 1
fi

# Verifies the required shortcuts script helper is available before continuing.
require_shortcuts_script() {
  if [[ ! -x "$SHORTCUTS_SCRIPT" ]]; then
    print_header
    row_bold "SHORTCUTS"
    empty_row
    row "Missing or non-executable script:"
    row " $SHORTCUTS_SCRIPT"
    row "Run:"
    row " chmod +x $SHORTCUTS_SCRIPT"
    print_footer
    pause_enter
    return 1
  fi
}

# Runs shortcuts screen.
run_shortcuts_screen() {
  local title="$1"
  shift

  require_shortcuts_script || return 1

  print_header
  row_bold "$title"
  empty_row

  if ! "$SHORTCUTS_SCRIPT" "$@"; then
    echo
    row "Shortcuts command failed."
  fi

  print_footer
  pause_enter
}

# Lists shortcuts, optionally only those in one folder.
list_shortcuts_menu() {
  local folder=""

  print_header
  row_bold "LIST SHORTCUTS"
  empty_row
  row "Leave folder blank to list everything."
  print_footer
  printf "${C_TITLE}Folder (optional): ${C_RESET}"
  read -r folder

  if [[ -n "${folder// }" ]]; then
    run_shortcuts_screen "SHORTCUTS IN: $folder" list "$folder"
  else
    run_shortcuts_screen "ALL SHORTCUTS" list
  fi
}

# Asks for a query and lists the shortcuts that match it.
search_shortcuts_menu() {
  local query=""
  local folder=""

  print_header
  row_bold "SEARCH SHORTCUTS"
  empty_row
  print_footer
  printf "${C_TITLE}Search query: ${C_RESET}"
  read -r query

  if [[ -z "${query// }" ]]; then
    ui_err "Search query cannot be empty."
    pause_enter
    return 1
  fi

  printf "${C_TITLE}Folder (optional): ${C_RESET}"
  read -r folder

  if [[ -n "${folder// }" ]]; then
    run_shortcuts_screen "SEARCH: $query" search "$query" "$folder"
  else
    run_shortcuts_screen "SEARCH: $query" search "$query"
  fi
}

# Runs shortcut menu.
run_shortcut_menu() {
  local name=""
  local input_path=""

  print_header
  row_bold "RUN SHORTCUT"
  empty_row
  print_footer
  printf "${C_TITLE}Shortcut name: ${C_RESET}"
  read -r name

  if [[ -z "${name// }" ]]; then
    ui_err "Shortcut name cannot be empty."
    pause_enter
    return 1
  fi

  printf "${C_TITLE}Input path (optional): ${C_RESET}"
  read -r input_path

  if [[ -n "${input_path// }" ]]; then
    run_shortcuts_screen "RUN: $name" run "$name" "$input_path"
  else
    run_shortcuts_screen "RUN: $name" run "$name"
  fi
}

# Asks for a shortcut name and shows its details.
view_shortcut_menu() {
  local name=""

  print_header
  row_bold "VIEW SHORTCUT"
  empty_row
  print_footer
  printf "${C_TITLE}Shortcut name: ${C_RESET}"
  read -r name

  if [[ -z "${name// }" ]]; then
    ui_err "Shortcut name cannot be empty."
    pause_enter
    return 1
  fi

  run_shortcuts_screen "VIEW: $name" view "$name"
}

# Opens shortcuts app.
open_shortcuts_app() {
  print_header
  row_bold "OPEN SHORTCUTS APP"
  empty_row
  row "Opening Shortcuts..."
  print_footer
  open -a "Shortcuts" >/dev/null 2>&1 || {
    ui_err "Could not open Shortcuts."
    pause_enter
    return 1
  }
}

# Shows shortcuts help.
show_shortcuts_help() {
  run_shortcuts_screen "MQSHORTCUTS HELP" help
}

# Prints menu.
print_shortcuts_menu() {
  local width panel_color
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"

  print_header
  surface_panel_header "MQlaunch / Shortcuts" "Shortcuts" "$width" "$panel_color"
  surface_menu_section "BROWSE" "$width" "$panel_color"
  surface_split_row "1. List shortcuts" "2. List folders" "$width" "$panel_color"
  surface_split_row "3. Search shortcuts" "4. Run shortcut" "$width" "$panel_color"
  surface_row "" "$width" "$panel_color"
  surface_menu_section "ACTIONS" "$width" "$panel_color"
  surface_split_row "5. View shortcut" "6. Open Shortcuts app" "$width" "$panel_color"
  surface_split_row "7. Show mqshortcuts help" "" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_row "Status: ready" "$width" "$panel_color"
  surface_menu_navigation "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Runs the menu loop.
shortcuts_menu_loop() {
  local choice

  while true; do
    print_shortcuts_menu
    read_menu_choice "" "shortcuts" || return
    choice="$REPLY"
    echo

    case "$choice" in
      1) list_shortcuts_menu ;;
      2) run_shortcuts_screen "SHORTCUT FOLDERS" folders ;;
      3) search_shortcuts_menu ;;
      4) run_shortcut_menu ;;
      5) view_shortcut_menu ;;
      6) open_shortcuts_app ;;
      7) show_shortcuts_help ;;
      x|X|exit) mq_menu_exit ;;
      b|B|back) mq_menu_back; ui_ok "Back."; break ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# Prints usage information.
usage() {
  cat <<USAGE
mq-shortcuts-menu.sh - interactive shortcuts menu

Usage:
  mq-shortcuts-menu.sh [command]

Commands:
  menu      Open menu (default)
  list      List shortcuts
  folders   List shortcut folders
  search    Open interactive search flow
  run       Open interactive run flow
  view      Open interactive view flow
  help      Show this help
USAGE
}

# Runs the main entry point.
main() {
  local cmd="${1:-menu}"

  case "$cmd" in
    menu) shortcuts_menu_loop ;;
    list) run_shortcuts_screen "ALL SHORTCUTS" list ;;
    folders) run_shortcuts_screen "SHORTCUT FOLDERS" folders ;;
    search) search_shortcuts_menu ;;
    run) run_shortcut_menu ;;
    view) view_shortcut_menu ;;
    help|-h|--help) usage ;;
    *)
      ui_err "Unknown command: $cmd"
      echo
      usage
      exit 1
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]:-}" == "${0}" ]] || [[ -z "${ZSH_VERSION:-}" && "${0}" == *mq-shortcuts-menu* ]]; then
  main "${1:-menu}"
fi
