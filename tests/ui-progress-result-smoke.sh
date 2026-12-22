#!/usr/bin/env bash
# Locks the shell contract for ui_progress_steps and ui_result_panel.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UI="$ROOT/ui/terminal-ui/mq-ui.sh"
PROGRESS="$ROOT/ui/terminal-ui/mq-progress.sh"
MENU="$ROOT/terminal/menus/mq-agent-menu.sh"

echo "SMOKE: step progress + result panel"

echo "[1/11] both primitives exist"
test -f "$PROGRESS"
grep -q '^ui_progress_steps()' "$PROGRESS"
grep -q '^ui_result_panel()' "$PROGRESS"

echo "[2/11] step progress has stable semantic glyphs"
out="$(bash -c "source '$UI'; source '$PROGRESS'; ui_progress_steps 'done|Scan' 'active|Review' 'pending|Save' 'warn|Check' 'fail|Write'")"
grep -q '^✓ Scan$' <<<"$out"
grep -q '^■ Review$' <<<"$out"
grep -q '^□ Save$' <<<"$out"
grep -q '^! Check$' <<<"$out"
grep -q '^✗ Write$' <<<"$out"

echo "[3/11] result panel is plain and deterministic when piped"
out="$(bash -c "source '$UI'; source '$PROGRESS'; ui_result_panel PASS 'Review complete' 'Brain: mqobsidian' 'Next: mqlaunch memory review-status'")"
test "$out" = $'✓ Review complete\nBrain: mqobsidian\nNext: mqlaunch memory review-status'

echo "[4/11] headless output contains no ANSI or cursor controls"
out="$(MQ_NO_TUI=1 bash -c "source '$UI'; source '$PROGRESS'; ui_progress_steps 'active|Work'; ui_result_panel WARN 'Needs attention' 'Findings: 2'")"
if LC_ALL=C grep -q $'\033' <<<"$out"; then
  echo "ANSI escape leaked into headless output" >&2
  exit 1
fi

echo "[5/11] interactive result uses the canonical box surface"
PYTHONPATH="$ROOT/tests/lib" python3 - "$UI" "$PROGRESS" <<'PY'
import os, sys

from pty_capture import run_pty

ui, progress = sys.argv[1:]
os.environ.pop("MQ_NO_TUI", None)

script = f"source '{ui}'; source '{progress}'; ui_result_panel PASS 'Done' 'Next: mqlaunch'"
status, seen = run_pty(script)
assert status == 0
text = seen.decode("utf-8", errors="replace")
assert "┌─ Result" in text
assert "✓ Done" in text
assert "Next: mqlaunch" in text
assert "└" in text
PY

echo "[6/12] NO_COLOR removes status color while preserving semantics"
out="$(NO_COLOR=1 bash -c "source '$UI'; source '$PROGRESS'; ui_progress_steps 'done|Scan'; ui_result_panel PASS 'Done'")"
if LC_ALL=C grep -q $'\033' <<<"$out"; then
  echo "ANSI escape leaked with NO_COLOR=1" >&2
  exit 1
fi
grep -q '✓ Scan' <<<"$out"
grep -q '✓ Done' <<<"$out"

echo "[7/12] both primitives run under zsh, the interactive menu shell"
out="$(zsh -c "source '$UI'; source '$PROGRESS'; ui_progress_steps 'active|zsh-step'; ui_result_panel INFO 'zsh-result'" 2>&1)"
grep -q '■ zsh-step' <<<"$out"
grep -q 'i zsh-result' <<<"$out"
! grep -qi 'read-only variable\|parse error\|command not found' <<<"$out"

echo "[8/12] Review repo → brain routes through the shared integration helper"
grep -q '^_run_agent_review_brain_ui()' "$MENU"
grep -q '1) _run_agent_review_brain_ui; pause_enter ;;' "$MENU"
grep -q '^_run_agent_menu_wait()' "$MENU"
grep -q '_run_agent_menu_wait "Running signal → brain" _run_agent signal --brain .' "$MENU"

echo "[9/12] panel-rendering repo analysis commands bypass the active spinner"
grep -q '^_run_agent_menu_passthrough()' "$MENU"
grep -q '_run_agent_menu_passthrough "Scoring repository" _run_agent score .' "$MENU"
grep -q '_run_agent_menu_passthrough "Running signal assessment" _run_agent signal .' "$MENU"
grep -q '_run_agent_menu_passthrough "Building repo summary" _run_agent repo-summary .' "$MENU"
grep -q '_run_agent_menu_passthrough "Listing mq-agent tools" _run_agent tools' "$MENU"
! grep -q '_run_agent_menu_wait "Scoring repository" _run_agent score .' "$MENU"

echo "[10/12] successful review + brain write finishes both steps and the PASS footer"
out="$(MQ_NO_TUI=1 BASE_DIR="$ROOT" bash -c "
  source '$UI'
  source '$PROGRESS'
  source '$MENU'
  # Stub spinner that runs the command without animation.
  ui_spinner() { shift; \"\$@\"; }
  # Stub review that succeeds and reports a brain write.
  _run_agent() { printf 'review body\\n→ brain: memory/reviews/demo.md\\n'; }
  _run_agent_review_brain_ui
")"
grep -q '^■ Review repository$' <<<"$out"
grep -q '^□ Save review to brain$' <<<"$out"
grep -q '^✓ Review repository$' <<<"$out"
grep -q '^✓ Save review to brain$' <<<"$out"
grep -q '^✓ Review complete$' <<<"$out"
grep -q '^Brain: memory/reviews/demo.md$' <<<"$out"

echo "[11/12] brain warning stays WARN even when the review command exits zero"
out="$(MQ_NO_TUI=1 BASE_DIR="$ROOT" bash -c "
  source '$UI'
  source '$PROGRESS'
  source '$MENU'
  # Stub spinner that runs the command without animation.
  ui_spinner() { shift; \"\$@\"; }
  # Stub review that succeeds but reports mqobsidian unavailable.
  _run_agent() { printf 'review body\\nbrain: mqobsidian unavailable\\n'; }
  _run_agent_review_brain_ui
")"
grep -q '^✓ Review repository$' <<<"$out"
grep -q '^! Save review to brain$' <<<"$out"
grep -q '^! Review complete; brain write needs attention$' <<<"$out"
grep -q '^Brain: mqobsidian unavailable$' <<<"$out"

echo "[12/12] review failure preserves the delegated exit code and skips brain"
out="$(MQ_NO_TUI=1 BASE_DIR="$ROOT" zsh -c "
  source '$UI'
  source '$PROGRESS'
  source '$MENU'
  # Stub spinner that runs the command without animation.
  ui_spinner() { shift; \"\$@\"; }
  # Stub review that fails with exit 7.
  _run_agent() { print -u2 -- 'review failed'; return 7; }
  rc=0
  _run_agent_review_brain_ui || rc=\$?
  print -- RC:\$rc
" 2>&1)"
grep -q '^✗ Review repository$' <<<"$out"
grep -q '^– Save review to brain$' <<<"$out"
grep -q '^✗ Review failed$' <<<"$out"
grep -q '^Brain: not updated$' <<<"$out"
grep -q '^RC:7$' <<<"$out"
! grep -qi 'read-only variable\|parse error\|command not found' <<<"$out"

echo "[13/14] MCP panel commands run through the real submenu without a spinner"
for menu_shell in bash zsh; do
  for menu_choice in 1 2; do
    out="$(MQ_NO_TUI=1 BASE_DIR="$ROOT" "$menu_shell" -c '
      source "$BASE_DIR/ui/terminal-ui/mq-ui.sh"
      source "$1"
      selected="$2"
      reads=0
      print_agent_mcp_menu() { :; }
      read_menu_choice() {
        reads=$((reads + 1))
        if [ "$reads" -eq 1 ]; then REPLY="$selected"; else REPLY=b; fi
      }
      pause_enter() { :; }
      # No repaint: any spinner would visibly glue its marker to the panel.
      ui_spinner() { printf "SPINNER_ACTIVE"; shift; "$@"; }
      _run_agent() { printf "╭─ MCP panel ─╮\nARGS:%s %s\n" "$1" "$2"; }
      agent_mcp_menu_loop
    ' _ "$MENU" "$menu_choice")"
    ! grep -q 'SPINNER_ACTIVE' <<<"$out"
    grep -q '^╭─ MCP panel ─╮$' <<<"$out"
    case "$menu_choice" in
      1) grep -q '^ARGS:mcp status$' <<<"$out" ;;
      2) grep -q '^ARGS:mcp tools$' <<<"$out" ;;
    esac
  done
done

echo "[14/14] panel passthrough preserves delegate failure and exact arguments"
for menu_shell in bash zsh; do
  out="$(MQ_NO_TUI=1 "$menu_shell" -c '
    source "$1"
    _run_agent() { printf "ARG:%s\n" "$@"; return 7; }
    rc=0
    _run_agent_menu_passthrough "Checking MCP status" _run_agent mcp status || rc=$?
    printf "RC:%s\n" "$rc"
  ' _ "$MENU")"
  grep -q '^ARG:mcp$' <<<"$out"
  grep -q '^ARG:status$' <<<"$out"
  grep -q '^RC:7$' <<<"$out"
done

echo "[15/15] stack sweep starts delegate output on its own line"
for menu_shell in bash zsh; do
  out="$(MQ_NO_TUI=1 "$menu_shell" -c '
    source "$1"
    pause_enter() { :; }
    ui_spinner() { printf "SPINNER_ACTIVE"; shift; "$@"; }
    _run_agent() { printf "── mqlaunch ──\nARG:%s\n" "$*"; }
    handle_agent_menu_choice 6
  ' _ "$MENU")"
  ! grep -q 'SPINNER_ACTIVE' <<<"$out"
  grep -q '^── mqlaunch ──$' <<<"$out"
  grep -q '^ARG:stack sweep --brain$' <<<"$out"
done

echo "[16/16] result time measures the wrapped command, not process start-up"
PYTHONPATH="$ROOT/tests/lib" python3 - "$UI" "$PROGRESS" <<'PY'
import os, re, sys

from pty_capture import run_pty

ui, progress = sys.argv[1:]
os.environ.pop("MQ_NO_TUI", None)
script = f"source '{ui}'; source '{progress}'; ui_run_with_result Sleep 'Return' sleep 0.4"
status, seen = run_pty(script)
assert status == 0, status
match = re.search(r"Time: (-?[0-9.]+) s", seen.decode("utf-8", errors="replace"))
assert match, seen
assert 0.3 <= float(match[1]) < 5, match[0]
PY

echo "OK: progress/result UI smoke passed"
