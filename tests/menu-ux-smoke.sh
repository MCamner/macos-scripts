#!/usr/bin/env bash
# Render real shell functions with isolated state; never execute menu actions.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "$ROOT" <<'PY'
import os
import pty
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(sys.argv.pop())
ANSI = re.compile(r"\x1b\[[0-9;]*m")


class MenuUX(unittest.TestCase):
    def run_shell(self, body, shell="bash", tty=False, **env):
        settings = dict(os.environ, MACOS_SCRIPTS_HOME=str(ROOT),
                        BASE_DIR=str(ROOT), TERM="xterm-256color", LANG="en_US.UTF-8",
                        MQ_THEME_FILE="/nonexistent", **env)
        with tempfile.TemporaryFile() as output:
            if tty:
                master, slave = pty.openpty()
                proc = subprocess.Popen([shell, "-c", body], cwd=ROOT, env=settings,
                                        stdin=subprocess.DEVNULL, stdout=slave, stderr=output)
                os.close(slave)
                chunks = []
                while True:
                    try:
                        chunk = os.read(master, 65536)
                    except OSError:
                        break
                    if not chunk:
                        break
                    chunks.append(chunk)
                os.close(master)
                proc.wait(timeout=20)
                text = b"".join(chunks).decode().replace("\r", "")
            else:
                proc = subprocess.run([shell, "-c", body], cwd=ROOT, env=settings,
                                      stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                      stderr=output, text=True, timeout=20)
                text = proc.stdout
            output.seek(0)
            self.assertEqual(proc.returncode, 0, output.read().decode())
            return text

    def ui(self):
        return 'source "$BASE_DIR/ui/terminal-ui/mq-ui.sh"; '

    def test_last_choice_is_local_to_each_menu_and_keeps_dimensions(self):
        for shell in ("/bin/bash", "zsh"):
            with self.subTest(shell=shell):
                body = self.ui() + '''
mq_has_interactive_tty() { return 0; }
fixture() {
  surface_top "$1" 60 ""
  surface_split_row "1. Run check" "2. More >" 60 ""
  surface_split_row "3. Another action" "b. Back" 60 ""
  surface_bottom 60 ""
}
fixture "MQlaunch / Parent"
read_menu_choice "" parent <<< 2 || exit 1
fixture "MQlaunch / Child"
read_menu_choice "" child <<< 1 || exit 1
printf '\\nRESULT_PARENT\\n'
fixture "MQlaunch / Parent"
read_menu_choice "" parent <<< b || exit 1
read_menu_choice "" parent <<< 99 || exit 1
printf '\\nRESULT_AGAIN\\n'
fixture "MQlaunch / Parent"
printf '\\nRESULT_CHILD\\n'
fixture "MQlaunch / Child"
'''
                text = self.run_shell(body, shell, NO_COLOR="1")
                parent = text.split("RESULT_PARENT\n")[1].split("RESULT_AGAIN")[0]
                again = text.split("RESULT_AGAIN\n")[1].split("RESULT_CHILD")[0]
                child = text.split("RESULT_CHILD\n")[1]
                for block in (parent, again):
                    self.assertIn("2▸ More >", block)
                    self.assertNotIn("1▸", block)
                self.assertIn("1▸ Run check", child)
                self.assertNotIn("2▸", child)
                for line in text.splitlines():
                    if line.startswith(("┌", "│", "└")):
                        self.assertEqual(len(line), 60, line)

    def test_last_choice_keeps_coloured_labels_and_main_prompt(self):
        for shell in ("/bin/bash", "zsh"):
            with self.subTest(shell=shell):
                body = self.ui() + '''
source "$BASE_DIR/terminal/menus/mq-main-menu.sh"
mq_has_interactive_tty() { return 0; }
surface_accept_scramble() { :; }
C_WARN=$(printf '\\033[33m')
C_RESET=$(printf '\\033[0m')
fixture() {
  surface_top "Main Menu" 60 ""
  surface_split_row "${C_WARN}1.${C_RESET} Check" "n. Network >" 60 ""
  surface_bottom 60 ""
}
fixture
read_main_choice mqlaunch <<< 1
printf '\\nSELECTED\\n'
fixture
'''
                text = self.run_shell(body, shell, MQ_DASHBOARD_FORCE_COLOR="1",
                                      NO_COLOR="", MQ_COLOR_TITLE="\x1b[35m")
                selected = text.split("SELECTED\n")[1]
                self.assertIn("\x1b[35m▸", selected)
                plain = ANSI.sub("", selected)
                self.assertEqual(plain.count("1▸ Check"), 1)
                self.assertEqual(plain.count("Check"), 1)
                self.assertTrue(all(len(line) == 60 for line in plain.splitlines()))

    def test_gitlaunch_border_repetition_keeps_utf8_in_byte_locales(self):
        body = '''
GITLAUNCH_SOURCE_ONLY=1 source "$BASE_DIR/terminal/launchers/gitlaunch.sh"
export LC_ALL=C
repeat_char "─" 4
'''
        self.assertEqual(self.run_shell(body, "zsh", NO_COLOR="1"), "────")

    def test_gitlaunch_remembers_its_own_menu_without_loading_shared_ui(self):
        body = '''
GITLAUNCH_SOURCE_ONLY=1 source "$BASE_DIR/terminal/launchers/gitlaunch.sh"
mq_has_interactive_tty() { return 0; }
UI_WIDTH=80
UI_INNER=76
render_menu
mq_menu_selection_remember 9
render_repo_menu
mq_menu_selection_remember 1
printf '\\nGIT_ROOT\\n'
render_menu
printf '\\nGIT_REPO\\n'
render_repo_menu
'''
        text = ANSI.sub("", self.run_shell(body, "zsh", NO_COLOR="1"))
        root = text.split("GIT_ROOT\n")[1].split("GIT_REPO")[0]
        repo = text.split("GIT_REPO\n")[1]
        self.assertIn("9▸ Repo and workspace", root)
        self.assertNotIn("1▸", root)
        self.assertIn("1▸ Open repo", repo)
        for block in (root, repo):
            for row in block.splitlines():
                if row.startswith("│"):
                    self.assertEqual(len(row), 80, row)

    def test_last_choice_does_not_change_plain_output(self):
        body = self.ui() + '''
mq_has_interactive_tty() { return 0; }
surface_top "MQlaunch / Fixture" 60 ""
surface_split_row "1. Run check" "2. More >" 60 ""
surface_bottom 60 ""
read_menu_choice "" fixture <<< 2 || exit 1
mq_has_interactive_tty() { return 1; }
printf '\\nPLAIN\\n'
surface_top "MQlaunch / Fixture" 60 ""
surface_split_row "1. Run check" "2. More >" 60 ""
surface_bottom 60 ""
'''
        text = self.run_shell(body, NO_COLOR="1").split("PLAIN\n")[1]
        self.assertIn("2. More >", text)
        self.assertNotIn("▸", text)

    def test_palette_preview_is_metadata_only(self):
        helper = ROOT / "tools/scripts/mq-palette-preview.py"
        for command, expected in (("doctor", "read-only"), ("git", "local-write"), ("dev", "MQlaunch / Dev")):
            with self.subTest(command=command):
                result = subprocess.run([sys.executable, str(helper), command], text=True, capture_output=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(expected, result.stdout)
                self.assertIn("mqlaunch " + command, result.stdout)
        with tempfile.TemporaryDirectory() as work:
            marker = Path(work) / "executed"
            result = subprocess.run([sys.executable, str(helper), f"$(touch {marker})"],
                                    text=True, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(marker.exists())
            known = subprocess.run([sys.executable, str(helper), f"doctor $(touch {marker})"],
                                   text=True, capture_output=True)
            self.assertEqual(known.returncode, 0, known.stderr)
            self.assertFalse(marker.exists())

    def test_result_card_preserves_exit_code_arguments_and_output(self):
        for shell in ("/bin/bash", "zsh"):
            with self.subTest(shell=shell):
                text = self.run_shell(self.ui() + '''
mq_has_interactive_tty() { return 0; }
probe() { printf 'BODY:%s\\n' "$1"; return 7; }
rc=0
ui_run_with_result 'Probe' 'Inspect output and retry' probe 'a b; literal' || rc=$?
printf 'RC:%s\\n' "$rc"
''', shell, NO_COLOR="1")
                self.assertEqual(text.count("BODY:a b; literal"), 1)
                self.assertIn("FAIL", text)
                self.assertIn("Exit: 7", text)
                self.assertIn("Time:", text)
                self.assertIn("Next: Inspect output and retry", text)
                self.assertIn("RC:7", text)

    def test_result_wrapper_leaves_json_and_headless_output_unchanged(self):
        for shell in ("/bin/bash", "zsh"):
            for interactive, args in ((False, ""), (True, "--json")):
                with self.subTest(shell=shell, interactive=interactive):
                    body = self.ui() + f'''
mq_has_interactive_tty() {{ return {0 if interactive else 1}; }}
probe() {{ printf '{{"ok":true}}\\n'; }}
ui_run_with_result 'Probe' 'Return' probe {args}
'''
                    self.assertEqual(self.run_shell(body, shell, NO_COLOR="1"), '{"ok":true}\n')

    def test_dev_script_result_reports_missing_script(self):
        text = self.run_shell(self.ui() + '''
source "$BASE_DIR/terminal/menus/mq-dev-menu.sh"
mq_has_interactive_tty() { return 0; }
pause_enter() { :; }
rc=0
run_dev_script 'Missing script' /nonexistent/mq-script || rc=$?
printf 'RC:%s\\n' "$rc"
''', NO_COLOR="1")
        self.assertIn("Exit: 127", text)
        self.assertIn("RC:127", text)


    def test_self_check_result_cannot_mask_a_delegate_failure(self):
        text = self.run_shell(self.ui() + '''
source "$BASE_DIR/terminal/launchers/mqlaunch-command-mode.sh"
mq_has_interactive_tty() { return 0; }
run_self_check() { return 7; }
rc=0
ui_run_with_result Self-check Return dispatch_cli_command self-check || rc=$?
printf 'RC:%s\\n' "$rc"
''', NO_COLOR="1")
        self.assertIn("FAIL", text)
        self.assertIn("Exit: 7", text)
        self.assertIn("RC:7", text)

    def test_prompts_offer_only_menu_keys(self):
        text = self.run_shell(self.ui() + 'read_menu_choice "" network || :')
        self.assertIn("option or shown key", text)
        for promise in ("shell command", "mqlaunch command", "x to exit"):
            self.assertNotIn(promise, text)

    def test_long_rows_preserve_text_and_frame_in_both_shells(self):
        for shell in ("bash", "zsh"):
            for width in (60, 80, 112):
                with self.subTest(shell=shell, width=width):
                    text = self.run_shell(self.ui() +
                        f'surface_top Test {width} ""; '
                        f'surface_row "$(printf \'%0150d\' 1)" {width} ""; '
                        f'surface_split_row "1. Stack truth export to brain" '
                        f'"2. Wi-Fi / netpulse diagnostic" {width} ""; '
                        f'surface_bottom {width} ""', shell)
                    self.assertTrue(all(len(line) == width for line in text.splitlines()))
                    self.assertIn("1. Stack truth export to brain", text)
                    self.assertIn("2. Wi-Fi / netpulse diagnostic", text)
                    contents = "".join(line[2:-2].rstrip() for line in text.splitlines()[1:-1])
                    self.assertIn("0" * 149 + "1", contents)

    def test_short_terminal_keeps_actions_and_prompt_on_screen(self):
        for file, function, count in (("mq-dev-menu.sh", "print_dev_menu", 10),
                                      ("mq-obsidian-menu.sh", "render_mq_obsidian_panel", 14)):
            with self.subTest(menu=file):
                text = self.run_shell(self.ui() +
                    f'source "$BASE_DIR/terminal/menus/{file}"; '
                    'print_header() { MQ_MENU_HEADER_ROWS=6; printf "header\\n%.0s" {1..6}; }; '
                    f'{function}; read_menu_choice "" test || :',
                    MQ_TERM_LINES="24", MQ_MENU_HEADER_ROWS="6", MQ_USE_DASHBOARD_HEADER="1")
                self.assertLessEqual(len(text.splitlines()), 24, text)
                choices = re.findall(r"\b(\d+)\. ", text)
                self.assertEqual(list(map(int, choices)), list(range(1, count + 1)))
                self.assertIn("b. Back", text)

    def test_theme_switcher_uses_surface_and_back(self):
        script = (ROOT / "terminal/themes/mq-zsh-theme-switcher.sh").read_text()
        # Source definitions without invoking main (which could apply a theme).
        defs = script.rsplit('\nmain "$@"', 1)[0]
        text = self.run_shell(defs + '\nprint_header() { :; }; print_menu')
        self.assertIn("┌─ MQlaunch / Themes / ZSH", text)
        self.assertIn("b. Back", text)
        text = self.run_shell(defs + '\nprint_header() { :; }; '
                              'mq_has_interactive_tty() { return 0; }; '
                              'menu_loop <<< b')
        self.assertNotIn("Invalid", text)

    def test_legacy_header_keeps_ghost_within_terminal_width(self):
        text = self.run_shell(self.ui() +
            'surface_terminal_width() { printf 60; }; print_header', tty=True,
            NO_COLOR="1", MQ_USE_DASHBOARD_HEADER="0")
        text = re.sub(r"\x1b\]0;[^\x07]*\x07|\x1b\[[0-9;]*[A-Za-z]", "", text)
        self.assertIn("(o o)", text)
        self.assertTrue(all(len(line) <= 60 for line in text.splitlines()), text)

    def test_primary_panels_fit_with_header_and_prompt(self):
        # Load the launcher's real definitions without entering its main loop.
        defs = (ROOT / "terminal/launchers/mqlaunch.sh").read_text().split("# --- Entry ")[0]
        functions = ("render_main_menu_panel", "render_system_panel", "print_release_menu",
                     "print_tools_menu", "print_agent_menu", "print_pulse_menu",
                     "render_hal_panel", "render_performance_panel")
        for function in functions:
            with self.subTest(panel=function):
                body = defs + '\nsource "$BASE_DIR/terminal/menus/mq-hal-menu.sh"\n' + \
                    'source "$BASE_DIR/terminal/menus/mq-performance-menu.sh"\n' + \
                    'print_header() { MQ_MENU_HEADER_ROWS=6; printf "header\\n%.0s" {1..6}; }\n' + \
                    'surface_terminal_width() { printf 80; }\n' + \
                    f'{function}\nread_menu_choice "" test || :'
                text = self.run_shell(body, "zsh", MQ_TERM_LINES="24",
                                      MQ_MENU_HEADER_ROWS="6", MQ_USE_DASHBOARD_HEADER="1")
                # Main/system/performance renderers let their caller draw the header.
                if function in ("render_main_menu_panel", "render_system_panel",
                                "render_performance_panel"):
                    text = "header\n" * 6 + text
                self.assertLessEqual(len(text.splitlines()), 24, text)

    def test_compact_groups_have_breathing_room(self):
        defs = (ROOT / "terminal/launchers/mqlaunch.sh").read_text().split("# --- Entry ")[0]
        panels = {
            "print_agent_menu": ("STACK  (writes to mqobsidian)", "9. MCP server", "b. Back"),
            "render_system_panel": ("4. Doctor", "7. Maintenance", "b. Back"),
            "print_release_menu": ("4. Dry run release", "8. Changelog",),
            "print_tools_menu": ("5. Boot Maker", "8. Skills", "b. Back"),
            "print_workflows_menu": ("7. Open workflows README", "9. Validate workflows", "b. Back"),
            "print_pulse_menu": ("4. System", "7. Memory"),
            "render_mq_obsidian_panel": ("5. Public-safe checks", "11. Show memory inbox"),
            "print_dev_menu": ("5. Create repo", "7. Comment scripts"),
            "render_hal_panel": ("5. Intelligence", "6. Doctor", "9. Diagnostics", "b. Back"),
            "print_net_menu": ("5. Copy network report",),
            "render_performance_panel": ("8. Create Snapshot",),
        }
        for function, starts in panels.items():
            with self.subTest(panel=function):
                body = defs + '\nsource "$BASE_DIR/terminal/menus/mq-hal-menu.sh"\n' + \
                    'source "$BASE_DIR/terminal/menus/mq-performance-menu.sh"\n' + \
                    'print_header() { :; }\nsurface_terminal_width() { printf 80; }\n' + function
                text = self.run_shell(body, "zsh", MQ_TERM_LINES="24",
                                      MQ_USE_DASHBOARD_HEADER="1", NO_COLOR="1")
                rows = [line for line in text.splitlines() if line.startswith("│")]
                for start in starts:
                    index = next(i for i, line in enumerate(rows) if start in line)
                    self.assertGreater(index, 0, start)
                    previous = index - 1
                    # The group label may now sit between its gap and first action.
                    if re.fullmatch(r"[A-Z][A-Z0-9 /()-]*", rows[previous].strip("│ ")):
                        previous -= 1
                    self.assertGreaterEqual(previous, 0, start)
                    self.assertEqual(rows[previous].strip("│ "), "", start)

    def test_submenu_breadcrumbs_fit_at_60_columns(self):
        defs = (ROOT / "terminal/launchers/mqlaunch.sh").read_text().split("# --- Entry ")[0]
        panels = [
            ("render_main_menu_panel", "Main Menu"),
            ("render_system_panel", "MQlaunch / System"),
            ("print_dev_menu", "MQlaunch / Dev"),
            ("print_release_menu", "MQlaunch / Release"),
            ("print_tools_menu", "MQlaunch / Tools"),
            ("print_agent_menu", "MQlaunch / Agent"),
            ("render_hal_panel", "MQlaunch / HAL"),
            ("render_mq_obsidian_panel", "MQlaunch / MQ Obsidian"),
            ("print_net_menu", "MQlaunch / Network"),
            ("print_ai_menu", "MQlaunch / AI Modes"),
            ("print_pulse_menu", "MQlaunch / Pulse"),
            ("print_workflows_menu", "MQlaunch / Workflows"),
            ("print_login_menu", "MQlaunch / Login"),
            ("print_shortcuts_menu", "MQlaunch / Shortcuts"),
            ("print_themes_menu", "MQlaunch / Themes"),
            ("render_help_center_panel", "MQlaunch / Help"),
            ("render_performance_panel", "MQlaunch / Performance"),
            ("render_recommendations_panel", "MQlaunch / Recommendations (read-only)"),
            ("print_document_functions_menu", "MQlaunch / Tools / Document Functions"),
            ("print_tools_skills_menu", "MQlaunch / Tools / Skills"),
            ('print_tools_skills_browse ""', "MQlaunch / Tools / Skills / Browse"),
            ("print_tools_repos_menu", "MQlaunch / Tools / Repos"),
            ("print_tools_markdown_menu", "MQlaunch / Tools / Markdown"),
            ("print_agent_repo_analysis_menu", "MQlaunch / Agent / Repo Analysis"),
            ("print_agent_review_brain_menu", "MQlaunch / Agent / Review to Brain"),
            ("print_agent_cochange_menu", "MQlaunch / Agent / Co-change and Memory"),
            ("print_agent_cochange_review_menu", "MQlaunch / Agent / Co-change and Memory / Review"),
            ("print_agent_mcp_menu", "MQlaunch / Agent / MCP Server"),
            ("print_agent_environment_menu", "MQlaunch / Agent / Environment"),
            ('_dev_submenu_panel Prompts "1. Example"', "MQlaunch / Dev / Prompts"),
            ('_system_submenu_panel Maintenance "1. Example"', "MQlaunch / System / Maintenance"),
            ('_release_submenu_panel Changelog "1. Example"', "MQlaunch / Release / Changelog"),
            ('_hal_submenu_panel Intelligence "1. Example"', "MQlaunch / HAL / Intelligence"),
            ('_hal_submenu_panel Routing "1. Example"', "MQlaunch / HAL / Intelligence / Routing"),
            ('_hal_submenu_panel "Cloud Code Plan" "1. Example"', "MQlaunch / HAL / Intelligence / Cloud Code Plan"),
        ]
        body = defs + '\nsource "$BASE_DIR/terminal/menus/mq-hal-menu.sh"\n' + \
            'source "$BASE_DIR/terminal/menus/mq-performance-menu.sh"\n' + \
            'print_header() { :; }\nsurface_terminal_width() { printf 60; }\n'
        for index, (call, _) in enumerate(panels):
            body += f"printf '\\nBREADCRUMB {index}\\n'; ( {call} )\n"
        text = self.run_shell(body, "zsh", MQ_TERM_LINES="24",
                              MQ_USE_DASHBOARD_HEADER="1", NO_COLOR="1")
        text = ANSI.sub("", text)
        blocks = text.split("\nBREADCRUMB ")[1:]
        self.assertEqual(len(blocks), len(panels))
        for block, (_, title) in zip(blocks, panels):
            rows = [line for line in block.splitlines() if line.startswith(("┌", "│", "└"))]
            self.assertTrue(rows[0].startswith(f"┌─ {title} "), rows[0])
            self.assertTrue(all(len(line) == 60 for line in rows), title)
            if title != "Main Menu":
                self.assertIn("b. Back", rows[-2], title)
                self.assertIn("x. Exit mqlaunch", rows[-2], title)
                self.assertEqual(rows[-3].strip("│ "), "", title)
                self.assertEqual(sum("b. Back" in row for row in rows), 1, title)

    def test_section_headings_adapt_to_each_menu(self):
        defs = (ROOT / "terminal/launchers/mqlaunch.sh").read_text().split("# --- Entry ")[0]
        for function, height, shown, hidden in (
            ("print_net_menu", 24, ("STATUS", "TOOLS"), ()),
            ("render_system_panel", 24, (), ("OBSERVE", "HEALTH", "MAINTAIN")),
            ("render_system_panel", 32, ("OBSERVE", "HEALTH", "OPEN"), ()),
            ("print_dev_menu", 32, (), ("PROMPTS", "FOLDERS")),
        ):
            with self.subTest(panel=function, height=height):
                body = defs + '\nprint_header() { MQ_MENU_HEADER_ROWS=6; }\n' + \
                    'surface_terminal_width() { printf 80; }\n' + function
                text = self.run_shell(body, "zsh", MQ_TERM_LINES=str(height),
                    MQ_MENU_HEADER_ROWS="6", MQ_USE_DASHBOARD_HEADER="1", NO_COLOR="1")
                rows = [line.strip("│ ") for line in text.splitlines()]
                for heading in shown:
                    self.assertIn(heading, rows)
                for heading in hidden:
                    self.assertNotIn(heading, rows)
                prompt_rows = 4 if height <= 30 else 6
                self.assertLessEqual(len(text.splitlines()) + 6 + prompt_rows, height, text)

    def test_heading_budget_counts_wrapped_rows_and_uses_accent(self):
        for shell in ("/bin/bash", "zsh"):
            for content, show_heading in (("short", True), ("x" * 150, False)):
                with self.subTest(shell=shell, wrapped=not show_heading):
                    body = self.ui() + 'surface_terminal_width() { printf 60; }; ' + \
                        'surface_panel_header "MQlaunch / Fixture" Test 60 "$C_PANEL"; ' + \
                        'surface_menu_section DETAILS 60 "$C_PANEL"; ' + \
                        f'surface_row "{content}" 60 "$C_PANEL"; ' + \
                        'surface_bottom 60 "$C_PANEL"'
                    text = self.run_shell(body, shell, MQ_TERM_LINES="9", MQ_MENU_HEADER_ROWS="0",
                        MQ_USE_DASHBOARD_HEADER="1", MQ_COLOR_TITLE="\x1b[35m",
                        MQ_DASHBOARD_FORCE_COLOR="1", NO_COLOR="")
                    self.assertEqual("DETAILS" in text, show_heading)
                    if show_heading:
                        self.assertIn("\x1b[35mDETAILS", text)
                    plain = ANSI.sub("", text)
                    self.assertLessEqual(len(plain.splitlines()) + 4, 9)
                    self.assertTrue(all(len(line) == 60 for line in plain.splitlines()))

    def test_banner_color_roles_no_color_and_art(self):
        for name in ("brew-check", "cleanup", "env-snap", "focus", "overseer", "port-scan"):
            with self.subTest(script=name):
                source = (ROOT / f"tools/scripts/{name}.sh").read_text()
                defs = source.rsplit('\nmain "', 1)[0]
                banner = source.split("<<'BANNER'\n", 1)[1].split("\nBANNER", 1)[0]
                body = defs + '\nprint_header'
                plain = self.run_shell(body, tty=True, NO_COLOR="1")
                self.assertFalse(ANSI.search(plain), name)
                self.assertIn(banner, plain)
                colored = self.run_shell(body, tty=True, NO_COLOR="",
                    MQ_COLOR_TITLE="\x1b[35m")
                self.assertIn("\x1b[35m", colored)
                self.assertIn(banner, ANSI.sub("", colored))


unittest.main(verbosity=2)
PY
