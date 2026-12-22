#!/usr/bin/env bash

BASE_DIR="${MACOS_SCRIPTS_HOME:-${HOME}/macos-scripts}"
WORK_DIR="${MQ_WORK_DIR:-$PWD}"

if repo_root="$(git -C "$WORK_DIR" rev-parse --show-toplevel 2>/dev/null)"; then
  WORK_DIR="$repo_root"
fi

UI_LIB="$BASE_DIR/ui/terminal-ui/mq-ui.sh"

# shellcheck disable=SC2034
APP_TITLE="MQ Tools Menu"
# shellcheck disable=SC2034
APP_SUBTITLE="Reusable Terminal Module"
# shellcheck disable=SC2034
APP_AUTHOR="Author Mattias Camner"
# shellcheck disable=SC2034
BOX_INNER=88
# shellcheck disable=SC2034
MQ_USE_DASHBOARD_HEADER=1

if [[ -f "$UI_LIB" ]]; then
  # shellcheck disable=SC1090
  source "$UI_LIB"
else
  echo "Missing UI library: $UI_LIB" >&2
  exit 1
fi

SYSTEM_CHECK="$BASE_DIR/tools/scripts/system-check.sh"
DOCUMENT_FUNCTIONS="$BASE_DIR/tools/scripts/document-functions.sh"
OLLAMA_DOCUMENT_REVIEW="$BASE_DIR/tools/scripts/ollama-document-review.py"
MQ_SKILLS="$BASE_DIR/tools/scripts/mq-skills.py"
MQ_REPOS="$BASE_DIR/tools/scripts/mq-repos.py"
MARKDOWNLINT="$BASE_DIR/tools/scripts/markdownlint.sh"
MQ_MCP_HOME="${MQ_MCP_HOME:-$HOME/mq-mcp}"
DOCUMENT_FUNCTION_TARGETS=("$WORK_DIR")
DOCUMENT_FUNCTION_ARGS=(--summary --exclude '*.bak.*' --exclude '*.bak' --exclude '*/.git/*' --exclude '*/backups/*')
MQLAUNCH="$BASE_DIR/terminal/launchers/mqlaunch.sh"
DASHBOARD="$BASE_DIR/ui/dashboards/mq-dashboard.sh"
THEMES_DIR="$BASE_DIR/terminal/themes"
LAUNCHERS_DIR="$BASE_DIR/terminal/launchers"
MENUS_DIR="$BASE_DIR/terminal/menus"
GUIDE_HTML="$BASE_DIR/tools/mac-terminal-guide/mac-terminal-guide.html"
GUIDE_URL="https://mcamner.github.io/macos-scripts/"

# Keeps the selected repository as the linter's working directory.
_tools_markdown_command() {
  (cd "$WORK_DIR" && bash "$MARKDOWNLINT" "$@")
}

# Runs markdownlint in the selected working repository.
run_markdownlint() {
  if [[ ! -f "$MARKDOWNLINT" ]]; then
    ui_err "markdownlint.sh not found: $MARKDOWNLINT"
    pause_if_interactive
    return 1
  fi

  ui_run_with_result "Markdown lint" "Return to Tools / Markdown" _tools_markdown_command "$@"
  # Not `status`. This file is sourced by mqlaunch.sh, which is zsh, where
  # `status` is a read-only special parameter — assigning to it aborted this
  # function before pause_if_interactive or the return ever ran.
  local lint_status=$?
  pause_if_interactive
  return "$lint_status"
}

# Runs markdownlint autofix after an explicit confirmation.
run_markdownlint_fix() {
  local confirm

  print_header
  row_bold "MARKDOWN FIX"
  empty_row
  row "Repo: $WORK_DIR"
  row "This may modify Markdown files."
  print_footer
  printf 'Fix Markdown files now? [y/N] '
  read -r confirm

  if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    ui_warn "Cancelled."
    pause_if_interactive
    return 0
  fi

  run_markdownlint --fix "$@"
}

# Normalizes document function target.
normalize_document_function_target() {
  local target="$1"

  if [[ "$target" = /* ]]; then
    printf '%s\n' "$target"
  else
    printf '%s/%s\n' "$WORK_DIR" "$target"
  fi
}

# Runs system check.
run_system_check() {
  if [[ -x "$SYSTEM_CHECK" ]]; then
    "$SYSTEM_CHECK"
  else
    print_header
    row "SYSTEM CHECK"
    empty_row
    row "system-check.sh not found or not executable:"
    row " $SYSTEM_CHECK"
    print_footer
    pause_enter
  fi
}

# Opens repo.
open_repo() {
  open "$BASE_DIR"
}

# Opens launchers.
open_launchers() {
  open "$LAUNCHERS_DIR"
}

# Opens themes.
open_themes() {
  open "$THEMES_DIR"
}

# Opens menus.
open_menus() {
  open "$MENUS_DIR"
}

# Opens dashboard.
open_dashboard() {
  if [[ -x "$DASHBOARD" ]]; then
    bash "$DASHBOARD" menu
  elif [[ -f "$DASHBOARD" ]]; then
    chmod +x "$DASHBOARD" 2>/dev/null || true
    bash "$DASHBOARD" menu
  else
    print_header
    row "DASHBOARD"
    empty_row
    row "Dashboard script missing:"
    row " $DASHBOARD"
    print_footer
    pause_enter
  fi
}

# Opens guide.
open_guide() {
  if [[ -f "$GUIDE_HTML" ]]; then
    open "$GUIDE_HTML"
  else
    open "$GUIDE_URL"
  fi
}

# Shows paths.
show_paths() {
  print_header
  row_bold "KEY PATHS"
  empty_row

  row "BASE_DIR"
  row " $BASE_DIR"
  empty_row

  row "WORK_DIR"
  row " $WORK_DIR"
  empty_row

  row "MQLAUNCH"
  row " $MQLAUNCH"
  empty_row

  row "DASHBOARD"
  row " $DASHBOARD"
  empty_row

  row "THEMES DIR"
  row " $THEMES_DIR"
  empty_row

  row "MENUS DIR"
  row " $MENUS_DIR"

  print_footer
  pause_enter
}

# Shows git status.
show_git_status() {
  print_header
  row_bold "GIT STATUS"
  empty_row

  if [[ -d "$BASE_DIR/.git" ]]; then
    git -C "$BASE_DIR" status --short --branch || true
  else
    row "Not a git repository:"
    row " $BASE_DIR"
  fi

  print_footer
  pause_enter
}

# Runs document functions preview.
run_document_functions_preview() {
  print_header
  row_bold "DOCUMENT FUNCTIONS"
  empty_row

  if [[ -x "$DOCUMENT_FUNCTIONS" ]]; then
    run_document_functions_command "${DOCUMENT_FUNCTION_ARGS[@]}" "${DOCUMENT_FUNCTION_TARGETS[@]}"
  elif [[ -f "$DOCUMENT_FUNCTIONS" ]]; then
    run_document_functions_command "${DOCUMENT_FUNCTION_ARGS[@]}" "${DOCUMENT_FUNCTION_TARGETS[@]}"
  else
    row "document-functions.sh not found:"
    row " $DOCUMENT_FUNCTIONS"
  fi

  print_footer
  if [[ -t 0 ]]; then
    pause_enter
  fi
}

# Runs document functions command.
run_document_functions_command() {
  if [[ -x "$DOCUMENT_FUNCTIONS" ]]; then
    ui_run_with_result "Document functions" "Return to Tools / Document Functions" env MACOS_SCRIPTS_HOME="$WORK_DIR" "$DOCUMENT_FUNCTIONS" "$@"
  else
    ui_run_with_result "Document functions" "Return to Tools / Document Functions" env MACOS_SCRIPTS_HOME="$WORK_DIR" bash "$DOCUMENT_FUNCTIONS" "$@"
  fi
}

# Waits for Enter only when stdin is a terminal.
pause_if_interactive() {
  if [[ -t 0 ]]; then
    pause_enter
  fi
}

# Runs a bundled tools script with a clear missing-file fallback.
run_tool_script() {
  local label="$1" script="$2" run_status=0
  shift 2
  if [[ -x "$script" ]]; then
    ui_run_with_result "$label" "Return to Tools" "$script" "$@" || run_status=$?
  else
    ui_run_with_result "$label" "Return to Tools" bash "$script" "$@" || run_status=$?
  fi
  pause_enter
  return "$run_status"
}

# Asks which paths document-functions should process and stores them in
# SELECTED_DOCUMENT_FUNCTION_TARGETS.
select_document_function_targets() {
  local action="${1:-update}"
  local selection custom target

  SELECTED_DOCUMENT_FUNCTION_TARGETS=()

  row "Choose what to $action:"
  row " a. Current repo/path (default)"
  row " 1. tools/scripts in current path"
  row " 2. terminal/menus in current path"
  row " 3. terminal/launchers in current path"
  row " 4. One script/path"
  row " c. Custom list"
  row " q. Cancel"
  empty_row

  printf 'Target [a,1-4,c,q] > '
  read -r selection
  selection="${selection:-a}"

  case "$selection" in
    a|A)
      SELECTED_DOCUMENT_FUNCTION_TARGETS=("${DOCUMENT_FUNCTION_TARGETS[@]}")
      ;;
    1)
      SELECTED_DOCUMENT_FUNCTION_TARGETS=("$(normalize_document_function_target "tools/scripts")")
      ;;
    2)
      SELECTED_DOCUMENT_FUNCTION_TARGETS=("$(normalize_document_function_target "terminal/menus")")
      ;;
    3)
      SELECTED_DOCUMENT_FUNCTION_TARGETS=("$(normalize_document_function_target "terminal/launchers")")
      ;;
    4)
      printf 'Script/path > '
      read -r custom
      if [[ -z "${custom// }" ]]; then
        ui_warn "No path entered."
        return 1
      fi
      SELECTED_DOCUMENT_FUNCTION_TARGETS=("$(normalize_document_function_target "$custom")")
      ;;
    c|C)
      row "Enter space-separated files or directories."
      printf 'Paths > '
      read -r custom
      if [[ -z "${custom// }" ]]; then
        ui_warn "No paths entered."
        return 1
      fi
      for target in $custom; do
        SELECTED_DOCUMENT_FUNCTION_TARGETS+=("$(normalize_document_function_target "$target")")
      done
      ;;
    q|Q|n|N)
      ui_warn "Cancelled."
      return 1
      ;;
    *)
      ui_err "Unknown target selection: $selection"
      return 1
      ;;
  esac

  return 0
}

# Prints document function targets.
print_document_function_targets() {
  local target

  for target in "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"; do
    row " $target"
  done
}

# Runs document functions preview selected.
run_document_functions_preview_selected() {
  print_header
  row_bold "DOCUMENT FUNCTIONS PREVIEW"
  empty_row

  if [[ ! -f "$DOCUMENT_FUNCTIONS" ]]; then
    row "document-functions.sh not found:"
    row " $DOCUMENT_FUNCTIONS"
    print_footer
    pause_if_interactive
    return 1
  fi

  if ! select_document_function_targets "preview"; then
    print_footer
    pause_if_interactive
    return 0
  fi

  empty_row
  run_document_functions_command "${DOCUMENT_FUNCTION_ARGS[@]}" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"

  print_footer
  pause_if_interactive
}

# Runs document functions diff selected.
run_document_functions_diff_selected() {
  print_header
  row_bold "DOCUMENT FUNCTIONS DIFF"
  empty_row

  if [[ ! -f "$DOCUMENT_FUNCTIONS" ]]; then
    row "document-functions.sh not found:"
    row " $DOCUMENT_FUNCTIONS"
    print_footer
    pause_if_interactive
    return 1
  fi

  if ! select_document_function_targets "diff"; then
    print_footer
    pause_if_interactive
    return 0
  fi

  empty_row
  run_document_functions_command --diff "${DOCUMENT_FUNCTION_ARGS[@]}" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"

  print_footer
  pause_if_interactive
}

# Runs document functions check selected.
run_document_functions_check_selected() {
  print_header
  row_bold "DOCUMENT FUNCTIONS CHECK"
  empty_row

  if [[ ! -f "$DOCUMENT_FUNCTIONS" ]]; then
    row "document-functions.sh not found:"
    row " $DOCUMENT_FUNCTIONS"
    print_footer
    pause_if_interactive
    return 1
  fi

  if ! select_document_function_targets "check"; then
    print_footer
    pause_if_interactive
    return 0
  fi

  empty_row
  if run_document_functions_command --check "${DOCUMENT_FUNCTION_ARGS[@]}" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"; then
    ui_ok "All selected function comments are current."
  else
    ui_warn "Selected files need function comment updates."
  fi

  print_footer
  pause_if_interactive
}

# Runs document comment quality check selected.
run_document_functions_quality_selected() {
  if [[ ! -f "$DOCUMENT_FUNCTIONS" ]]; then
    print_header
    row "document-functions.sh not found:"
    row " $DOCUMENT_FUNCTIONS"
    print_footer
    pause_if_interactive
    return 1
  fi

  if ! select_document_function_targets "quality-check"; then
    return 0
  fi

  print_header
  row_bold "FUNCTION COMMENT QUALITY"
  empty_row
  if run_document_functions_command --quality --check --summary "${DOCUMENT_FUNCTION_ARGS[@]}" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"; then
    ui_ok "Selected function comments are specific enough."
  else
    ui_warn "Selected files have generic comments to review."
  fi
  print_footer
  pause_if_interactive
}

# Runs auto comment flow: check → update → commit.
auto_document_functions() {
  local confirm check_status

  print_header
  row_bold "AUTO COMMENT — PREVIEW"
  empty_row
  row "Repo: $WORK_DIR"
  empty_row
  row "Steps:"
  row " 1. Select target"
  row " 2. Check which files need updates"
  row " 3. Update function comments"
  row " 4. Optionally commit changes"
  empty_row
  print_footer

  printf "%bProceed with auto comment? [y/N]: %b" "$C_TITLE" "$C_RESET"
  read -r confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || { ui_warn "Cancelled."; pause_enter; return 1; }

  if [[ ! -f "$DOCUMENT_FUNCTIONS" ]]; then
    ui_err "document-functions.sh not found: $DOCUMENT_FUNCTIONS"
    pause_enter
    return 1
  fi

  # Select target
  print_header
  row_bold "AUTO COMMENT — SELECT TARGET"
  empty_row
  if ! select_document_function_targets "auto-comment"; then
    print_footer
    pause_enter
    return 0
  fi
  print_footer

  # Check which files need updates
  print_header
  row_bold "AUTO COMMENT — CHECK"
  empty_row
  check_status=0
  run_document_functions_command --check "${DOCUMENT_FUNCTION_ARGS[@]}" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}" || check_status=$?

  if [[ $check_status -eq 0 ]]; then
    empty_row
    ui_ok "All function comments are current. Nothing to update."
    print_footer
    pause_enter
    return 0
  fi

  empty_row
  row "Files need function comment updates."
  print_footer

  printf "%bRun update? [y/N]: %b" "$C_TITLE" "$C_RESET"
  read -r confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || { ui_warn "Cancelled."; pause_enter; return 1; }

  # Update
  print_header
  row_bold "AUTO COMMENT — UPDATE"
  empty_row
  run_document_functions_command --write --backup "${DOCUMENT_FUNCTION_ARGS[@]}" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"
  empty_row
  ui_ok "Function comments updated."
  print_footer

  # Optionally commit
  if git -C "$WORK_DIR" diff --quiet 2>/dev/null && git -C "$WORK_DIR" diff --cached --quiet 2>/dev/null; then
    ui_warn "No git changes detected after update."
    pause_enter
    return 0
  fi

  printf "%bCommit changes? [y/N]: %b" "$C_TITLE" "$C_RESET"
  read -r confirm
  if [[ "$confirm" =~ ^[Yy]$ ]]; then
    printf "%bCommit message [docs: update function comments]: %b" "$C_TITLE" "$C_RESET"
    read -r msg
    msg="${msg:-docs: update function comments}"
    (cd "$WORK_DIR" && git add -A && git commit -m "$msg") || {
      ui_err "Commit failed."
      pause_enter
      return 1
    }
    ui_ok "Committed."
  fi

  pause_enter
}

# Runs document functions update.
run_document_functions_update() {
  local confirm

  print_header
  row_bold "UPDATE FUNCTION COMMENTS"
  empty_row

  if [[ ! -f "$DOCUMENT_FUNCTIONS" ]]; then
    row "document-functions.sh not found:"
    row " $DOCUMENT_FUNCTIONS"
    print_footer
    if [[ -t 0 ]]; then
      pause_enter
    fi
    return 1
  fi

  if ! select_document_function_targets "update"; then
    print_footer
    if [[ -t 0 ]]; then
      pause_enter
    fi
    return 0
  fi

  empty_row
  row "This will add missing generated function comments in:"
  print_document_function_targets
  empty_row
  row "Backups will be saved under backups/scripts before files are changed."
  empty_row

  printf 'Update comments now? [y/N] '
  read -r confirm
  if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    ui_warn "Cancelled."
    print_footer
    if [[ -t 0 ]]; then
      pause_enter
    fi
    return 0
  fi

  empty_row
  run_document_functions_command --write --backup "${DOCUMENT_FUNCTION_ARGS[@]}" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"

  print_footer
  if [[ -t 0 ]]; then
    pause_enter
  fi
}

# Runs Ollama document review (read-only, never writes files).
run_ollama_document_review() {
  local model entered_model

  print_header
  row_bold "OLLAMA DOCUMENT REVIEW"
  empty_row
  row "Review-only: no files will be modified."
  row "Requires local Ollama (ollama serve)."
  row "Default model: ${MQ_OLLAMA_REVIEW_MODEL:-qwen3.5:9b}"
  empty_row

  if ! command -v ollama >/dev/null 2>&1; then
    ui_err "Ollama not found. Install or start Ollama first."
    pause_enter
    return 1
  fi

  if [[ ! -f "$OLLAMA_DOCUMENT_REVIEW" ]]; then
    ui_err "Review script missing: $OLLAMA_DOCUMENT_REVIEW"
    pause_enter
    return 1
  fi

  if ! select_document_function_targets "review with Ollama"; then
    return 0
  fi

  empty_row
  row "Targets:"
  print_document_function_targets
  empty_row

  model="${MQ_OLLAMA_REVIEW_MODEL:-qwen3.5:9b}"
  printf '%bModel (Enter to keep %s): %b' "${C_TITLE:-}" "$model" "${C_RESET:-}"
  read -r entered_model
  # Ignore single-character input — likely accidental (e.g. "y" as confirmation).
  if [[ "${#entered_model}" -gt 1 ]]; then
    model="$entered_model"
  fi

  empty_row
  row "Running Ollama review — model: $model"
  print_footer

  if [[ -x "$OLLAMA_DOCUMENT_REVIEW" ]]; then
    "$OLLAMA_DOCUMENT_REVIEW" --model "$model" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"
  else
    python3 "$OLLAMA_DOCUMENT_REVIEW" --model "$model" "${SELECTED_DOCUMENT_FUNCTION_TARGETS[@]}"
  fi

  pause_enter
}

# Runs mq-mcp review through mq-agent orchestration.
run_mq_mcp_review() {
  local mode entered_mode scope

  print_header
  row_bold "MQ-MCP REVIEW VIA MQ-AGENT"
  empty_row
  row "Review-only: no files will be modified."
  row "mqlaunch delegates to mq-agent; mq-agent calls mq-mcp."
  row "Default mode: ${MQ_MCP_REVIEW_MODE:-comment}"
  empty_row

  if ! declare -f run_agent_command >/dev/null; then
    local _agent_menu="$BASE_DIR/terminal/menus/mq-agent-menu.sh"
    if [[ -f "$_agent_menu" ]]; then
      # shellcheck disable=SC1090
      source "$_agent_menu"
    fi
  fi
  if ! declare -f run_agent_command >/dev/null; then
    ui_err "mq-agent bridge not loaded."
    pause_enter
    return 1
  fi

  mode="${MQ_MCP_REVIEW_MODE:-comment}"
  printf '%bMode (comment/security/architecture) [%s]: %b' "${C_TITLE:-}" "$mode" "${C_RESET:-}"
  read -r entered_mode
  if [[ "${#entered_mode}" -gt 1 ]]; then
    mode="$entered_mode"
  fi

  scope="diff"

  empty_row
  row "Running mq-agent review $scope $mode"
  print_footer

  run_agent_command review "$mode"

  pause_enter
}

# Runs MQ skills audit.
run_mq_skills_audit() {
  local run_status=0
  if [[ -x "$MQ_SKILLS" ]]; then
    ui_run_with_result "Skills audit" "Return to Tools" "$MQ_SKILLS" audit || run_status=$?
  else
    ui_run_with_result "Skills audit" "Return to Tools" python3 "$MQ_SKILLS" audit || run_status=$?
  fi
  pause_enter
  return "$run_status"
}

# Runs MQ skills validation.
run_mq_skills_validate() {
  local run_status=0
  if [[ -x "$MQ_SKILLS" ]]; then
    ui_run_with_result "Skills validation" "Return to Tools" "$MQ_SKILLS" validate || run_status=$?
  else
    ui_run_with_result "Skills validation" "Return to Tools" python3 "$MQ_SKILLS" validate || run_status=$?
  fi
  pause_enter
  return "$run_status"
}

# Runs MQ ecosystem skills validation.
run_mq_skills_ecosystem_validate() {
  local run_status=0
  if [[ -x "$MQ_SKILLS" ]]; then
    ui_run_with_result "Skills ecosystem validation" "Return to Tools" "$MQ_SKILLS" validate --ecosystem || run_status=$?
  else
    ui_run_with_result "Skills ecosystem validation" "Return to Tools" python3 "$MQ_SKILLS" validate --ecosystem || run_status=$?
  fi
  pause_enter
  return "$run_status"
}

# Runs MQ repos summary.
_tools_repos_summary_commands() {
  local run_status=0
  if [[ -x "$MQ_REPOS" ]]; then
    "$MQ_REPOS" skills || run_status=$?
    printf '\n'
    "$MQ_REPOS" roadmaps || run_status=$?
  else
    python3 "$MQ_REPOS" skills || run_status=$?
    printf '\n'
    python3 "$MQ_REPOS" roadmaps || run_status=$?
  fi
  return "$run_status"
}

run_mq_repos_summary() {
  local run_status=0
  ui_run_with_result "Repo summary" "Return to Tools" _tools_repos_summary_commands || run_status=$?
  pause_enter
  return "$run_status"
}

# Runs MQ repos diff summary.
run_mq_repos_diff_summary() {
  local run_status=0
  if [[ -x "$MQ_REPOS" ]]; then
    ui_run_with_result "Repo diff summary" "Return to Tools" "$MQ_REPOS" diff-summary || run_status=$?
  else
    ui_run_with_result "Repo diff summary" "Return to Tools" python3 "$MQ_REPOS" diff-summary || run_status=$?
  fi
  pause_enter
  return "$run_status"
}

# Runs MQ repos status.
run_mq_repos_status() {
  local run_status=0
  if [[ -x "$MQ_REPOS" ]]; then
    ui_run_with_result "Repo status" "Return to Tools" "$MQ_REPOS" status || run_status=$?
  else
    ui_run_with_result "Repo status" "Return to Tools" python3 "$MQ_REPOS" status || run_status=$?
  fi
  pause_enter
  return "$run_status"
}

# Reads a Tools panel with a stable state key and the actual caller breadcrumb.
_tools_panel_choice() {
  local context="$1" classic_context="$2" suffix="$3" renderer="$4"
  local panel_title="${MQ_TOOLS_PANEL_PATH:-${MQ_PANEL_PARENT:-MQlaunch} / Tools}"
  shift 4
  [[ -z "$suffix" ]] || panel_title="$panel_title / $suffix"
  if mq_panel_menu_enabled && mq_panel_menu_read "$context" "$panel_title" "$renderer" "$@"; then
    return 0
  fi
  "$renderer" "$@"
  read_menu_choice "" "$classic_context" || return
}

# Prints document functions menu.
print_document_functions_menu() {
  local width panel_color
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"
  # The prompt-separator contract documented in
  # .claude/templates/submenu-prompt-separator.sh: the panel renderer publishes
  # the width it drew at, and the prompt reads it back.
  # shellcheck disable=SC2034
  MQ_SURFACE_WIDTH="$width"

  [[ "${MQ_PANEL_RENDER_ONLY:-}" == 1 ]] || clear_screen
  surface_panel_header "MQlaunch / Tools / Document Functions" "Docs" "$width" "$panel_color"
  surface_menu_section "PREVIEW" "$width" "$panel_color"
  surface_split_row "1. Preview active areas" "2. Preview selected" "$width" "$panel_color"
  surface_split_row "3. Diff selected" "4. Check selected" "$width" "$panel_color"
  surface_split_row "5. Quality selected" "" "$width" "$panel_color"
  surface_row "" "$width" "$panel_color"
  surface_menu_section "UPDATE" "$width" "$panel_color"
  surface_split_row "6. Update selected" "7. Auto comment" "$width" "$panel_color"
  surface_split_row "8. Ollama review" "9. mq-agent review" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_row "Status: ready" "$width" "$panel_color"
  surface_menu_navigation "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Documents functions menu loop.
document_functions_menu_loop() {
  local choice

  while true; do
    _tools_panel_choice tools-docs docs "Document Functions" print_document_functions_menu || return
    choice="$REPLY"
    echo

    case "$choice" in
      1) run_document_functions_preview ;;
      2) run_document_functions_preview_selected ;;
      3) run_document_functions_diff_selected ;;
      4) run_document_functions_check_selected ;;
      5) run_document_functions_quality_selected ;;
      6) run_document_functions_update ;;
      7) auto_document_functions ;;
      8) run_ollama_document_review ;;
      9) run_mq_mcp_review ;;
      /|:*|@*) mq_panel_menu_command "$choice" ;;
      x|X|exit) mq_menu_exit ;;
      b|B|back) mq_menu_back; ui_ok "Back."; break ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# The Tools menu keeps ten operator choices. Skills, Repos and Markdown were
# eight rows spread across two sections; they are three rows and three submenus
# now, which is the grouping ROADMAP P2 asks for rather than a shorter list of
# the same flat things.
#
# All three follow the prompt-separator contract in
# .claude/templates/submenu-prompt-separator.sh, the same as
# print_document_functions_menu above.

# Prints the skills submenu.
print_tools_skills_menu() {
  local width panel_color
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"
  # shellcheck disable=SC2034
  MQ_SURFACE_WIDTH="$width"

  [[ "${MQ_PANEL_RENDER_ONLY:-}" == 1 ]] || clear_screen
  surface_panel_header "MQlaunch / Tools / Skills" "Tools" "$width" "$panel_color"
  surface_menu_section "SKILLS" "$width" "$panel_color"
  surface_split_row "1. Audit" "2. Validate" "$width" "$panel_color"
  surface_split_row "3. Ecosystem validate" "4. Browse >" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_row "Status: ready" "$width" "$panel_color"
  surface_menu_navigation "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Runs the skills submenu loop.
tools_skills_menu_loop() {
  local choice

  while true; do
    _tools_panel_choice tools-skills skills "Skills" print_tools_skills_menu || return
    choice="$REPLY"
    echo

    case "$choice" in
      1) run_mq_skills_audit ;;
      2) run_mq_skills_validate ;;
      3) run_mq_skills_ecosystem_validate ;;
      4) tools_skills_browse_loop ;;
      /|:*|@*) mq_panel_menu_command "$choice" ;;
      x|X|exit) mq_menu_exit ;;
      b|B|back) mq_menu_back; ui_ok "Back."; break ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# Prints this repo's skills as a numbered list. Expects "name<TAB>description"
# lines in $1, as `mq-skills.py list --format tsv` prints them.
print_tools_skills_browse() {
  local listing="$1"
  local width panel_color inner n name desc text
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"
  inner=$(( width - 4 ))
  # shellcheck disable=SC2034
  MQ_SURFACE_WIDTH="$width"

  [[ "${MQ_PANEL_RENDER_ONLY:-}" == 1 ]] || clear_screen
  surface_panel_header "MQlaunch / Tools / Skills / Browse" "Skills" "$width" "$panel_color"
  surface_row "SKILLS IN $(basename "$BASE_DIR")" "$width" "$panel_color"
  n=0
  while IFS=$'\t' read -r name desc; do
    [[ -n "$name" ]] || continue
    n=$(( n + 1 ))
    text="$(printf '%2d. %-28s %s' "$n" "$name" "$desc")"
    (( ${#text} > inner )) && text="${text:0:$(( inner - 1 ))}…"
    surface_row "$text" "$width" "$panel_color"
  done <<<"$listing"
  surface_menu_section "" "$width" "$panel_color"
  surface_row "Number opens SKILL.md" "$width" "$panel_color"
  surface_menu_navigation "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Emits the cached skill inventory without truncating names or descriptions.
_tools_skills_browse_frame() {
  local listing="$1" n=0 name description
  while IFS=$'\t' read -r name description; do
    [[ -n "$name" ]] || continue
    n=$(( n + 1 ))
    printf '│ %s. %s  %s │\n' "$n" "$name" "$description"
  done <<< "$listing"
}

# Runs the skill browser: pick a number, read that SKILL.md in a pager.
#
# The list is kept as text and picked with sed rather than an array, because
# mqlaunch.sh sources this file from zsh, where arrays start at 1, not 0.
tools_skills_browse_loop() {
  local listing count choice name

  listing="$(python3 "$MQ_SKILLS" list --repo "$BASE_DIR" --format tsv)" || {
    ui_err "Could not list skills."
    pause_enter
    return 1
  }
  count="$(printf '%s\n' "$listing" | grep -c .)"

  while true; do
    if (( count > 0 )) && mq_panel_menu_enabled && mq_panel_menu_read tools-skills-browse "${MQ_TOOLS_PANEL_PATH:-${MQ_PANEL_PARENT:-MQlaunch} / Tools} / Skills / Browse" _tools_skills_browse_frame "$listing"; then
      choice="$REPLY"
    else
      print_tools_skills_browse "$listing"
      read_menu_choice "" "browse" || return
      choice="$REPLY"
    fi
    echo

    case "$choice" in
      /|:*|@*) mq_panel_menu_command "$choice"; continue ;;
      x|X|exit) mq_menu_exit ;;
      b|B|back) mq_menu_back; ui_ok "Back."; break ;;
    esac
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= count )); then
      name="$(printf '%s\n' "$listing" | sed -n "${choice}p" | cut -f1)"
      if command -v less >/dev/null 2>&1; then
        python3 "$MQ_SKILLS" show "$name" --repo "$BASE_DIR" | less -R
      else
        python3 "$MQ_SKILLS" show "$name" --repo "$BASE_DIR"
        pause_enter
      fi
    else
      ui_err "Invalid option."
      pause_enter
    fi
  done
}

# Prints the repos submenu.
print_tools_repos_menu() {
  local width panel_color
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"
  # shellcheck disable=SC2034
  MQ_SURFACE_WIDTH="$width"

  [[ "${MQ_PANEL_RENDER_ONLY:-}" == 1 ]] || clear_screen
  surface_panel_header "MQlaunch / Tools / Repos" "Tools" "$width" "$panel_color"
  surface_menu_section "REPOS" "$width" "$panel_color"
  surface_split_row "1. Summary" "2. Diff summary" "$width" "$panel_color"
  surface_split_row "3. Status" "" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_row "Status: ready" "$width" "$panel_color"
  surface_menu_navigation "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Runs the repos submenu loop.
tools_repos_menu_loop() {
  local choice

  while true; do
    _tools_panel_choice tools-repos repos "Repos" print_tools_repos_menu || return
    choice="$REPLY"
    echo

    case "$choice" in
      1) run_mq_repos_summary ;;
      2) run_mq_repos_diff_summary ;;
      3) run_mq_repos_status ;;
      /|:*|@*) mq_panel_menu_command "$choice" ;;
      x|X|exit) mq_menu_exit ;;
      b|B|back) mq_menu_back; ui_ok "Back."; break ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# Prints the markdown submenu.
print_tools_markdown_menu() {
  local width panel_color
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"
  # shellcheck disable=SC2034
  MQ_SURFACE_WIDTH="$width"

  [[ "${MQ_PANEL_RENDER_ONLY:-}" == 1 ]] || clear_screen
  surface_panel_header "MQlaunch / Tools / Markdown" "Tools" "$width" "$panel_color"
  surface_menu_section "MARKDOWN" "$width" "$panel_color"
  surface_split_row "1. Markdown lint" "2. Markdown fix" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_row "Status: ready" "$width" "$panel_color"
  surface_menu_navigation "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Runs the markdown submenu loop.
tools_markdown_menu_loop() {
  local choice

  while true; do
    _tools_panel_choice tools-markdown markdown "Markdown" print_tools_markdown_menu || return
    choice="$REPLY"
    echo

    case "$choice" in
      1) run_markdownlint ;;
      2) run_markdownlint_fix ;;
      /|:*|@*) mq_panel_menu_command "$choice" ;;
      x|X|exit) mq_menu_exit ;;
      b|B|back) mq_menu_back; ui_ok "Back."; break ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# Prints menu.
print_tools_menu() {
  local width panel_color
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"

  [[ "${MQ_PANEL_RENDER_ONLY:-}" == 1 ]] || print_header
  surface_panel_header "MQlaunch / Tools" "Tools" "$width" "$panel_color"
  surface_menu_section "REFERENCE" "$width" "$panel_color"
  surface_split_row "1. Open dashboard" "2. Open terminal guide" "$width" "$panel_color"
  surface_split_row "3. Show key paths" "4. Show git status" "$width" "$panel_color"
  surface_row "" "$width" "$panel_color"
  surface_menu_section "WORKBENCH" "$width" "$panel_color"
  surface_split_row "5. Boot Maker" "6. Document functions >" "$width" "$panel_color"
  surface_split_row "7. Smoke test" "" "$width" "$panel_color"
  surface_row "" "$width" "$panel_color"
  surface_menu_section "ECOSYSTEM" "$width" "$panel_color"
  surface_split_row "8. Skills >" "9. Repos >" "$width" "$panel_color"
  surface_split_row "10. Markdown >" "" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_row "Status: ready" "$width" "$panel_color"
  surface_menu_navigation "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Runs the menu loop.
tools_menu_loop() {
  local choice
  local MQ_TOOLS_PANEL_PATH="${MQ_PANEL_PARENT:-MQlaunch} / Tools"

  while true; do
    _tools_panel_choice tools tools "" print_tools_menu || return
    choice="$REPLY"
    echo

    case "$choice" in
      1) open_dashboard ;;
      2) open_guide ;;
      3) show_paths ;;
      4) show_git_status ;;
      5) run_tool_script "BOOT MAKER" "$BASE_DIR/tools/cli/boot-maker.sh" ;;
      6) document_functions_menu_loop ;;
    # The two doctor rows and the self-check row are gone. Every one of them was
    # also on the system menu, which is where checks belong, and a command
    # reachable from two menus is the duplication ROADMAP P2 asks to remove —
    # not a convenience. All three still run from the CLI and from SYSTEM.
    #
    # Gone with them: the system check and the four folder openers, which are
    # `mqlaunch check` and `mqlaunch repo` with extra steps, and the Focus Timer.
      7) run_tool_script "SMOKE TEST" "$BASE_DIR/tools/scripts/install-smoke.sh" ;;
      8) tools_skills_menu_loop ;;
      9) tools_repos_menu_loop ;;
    10) tools_markdown_menu_loop ;;
      /|:*|@*) mq_panel_menu_command "$choice" ;;
      x|X|exit) mq_menu_exit ;;
      b|B|back) mq_menu_back; ui_ok "Back."; break ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# Prints usage information.
usage() {
  cat <<USAGE
mq-tools-menu.sh - reusable tools menu

Usage:
  mq-tools-menu.sh [command]

Commands:
  menu        Open menu (default)
  check       Run system check
  dashboard   Open dashboard
  guide       Open terminal guide
  paths       Show key paths
  git         Show git status
  docfunc     Open function documentation menu
  docpreview  Preview missing shell function comments
  docwrite    Add/update shell function comments with backups
  skills      Audit local MQ ecosystem skills
  skills-ecosystem
              Validate skills across all known MQ repos
  skills-browse
              Browse this repo's skills and read their SKILL.md
  repos       Summarize local MQ ecosystem repos
  repos-status
              Show branch, upstream and dirty state for known MQ repos
  markdownlint Lint Markdown files in the current repo
  markdownlint-fix
              Fix Markdown files after confirmation
USAGE
}

# Runs the main entry point.
main() {
  local cmd="${1:-menu}"

  case "$cmd" in
    menu) tools_menu_loop ;;
    check) run_system_check ;;
    dashboard) open_dashboard ;;
    guide) open_guide ;;
    paths) show_paths ;;
    git) show_git_status ;;
    docfunc|document-functions|docs) document_functions_menu_loop ;;
    docpreview|document-functions-preview) run_document_functions_preview ;;
    docwrite|document-functions-write) run_document_functions_update ;;
    skills|skills-audit) run_mq_skills_audit ;;
    skills-validate) run_mq_skills_validate ;;
    skills-browse) tools_skills_browse_loop ;;
    skills-ecosystem|skills-validate-ecosystem) run_mq_skills_ecosystem_validate ;;
    repos|repos-summary) run_mq_repos_summary ;;
    repos-diff|diff-summary) run_mq_repos_diff_summary ;;
    repos-status|status) run_mq_repos_status ;;
    markdownlint|mdlint) run_markdownlint "${@:2}" ;;
    markdownlint-fix|mdlint-fix) run_markdownlint_fix "${@:2}" ;;
    help|-h|--help) usage ;;
    *)
      ui_err "Unknown command: $cmd"
      echo
      usage
      exit 1
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]:-}" == "${0}" ]] || [[ -z "${ZSH_VERSION:-}" && "${0}" == *mq-tools-menu* ]]; then
  main "$@"
fi
