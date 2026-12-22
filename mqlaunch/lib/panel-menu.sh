#!/usr/bin/env bash
# Optional presentation adapter. Numbered actions remain in their owning menus.
mq_panel_menu_enabled() {
  local dimensions rows columns
  [[ "${MQ_MENU_STYLE:-classic}" == mongo ]] || return 1
  [[ -z "${MQ_NO_TUI:-}" && -t 0 && -t 1 && "${TERM:-dumb}" != dumb ]] || return 1
  command -v python3 >/dev/null 2>&1 || return 1
  dimensions="$(stty size 2>/dev/null)" || return 1
  rows="${dimensions%% *}"
  columns="${dimensions##* }"
  [[ "$rows" -ge 20 && "$columns" -ge 60 ]]
}

mq_panel_menu_read() {
  local context="$1" title="$2" renderer="$3" selected=0 scroll=0 result frame rest
  case "$context" in
    system) selected="${MQ_PANEL_SYSTEM_SELECTED:-0}"; scroll="${MQ_PANEL_SYSTEM_SCROLL:-0}" ;;
    performance) selected="${MQ_PANEL_PERFORMANCE_SELECTED:-0}"; scroll="${MQ_PANEL_PERFORMANCE_SCROLL:-0}" ;;
    network) selected="${MQ_PANEL_NETWORK_SELECTED:-0}"; scroll="${MQ_PANEL_NETWORK_SCROLL:-0}" ;;
    dev) selected="${MQ_PANEL_DEV_SELECTED:-0}"; scroll="${MQ_PANEL_DEV_SCROLL:-0}" ;;
    dev-prompts) selected="${MQ_PANEL_DEV_PROMPTS_SELECTED:-0}"; scroll="${MQ_PANEL_DEV_PROMPTS_SCROLL:-0}" ;;
    dev-folders) selected="${MQ_PANEL_DEV_FOLDERS_SELECTED:-0}"; scroll="${MQ_PANEL_DEV_FOLDERS_SCROLL:-0}" ;;
    dev-menus) selected="${MQ_PANEL_DEV_MENUS_SELECTED:-0}"; scroll="${MQ_PANEL_DEV_MENUS_SCROLL:-0}" ;;
    system-checks) selected="${MQ_PANEL_SYSTEM_CHECKS_SELECTED:-0}"; scroll="${MQ_PANEL_SYSTEM_CHECKS_SCROLL:-0}" ;;
    system-maintenance) selected="${MQ_PANEL_SYSTEM_MAINTENANCE_SELECTED:-0}"; scroll="${MQ_PANEL_SYSTEM_MAINTENANCE_SCROLL:-0}" ;;
    system-desktop) selected="${MQ_PANEL_SYSTEM_DESKTOP_SELECTED:-0}"; scroll="${MQ_PANEL_SYSTEM_DESKTOP_SCROLL:-0}" ;;
    processes) selected="${MQ_PANEL_PROCESSES_SELECTED:-0}"; scroll="${MQ_PANEL_PROCESSES_SCROLL:-0}" ;;
    themes) selected="${MQ_PANEL_THEMES_SELECTED:-0}"; scroll="${MQ_PANEL_THEMES_SCROLL:-0}" ;;
    tools) selected="${MQ_PANEL_TOOLS_SELECTED:-0}"; scroll="${MQ_PANEL_TOOLS_SCROLL:-0}" ;;
    tools-docs) selected="${MQ_PANEL_TOOLS_DOCS_SELECTED:-0}"; scroll="${MQ_PANEL_TOOLS_DOCS_SCROLL:-0}" ;;
    tools-skills) selected="${MQ_PANEL_TOOLS_SKILLS_SELECTED:-0}"; scroll="${MQ_PANEL_TOOLS_SKILLS_SCROLL:-0}" ;;
    tools-skills-browse) selected="${MQ_PANEL_TOOLS_SKILLS_BROWSE_SELECTED:-0}"; scroll="${MQ_PANEL_TOOLS_SKILLS_BROWSE_SCROLL:-0}" ;;
    tools-repos) selected="${MQ_PANEL_TOOLS_REPOS_SELECTED:-0}"; scroll="${MQ_PANEL_TOOLS_REPOS_SCROLL:-0}" ;;
    tools-markdown) selected="${MQ_PANEL_TOOLS_MARKDOWN_SELECTED:-0}"; scroll="${MQ_PANEL_TOOLS_MARKDOWN_SCROLL:-0}" ;;
    agent) selected="${MQ_PANEL_AGENT_SELECTED:-0}"; scroll="${MQ_PANEL_AGENT_SCROLL:-0}" ;;
    agent-analysis) selected="${MQ_PANEL_AGENT_ANALYSIS_SELECTED:-0}"; scroll="${MQ_PANEL_AGENT_ANALYSIS_SCROLL:-0}" ;;
    agent-review) selected="${MQ_PANEL_AGENT_REVIEW_SELECTED:-0}"; scroll="${MQ_PANEL_AGENT_REVIEW_SCROLL:-0}" ;;
    agent-cochange) selected="${MQ_PANEL_AGENT_COCHANGE_SELECTED:-0}"; scroll="${MQ_PANEL_AGENT_COCHANGE_SCROLL:-0}" ;;
    agent-cochange-review) selected="${MQ_PANEL_AGENT_COCHANGE_REVIEW_SELECTED:-0}"; scroll="${MQ_PANEL_AGENT_COCHANGE_REVIEW_SCROLL:-0}" ;;
    agent-mcp) selected="${MQ_PANEL_AGENT_MCP_SELECTED:-0}"; scroll="${MQ_PANEL_AGENT_MCP_SCROLL:-0}" ;;
    agent-environment) selected="${MQ_PANEL_AGENT_ENVIRONMENT_SELECTED:-0}"; scroll="${MQ_PANEL_AGENT_ENVIRONMENT_SCROLL:-0}" ;;
    *) return 1 ;;
  esac
  shift 3
  mq_menu_session_start
  # Curses restores this normal screen between menu invocations. Remove the
  # old launcher header before entering its alternate screen, so submenu
  # transitions cannot briefly reveal the stale ASCII banner.
  printf '\033[H\033[2J'
  frame="$(MQ_PANEL_RENDER_ONLY=1 "$renderer" "$@")"
  if ! result="$(python3 "$BASE_DIR/ui/terminal-ui/mq_panel_menu.py" \
      --root "$BASE_DIR" --context "$context" --title "$title" --source "$frame" \
      --selected "$selected" --scroll "$scroll")"; then
    printf '%s\n' 'Panel unavailable; returning to classic menu.' >&2
    return 1
  fi
  selected="${result%%$'\t'*}"
  rest="${result#*$'\t'}"
  scroll="${rest%%$'\t'*}"
  REPLY="${rest#*$'\t'}"
  case "$context" in
    system) MQ_PANEL_SYSTEM_SELECTED="$selected"; MQ_PANEL_SYSTEM_SCROLL="$scroll" ;;
    themes) MQ_PANEL_THEMES_SELECTED="$selected"; MQ_PANEL_THEMES_SCROLL="$scroll" ;;
    tools) MQ_PANEL_TOOLS_SELECTED="$selected"; MQ_PANEL_TOOLS_SCROLL="$scroll" ;;
    tools-docs) MQ_PANEL_TOOLS_DOCS_SELECTED="$selected"; MQ_PANEL_TOOLS_DOCS_SCROLL="$scroll" ;;
    tools-skills) MQ_PANEL_TOOLS_SKILLS_SELECTED="$selected"; MQ_PANEL_TOOLS_SKILLS_SCROLL="$scroll" ;;
    tools-skills-browse) MQ_PANEL_TOOLS_SKILLS_BROWSE_SELECTED="$selected"; MQ_PANEL_TOOLS_SKILLS_BROWSE_SCROLL="$scroll" ;;
    tools-repos) MQ_PANEL_TOOLS_REPOS_SELECTED="$selected"; MQ_PANEL_TOOLS_REPOS_SCROLL="$scroll" ;;
    tools-markdown) MQ_PANEL_TOOLS_MARKDOWN_SELECTED="$selected"; MQ_PANEL_TOOLS_MARKDOWN_SCROLL="$scroll" ;;
    processes) MQ_PANEL_PROCESSES_SELECTED="$selected"; MQ_PANEL_PROCESSES_SCROLL="$scroll" ;;
    system-checks) MQ_PANEL_SYSTEM_CHECKS_SELECTED="$selected"; MQ_PANEL_SYSTEM_CHECKS_SCROLL="$scroll" ;;
    system-maintenance) MQ_PANEL_SYSTEM_MAINTENANCE_SELECTED="$selected"; MQ_PANEL_SYSTEM_MAINTENANCE_SCROLL="$scroll" ;;
    system-desktop) MQ_PANEL_SYSTEM_DESKTOP_SELECTED="$selected"; MQ_PANEL_SYSTEM_DESKTOP_SCROLL="$scroll" ;;
    performance) MQ_PANEL_PERFORMANCE_SELECTED="$selected"; MQ_PANEL_PERFORMANCE_SCROLL="$scroll" ;;
    network) MQ_PANEL_NETWORK_SELECTED="$selected"; MQ_PANEL_NETWORK_SCROLL="$scroll" ;;
    dev) MQ_PANEL_DEV_SELECTED="$selected"; MQ_PANEL_DEV_SCROLL="$scroll" ;;
    dev-prompts) MQ_PANEL_DEV_PROMPTS_SELECTED="$selected"; MQ_PANEL_DEV_PROMPTS_SCROLL="$scroll" ;;
    dev-folders) MQ_PANEL_DEV_FOLDERS_SELECTED="$selected"; MQ_PANEL_DEV_FOLDERS_SCROLL="$scroll" ;;
    dev-menus) MQ_PANEL_DEV_MENUS_SELECTED="$selected"; MQ_PANEL_DEV_MENUS_SCROLL="$scroll" ;;
    agent) MQ_PANEL_AGENT_SELECTED="$selected"; MQ_PANEL_AGENT_SCROLL="$scroll" ;;
    agent-analysis) MQ_PANEL_AGENT_ANALYSIS_SELECTED="$selected"; MQ_PANEL_AGENT_ANALYSIS_SCROLL="$scroll" ;;
    agent-review) MQ_PANEL_AGENT_REVIEW_SELECTED="$selected"; MQ_PANEL_AGENT_REVIEW_SCROLL="$scroll" ;;
    agent-cochange) MQ_PANEL_AGENT_COCHANGE_SELECTED="$selected"; MQ_PANEL_AGENT_COCHANGE_SCROLL="$scroll" ;;
    agent-cochange-review) MQ_PANEL_AGENT_COCHANGE_REVIEW_SELECTED="$selected"; MQ_PANEL_AGENT_COCHANGE_REVIEW_SCROLL="$scroll" ;;
    agent-mcp) MQ_PANEL_AGENT_MCP_SELECTED="$selected"; MQ_PANEL_AGENT_MCP_SCROLL="$scroll" ;;
    agent-environment) MQ_PANEL_AGENT_ENVIRONMENT_SELECTED="$selected"; MQ_PANEL_AGENT_ENVIRONMENT_SCROLL="$scroll" ;;
  esac
}

mq_panel_menu_command() {
  local choice="$1"
  case "$choice" in
    /) if command -v run_command_palette >/dev/null 2>&1; then run_command_palette; else "$BASE_DIR/bin/mqlaunch" palette; fi ;;
    :*) ui_run_with_result "${choice#:}" "Return to menu" env MQ_DEFER_MENU_PAUSE=1 "$BASE_DIR/bin/mqlaunch" "${choice#:}"; pause_enter ;;
    @*) "$BASE_DIR/bin/mqlaunch" "${choice#@}" ;;
  esac
  mq_menu_check_exit
}
