#!/usr/bin/env bash
# Health Check presentation over isolated filesystem/PATH fixtures.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "$ROOT" <<'PY'
import os
import pty
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(sys.argv.pop())
ANSI = re.compile(r"\x1b\[[0-9;]*m")


class HealthCheck(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir="/private/tmp" if sys.platform == "darwin" else None)
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)
        (self.base / "bin").mkdir()
        (self.base / "prompts").mkdir()
        for name in ("one.md", "two.md"):
            (self.base / "prompts" / name).touch()
        for name in ("launcher", "ai", "guide.html"):
            path = self.base / name
            path.touch()
            path.chmod(0o755)
        self.link = self.base / "link"
        self.link.symlink_to(self.base / "launcher")
        # A controlled PATH makes missing tools testable on macOS and Linux.
        for name in ("find", "wc", "tr", "readlink", "sed", "hostname", "dirname", "date"):
            (self.base / "bin" / name).symlink_to(shutil.which(name))
        for name in ("mqlaunch", "git", "open", "pbcopy"):
            path = self.base / "bin" / name
            path.write_text("#!/bin/sh\nexit 0\n")
            path.chmod(0o755)

    def render(self, shell="/bin/bash", tty=False, no_color="1"):
        body = f'''
source {shlex.quote(str(ROOT / 'ui/terminal-ui/mq-ui.sh'))}
source {shlex.quote(str(ROOT / 'mqlaunch/lib/diagnostics.sh'))}
MQ_SCRIPT="$BASE_DIR/launcher"
AI_SCRIPT="$BASE_DIR/ai"
PROMPT_DIR="$BASE_DIR/prompts"
BIN_LINK="$BASE_DIR/link"
TERMINAL_GUIDE_HTML="$BASE_DIR/guide.html"
resolve_prompt_dir() {{ [[ -d "$PROMPT_DIR" ]] && printf '%s' "$PROMPT_DIR"; }}
resolve_ai_status() {{
  if [[ -x "$AI_SCRIPT" ]]; then printf OK
  elif [[ -e "$AI_SCRIPT" ]]; then printf FOUND_NOT_EXECUTABLE
  else printf MISSING; fi
}}
surface_terminal_width() {{ printf 80; }}
print_header() {{ if [[ -t 1 ]]; then printf 'ASCII HEADER\\n%.0s' {{1..6}}; fi; }}
pause_enter() {{ if [[ -t 1 ]]; then printf '\\nEnter → back\\n'; fi; }}
system_check
'''
        env = dict(os.environ, BASE_DIR=str(self.base), PATH=str(self.base / "bin"),
                   MQ_THEME_FILE="/nonexistent", MQ_PULSE_CACHE="/nonexistent/pulse.json",
                   MQ_TERM_LINES="24", NO_COLOR=no_color,
                   TERM="xterm-256color", LANG="en_US.UTF-8")
        if not tty:
            result = subprocess.run([shell, "-c", body], env=env, capture_output=True,
                                    text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stderr, "")
            return result.stdout
        master, slave = pty.openpty()
        proc = subprocess.Popen([shell, "-c", body], env=env, stdin=subprocess.DEVNULL,
                                stdout=slave, stderr=slave)
        os.close(slave)
        output = b""
        while True:
            try:
                part = os.read(master, 65536)
            except OSError:
                break
            if not part:
                break
            output += part
        os.close(master)
        self.assertEqual(proc.wait(timeout=10), 0)
        return output.decode().replace("\r", "")

    def test_success_panel_is_grouped_compact_and_truthful(self):
        for shell in ("/bin/bash", shutil.which("zsh")):
            with self.subTest(shell=shell):
                text = self.render(shell, tty=True)
                self.assertIn("┌─ Health Check", text)
                self.assertIn("10/10 checks passed", text)
                for label in ("MQLAUNCH", "CONTENT", "SYSTEM TOOLS", "2 files", "git · open · pbcopy"):
                    self.assertIn(label, text)
                self.assertNotIn(str(self.base), text)
                self.assertLessEqual(len(text.splitlines()), 24, text)
                self.assertTrue(all(len(line) == 80 for line in text.splitlines()
                                    if line.startswith(("┌", "│", "└"))), text)

    def test_failure_count_and_details_follow_each_check(self):
        (self.base / "launcher").chmod(0o644)
        shutil.rmtree(self.base / "prompts")
        self.link.unlink()
        self.link.symlink_to(self.base / "wrong-target")
        (self.base / "bin/pbcopy").unlink()
        for shell in ("/bin/bash", shutil.which("zsh")):
            with self.subTest(shell=shell):
                text = self.render(shell)
                self.assertIn("6/10 checks passed · 4 failed", text)
                for reason in ("not executable", "Prompt directory missing", "points elsewhere", "pbcopy missing"):
                    self.assertIn(reason, text)
                for path in ("launcher", "prompts", "wrong-target"):
                    self.assertIn(str(self.base / path), text)
                self.assertNotIn("10/10 checks passed", text)
                panel = self.render(shell, tty=True)
                self.assertIn("6/10 checks passed · 4 failed", panel)
                self.assertTrue(all(len(line) == 80 for line in panel.splitlines()
                                    if line.startswith(("┌", "│", "└"))), panel)

    def test_plain_output_and_no_color_keep_the_same_facts(self):
        plain = self.render()
        self.assertNotRegex(plain, r"\x1b|[┌│└]")
        self.assertIn("10/10 checks passed", plain)
        colored = self.render(tty=True, no_color="")
        uncolored = self.render(tty=True)
        self.assertRegex(colored, ANSI)
        self.assertNotRegex(uncolored, ANSI)
        self.assertEqual(ANSI.sub("", colored), uncolored)


unittest.main(verbosity=2)
PY
