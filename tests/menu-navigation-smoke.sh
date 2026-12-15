#!/usr/bin/env bash
# Navigation tests never run maintenance actions or signal another process.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "$ROOT" <<'PY'
import os
import shlex
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(sys.argv.pop())
UI = ROOT / "ui/terminal-ui/mq-ui.sh"


class Navigation(unittest.TestCase):
    def run_shell(self, script, keys="", shell="/bin/bash", **extra):
        env = dict(os.environ, BASE_DIR=str(ROOT), MACOS_SCRIPTS_HOME=str(ROOT),
                   MQ_TERM_LINES="24", MQ_USE_DASHBOARD_HEADER="1", NO_COLOR="1",
                   MQ_MENU_SESSION_DIR="", MQ_MENU_SESSION_OWNER="", **extra)
        result = subprocess.run([shell, "-c", script], input=keys, text=True,
                                capture_output=True, env=env, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        return result.stdout

    def system(self):
        return f'''
source {shlex.quote(str(UI))}
source "$BASE_DIR/terminal/menus/mq-system-menu.sh"
print_header() {{ MQ_MENU_HEADER_ROWS=0; }}
read_menu_choice() {{ IFS= read -r REPLY; }}
pause_enter() {{ :; }}
'''

    def test_maintenance_back_returns_but_exit_stops_launcher(self):
        for shell in ("/bin/bash", "/bin/zsh"):
            with self.subTest(shell=shell):
                script = self.system() + '\nsystem_maintenance_menu_loop\nprintf "PARENT\\n"'
                back = self.run_shell(script, "b\n", shell)
                self.assertIn("PARENT", back)
                exited = self.run_shell(script, "x\n", shell)
                self.assertNotIn("PARENT", exited)
                self.assertIn("x. Exit mqlaunch", exited)
                rows = [line for line in exited.splitlines() if line.startswith("│")]
                self.assertIn("b. Back", rows[-1])
                self.assertIn("x. Exit mqlaunch", rows[-1])
                self.assertEqual(rows[-2].strip("│ "), "")

    def test_nested_back_returns_exactly_one_level(self):
        script = self.system() + '\nopen_system_menu\nprintf "PARENT\\n"'
        text = self.run_shell(script, "7\nb\nb\n")
        self.assertEqual(text.count("┌─ MQlaunch / System / Maintenance "), 1)
        self.assertEqual(text.count("┌─ MQlaunch / System ─"), 2)
        self.assertIn("PARENT", text)
        text = self.run_shell(script, "7\nx\n")
        self.assertNotIn("PARENT", text)
        self.assertEqual(text.count("┌─ MQlaunch / System ─"), 1)

    def test_child_exit_reaches_parent_and_cleans_its_session(self):
        for shell in ("/bin/bash", "/bin/zsh"):
            with self.subTest(shell=shell), tempfile.TemporaryDirectory() as work:
                log = Path(work) / "session-dir"
                child = f'source {shlex.quote(str(UI))}; mq_menu_exit'
                script = f'''
source {shlex.quote(str(UI))}
mq_menu_session_start
printf '%s' "$MQ_MENU_SESSION_DIR" > {shlex.quote(str(log))}
{shlex.quote(shell)} -c {shlex.quote(child)}
pause_enter
printf 'PARENT_SURVIVED\\n'
'''
                text = self.run_shell(script, shell=shell, TMPDIR=work)
                self.assertNotIn("PARENT_SURVIVED", text)
                self.assertFalse(Path(log.read_text()).exists())

    def test_git_bridge_propagates_child_exit_without_restart(self):
        with tempfile.TemporaryDirectory() as work:
            launcher = Path(work) / "terminal/launchers/gitlaunch.sh"
            launcher.parent.mkdir(parents=True)
            launcher.write_text(f'#!/bin/bash\nsource {shlex.quote(str(UI))}\nmq_menu_exit\n')
            launcher.chmod(0o755)
            script = f'''
source {shlex.quote(str(UI))}
source {shlex.quote(str(ROOT / 'mqlaunch/lib/git-menus.sh'))}
mq_menu_session_start
BASE_DIR={shlex.quote(work)}
mq_has_interactive_tty() {{ return 0; }}
open_git_menu {shlex.quote(work)}
printf 'PARENT_SURVIVED\\n'
'''
            self.assertNotIn("PARENT_SURVIVED", self.run_shell(script, TMPDIR=work))

    def test_standalone_tools_accept_the_displayed_back_and_exit(self):
        for name in ("brew-check", "cleanup", "env-snap", "focus", "overseer", "port-scan"):
            source = (ROOT / f"tools/scripts/{name}.sh").read_text()
            definitions = source.rsplit('\nmain "', 1)[0]
            script = definitions + '''
print_header() { :; }
read_menu_choice() { IFS= read -r REPLY; }
# Only navigation runs; Homebrew metadata is irrelevant to these keys.
require_brew() { :; }
brew() { printf 'test\\n'; }
main
printf 'PARENT_SURVIVED\\n'
'''
            with self.subTest(tool=name):
                back = self.run_shell(script, "b\n")
                self.assertIn("PARENT_SURVIVED", back)
                self.assertIn("x. Exit mqlaunch", back)
                self.assertNotIn("PARENT_SURVIVED", self.run_shell(script, "x\n"))

    def test_exit_requests_are_isolated_between_sessions(self):
        with tempfile.TemporaryDirectory() as work:
            child = f'''
source {shlex.quote(str(UI))}
# An independent launcher starts without the parent's session environment.
unset MQ_MENU_SESSION_DIR MQ_MENU_SESSION_OWNER
mq_menu_session_start
mq_menu_exit
'''
            script = f'''
source {shlex.quote(str(UI))}
mq_menu_session_start
/bin/bash -c {shlex.quote(child)}
mq_menu_check_exit
printf 'INDEPENDENT_OK\\n'
'''
            self.assertIn("INDEPENDENT_OK", self.run_shell(script, TMPDIR=work))
            self.assertEqual(list(Path(work).iterdir()), [])


    def test_back_skips_only_the_return_pause(self):
        with tempfile.TemporaryDirectory() as work:
            child = f'source {shlex.quote(str(UI))}; mq_menu_back'
            script = f'''
source {shlex.quote(str(UI))}
mq_menu_session_start
mq_has_interactive_tty() {{ return 0; }}
ui_run_with_result Child Return /bin/bash -c {shlex.quote(child)}
pause_enter
test ! -e "$MQ_MENU_SESSION_DIR/back"
printf 'BACK_OK\\n'
'''
            text = self.run_shell(script, TMPDIR=work)
            self.assertIn("BACK_OK", text)
            self.assertNotIn("Time:", text)


unittest.main(verbosity=2)
PY
