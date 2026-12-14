#!/usr/bin/env bash
# mqlaunch diagnostics — version reporting, self-check, debug bundle, release
# notes, and the system check.
#
# Extracted from terminal/launchers/mqlaunch.sh as part of Step 11a (monolith
# de-layering, audit P4). Sourced into the launcher's scope, so it relies on the
# launcher's ambient UI helpers (print_header/row/empty_row/print_footer/
# pause_enter) and $BASE_DIR. The Health Check view groups local check results;
# the other diagnostic functions retain their original presentation. Pure bash
# (no zsh builtins), so it is also covered by shellcheck.

# Gets repo version.
get_repo_version() {
  local version_file="$BASE_DIR/VERSION"

  if [[ -f "$version_file" ]]; then
    head -n 1 "$version_file"
  else
    echo "unknown"
  fi
}

# Shows version info.
show_version_info() {
  print_header
  row_bold "VERSION INFO"
  empty_row

  local version
  version="$(get_repo_version)"
  local launcher="$BASE_DIR/terminal/launchers/mqlaunch.sh"
  local main_menu="$BASE_DIR/terminal/menus/mq-main-menu.sh"
  local help_menu="$BASE_DIR/terminal/menus/mq-help-menu.sh"

  row "Project:        macos-scripts"
  row "Version:        $version"
  row "Release stage:  baseline"
  row "Shell:          zsh"
  row "Project root:   $BASE_DIR"
  row "Launcher:       $launcher"
  row "Main menu:      $main_menu"
  row "Help module:    $help_menu"

  print_footer
  pause_enter
}

# Runs self check.
run_self_check() {
  print_header
  row_bold "SELF-CHECK"
  empty_row

  local check_script="$BASE_DIR/tools/scripts/test-all.sh"

  row "Running smoke checks..."
  empty_row

  if [[ ! -x "$check_script" ]]; then
    echo "${C_ERR}Missing or non-executable:${C_RESET} $check_script"
    print_footer
    pause_enter
    return 1
  fi

  "$check_script"
  local rc=$?

  echo
  if [[ $rc -eq 0 ]]; then
    echo "${C_OK}All smoke checks passed.${C_RESET}"
  else
    echo "${C_ERR}Smoke checks failed.${C_RESET}"
  fi

  print_footer
  pause_enter
  return $rc
}

# Runs debug bundle.
run_debug_bundle() {
  print_header
  row_bold "DEBUG BUNDLE"
  empty_row

  local bundle_script="$BASE_DIR/tools/scripts/create-debug-bundle.sh"

  if [[ ! -x "$bundle_script" ]]; then
    echo "${C_ERR}Missing or non-executable:${C_RESET} $bundle_script"
    print_footer
    pause_enter
    return 1
  fi

  # The bundle runs the whole smoke suite and writes everything into the file,
  # so stdout carries only the path — which is why the call is captured. That
  # capture is also why the screen sat blank for the whole run: there was
  # nothing to print. ui_spinner is built for exactly this shape; its frames go
  # to /dev/tty, so the substitution still captures the path unchanged.
  #
  # This is the moment something is already wrong and the operator is waiting
  # on evidence, which is the worst moment to look hung.
  local outfile rc=0
  outfile="$(ui_spinner "Collecting diagnostics" "$bundle_script")" || rc=$?

  echo
  if [[ $rc -eq 0 ]]; then
    echo "${C_OK}Debug bundle created:${C_RESET}"
    echo " $outfile"
    [[ -f "$outfile" ]] && open -R "$outfile" 2>/dev/null || true
  else
    echo "${C_ERR}Debug bundle failed.${C_RESET}"
  fi

  print_footer
  pause_enter
  return $rc
}

# Shows release notes.
show_release_notes() {
  print_header
  row_bold "RELEASE NOTES"
  empty_row

  local changelog="$BASE_DIR/CHANGELOG.md"

  if [[ ! -f "$changelog" ]]; then
    echo "${C_ERR}Missing:${C_RESET} $changelog"
    print_footer
    pause_enter
    return 1
  fi

  if command -v bat >/dev/null 2>&1; then
    bat --style=plain --paging=never "$changelog" | head -n 80
  else
    head -n 80 "$changelog"
  fi

  print_footer
  pause_enter
}

# Prints one Health Check row, with no frame or colour in piped output.
_system_check_row() {
  local text="$1" width="$2" frame="$3" tone="${4:-}"
  if mq_wants_plain_output; then
    printf '%s\n' "$text"
  else
    surface_row "${tone}${text}${C_RESET}${frame}" "$width" "$frame"
  fi
}

# Collapses successful checks; expands only failed checks with their evidence.
_system_check_group() {
  local width="$1" frame="$2" group="$3" title="$4"
  shift 4
  local check rest reason detail failed=0
  for check in "$@"; do
    case "$check" in "$group|fail|"*) failed=$(( failed + 1 )) ;; esac
  done
  if (( failed == 0 )); then
    _system_check_row "✓ $title" "$width" "$frame" "${C_OK:-}"
    return 0
  fi
  _system_check_row "✗ $title" "$width" "$frame" "${C_ERR:-}"
  for check in "$@"; do
    case "$check" in
      "$group|fail|"*)
        rest="${check#*|}"
        rest="${rest#*|}"
        reason="${rest%%|*}"
        detail="${rest#*|}"
        _system_check_row "  ✗ $reason" "$width" "$frame" "${C_ERR:-}"
        [[ -z "$detail" ]] || _system_check_row "    $detail" "$width" "$frame"
        ;;
    esac
  done
}

# The same ten local checks as before, presented as a grouped informational view.
# Records carry group|pass/fail|reason|detail; the summary counts these records,
# not the five collapsed rows. This screen keeps its existing exit behaviour.
system_check() {
  local prompt_count=0 resolved_prompt_dir ai_status link_target="" active_cmd
  local width panel_color check rest tool total=0 passed=0 failed summary summary_color
  local -a checks
  checks=()

  resolved_prompt_dir="$(resolve_prompt_dir 2>/dev/null || true)"
  ai_status="$(resolve_ai_status)"
  if [[ -n "$resolved_prompt_dir" ]]; then
    prompt_count="$(find "$resolved_prompt_dir" -maxdepth 1 -type f 2>/dev/null | wc -l | tr -d ' ')"
  fi

  if [[ -d "$BASE_DIR" ]]; then
    checks+=("install|pass|Base directory found|")
  else
    checks+=("install|fail|Base directory missing|Expected: $BASE_DIR")
  fi
  if [[ -x "$MQ_SCRIPT" ]]; then
    checks+=("install|pass|mqlaunch.sh executable|")
  elif [[ -e "$MQ_SCRIPT" ]]; then
    checks+=("install|fail|mqlaunch.sh not executable|File: $MQ_SCRIPT")
  else
    checks+=("install|fail|mqlaunch.sh missing|Expected: $MQ_SCRIPT")
  fi
  case "$ai_status" in
    OK) checks+=("install|pass|AI backend executable|") ;;
    FOUND_NOT_EXECUTABLE) checks+=("install|fail|AI backend not executable|File: $AI_SCRIPT") ;;
    MISSING) checks+=("install|fail|AI backend missing|Expected: $AI_SCRIPT") ;;
    *) checks+=("install|fail|AI backend unavailable ($ai_status)|Expected: $AI_SCRIPT") ;;
  esac

  if [[ -n "$resolved_prompt_dir" ]]; then
    checks+=("prompts|pass|Prompt directory found|")
  else
    checks+=("prompts|fail|Prompt directory missing|Checked: $BASE_DIR/ai-prompts; $PROMPT_DIR")
  fi
  if [[ -f "$TERMINAL_GUIDE_HTML" ]]; then
    checks+=("guide|pass|Local terminal guide found|")
  else
    checks+=("guide|fail|Local terminal guide missing|Expected: $TERMINAL_GUIDE_HTML")
  fi

  if [[ -L "$BIN_LINK" ]]; then
    link_target="$(readlink "$BIN_LINK" 2>/dev/null || true)"
    if [[ "$link_target" == "$BASE_DIR/bin/mqlaunch" || "$link_target" == "$MQ_SCRIPT" ]]; then
      checks+=("command|pass|mqlaunch symlink correct|")
    else
      checks+=("command|fail|mqlaunch symlink points elsewhere|Found: $link_target; expected: $BASE_DIR/bin/mqlaunch or $MQ_SCRIPT")
    fi
  elif [[ -e "$BIN_LINK" ]]; then
    checks+=("command|fail|mqlaunch link is not a symlink|File: $BIN_LINK")
  else
    checks+=("command|fail|mqlaunch link missing|Expected: $BIN_LINK")
  fi
  active_cmd="$(command -v mqlaunch 2>/dev/null || true)"
  if [[ -n "$active_cmd" ]]; then
    checks+=("command|pass|mqlaunch command resolves|")
  else
    checks+=("command|fail|mqlaunch command not found in PATH|Expected: mqlaunch on PATH")
  fi
  for tool in git open pbcopy; do
    if command -v "$tool" >/dev/null 2>&1; then
      checks+=("tools|pass|$tool available|")
    else
      checks+=("tools|fail|$tool missing|Expected: $tool on PATH")
    fi
  done

  for check in "${checks[@]}"; do
    total=$(( total + 1 ))
    rest="${check#*|}"
    [[ "${rest%%|*}" != pass ]] || passed=$(( passed + 1 ))
  done
  failed=$(( total - passed ))
  summary="✓ $passed/$total checks passed"
  width="$(surface_terminal_width)"
  panel_color="${C_PANEL:-}"
  summary_color="${C_OK:-}"
  if (( failed > 0 )); then
    summary="✗ $passed/$total checks passed · $failed failed"
    panel_color="${C_ERR:-}"
    summary_color="${C_ERR:-}"
  fi

  print_header
  if mq_wants_plain_output; then
    printf 'Health Check\n'
  else
    surface_top "Health Check" "$width" "$panel_color"
  fi
  _system_check_row "$summary" "$width" "$panel_color" "$summary_color"
  _system_check_row "" "$width" "$panel_color"
  _system_check_row "MQLAUNCH" "$width" "$panel_color"
  _system_check_group "$width" "$panel_color" install "Installation and executable files" "${checks[@]}"
  _system_check_group "$width" "$panel_color" command "Command link and PATH" "${checks[@]}"
  _system_check_row "" "$width" "$panel_color"
  _system_check_row "CONTENT" "$width" "$panel_color"
  _system_check_group "$width" "$panel_color" prompts "Prompt directory · $prompt_count files" "${checks[@]}"
  _system_check_group "$width" "$panel_color" guide "Local terminal guide" "${checks[@]}"
  _system_check_row "" "$width" "$panel_color"
  _system_check_row "SYSTEM TOOLS" "$width" "$panel_color"
  _system_check_group "$width" "$panel_color" tools "git · open · pbcopy" "${checks[@]}"
  mq_wants_plain_output || surface_bottom "$width" "$panel_color"
  pause_enter
  return 0
}
