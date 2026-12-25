"""Pilot menu contracts: no probes/actions while selecting, stable keys and bounded frames."""
import ast
import curses
import importlib.util
import fcntl
import os
import pty
import select
import signal
import struct
import subprocess
import termios
import tempfile
import time
import sys
import unittest
from unittest.mock import Mock, patch
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PATH = ROOT / 'ui/terminal-ui/mq_panel_menu.py'
spec = importlib.util.spec_from_file_location('mq_panel_menu', PATH)
assert spec and spec.loader
panel = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = panel
spec.loader.exec_module(panel)

FRAME = '''│ 1. Performance >                 2. Network >                         │
│ 3. Processes                                                         │
│ 4. Doctor                        5. Checks >                          │
│ 6. Debug bundle                                                      │
│ 7. Maintenance >                 8. Desktop >                         │
│ 9. Repo folder                   10. Repo in browser                  │
│ b. Back                          x. Exit mqlaunch                     │'''


class PanelTests(unittest.TestCase):
    def model(self):
        return panel.Menu('system', 'MQlaunch / System', FRAME, panel.load_registry(ROOT))

    def test_existing_rendered_rows_are_the_action_inventory(self):
        model = self.model()
        self.assertEqual([a['key'] for a in model.actions], [str(n) for n in range(1, 11)])
        self.assertEqual(model.actions[3]['label'], 'Doctor')
        self.assertIn('read-only', model.details(3))
        self.assertNotIn('PASS', model.details(3))

    def test_arrows_numbers_names_and_escape(self):
        state = panel.State(self.model())
        for _ in range(3):
            self.assertIsNone(state.feed(curses.KEY_DOWN))
        self.assertEqual(state.selected, 3)
        self.assertEqual(state.feed('\n'), '4')
        state = panel.State(self.model())
        self.assertIsNone(state.feed('1'))
        self.assertIsNone(state.feed('0'))
        self.assertEqual(state.feed('\n'), '10')
        state = panel.State(self.model())
        for char in 'doctor':
            self.assertIsNone(state.feed(char))
        self.assertEqual(state.feed('\n'), ':doctor')
        state = panel.State(self.model())
        state.feed('d')
        state.feed(curses.KEY_DOWN)
        self.assertEqual(state.text, 'd')
        self.assertEqual(state.selected, 0)
        self.assertIsNone(state.feed('\x1b'))
        self.assertEqual(state.text, '')
        self.assertEqual(state.feed('\x1b'), 'b')

    def test_invalid_input_never_becomes_shell_input(self):
        state = panel.State(self.model())
        for char in 'not-a-command;touch /tmp/never':
            state.feed(char)
        self.assertIsNone(state.feed('\n'))
        self.assertTrue(state.message)
        self.assertEqual(state.selected, 0)
        state.feed('\x1b')
        state.feed('x')
        self.assertEqual(state.feed('\n'), 'x')
        self.assertEqual(panel.State(self.model()).feed('\x04'), 'b')

    def test_frames_scroll_and_keep_input_at_all_target_sizes(self):
        for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
            with self.subTest(width=width, height=height):
                state = panel.State(self.model(), selected=9, scroll=8)
                state.text = 'doctor'
                lines, selected_row = panel.render(state, width, height)
                self.assertEqual(len(lines), height)
                self.assertTrue(all(len(line) <= width - 1 for line in lines))
                self.assertIn('10. Repo in browser', lines[selected_row])
                self.assertIn('doctor', '\n'.join(lines[-5:]))
                self.assertEqual('DETAILS' in '\n'.join(lines), width >= 100)
                self.assertEqual(state.text, 'doctor')
                if height >= 24:
                    self.assertIn('1. Performance >', '\n'.join(lines))

    def test_box_edges_and_highlight_stay_out_of_details(self):
        state = panel.State(self.model(), selected=3)
        for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
            lines, selected = panel.render(state, width, height)
            self.assertTrue(lines[0].startswith('┌'))
            self.assertTrue(lines[3].endswith('┐'))
            self.assertTrue(lines[-1].endswith('┘'))
            self.assertTrue(lines[selected].startswith('│'))
            self.assertEqual(len(lines[selected]), width - 1)
            self.assertIn('COMMAND', lines[-5])
        screen = Mock()
        screen.getmaxyx.return_value = (32, 100)
        screen.get_wch.return_value = '\x04'
        with patch.object(panel.curses, 'has_colors', return_value=False), patch.object(panel.curses, 'curs_set'):
            self.assertEqual(panel.interact(screen, state), 'b')
        highlights = [call.args for call in screen.addstr.call_args_list
                      if call.args[3] == curses.A_REVERSE | curses.A_BOLD]
        self.assertEqual(len(highlights), 1)
        self.assertEqual(highlights[0][1], 1)
        self.assertLessEqual(len(highlights[0][2]), 41)
        self.assertNotIn('│', highlights[0][2])

    def test_groups_replace_spacing_between_every_action(self):
        lines, selected = panel.render(panel.State(self.model()), 100, 32)
        positions = [next(i for i, line in enumerate(lines) if ' {}. '.format(n) in line)
                     for n in range(1, 11)]
        self.assertEqual(positions[1] - positions[0], 1)
        self.assertEqual(positions[2] - positions[1], 1)
        for heading in ('OBSERVE', 'HEALTH', 'MAINTAIN', 'DESKTOP', 'OPEN'):
            self.assertIn(heading, '\n'.join(lines))
        self.assertEqual(selected, positions[0])
        self.assertLess(positions[-1] - positions[0], 19)

    def test_colour_palette_matches_classic_launcher(self):
        screen = Mock()
        screen.getmaxyx.return_value = (32, 100)
        screen.get_wch.return_value = '\x04'
        with patch.dict(panel.os.environ, {'NO_COLOR': ''}), \
                patch.object(panel.curses, 'has_colors', return_value=True), \
                patch.object(panel.curses, 'COLORS', 256, create=True), \
                patch.object(panel.curses, 'start_color'), \
                patch.object(panel.curses, 'use_default_colors'), \
                patch.object(panel.curses, 'init_pair') as init_pair, \
                patch.object(panel.curses, 'color_pair', side_effect=lambda n: n << 8), \
                patch.object(panel.curses, 'curs_set'):
            self.assertEqual(panel.interact(screen, panel.State(self.model())), 'b')
        self.assertEqual([call.args for call in init_pair.call_args_list],
                         [(1, 15, -1), (2, 82, -1), (3, 159, -1)])
        green_calls = [call.args for call in screen.addstr.call_args_list
                       if call.args[3] == (2 << 8) | curses.A_BOLD]
        self.assertTrue(any('1. Performance' in args[2] for args in green_calls))
        self.assertTrue(any(args[0] == 28 and args[1] == 1 for args in green_calls))

    def test_network_inventory_groups_and_effects(self):
        result = subprocess.run(['/bin/bash', '-c',
            'source ui/terminal-ui/mq-ui.sh; source terminal/menus/mq-net-menu.sh; render_net_panel'],
            cwd=ROOT, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        menu = panel.Menu('network', 'MQlaunch / Network', result.stdout, panel.load_registry(ROOT))
        self.assertEqual([a['key'] for a in menu.actions], [str(n) for n in range(1, 10)])
        self.assertIn('clipboard', menu.details(4))
        self.assertIn('change network settings', menu.details(7))
        for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
            state = panel.State(menu, selected=8)
            lines, selected = panel.render(state, width, height)
            self.assertIn('9. Open Network Settings', lines[selected])
            self.assertTrue(all(len(line) <= width - 1 for line in lines))
            if height >= 24:
                self.assertIn('STATUS', '\n'.join(lines))
                self.assertIn('TOOLS', '\n'.join(lines))
            state.text = '!echo no'
            self.assertIsNone(state.feed('\n'))

    def test_dev_preserves_numeric_and_atlas_choices(self):
        result = subprocess.run(['/bin/bash', '-c',
            'source ui/terminal-ui/mq-ui.sh; source terminal/menus/mq-dev-menu.sh; MQ_PANEL_RENDER_ONLY=1 print_dev_menu'],
            cwd=ROOT, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        menu = panel.Menu('dev', 'MQlaunch / Dev', result.stdout, panel.load_registry(ROOT))
        self.assertEqual([a['key'] for a in menu.actions], [str(n) for n in range(1, 11)] + ['a'])
        self.assertNotIn('b', [a['key'] for a in menu.actions])
        for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
            state = panel.State(menu, selected=10)
            lines, selected = panel.render(state, width, height)
            self.assertIn('a. B2 Atlas Prompt TUI', lines[selected])
            self.assertTrue(all(len(line) <= width - 1 for line in lines))
        state = panel.State(menu)
        state.feed('A')
        self.assertEqual(state.feed('\n'), 'a')
        self.assertEqual(state.selected, 10)

    def test_system_submenu_inventories_and_effect_previews(self):
        fixtures = (
            ('checks', 'Checks', ['1. Self-check', '2. System check', '3. Vault scan', '4. Credentials']),
            ('maintenance', 'Maintenance', ['1. Brew check', '2. Cleanup', '3. Rotate OpenAI API key']),
            ('desktop', 'Desktop', ['1. Lock screen', '2. Sleep display', '3. Restart Finder', '4. Show date and time']))
        for context, title, rows in fixtures:
            result = subprocess.run(['/bin/bash', '-c',
                'source ui/terminal-ui/mq-ui.sh; source terminal/menus/mq-system-menu.sh; '
                'MQ_PANEL_RENDER_ONLY=1 _system_submenu_panel "$@"', 'fixture', title, *rows],
                cwd=ROOT, capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            model = panel.Menu('system-' + context, 'MQlaunch / System / ' + title,
                               result.stdout, panel.load_registry(ROOT))
            self.assertEqual([a['key'] for a in model.actions], [str(n) for n in range(1, len(rows) + 1)])
            for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
                state = panel.State(model, selected=len(rows) - 1)
                lines, selected = panel.render(state, width, height)
                self.assertIn(rows[-1], lines[selected])
                self.assertTrue(all(len(line) <= width - 1 for line in lines))
            if context == 'maintenance':
                lines, _ = panel.render(panel.State(model, selected=1), 100, 32)
                self.assertIn('delete files', '\n'.join(lines))
                self.assertIn('confirmation prompts', '\n'.join(lines))

    def test_process_menu_inventory_and_confirmation_preview(self):
        result = subprocess.run(['/bin/bash', 'tools/scripts/overseer.sh'], cwd=ROOT,
            input='b\n', text=True, capture_output=True, timeout=10,
            env=dict(os.environ, MACOS_SCRIPTS_HOME=str(ROOT), MQ_NO_TUI='1', TERM='dumb', NO_COLOR='1'))
        self.assertEqual(result.returncode, 0, result.stderr)
        menu = panel.Menu('processes', 'MQlaunch / System / Processes', result.stdout, panel.load_registry(ROOT))
        self.assertEqual([a['key'] for a in menu.actions], ['1', '2', '3', '4'])
        self.assertIn('TERM', menu.details(2))
        state = panel.State(menu)
        state.feed('q')
        self.assertEqual(state.feed('\n'), 'b')
        self.assertIn('separate confirmation', menu.details(2))
        for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
            lines, selected = panel.render(panel.State(menu, selected=3), width, height)
            self.assertIn('4. Search then kill', lines[selected])
            self.assertTrue(all(len(line) <= width - 1 for line in lines))
            if width >= 100:
                self.assertIn('KILL', '\n'.join(lines))

    def test_process_signal_confirmations_use_only_stubbed_signals(self):
        source = (ROOT / 'tools/scripts/overseer.sh').read_text().rstrip()
        entrypoint = 'main "${1:-}"'
        self.assertTrue(source.endswith(entrypoint))
        source = source[:-len(entrypoint)]
        body = r'''source "$1"
kill() { printf 'STUB_SIGNAL:%s:%s\n' "$1" "$2"; }
sleep() { :; }
process_exists() { return 0; }
terminate_process 424242 fixture
'''
        with tempfile.TemporaryDirectory() as temporary:
            fixture = Path(temporary) / 'overseer-functions.sh'
            fixture.write_text(source)
            for answers, signals in (('n\n', []), ('y\nn\n', ['-TERM']), ('y\ny\n', ['-TERM', '-KILL'])):
                result = subprocess.run(['/bin/bash', '-c', body, 'fixture', str(fixture)], cwd=ROOT, input=answers,
                    text=True, capture_output=True, timeout=10,
                    env=dict(os.environ, MACOS_SCRIPTS_HOME=str(ROOT), MQ_NO_TUI='1', NO_COLOR='1'))
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual([line.split(':')[1] for line in result.stdout.splitlines()
                                  if line.startswith('STUB_SIGNAL:')], signals)

    def test_linked_tools_and_theme_inventories(self):
        setup = 'source terminal/menus/mq-tools-menu.sh; source terminal/menus/mq-themes-menu.sh; MQ_PANEL_RENDER_ONLY=1 "$1"'
        for renderer, context, count in (
                ('print_tools_menu', 'tools', 10), ('print_document_functions_menu', 'tools-docs', 9),
                ('print_tools_skills_menu', 'tools-skills', 4), ('print_tools_repos_menu', 'tools-repos', 3),
                ('print_tools_markdown_menu', 'tools-markdown', 2), ('print_themes_menu', 'themes', 7)):
            result = subprocess.run(['/bin/bash', '-c', setup, 'fixture', renderer], cwd=ROOT,
                text=True, capture_output=True, timeout=10,
                env=dict(os.environ, MACOS_SCRIPTS_HOME=str(ROOT)))
            self.assertEqual(result.returncode, 0, result.stderr)
            menu = panel.Menu(context, 'MQlaunch / Dev / Menus / ' + context, result.stdout, panel.load_registry(ROOT))
            self.assertEqual([a['key'] for a in menu.actions], [str(n) for n in range(1, count + 1)])
            for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
                lines, selected = panel.render(panel.State(menu, selected=count - 1), width, height)
                self.assertIn(str(count) + '. ', lines[selected])
                self.assertTrue(all(len(line) <= width - 1 for line in lines))
            if context == 'themes':
                state = panel.State(menu)
                state.feed('0')
                self.assertEqual(state.feed('\n'), 'b')

    def test_skill_browser_preserves_cached_metadata_and_large_choices(self):
        frame = '\n'.join('│ {}. skill-{}  Description with 2. numbered prose │'.format(n, n) for n in range(1, 101))
        menu = panel.Menu('tools-skills-browse', 'MQlaunch / Tools / Skills / Browse', frame, panel.load_registry(ROOT))
        self.assertEqual(len(menu.actions), 100)
        self.assertIn('numbered prose', menu.details(99))
        state = panel.State(menu)
        for key in '100':
            self.assertIsNone(state.feed(key))
        self.assertEqual(state.feed('\n'), '100')
        lines, selected = panel.render(state, 60, 20)
        self.assertIn('100. skill-100', lines[selected])

    def test_agent_inventories_groups_and_effect_previews(self):
        def frame(renderer):
            result = subprocess.run(['/bin/bash', '-c',
                'source ui/terminal-ui/mq-ui.sh; source terminal/menus/mq-agent-menu.sh; '
                'print_header() { printf "HEADER\\n"; }; MQ_PANEL_RENDER_ONLY=1 ' + renderer],
                cwd=ROOT, capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn('HEADER', result.stdout)
            return result.stdout
        registry = panel.load_registry(ROOT)
        menu = panel.Menu('agent', 'MQlaunch / Agent', frame('print_agent_menu'), registry)
        self.assertEqual([a['key'] for a in menu.actions], [str(n) for n in range(1, 11)])
        # STACK rows write to mqobsidian; the preview must say so, not hide it.
        for index in (4, 5, 6):
            self.assertIn('mqobsidian', menu.details(index))
        self.assertIn('release-check --no-dry-run', menu.details(2))
        for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
            state = panel.State(menu, selected=9)
            lines, selected = panel.render(state, width, height)
            self.assertIn('10. Environment >', lines[selected])
            self.assertTrue(all(len(line) <= width - 1 for line in lines))
            if height >= 32:
                text = '\n'.join(lines)
                for heading in ('ANALYSE', 'STACK', 'LOCAL'):
                    self.assertIn(heading, text)
        fixtures = (
            ('agent-analysis', 'print_agent_repo_analysis_menu', 4),
            ('agent-review', 'print_agent_review_brain_menu', 3),
            ('agent-cochange', 'print_agent_cochange_menu', 3),
            ('agent-cochange-review', 'print_agent_cochange_review_menu', 3),
            ('agent-mcp', 'print_agent_mcp_menu', 4),
            ('agent-environment', 'print_agent_environment_menu', 2))
        for context, renderer, count in fixtures:
            with self.subTest(context=context):
                model = panel.Menu(context, 'MQlaunch / Agent', frame(renderer), registry)
                self.assertEqual([a['key'] for a in model.actions], [str(n) for n in range(1, count + 1)])
                for index in range(count):
                    self.assertNotIn('Uses the existing menu action', model.details(index))
        environment = panel.Menu('agent-environment', 'MQlaunch / Agent / Environment',
                                 frame('print_agent_environment_menu'), registry)
        # Agent's Doctor is mq-agent doctor, not the mqlaunch doctor registry entry.
        self.assertIn('mq-agent doctor', environment.details(0))
        self.assertNotIn('Target: mqlaunch doctor', environment.details(0))

    def test_python39_syntax(self):
        ast.parse(PATH.read_text(), feature_version=(3, 9))


class PerformanceReadingsTests(unittest.TestCase):
    def shell(self, body, **env):
        result = subprocess.run(['/bin/bash', '-c', body], cwd=ROOT, capture_output=True,
                                text=True, timeout=10,
                                env=dict(os.environ, BASE_DIR=str(ROOT), **env))
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def test_load_separators_and_missing_data(self):
        for source, expected in (
                ('load averages: 2,37 1,20 0,90', '2.37'),
                ('load averages: 2.37 1.20 0.90', '2.37'),
                ('load average: 2.37, 1.20, 0.90', '2.37'),
                ('load averages: 237 100 90', '237.00'),
                ('load averages: unknown', ''), ('unavailable', '')):
            with self.subTest(source=source):
                self.assertEqual(self.shell(
                    'source mqlaunch/lib/performance.sh; '
                    'uptime() { printf "%s\\n" "$READING"; }; perf_load_1m',
                    READING=source), expected)

    def test_status_labels_percentages_and_unavailable(self):
        setup = ('source ui/terminal-ui/mq-ui.sh; source terminal/menus/mq-performance-menu.sh; '
                 'perf_load_1m() { printf "%s" "$LOAD_READING"; }; '
                 'perf_disk_percent_root() { printf "%s" "$DISK_READING"; }; '
                 'perf_battery_display() { printf "%s" "$BATTERY_READING"; }; perf_menu_signals')
        self.assertEqual(self.shell(setup, LOAD_READING='2.37', DISK_READING='36', BATTERY_READING='95'),
                         'Load (1m): 2.37 · Disk: 36% · Battery: 95%')
        self.assertEqual(self.shell(setup, LOAD_READING='', DISK_READING='bad', BATTERY_READING='N/A'),
                         'Load (1m): Unavailable · Disk: Unavailable · Battery: Unavailable')
        self.assertIn('Disk: Unavailable', self.shell(setup, LOAD_READING='1', DISK_READING='101', BATTERY_READING='-1'))


class Terminal:
    """Real controlling PTY, deterministic marker waits and bounded cleanup."""
    def __init__(self, argv, width=100, height=32, **env):
        self.master, self.slave = pty.openpty()
        self.resize(width, height)
        self.before = termios.tcgetattr(self.slave)
        def controlling_terminal():
            os.setsid()
            fcntl.ioctl(self.slave, termios.TIOCSCTTY, 0)
        # This is a TUI test: release-check exports MQ_NO_TUI=1, which would
        # silently fall back to the classic layout.
        base_env = {k: v for k, v in os.environ.items() if k != 'MQ_NO_TUI'}
        self.proc = subprocess.Popen(
            argv, stdin=self.slave, stdout=self.slave, stderr=self.slave,
            cwd=ROOT, preexec_fn=controlling_terminal,
            env=dict(base_env, BASE_DIR=str(ROOT), MACOS_SCRIPTS_HOME=str(ROOT),
                     TERM='xterm-256color', LANG='en_US.UTF-8', MQ_MENU_STYLE='mongo',
                     MQ_THEME_FILE='/nonexistent', **env))
        self.output = b''
        self.offset = 0

    def resize(self, width, height):
        fcntl.ioctl(self.slave, termios.TIOCSWINSZ, struct.pack('HHHH', height, width, 0, 0))
        if hasattr(self, 'proc'):
            os.kill(self.proc.pid, signal.SIGWINCH)

    def send(self, value):
        os.write(self.master, value.encode())

    def expect(self, marker):
        deadline = time.monotonic() + 12
        marker = marker.encode()
        while time.monotonic() < deadline:
            found = self.output.find(marker, self.offset)
            if found >= 0:
                self.offset = found + len(marker)
                return
            if select.select([self.master], [], [], .1)[0]:
                try:
                    self.output += os.read(self.master, 65536)
                except OSError:
                    break
        raise AssertionError('Missing {!r}; output: {!r}'.format(marker, self.output[-3000:]))

    def finish(self, exited=False, codes=(0,), cursor=True):
        if not exited:
            assert termios.tcgetattr(self.slave) == self.before, 'Terminal input mode leaked'
            self.send('\n')
        os.close(self.slave)
        self.slave = None
        deadline = time.monotonic() + 12
        while self.proc.poll() is None and time.monotonic() < deadline:
            if select.select([self.master], [], [], .1)[0]:
                try:
                    self.output += os.read(self.master, 65536)
                except OSError:
                    pass
        self.proc.wait(timeout=1)
        assert self.proc.returncode in codes, self.output[-3000:]
        if cursor:
            assert b'\x1b[?25h' in self.output, 'Cursor was not restored'

    def close(self):
        if self.proc.poll() is None:
            os.killpg(self.proc.pid, signal.SIGKILL)
            self.proc.wait(timeout=3)
        os.close(self.master)
        if self.slave is not None:
            os.close(self.slave)


class PtyTests(unittest.TestCase):
    body = r'''source "$BASE_DIR/ui/terminal-ui/mq-ui.sh"
source "$BASE_DIR/terminal/menus/mq-performance-menu.sh"
source "$BASE_DIR/terminal/menus/mq-system-menu.sh"
source "$BASE_DIR/terminal/menus/mq-net-menu.sh"
print_header() { :; }
perf_health_score() { printf '90\n'; }
perf_load_1m() { printf '1.2'; }
perf_disk_percent_root() { printf '40'; }
perf_battery_display() { printf '80'; }
ui_run_with_result() { printf 'ACTION:%s\n' "$1"; }
pause_enter() { :; }
open_repo_browser() { printf 'ACTION:browser\n'; }
command_perf_snapshot() { printf 'ACTION:snapshot\n'; }
run_command_palette() { printf 'ACTION:palette\n'; }
open_system_menu
printf 'FINISHED:%s:%s\n' "${MQ_PANEL_SYSTEM_SELECTED:-none}" "${MQ_PANEL_PERFORMANCE_SELECTED:-none}"
read -r finished
'''

    def terminal(self, shell, **kwargs):
        terminal = Terminal([shell, '-c', self.body], **kwargs)
        self.addCleanup(terminal.close)
        terminal.expect('COMMAND')
        return terminal

    def test_shell_routes_and_parent_child_focus(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            with self.subTest(shell=shell):
                t = self.terminal(shell)
                # Arrow selection executes Doctor once, after Enter only.
                t.send('\x1bOB' * 3 + '\n')
                t.expect('ACTION:Doctor')
                t.expect('COMMAND')
                t.send('4\n')
                t.expect('ACTION:Doctor')
                t.expect('COMMAND')
                t.send('doctor\n')
                t.expect('ACTION:doctor')
                t.expect('COMMAND')
                t.send('10\n')
                t.expect('ACTION:browser')
                t.expect('COMMAND')
                t.send('/\n')
                t.expect('ACTION:palette')
                t.expect('COMMAND')
                t.send('1\n')
                t.expect('System / Performance')
                t.expect('COMMAND')
                t.send('8\n')
                t.expect('ACTION:snapshot')
                t.expect('COMMAND')
                t.send('b\n')
                t.expect('COMMAND')
                t.send('b\n')
                t.expect('FINISHED:0:7')
                t.finish()
                self.assertEqual(t.output.count(b'ACTION:Doctor'), 2)
                self.assertEqual(t.output.count(b'ACTION:snapshot'), 1)

    def test_geometry_resize_monochrome_eof_and_restore(self):
        for width, height in ((60, 20), (80, 24), (100, 32), (120, 40)):
            with self.subTest(width=width, height=height):
                t = self.terminal('/bin/bash', width=width, height=height, NO_COLOR='1')
                t.send('misspelled\n')
                t.expect('Unknown choice')
                t.resize(80 if width != 80 else 100, 24)
                t.send('\x1b')
                # Esc clears only; Ctrl-D returns to caller.
                t.send('\x04')
                t.expect('FINISHED:0:none')
                t.finish()
                self.assertNotIn(b'ACTION:', t.output)

    def test_interrupt_and_global_exit(self):
        t = self.terminal('/bin/bash')
        # SIGINT to the Python foreground process group is the real Ctrl-C path.
        t.send('\x03')
        t.expect('\x1b[?25h')
        t.finish(exited=True, codes=(0, -signal.SIGINT, 130))
        for shell in ('/bin/bash', '/bin/zsh'):
            t = self.terminal(shell)
            t.send('1\n')
            t.expect('System / Performance')
            t.expect('COMMAND')
            t.send('x\n')
            t.expect('\x1b[?25h')
            t.finish(exited=True)
            self.assertNotIn(b'FINISHED:', t.output)

    def test_interrupt_pending_during_blocking_read(self):
        # Ctrl-C while a frame is drawn can land between Python's last signal
        # check and the read, and then waited for the next key. Signalling
        # another thread gives the same state every time: Python has the signal,
        # but the main thread's read is not interrupted.
        code = r'''
import curses, signal, sys, threading, time
sys.path.insert(0, 'ui/terminal-ui')
import mq_panel_menu as panel
panel.render = lambda state, width, height: (['READY'] + [''] * (height - 1), 0)
def interrupt():
    time.sleep(1)
    signal.pthread_kill(threading.get_ident(), signal.SIGINT)
threading.Thread(target=interrupt, daemon=True).start()
try:
    curses.wrapper(panel.interact, None)
except KeyboardInterrupt:
    print('INTERRUPTED')
'''
        t = Terminal([sys.executable, '-c', code])
        self.addCleanup(t.close)
        t.expect('READY')
        t.expect('INTERRUPTED')
        t.finish(exited=True)

    def test_read_error_is_not_mistaken_for_an_idle_timeout(self):
        # An idle timeout keeps waiting; an immediate error must reach the
        # caller, which falls back to the classic menu, instead of spinning.
        class Screen:
            calls = 0
            def getmaxyx(self):
                return 24, 80
            def get_wch(self):
                self.calls += 1
                if self.calls < 3:
                    time.sleep(panel.KEY_WAIT_MS / 1000)
                raise curses.error('no input')
            def __getattr__(self, name):
                return lambda *args: None
        screen = Screen()
        with patch.object(panel, 'render', lambda *args: ([''] * 24, 0)), \
                patch.object(panel.curses, 'curs_set'), \
                patch.dict(os.environ, NO_COLOR='1'), \
                self.assertRaises(curses.error):
            panel.interact(screen, None)
        self.assertEqual(screen.calls, 3)

    def test_direct_performance_back_and_renderer_failure(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            body = self.body.replace('open_system_menu\nprintf', 'open_performance_menu\nprintf')
            t = Terminal([shell, '-c', body])
            self.addCleanup(t.close)
            t.expect('MQlaunch / Performance')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('FINISHED:none:0')
            t.finish()
            body = self.body.replace('open_system_menu\nprintf',
                                     'python3() { return 1; }; open_system_menu\nprintf')
            t = Terminal([shell, '-c', body])
            self.addCleanup(t.close)
            t.expect('Panel unavailable; returning to classic menu.')
            t.send('b\n')
            t.expect('FINISHED:none:none')
            # No curses session was opened in this fallback.
            self.assertEqual(termios.tcgetattr(t.slave), t.before)
            t.finish(cursor=False)

    def test_menu_transitions_do_not_restore_stale_ascii_header(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            t = Terminal([shell, '-c', "printf 'STALE_ASCII_HEADER\\n';\n" + self.body])
            self.addCleanup(t.close)
            t.expect('COMMAND')
            t.send('1\n')
            t.expect('System / Performance')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('FINISHED:0:0')
            t.finish()
            # Curses restores the normal screen between invocations. It must
            # be cleared before entering each alternate screen, not inside it.
            entries = 0
            for normal in t.output.split(b'\x1b[?1049l'):
                if b'\x1b[?1049h' in normal:
                    before_entry = normal.split(b'\x1b[?1049h', 1)[0]
                    self.assertIn(b'\x1b[2J', before_entry)
                    entries += 1
            self.assertEqual(entries, 3)

    def test_network_parent_focus_and_direct_back(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            body = self.body.replace('open_system_menu\nprintf',
                'run_network_pulse() { printf "ACTION:netpulse\\n"; }; '
                'open_network_settings() { printf "ACTION:settings\\n"; }; open_system_menu\nprintf')
            body = body.replace('read -r finished',
                'printf "NETWORK_SELECTED:%s\\n" "${MQ_PANEL_NETWORK_SELECTED:-none}"; read -r finished')
            t = Terminal([shell, '-c', body])
            self.addCleanup(t.close)
            t.expect('COMMAND')
            t.send('2\n')
            t.expect('System / Network')
            t.expect('COMMAND')
            t.send('4\n')
            t.expect('ACTION:netpulse')
            t.expect('COMMAND')
            t.send('9\n')
            t.expect('ACTION:settings')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('FINISHED:1:none')
            t.expect('NETWORK_SELECTED:8')
            t.finish()
            self.assertEqual(t.output.count(b'ACTION:netpulse'), 1)
            body = self.body.replace('open_system_menu\nprintf', 'open_net_menu\nprintf')
            t = Terminal([shell, '-c', body])
            self.addCleanup(t.close)
            t.expect('MQlaunch / Network')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('FINISHED:none:none')
            t.finish()

    def test_dev_submenus_atlas_and_focus(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            body = self.body.replace('open_system_menu\nprintf', r'''source "$BASE_DIR/terminal/menus/mq-dev-menu.sh"
open_ai_prompts_folder() { printf 'ACTION:prompts\n'; }
show_prompt_files() { printf 'ACTION:files\n'; }
open_base_dir() { printf 'ACTION:folder\n'; }
run_dev_script() { printf 'ACTION:guide\n'; }
python3() { if [[ "${1:-}" == -m ]]; then printf 'ACTION:atlas\n'; else command python3 "$@"; fi; }
open_dev_menu
printf''')
            body = body.replace('read -r finished',
                'printf "DEV_STATE:%s:%s:%s:%s\\n" "${MQ_PANEL_DEV_SELECTED:-none}" '
                '"${MQ_PANEL_DEV_PROMPTS_SELECTED:-none}" "${MQ_PANEL_DEV_FOLDERS_SELECTED:-none}" '
                '"${MQ_PANEL_DEV_MENUS_SELECTED:-none}"; read -r finished')
            t = Terminal([shell, '-c', body])
            self.addCleanup(t.close)
            t.expect('COMMAND')
            for choice, title, action in (('1', 'Prompts', '2'), ('4', 'Folders', '1'), ('10', 'Menus', '4')):
                t.send(choice + '\n')
                t.expect('Dev / ' + title)
                t.expect('COMMAND')
                t.send(action + '\n')
                t.expect('ACTION:')
                t.expect('COMMAND')
                t.send('b\n')
                t.expect('COMMAND')
            t.send('a\n')
            t.expect('ACTION:atlas')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('DEV_STATE:10:1:0:3')
            t.finish()
            self.assertEqual(t.output.count(b'ACTION:atlas'), 1)

    def test_all_system_submenus_restore_parent_focus_and_exit(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            body = self.body.replace('open_system_menu\nprintf',
                "show_date_time() { printf 'ACTION:date\\n'; }; open_system_menu\nprintf")
            body = body.replace('read -r finished',
                'printf "SYSTEM_STATE:%s:%s:%s\\n" "${MQ_PANEL_SYSTEM_CHECKS_SELECTED:-none}" '
                '"${MQ_PANEL_SYSTEM_MAINTENANCE_SELECTED:-none}" '
                '"${MQ_PANEL_SYSTEM_DESKTOP_SELECTED:-none}"; read -r finished')
            t = Terminal([shell, '-c', body])
            self.addCleanup(t.close)
            t.expect('COMMAND')
            t.send('5\n')
            t.expect('System / Checks')
            t.expect('COMMAND')
            t.send('4\n')
            t.expect('ACTION:Credentials')
            t.expect('COMMAND')
            t.send('/\n')
            t.expect('ACTION:palette')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('COMMAND')
            t.send('7\n')
            t.expect('System / Maintenance')
            t.expect('COMMAND')
            # Focus Cleanup without running it, then return to the parent.
            t.send('\x1bOBb\n')
            t.expect('COMMAND')
            t.send('8\n')
            t.expect('System / Desktop')
            t.expect('COMMAND')
            t.send('4\n')
            t.expect('ACTION:date')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('FINISHED:7:none')
            t.expect('SYSTEM_STATE:3:1:3')
            t.finish()
            for selection, title in (('5', 'Checks'), ('7', 'Maintenance'), ('8', 'Desktop')):
                t = self.terminal(shell)
                t.send(selection + '\n')
                t.expect('System / ' + title)
                t.expect('COMMAND')
                t.send('x\n')
                t.expect('\x1b[?25h')
                t.finish(exited=True)
                self.assertNotIn(b'FINISHED:', t.output)

    def test_process_child_back_and_global_exit(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            body = self.body.replace('pause_enter() { :; }\n', '')
            t = Terminal([shell, '-c', body])
            self.addCleanup(t.close)
            t.expect('COMMAND')
            t.send('3\n')
            t.expect('System / Processes')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('COMMAND')
            t.send('b\n')
            t.expect('FINISHED:2:none')
            t.finish()
            body = self.body.replace('pause_enter() { :; }\n', '')
            t = Terminal([shell, '-c', body])
            self.addCleanup(t.close)
            t.expect('COMMAND')
            t.send('3\n')
            t.expect('System / Processes')
            t.expect('COMMAND')
            t.send('x\n')
            t.expect('\x1b[?25h')
            t.finish(exited=True)
            self.assertNotIn(b'FINISHED:', t.output)

    def test_dev_linked_network_themes_tools_and_browse(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            body = self.body.replace('open_system_menu\nprintf', r'''source "$BASE_DIR/terminal/menus/mq-tools-menu.sh"
source "$BASE_DIR/terminal/menus/mq-themes-menu.sh"
source "$BASE_DIR/terminal/menus/mq-dev-menu.sh"
open_tools_menu() { tools_menu_loop; }
theme_cmd() { printf 'ACTION:theme:%s:%s\n' "$1" "${2:-}"; }
run_document_functions_preview_selected() { printf 'ACTION:docs\n'; }
run_mq_repos_status() { printf 'ACTION:repos\n'; }
run_markdownlint() { printf 'ACTION:markdown\n'; }
less() { cat; }
python3() {
  if [[ "${1:-}" == "$MQ_SKILLS" ]]; then
    case "${2:-}" in
      list) printf 'SKILLS_LIST_REQUEST\n' >&2; printf 'alpha\tFirst skill\nbeta\tSecond skill\n' ;;
      show) printf 'READ_SKILL:%s\n' "$3" ;;
    esac
  else
    command python3 "$@"
  fi
}
open_dev_menu
printf''')
            body = body.replace('read -r finished',
                'printf "LINK_STATE:%s:%s:%s:%s:%s:%s:%s:%s:%s\\n" '
                '"${MQ_PANEL_DEV_SELECTED:-none}" "${MQ_PANEL_DEV_MENUS_SELECTED:-none}" '
                '"${MQ_PANEL_TOOLS_SELECTED:-none}" "${MQ_PANEL_TOOLS_DOCS_SELECTED:-none}" '
                '"${MQ_PANEL_TOOLS_SKILLS_SELECTED:-none}" "${MQ_PANEL_TOOLS_SKILLS_BROWSE_SELECTED:-none}" '
                '"${MQ_PANEL_TOOLS_REPOS_SELECTED:-none}" "${MQ_PANEL_TOOLS_MARKDOWN_SELECTED:-none}" '
                '"${MQ_PANEL_THEMES_SELECTED:-none}"; read -r finished')
            t = Terminal([shell, '-c', body], width=120, height=40)
            self.addCleanup(t.close)
            t.expect('COMMAND')
            def choose(key, title=None, action=None):
                t.send(key + '\n')
                if title:
                    t.expect(title)
                if action:
                    t.expect(action)
                t.expect('COMMAND')
            choose('10', 'Dev / Menus')
            choose('1', 'Dev / Menus / Network')
            choose('b')
            choose('2', 'Dev / Menus / Themes')
            choose('3', action='ACTION:theme:apply:green')
            choose('0')
            choose('3', 'Dev / Menus / Tools')
            choose('6', 'Tools / Document Functions')
            choose('2', action='ACTION:docs')
            choose('b')
            choose('8', 'Tools / Skills')
            choose('4', 'Skills / Browse')
            choose('2', action='READ_SKILL:beta')
            choose('b')
            choose('b')
            choose('9', 'Tools / Repos')
            choose('3', action='ACTION:repos')
            choose('b')
            choose('10', 'Tools / Markdown')
            choose('1', action='ACTION:markdown')
            choose('b')
            choose('b')
            choose('b')
            t.send('b\n')
            t.expect('LINK_STATE:9:2:9:1:3:1:2:0:2')
            t.finish()
            self.assertEqual(t.output.count(b'SKILLS_LIST_REQUEST'), 1)

    def test_standalone_documentation_child_back_and_exit(self):
        for selection in ('b', 'x'):
            t = Terminal(['/bin/bash', str(ROOT / 'terminal/menus/mq-tools-menu.sh'), 'docfunc'],
                         MQ_PANEL_PARENT='MQlaunch / Dev')
            self.addCleanup(t.close)
            t.expect('Dev / Tools / Document Functions')
            t.expect('COMMAND')
            t.send(selection + '\n')
            t.expect('\x1b[?25h')
            t.finish(exited=True)

    def test_agent_routes_child_focus_and_global_exit(self):
        body = r"""source "$BASE_DIR/ui/terminal-ui/mq-ui.sh"
source "$BASE_DIR/terminal/menus/mq-agent-menu.sh"
print_header() { :; }
pause_enter() { :; }
_run_agent() { printf 'ACTION:%s\n' "$*"; }
_run_agent_menu_wait() { shift; "$@"; }
_run_agent_menu_passthrough() { shift; "$@"; }
run_command_palette() { printf 'ACTION:palette\n'; }
open_agent_menu
printf 'AGENT_STATE:%s:%s:%s\n' "${MQ_PANEL_AGENT_SELECTED:-none}" "${MQ_PANEL_AGENT_ANALYSIS_SELECTED:-none}" "${MQ_PANEL_AGENT_ENVIRONMENT_SELECTED:-none}"
read -r finished
"""
        for shell in ('/bin/bash', '/bin/zsh'):
            with self.subTest(shell=shell):
                t = Terminal([shell, '-c', body])
                self.addCleanup(t.close)
                t.expect('MQlaunch / Agent')
                t.expect('COMMAND')
                # Arrow selection runs Audit once, after Enter only.
                t.send('\x1bOB\n')
                t.expect('ACTION:audit .')
                t.expect('COMMAND')
                t.send('1\n')
                t.expect('Agent / Repo Analysis')
                t.expect('COMMAND')
                t.send('3\n')
                t.expect('ACTION:repo-summary .')
                t.expect('COMMAND')
                t.send('b\n')
                t.expect('COMMAND')
                t.send('10\n')
                t.expect('Agent / Environment')
                t.expect('COMMAND')
                t.send('1\n')
                t.expect('ACTION:doctor')
                t.expect('COMMAND')
                t.send('b\n')
                t.expect('COMMAND')
                t.send('/\n')
                t.expect('ACTION:palette')
                t.expect('COMMAND')
                t.send('nonsense\n')
                t.expect('Unknown choice')
                t.send('\x1b')
                t.send('b\n')
                t.expect('AGENT_STATE:9:2:0')
                t.finish()
                self.assertEqual(t.output.count(b'ACTION:audit .'), 1)
                self.assertEqual(t.output.count(b'ACTION:repo-summary .'), 1)
        # x from a child menu leaves the whole launcher, without returning to Agent.
        t = Terminal(['/bin/bash', '-c', body])
        self.addCleanup(t.close)
        t.expect('COMMAND')
        t.send('9\n')
        t.expect('Agent / MCP Server')
        t.expect('COMMAND')
        t.send('x\n')
        t.expect('\x1b[?25h')
        t.finish(exited=True)
        self.assertNotIn(b'AGENT_STATE:', t.output)

    def test_classic_is_default_and_headless_is_unchanged(self):
        for shell in ('/bin/bash', '/bin/zsh'):
            for style in ('classic', 'mongo'):
                result = subprocess.run([shell, '-c',
                    'source "$BASE_DIR/ui/terminal-ui/mq-ui.sh"; '
                    'if mq_panel_menu_enabled; then echo ENABLED; else echo CLASSIC; fi'],
                    env=dict(os.environ, BASE_DIR=str(ROOT), MQ_MENU_STYLE=style),
                    stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), 'CLASSIC')


if __name__ == '__main__':
    unittest.main()
