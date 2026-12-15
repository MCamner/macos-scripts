#!/usr/bin/env bash

BASE_DIR="${MACOS_SCRIPTS_HOME:-${HOME}/macos-scripts}"
UI_LIB="$BASE_DIR/ui/terminal-ui/mq-ui.sh"
RELEASE_REPO="${MQ_RELEASE_REPO:-}"
RELEASE_SCRIPT=""
CHANGELOG_FILE=""
VERSION_FILE=""

# shellcheck disable=SC2034
APP_TITLE="MQ Release"
# shellcheck disable=SC2034
APP_SUBTITLE="Release Automation and Versioning"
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

# Refreshes release paths before later checks use it.
refresh_release_paths() {
  RELEASE_SCRIPT="$RELEASE_REPO/release.sh"
  CHANGELOG_FILE="$RELEASE_REPO/CHANGELOG.md"
  VERSION_FILE="$RELEASE_REPO/VERSION"
}

# Returns the default release repo when no explicit value is set.
default_release_repo() {
  local detected=""

  detected="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ -n "$detected" ]]; then
    printf '%s\n' "$detected"
  else
    printf '%s\n' "$BASE_DIR"
  fi
}

# Resolves repo path.
resolve_repo_path() {
  local path="$1"

  case "$path" in
    \~) path="$HOME" ;;
    \~/*) path="$HOME/${path#\~/}" ;;
  esac

  if [[ "$path" != /* ]]; then
    path="$(pwd)/$path"
  fi

  (cd "$path" 2>/dev/null && pwd) || return 1
}

# Sets release repo.
set_release_repo() {
  local path="$1"
  local resolved

  resolved="$(resolve_repo_path "$path")" || {
    ui_err "Repo path not found: $path"
    pause_enter
    return 1
  }

  if [[ ! -d "$resolved/.git" ]]; then
    ui_err "Not a git repository: $resolved"
    pause_enter
    return 1
  fi

  RELEASE_REPO="$resolved"
  refresh_release_paths
}

# Chooses release repo.
choose_release_repo() {
  local path=""

  print_header
  row_bold "SELECT RELEASE REPO"
  empty_row
  row "Detected from current PATH:"
  row " $(default_release_repo)"
  empty_row
  row "Current repo:"
  row " $RELEASE_REPO"
  empty_row
  row "Press Enter to keep current repo."
  row "Or enter another repo path."
  print_footer

  printf "%bRepo path: %b" "$C_TITLE" "$C_RESET"
  read -r path

  if [[ -z "${path// }" ]]; then
    refresh_release_paths
    return 0
  fi

  set_release_repo "$path"
}

# Outputs "ok", "not_executable", or "missing:file1,file2".
_release_files_status() {
  local missing=()
  [[ ! -f "$RELEASE_SCRIPT" ]]  && missing+=("release.sh")
  [[ ! -f "$VERSION_FILE" ]]    && missing+=("VERSION")
  [[ ! -f "$CHANGELOG_FILE" ]]  && missing+=("CHANGELOG.md")

  if (( ${#missing[@]} > 0 )); then
    local IFS=','
    printf 'missing:%s' "${missing[*]}"
    return
  fi

  [[ ! -x "$RELEASE_SCRIPT" ]] && printf 'not_executable' || printf 'ok'
}

# Verifies the required release script helper is available before continuing.
require_release_script() {
  local files_status
  files_status="$(_release_files_status)"
  [[ "$files_status" == "ok" ]] && return 0

  print_header
  row_bold "RELEASE"
  empty_row
  case "$files_status" in
    missing:*)
      row "release.sh not found in this repo."
      empty_row
      row "Run option 3 (Initialize files) to create it."
      ;;
    not_executable)
      row "release.sh exists but is not executable."
      row " $RELEASE_SCRIPT"
      empty_row
      row "Run option 3 (Initialize files) to fix it,"
      row "or run manually:"
      row " chmod +x $RELEASE_SCRIPT"
      ;;
  esac
  print_footer
  pause_enter
  return 1
}

# Creates the missing release.sh, VERSION and CHANGELOG.md in the release repo
# after confirmation.
init_release_files() {
  local version today confirm

  print_header
  row_bold "INITIALIZE RELEASE FILES"
  empty_row
  row "Repo:"
  row " $RELEASE_REPO"
  empty_row
  row "This can create missing files:"
  row " release.sh"
  row " VERSION"
  row " CHANGELOG.md"
  empty_row
  row "Existing files will not be overwritten."
  print_footer

  printf "%bInitial version [0.1.0]: %b" "$C_TITLE" "$C_RESET"
  read -r version
  version="${version:-0.1.0}"

  printf "%bCreate missing release files? [y/N]: %b" "$C_TITLE" "$C_RESET"
  read -r confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || {
    ui_warn "Initialization cancelled."
    pause_enter
    return 1
  }

  today="$(date +%F)"

  if [[ ! -f "$VERSION_FILE" ]]; then
    printf '%s\n' "$version" > "$VERSION_FILE"
  fi

  if [[ ! -f "$CHANGELOG_FILE" ]]; then
    cat > "$CHANGELOG_FILE" <<EOF_CHANGELOG
# Changelog

<!-- markdownlint-disable MD024 -->

All notable changes to this project will be documented in this file.

## [$version] - $today

### Added

* Initial release setup
EOF_CHANGELOG
  fi

  if [[ ! -f "$RELEASE_SCRIPT" ]]; then
    cp "$BASE_DIR/release.sh" "$RELEASE_SCRIPT"
    chmod +x "$RELEASE_SCRIPT"
  elif [[ ! -x "$RELEASE_SCRIPT" ]]; then
    chmod +x "$RELEASE_SCRIPT"
  fi

  print_header
  row_bold "INITIALIZE RELEASE FILES"
  empty_row
  row "Release files are ready:"
  row " $RELEASE_SCRIPT"
  row " $VERSION_FILE"
  row " $CHANGELOG_FILE"
  print_footer
  pause_enter
}

# Reads the current version from repo or tool state.
current_version() {
  if [[ -f "$VERSION_FILE" ]]; then
    head -n 1 "$VERSION_FILE"
  else
    echo "unknown"
  fi
}

# Reads the latest tag from git or release state.
latest_tag() {
  git -C "$RELEASE_REPO" describe --tags --abbrev=0 2>/dev/null || true
}

# Shows release status.
show_release_status() {
  print_header
  row_bold "RELEASE STATUS"
  empty_row

  local snapshot change_count state severity next_action
  snapshot="$(mq_git_status_snapshot "$RELEASE_REPO")"
  change_count="$(printf '%s' "$snapshot" | cut -d'|' -f4)"
  state="$(printf '%s' "$snapshot" | cut -d'|' -f5)"
  severity="$(printf '%s' "$snapshot" | cut -d'|' -f6)"
  next_action="$(printf '%s' "$snapshot" | cut -d'|' -f7)"

  row "Repo:            $RELEASE_REPO"
  row "Current version: $(current_version)"
  row "Latest tag:      $(latest_tag || true)"
  row "Working tree:    $state ($change_count changes)"
  row "Severity:        $severity"
  row "Next action:     $next_action"

  print_footer
  pause_enter
}

# Shows changelog.
show_changelog() {
  print_header
  row_bold "CHANGELOG"
  empty_row

  if [[ ! -f "$CHANGELOG_FILE" ]]; then
    row "Missing changelog:"
    row " $CHANGELOG_FILE"
  elif command -v bat >/dev/null 2>&1; then
    bat --style=plain --paging=never "$CHANGELOG_FILE" | head -n 80
  else
    head -n 80 "$CHANGELOG_FILE"
  fi

  print_footer
  pause_enter
}

# Shows tags.
show_tags() {
  print_header
  row_bold "LATEST TAGS"
  empty_row

  git -C "$RELEASE_REPO" tag --sort=-creatordate | head -n 12 || true

  print_footer
  pause_enter
}

# Opens changelog in editor.
open_changelog_in_editor() {
  print_header
  row_bold "OPEN CHANGELOG"
  empty_row
  row "Opening:"
  row " $CHANGELOG_FILE"
  print_footer

  if command -v code >/dev/null 2>&1; then
    code "$CHANGELOG_FILE"
  else
    open "$CHANGELOG_FILE"
  fi
}

# Opens release script in editor.
open_release_script_in_editor() {
  print_header
  row_bold "OPEN RELEASE SCRIPT"
  empty_row
  row "Opening:"
  row " $RELEASE_SCRIPT"
  print_footer

  if command -v code >/dev/null 2>&1; then
    code "$RELEASE_SCRIPT"
  else
    open "$RELEASE_SCRIPT"
  fi
}

# Prompts for version with script-level validation.
prompt_version() {
  local prompt="$1"

  print_header
  row_bold "$prompt"
  empty_row
  row "Example: 0.1.4"
  print_footer
  printf "%bVersion: %b" "$C_TITLE" "$C_RESET"
  read -r REPLY

  if [[ -z "${REPLY// }" ]]; then
    ui_warn "No version entered."
    pause_enter
    return 1
  fi
}

# Runs release command.
run_release_command() {
  local title="$1"
  local exit_code=0
  shift

  require_release_script || return 1

  print_header
  row_bold "$title"
  empty_row

  (
    cd "$RELEASE_REPO" || exit 1
    "$RELEASE_SCRIPT" "$@"
  ) || exit_code=$?

  if [[ "$exit_code" -ne 0 ]]; then
    empty_row
    row "Release command failed with exit code: $exit_code"
  fi

  print_footer
  pause_enter
  return "$exit_code"
}

# Runs release dry.
run_release_dry() {
  local version=""
  prompt_version "DRY RUN RELEASE" || return 1
  version="$REPLY"
  run_release_command "DRY RUN RELEASE" --dry-run "$version"
}

# Runs release live.
run_release_live() {
  local version=""
  prompt_version "RUN RELEASE" || return 1
  version="$REPLY"
  run_release_command "RUN RELEASE" "$version"
}

# Creates github release only through the configured workflow.
create_github_release_only() {
  local tag=""
  local latest=""

  latest="$(latest_tag)"

  print_header
  row_bold "CREATE GITHUB RELEASE"
  empty_row

  if [[ -n "$latest" ]]; then
    row "Press Enter to use latest tag: $latest"
  fi

  print_footer
  printf "%bTag: %b" "$C_TITLE" "$C_RESET"
  read -r tag

  if [[ -z "${tag// }" && -n "$latest" ]]; then
    tag="$latest"
  fi

  if [[ -z "${tag// }" ]]; then
    ui_warn "No tag entered."
    pause_enter
    return 1
  fi

  print_header
  row_bold "GITHUB RELEASE"
  empty_row

  local exit_code=0
  (
    cd "$RELEASE_REPO" || exit 1
    gh release create "$tag" \
      --title "Release $tag" \
      --notes-file "$CHANGELOG_FILE"
  ) || exit_code=$?

  if [[ $exit_code -ne 0 ]]; then
    ui_err "GitHub release failed (exit $exit_code). Check network/API status and try again."
  else
    ui_ok "Release $tag created successfully."
  fi

  print_footer
  pause_enter
}

# Extracts one changelog section.
changelog_section_for_version() {
  local version="$1"
  local changelog="$2"

  awk "
    /^## / {
      if (found) exit
      if (\$0 ~ /\[?v?${version}\]?/) found=1
    }
    found { print }
  " "$changelog"
}

# Checks whether a changelog section has real release notes.
changelog_section_has_real_entries() {
  local version="$1"
  local changelog="$2"
  local section bullet_count

  [[ -f "$changelog" ]] || return 1
  section="$(changelog_section_for_version "$version" "$changelog")"
  [[ -n "$section" ]] || return 1

  bullet_count="$(printf '%s\n' "$section" \
    | grep -E '^[*-] ' \
    | grep -Ev '^[*-][[:space:]]*$' \
    | grep -Evi "^[*-][[:space:]]+(initial release setup|release[[:space:]]+setup|release[[:space:]]+${version}|todo|tbd|placeholder)[[:space:]]*$" \
    | wc -l \
    | tr -d ' ')"

  [[ "$bullet_count" != "0" ]]
}

# Removes one changelog section so it can be regenerated cleanly.
remove_changelog_section_for_version() {
  local version="$1"
  local changelog="$2"
  local tmp_file

  tmp_file="$(mktemp)"
  awk "
    /^## / {
      if (skip && \$0 !~ /\[?v?${version}\]?/) skip=0
      if (\$0 ~ /\[?v?${version}\]?/) { skip=1; next }
    }
    !skip { print }
  " "$changelog" > "$tmp_file"
  mv "$tmp_file" "$changelog"
}

# Generates changelog section for docs or release automation.
generate_changelog_section() {
  local version="$1"
  local changelog="$2"
  local today last_tag commits entry confirm

  today="$(date +%F)"
  last_tag="$(git -C "$RELEASE_REPO" describe --tags --abbrev=0 2>/dev/null || true)"

  if [[ -n "$last_tag" ]]; then
    commits="$(git -C "$RELEASE_REPO" log "${last_tag}..HEAD" --oneline --no-merges 2>/dev/null || true)"
  else
    commits="$(git -C "$RELEASE_REPO" log --oneline --no-merges --max-count=20 2>/dev/null || true)"
  fi

  print_header
  row_bold "AUTO RELEASE — CHANGELOG"
  empty_row
  row "Genererar sektion för $version baserat på commits sedan $last_tag:"
  empty_row

  if [[ -n "$commits" ]]; then
    while IFS= read -r line; do
      row "  $line"
    done <<< "$commits"
  else
    row "  (inga commits hittades)"
  fi

  empty_row
  print_footer

  printf "%bSkriv in changelog-sektion automatiskt? [y/N]: %b" "$C_TITLE" "$C_RESET"
  read -r confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || {
    ui_warn "Hoppar över changelog-generering. Lägg till manuellt."
    pause_enter
    return 1
  }

  # Build the new section
  entry="## [$version] - $today"$'\n'
  entry+=$'\n'
  entry+="### Changed"$'\n'
  entry+=$'\n'
  if [[ -z "$commits" ]]; then
    ui_err "No commits found since ${last_tag:-the beginning}. Add a changelog entry manually or make changes before releasing."
    pause_enter
    return 1
  fi

  while IFS= read -r line; do
    entry+="* ${line#* }"$'\n'
  done <<< "$commits"
  entry+=$'\n'"---"$'\n'

  # Replace a missing, empty, or placeholder section instead of duplicating it.
  if grep -qE "^## \[?v?${version}\]?" "$changelog"; then
    remove_changelog_section_for_version "$version" "$changelog"
  fi

  # Insert after the header block (first blank line after the intro paragraph)
  local header_end
  header_end="$(grep -n "^All notable" "$changelog" | head -1 | cut -d: -f1)"

  if [[ -n "$header_end" ]]; then
    local before after
    before="$(head -n "$((header_end + 1))" "$changelog")"
    after="$(tail -n "+$((header_end + 2))" "$changelog")"
    printf '%s\n\n%s\n%s\n' "$before" "$entry" "$after" > "$changelog"
  else
    # Fallback: prepend after first line
    local rest
    rest="$(tail -n +2 "$changelog")"
    printf '%s\n\n%s\n%s\n' "$(head -1 "$changelog")" "$entry" "$rest" > "$changelog"
  fi

  ui_ok "Changelog-sektion för $version skriven."
  pause_enter
}

# Previews and, after confirmation, runs the full release: tree check,
# changelog, dry run, release and GitHub release.
auto_release() {
  local version confirm dry_status

  prompt_version "AUTO RELEASE" || return 1
  version="$REPLY"

  print_header
  row_bold "AUTO RELEASE — PREVIEW"
  empty_row
  row "Repo:    $RELEASE_REPO"
  row "Version: $version"
  empty_row
  row "Steps:"
  row " 1. Check working tree (commit or stash if dirty)"
  row " 2. Auto-generate changelog (if missing/thin)"
  row " 3. Dry run"
  row " 4. Live release"
  row " 5. Create GitHub release"
  empty_row
  print_footer

  printf "%bProceed with auto release %s? [y/N]: %b" "$C_TITLE" "$version" "$C_RESET"
  read -r confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || { ui_warn "Cancelled."; pause_enter; return 1; }

  # Check for unclean working tree
  if ! git -C "$RELEASE_REPO" diff --quiet --ignore-submodules HEAD 2>/dev/null; then
    local dirty_files
    dirty_files="$(git -C "$RELEASE_REPO" status --short)"

    print_header
    row_bold "AUTO RELEASE — UNCOMMITTED CHANGES"
    empty_row
    ui_warn "Working tree is not clean:"
    empty_row
    while IFS= read -r line; do row "  $line"; done <<< "$dirty_files"
    empty_row
    row "  c) Commit all changes"
    row "  s) Stash changes"
    row "  x) Abort"
    print_footer

    printf "%b[c/s/x]: %b" "$C_TITLE" "$C_RESET"
    read -r confirm
    case "$confirm" in
      c|C)
        printf "%bCommit message: %b" "$C_TITLE" "$C_RESET"
        read -r msg
        msg="${msg:-chore: prepare release $version}"
        (cd "$RELEASE_REPO" && git add -A && git commit -m "$msg") || {
          ui_err "Commit failed."
          pause_enter
          return 1
        }
        ui_ok "Committed."
        ;;
      s|S)
        (cd "$RELEASE_REPO" && git stash push -m "auto-release stash before $version") || {
          ui_err "Stash failed."
          pause_enter
          return 1
        }
        ui_ok "Stashed."
        ;;
      *)
        ui_warn "Aborted."
        pause_enter
        return 1
        ;;
    esac
  fi

  # Auto-generate changelog section if missing, empty, or placeholder-only, then commit it
  if [[ -f "$CHANGELOG_FILE" ]] && ! changelog_section_has_real_entries "$version" "$CHANGELOG_FILE"; then
    generate_changelog_section "$version" "$CHANGELOG_FILE" || return 1
    if ! git -C "$RELEASE_REPO" diff --quiet "$CHANGELOG_FILE" 2>/dev/null; then
      (cd "$RELEASE_REPO" && git add "$CHANGELOG_FILE" && \
        git commit -m "docs: add changelog section for $version") || {
        ui_err "Failed to commit changelog. Fix manually and retry."
        pause_enter
        return 1
      }
      ui_ok "Changelog committed."
    fi
  fi

  print_header
  row_bold "AUTO RELEASE — DRY RUN"
  empty_row
  dry_status=0
  (cd "$RELEASE_REPO" && "$RELEASE_SCRIPT" --dry-run "$version") || dry_status=$?

  if [[ $dry_status -ne 0 ]]; then
    empty_row
    ui_err "Dry run failed (exit $dry_status). Aborting."
    print_footer
    pause_enter
    return 1
  fi

  empty_row
  row "Dry run OK."
  print_footer

  printf "%bDry run passed. Run live release? [y/N]: %b" "$C_TITLE" "$C_RESET"
  read -r confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || { ui_warn "Cancelled after dry run."; pause_enter; return 1; }

  print_header
  row_bold "AUTO RELEASE — LIVE"
  empty_row
  (cd "$RELEASE_REPO" && "$RELEASE_SCRIPT" "$version") || {
    ui_err "Live release failed. Check output above."
    print_footer
    pause_enter
    return 1
  }
  empty_row
  row "Release $version complete."
  print_footer

  printf "%bCreate GitHub release for %s? [y/N]: %b" "$C_TITLE" "$version" "$C_RESET"
  read -r confirm
  if [[ "$confirm" =~ ^[Yy]$ ]]; then
    (
      cd "$RELEASE_REPO"
      gh release create "$version" \
        --title "Release $version" \
        --notes-file "$CHANGELOG_FILE"
    ) && ui_ok "GitHub release $version created." || ui_err "GitHub release failed."
  fi

  pause_enter
}

# Returns a compact status string for the menu footer.
release_status_line() {
  local files_status snapshot change_count
  files_status="$(_release_files_status)"
  case "$files_status" in
    missing:*)
      printf 'not initialized'
      ;;
    not_executable)
      printf 'release.sh not executable'
      ;;
    *)
      snapshot="$(mq_git_status_snapshot "$RELEASE_REPO")"
      change_count="$(printf '%s' "$snapshot" | cut -d'|' -f4)"
      if (( change_count > 0 )); then
        printf 'blocked — dirty (%s)' "$change_count"
      else
        printf 'ready (v%s)' "$(current_version)"
      fi
      ;;
  esac
}

# Returns release status detail for the menu footer.
release_status_detail() {
  local files_status missing_files snapshot change_count severity
  files_status="$(_release_files_status)"
  case "$files_status" in
    missing:*)
      missing_files="${files_status#missing:}"
      missing_files="${missing_files//,/ , }"
      missing_files="${missing_files// ,/,}"
      printf 'Missing: %s' "$missing_files"
      ;;
    not_executable)
      printf 'Script: %s' "$RELEASE_SCRIPT"
      ;;
    *)
      snapshot="$(mq_git_status_snapshot "$RELEASE_REPO")"
      change_count="$(printf '%s' "$snapshot" | cut -d'|' -f4)"
      severity="$(printf '%s' "$snapshot" | cut -d'|' -f6)"
      if (( change_count > 0 )); then
        printf 'Severity: %s — review or stash changes before release' "$severity"
      else
        printf 'Latest tag: %s' "$(latest_tag || true)"
      fi
      ;;
  esac
}

# Returns the next recommended release menu action.
release_status_next() {
  local files_status snapshot change_count
  files_status="$(_release_files_status)"
  case "$files_status" in
    missing:*|not_executable)
      printf 'Next: 3. Initialize files'
      ;;
    *)
      snapshot="$(mq_git_status_snapshot "$RELEASE_REPO")"
      change_count="$(printf '%s' "$snapshot" | cut -d'|' -f4)"
      if (( change_count > 0 )); then
        printf 'Next: 1. Review status'
      else
        printf 'Next: 4. Dry run release'
      fi
      ;;
  esac
}

# Runs the repo-signal publish checklist against the selected release repo.
run_repo_signal_check() {
  local check_script="$BASE_DIR/terminal/release/mq-repo-signal-check.sh"

  print_header
  row_bold "REPO SIGNAL CHECK"
  empty_row
  row "Repo: $RELEASE_REPO"
  print_footer

  if [[ ! -x "$check_script" ]]; then
    ui_err "mq-repo-signal-check.sh not found or not executable."
    pause_enter
    return 1
  fi

  (cd "$RELEASE_REPO" && "$check_script" "${MQ_REPO_SIGNAL_FAIL_UNDER:-14}")
  pause_enter
}

# Renders a Release submenu panel from a title and its rows.
_release_submenu_panel() {
  local title="$1"; shift
  local width panel_color heading
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"
  # `tr` rather than `${title^^}`: that expansion is bash 4, and this menu is
  # sourced into whatever shell mqlaunch runs under — on macOS that can be
  # /bin/bash 3.2 or zsh, neither of which has it.
  heading="$(printf '%s' "$title" | tr '[:lower:]' '[:upper:]')"

  print_header
  surface_panel_header "MQlaunch / Release / $title" "Release" "$width" "$panel_color"
  surface_menu_section "$heading" "$width" "$panel_color"
  local row
  for row in "$@"; do
    surface_split_row "$row" "" "$width" "$panel_color"
  done
  surface_row "" "$width" "$panel_color"
  surface_split_row "b. Back" "" "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Runs the changelog submenu.
release_changelog_menu_loop() {
  local choice
  while true; do
    _release_submenu_panel "Changelog" "1. View changelog" "2. Open changelog"
    read_menu_choice "" "changelog" || return
    choice="$REPLY"
    echo
    case "$choice" in
      1) show_changelog ;;
      2) open_changelog_in_editor ;;
      b|B|back|x|X|exit) return ;;
      "") ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# Runs the setup submenu.
#
# Three things done once per repo, not once per release: pointing the menu at a
# repo, creating the files a release needs, and editing the release script.
# They were rows 2, 3 and 10, interleaved with the ship path.
release_setup_menu_loop() {
  local choice
  while true; do
    _release_submenu_panel "Setup" "1. Change repo" "2. Initialize files" \
      "3. Open release script"
    read_menu_choice "" "setup" || return
    choice="$REPLY"
    echo
    case "$choice" in
      1) choose_release_repo || true ;;
      2) init_release_files || true ;;
      3) open_release_script_in_editor ;;
      b|B|back|x|X|exit) return ;;
      "") ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# Prints menu.
print_release_menu() {
  local width panel_color
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"

  print_header
  surface_panel_header "MQlaunch / Release" "Release" "$width" "$panel_color"
  surface_row "Repo: $RELEASE_REPO" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_menu_section "CHECKS" "$width" "$panel_color"
  surface_split_row "1. Release status" "${C_WARN}2. Repo signal check${C_RESET}" "$width" "$panel_color"
  surface_split_row "3. Latest tags" "" "$width" "$panel_color"
  surface_row "" "$width" "$panel_color"
  surface_menu_section "SHIP" "$width" "$panel_color"
  surface_split_row "4. Dry run release" "5. Run release" "$width" "$panel_color"
  surface_split_row "6. Auto release" "7. Create GitHub release" "$width" "$panel_color"
  surface_row "" "$width" "$panel_color"
  surface_menu_section "CHANGELOG" "$width" "$panel_color"
  surface_split_row "8. Changelog" "" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_menu_section "SETUP" "$width" "$panel_color"
  surface_split_row "9. Setup" "b. Back" "$width" "$panel_color"
  surface_row "" "$width" "$panel_color"
  surface_menu_section "STATUS" "$width" "$panel_color"
  surface_split_row "Status: $(release_status_line)" "$(release_status_next)" "$width" "$panel_color"
  surface_row "$(release_status_detail)" "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Runs the menu loop.
release_menu_loop() {
  local choice

  if [[ -z "$RELEASE_REPO" ]]; then
    RELEASE_REPO="$(default_release_repo)"
    refresh_release_paths
  fi

  while true; do
    print_release_menu
    read_menu_choice "" "release" || return
    choice="$REPLY"
    echo

    case "$choice" in
      1) show_release_status ;;
      2) run_repo_signal_check || true ;;
      3) show_tags ;;
      4) run_release_dry || true ;;
      5) run_release_live || true ;;
      6) require_release_script && auto_release || true ;;
      7) create_github_release_only || true ;;
      8) release_changelog_menu_loop ;;
      9) release_setup_menu_loop ;;
      b|B|x|X|exit) ui_ok "Exiting."; break ;;
      *) ui_err "Invalid option."; pause_enter ;;
    esac
  done
}

# Prints usage information.
usage() {
  cat <<USAGE
mq-release-menu.sh - interactive release menu

Usage:
  mq-release-menu.sh [command] [repo-path]

Commands:
  menu      Open menu (default)
  repo      Select repo, then open menu
  init      Create missing release files for selected repo
  status    Show release status
  dry-run   Start dry-run release flow
  release   Start live release flow
  notes     View changelog
  tags      Show latest tags
  help      Show this help
USAGE
}

# Runs the main entry point.
main() {
  local cmd="${1:-menu}"
  local repo_arg="${2:-}"

  if [[ -n "$repo_arg" ]]; then
    set_release_repo "$repo_arg" || exit 1
  elif [[ -n "$RELEASE_REPO" ]]; then
    set_release_repo "$RELEASE_REPO" || exit 1
  else
    RELEASE_REPO="$(default_release_repo)"
    refresh_release_paths
  fi

  case "$cmd" in
    menu) release_menu_loop ;;
    repo) choose_release_repo && release_menu_loop ;;
    init) init_release_files ;;
    status) show_release_status ;;
    dry-run) run_release_dry ;;
    release) run_release_live ;;
    notes) show_changelog ;;
    tags) show_tags ;;
    help|-h|--help) usage ;;
    *)
      ui_err "Unknown command: $cmd"
      echo
      usage
      exit 1
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]:-}" == "${0}" ]] || [[ -z "${ZSH_VERSION:-}" && "${0}" == *mq-release-menu* ]]; then
  main "$@"
fi
