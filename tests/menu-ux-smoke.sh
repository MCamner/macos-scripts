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
                    'print_header() { printf "header\\n%.0s" {1..7}; }; '
                    f'{function}; read_menu_choice "" test || :',
                    MQ_TERM_LINES="24", MQ_USE_DASHBOARD_HEADER="1")
                self.assertLessEqual(len(text.splitlines()), 24, text)
                choices = re.findall(r"\b(\d+)\. ", text)
                self.assertEqual(list(map(int, choices)), list(range(1, count + 1)))
                self.assertIn("b. Back", text)

    def test_theme_switcher_uses_surface_and_back(self):
        script = (ROOT / "terminal/themes/mq-zsh-theme-switcher.sh").read_text()
        # Source definitions without invoking main (which could apply a theme).
        defs = script.rsplit('\nmain "$@"', 1)[0]
        text = self.run_shell(defs + '\nprint_header() { :; }; print_menu')
        self.assertIn("┌─ ZSH Theme Switcher", text)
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
                    'print_header() { printf "header\\n%.0s" {1..7}; }\n' + \
                    'surface_terminal_width() { printf 80; }\n' + \
                    f'{function}\nread_menu_choice "" test || :'
                text = self.run_shell(body, "zsh", MQ_TERM_LINES="24",
                                      MQ_USE_DASHBOARD_HEADER="1")
                # Main/system/performance renderers let their caller draw the header.
                if function in ("render_main_menu_panel", "render_system_panel",
                                "render_performance_panel"):
                    text = "header\n" * 7 + text
                self.assertLessEqual(len(text.splitlines()), 24, text)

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
