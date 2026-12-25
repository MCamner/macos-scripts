#!/usr/bin/env python3
"""Optional terminal presentation. Existing shell menus own all actions."""
from __future__ import annotations

import argparse
import curses
import json
import os
import re
import signal
import sys
import textwrap
import time
from pathlib import Path


def load_registry(root):
    data = json.loads((Path(root) / 'mqlaunch/lib/command-registry.json').read_text())
    result = {}
    for command in data['commands']:
        for name in [command['name']] + command.get('aliases', []):
            result[name] = command
    return result


AGENT_DESCRIPTIONS = {
    'Repo analysis': 'Open submenu: score, signal, summary and tool list. No API key required.',
    'Audit repository': 'Run mq-agent audit on the current directory.',
    'Release check': "Run mq-agent release-check --no-dry-run. It runs each repo's release gate and can take minutes.",
    'Diagnose CI': 'Run mq-agent fix-ci. Effects are defined by mq-agent; review its output.',
    'Review to brain': 'Open submenu. Its actions write results to mqobsidian.',
    'Stack health sweep': 'Run mq-agent stack sweep --brain. Writes the sweep to mqobsidian.',
    'Stack loop plan': 'Run mq-agent stack loop. Listed under STACK, which writes to mqobsidian.',
    'Co-change and memory': 'Open submenu: co-change intake, review queues and learn promotion through mq-agent.',
    'MCP server (:8765)': 'Open submenu: status, tool list, start and stop the local MCP server.',
    'Environment': 'Open submenu: mq-agent doctor and the mq-agent TUI dashboard.',
    'Score repository': 'Run mq-agent score on the current directory. No API key required.',
    'Full signal assessment': 'Run mq-agent signal on the current directory. No API key required.',
    'Repo summary': 'Run mq-agent repo-summary on the current directory.',
    'List tools': 'List the tools mq-agent provides.',
    'Review repo → brain': 'Review a repository and write the result to mqobsidian.',
    'Signal + save to brain': 'Run mq-agent signal --brain. Writes the assessment to mqobsidian.',
    'Stack truth export': 'Run mq-agent stack truth-export. Writes the stack truth note to mqobsidian.',
    'Co-change intake': 'Asks for a repo and file, then runs mq-agent memory inbox-cochange.',
    'Co-change review': 'Open submenu: review status, promote held proposals, resolve supersedes.',
    'Promote learn pattern': 'Pick a learn/ slug, then run mq-agent learn promote --approve. Writes to memory.',
    'Status (tiers + held review queues)': 'Run mq-agent memory review-status. Reads only.',
    'Promote from review (land a held proposal)': 'Asks for a memory_id, then runs promote-from-review --apply. Writes to memory.',
    'Resolve supersede (accept/reject a conflict)': 'Asks for a memory_id and accept or reject, then applies it. Writes to memory.',
    'MCP status': 'Run mq-agent mcp status.',
    'MCP tools list': 'Run mq-agent mcp tools.',
    'Start MCP server': 'Start the local MCP server on port 8765.',
    'Stop MCP server': 'Stop the local MCP server.',
    'Doctor': 'Run mq-agent doctor. This is not mqlaunch doctor.',
    'TUI dashboard': 'Open the mq-agent TUI dashboard.',
}


class Menu:
    def __init__(self, context, title, source_frame, registry):
        self.context, self.title, self.registry = context, title, registry
        self.actions = []
        clean = re.sub(r'\x1b\[[0-?]*[ -/]*[@-~]', '', source_frame)
        for line in clean.splitlines():
            if not line.startswith('│'):
                continue
            fields = re.split(r'\s{2,}', line.strip('│ '))
            for field in fields:
                match = re.match(r'^([1-9]\d*|[a-z])[.▸]\s+(.+)$', field)
                if match and match[1] not in ('b', 'x'):
                    action = dict(key=match[1], label=match[2].strip())
                    if context == 'tools-skills-browse':
                        action['summary'] = ' '.join(fields[1:])
                    self.actions.append(action)
                    if context == 'tools-skills-browse':
                        break
        if not self.actions:
            raise ValueError('No menu actions found')
        self.signals = [line.strip('│ ') for line in clean.splitlines()
                        if 'Health Score:' in line or 'Signals:' in line]

    def details(self, index):
        label = self.actions[index]['label']
        if self.context == 'tools-skills-browse':
            return label + '\n\n' + self.actions[index].get('summary', '') + '\n\nEnter to read SKILL.md.'
        if self.context.startswith('agent'):
            # Agent labels such as Doctor name mq-agent actions, not mqlaunch commands.
            description = AGENT_DESCRIPTIONS.get(label.rstrip(' >').strip())
            if description:
                verb = 'open' if label.endswith('>') else 'run'
                return '{}\n\n{}\n\nEnter to {}.'.format(label, description, verb)
        command = {'Performance >': 'perf', 'Network >': 'net',
                   'Processes': 'reap', 'Doctor': 'doctor',
                   'Debug bundle': 'bundle'}.get(label)
        meta = self.registry.get(command, {})
        if meta:
            return '{}\n\n{}\n\nTarget: mqlaunch {}\nSafety: {}\n\nEnter to run.'.format(
                label, meta['summary'], meta['name'], meta.get('safety', 'unspecified'))
        descriptions = {
            'Overview': 'CPU, memory, disk and battery at a glance.',
            'Detailed Health': 'Show measured health signals and their score.',
            'Top CPU': 'Show processes sorted by CPU use.',
            'Top Memory': 'Show processes sorted by memory use.',
            'Disk Usage': 'Show disk usage.',
            'Network Overview': 'Show network information.',
            'Battery Status': 'Show battery information.',
            'Create Snapshot': 'Save a performance snapshot for later comparison.',
            'Quick Watch': 'Watch live performance. Use the watch controls to stop.',
            'MQ Scan': 'Scan the MQ environment and review its findings.',
            'Network overview': 'View interface, addressing and network report details.',
            'Connectivity test': 'Send pings to the gateway, Cloudflare and Google DNS.',
            'DNS + gateway': 'Read the configured DNS server and default gateway.',
            'Wi-Fi / netpulse': 'Run mqlaunch netpulse diagnostics. Network checks start only after Enter.',
            'Copy network report': 'Collect the network report and replace the clipboard contents.',
            'Port scan': 'Inspect local TCP listeners by port or process using lsof.',
            'Network quality': 'Run macOS networkQuality. This test generates network traffic.',
            'Network ghost': 'Open mqlaunch ghost diagnostics and cloaking actions. Some actions can change network settings.',
            'Open Network Settings': 'Open the Network pane in macOS System Settings.',
            'Edit mqlaunch': 'Open the launcher for editing.',
            'Backup mqlaunch': 'Create a backup of the launcher.',
            'Create repo': 'Open the repository creation workflow. Review its prompts before creating files.',
            'Repo signal folder check': 'Run the repository signal folder check.',
            'Comment scripts': 'Open function-documentation tools. Selected operations can modify scripts.',
            'Env snapshot': 'Save an environment snapshot using the existing tool.',
            'Excalidraw': 'Open the existing Excalidraw workflow.',
            'B2 Atlas Prompt TUI': 'Open the B2 Atlas prompt interface.',
            'Open AI Prompts folder': 'Open the prompt library in Finder.',
            'Show prompt files': 'List files in the prompt library.',
            'Backup prompts': 'Create a backup of the prompt library.',
            'macos-scripts folder': 'Open this checkout in Finder.',
            'Launcher folder': 'Open the launcher folder in Finder.',
            'HAL terminal guide': 'Open the HAL terminal guide.',
            'Start ComfyUI': 'Start ComfyUI using the existing dispatcher.',
            'Stop ComfyUI': 'Stop ComfyUI using the existing dispatcher.',
            'Self-check': 'Run the mqlaunch test suite and review its results.',
            'System check': 'Check installation paths, dependencies and launcher setup.',
            'Vault scan': 'Run the existing mqobsidian vault scan.',
            'Credentials': 'Show credential status through mqlaunch auth status.',
            'Brew check': 'Open the Homebrew check tool and review its available operations.',
            'Cleanup': 'Can delete files and clear caches. The cleanup tool keeps its existing confirmation prompts.',
            'Rotate OpenAI API key': 'Update the OpenAI key in macOS Keychain through the existing rotation workflow. Review each prompt.',
            'Lock screen': 'Lock this Mac immediately when you press Enter.',
            'Sleep display': 'Put the display to sleep when you press Enter.',
            'Restart Finder': 'Restart Finder when you press Enter. Finder windows may be affected.',
            'Show date and time': 'Display the current date and time.',
            'List top processes': 'List the top 20 processes sorted by CPU and memory use.',
            'Search by name': 'Search process names. The query is requested after Enter.',
            'Kill by PID': 'Choose a PID, then confirm TERM. KILL requires a separate confirmation if the process survives.',
            'Search then kill': 'Search for a process, choose its PID, then confirm TERM. Any KILL escalation needs a separate confirmation.',
            'Current theme': 'Show the configured terminal theme.',
            'Apply amber': 'Apply the amber theme using the existing theme command.',
            'Apply green': 'Apply the green theme using the existing theme command.',
            'Apply minimal': 'Apply the minimal theme using the existing theme command.',
            'Apply ice': 'Apply the ice theme using the existing theme command.',
            'Apply macos': 'Apply the macOS theme using the existing theme command.',
            'Reset theme': 'Reset the theme using the existing theme command.',
            'Open dashboard': 'Open the existing dashboard.',
            'Open terminal guide': 'Open the terminal guide.',
            'Show key paths': 'Display configured project paths.',
            'Show git status': 'Read the current repository Git status.',
            'Boot Maker': 'Open the existing boot-media workflow. Review its disk and formatting prompts.',
            'Smoke test': 'Run the installation smoke checks.',
            'Preview active areas': 'Preview function-documentation changes in active areas.',
            'Preview selected': 'Preview documentation changes for selected targets.',
            'Diff selected': 'Show the documentation diff for selected targets.',
            'Check selected': 'Check function documentation for selected targets.',
            'Quality selected': 'Check documentation quality for selected targets.',
            'Update selected': 'Update documentation in selected files using the existing workflow.',
            'Auto comment': 'Run the existing automatic documentation workflow. It can modify files.',
            'Ollama review': 'Run the existing Ollama document review after Enter.',
            'mq-agent review': 'Delegate the document review through the existing mq-agent route after Enter.',
            'Audit': 'Audit the local skills inventory.',
            'Validate': 'Validate local skills.',
            'Ecosystem validate': 'Validate skills across configured MQ repositories.',
            'Summary': 'Show a summary of configured repositories.',
            'Diff summary': 'Show repository diff summaries.',
            'Status': 'Show branch, upstream and worktree status.',
            'Markdown lint': 'Check Markdown in the selected working directory.',
            'Markdown fix': 'Run the existing Markdown fix workflow with its confirmation prompts.',
            'Repo folder': 'Open this checkout in Finder.',
            'Repo in browser': 'Open this repository in the browser.',
        }
        if label in descriptions:
            return label + '\n\n' + descriptions[label] + '\n\nEnter to run.'
        if label.endswith('>'):
            return label + '\n\nOpen submenu.\n\nEnter to open.'
        return label + '\n\nUses the existing menu action.\nEffects: see command output.\n\nEnter to run.'


class State:
    def __init__(self, menu, selected=0, scroll=0):
        self.menu = menu
        self.selected = max(0, min(selected, len(menu.actions) - 1))
        self.scroll = max(0, scroll)
        self.text = ''
        self.message = ''

    def feed(self, key):
        if key in ('\x04', '\x03'):
            return 'b'
        if key == '\x1b':
            if self.text:
                self.text = self.message = ''
                return None
            return 'b'
        if key in (curses.KEY_BACKSPACE, '\x7f', '\b'):
            self.text = self.text[:-1]
            self.message = ''
        elif key in (curses.KEY_UP, curses.KEY_DOWN, curses.KEY_HOME, curses.KEY_END,
                     curses.KEY_PPAGE, curses.KEY_NPAGE):
            if self.text:
                self.message = 'Esc clears input before navigating.'
            else:
                delta = {curses.KEY_UP: -1, curses.KEY_DOWN: 1,
                         curses.KEY_PPAGE: -5, curses.KEY_NPAGE: 5}.get(key, 0)
                self.selected = max(0, min(self.selected + delta, len(self.menu.actions) - 1))
                if key == curses.KEY_HOME:
                    self.selected = 0
                elif key == curses.KEY_END:
                    self.selected = len(self.menu.actions) - 1
                self.message = ''
        elif key in ('\n', '\r', curses.KEY_ENTER):
            value = self.text.strip()
            if not value:
                return self.menu.actions[self.selected]['key']
            for i, action in enumerate(self.menu.actions):
                if value.lower() == action['key']:
                    self.selected = i
                    return action['key']
            if value == '0' and self.menu.context == 'themes':
                return 'b'
            if value.lower() == 'q' and self.menu.context == 'processes':
                return 'b'
            if value.lower() in ('b', 'back', 'x', 'exit'):
                return 'b' if value.lower() in ('b', 'back') else 'x'
            if value == '/':
                return '/'
            if value.startswith('!') and self.menu.context == 'performance':
                return value
            meta = self.menu.registry.get(value)
            if meta:
                return ('@' if meta.get('interactive') else ':') + meta['name']
            self.message = 'Unknown choice. Use a number or registered command.'
        elif isinstance(key, str) and key.isprintable() and len(self.text) < 512:
            self.text += key
            self.message = ''
        return None


def render(state, width, height):
    limit = max(0, width - 1)
    lines = [''] * height
    if height < 16 or width < 40:
        if height:
            lines[0] = 'Resize terminal; Esc back, x Enter exit.'[:limit]
        return lines, 0

    def edge(label='', left='┌', right='┐'):
        return left + ('─ ' + label + ' ' if label else '').ljust(limit - 2, '─')[:limit - 2] + right

    def boxed(text):
        return '│ ' + text[:limit - 4].ljust(limit - 4) + ' │'

    lines[0] = edge('MQLAUNCH')
    lines[1] = boxed('●  ' + state.menu.title)
    lines[2] = edge(left='└', right='┘')
    wide = width >= 100
    left_width = 40
    right_width = limit - left_width - 5
    if wide:
        lines[3] = ('┌' + '─ ACTIONS '.ljust(left_width + 1, '─') + '┬' +
                    '─ DETAILS '.ljust(right_width + 1, '─') + '┐')
    else:
        lines[3] = edge('ACTIONS')
    # Group headings are presentation only; existing action keys stay authoritative.
    groups = {
        'system': {'1': 'OBSERVE', '4': 'HEALTH', '7': 'MAINTAIN', '8': 'DESKTOP', '9': 'OPEN'},
        'performance': {'1': 'MONITORING', '8': 'TOOLS'},
        'network': {'1': 'STATUS', '5': 'TOOLS'},
        'processes': {'1': 'INSPECT', '3': 'CONTROL'},
        'themes': {'1': 'CURRENT', '2': 'APPLY', '7': 'RESET'},
        'tools': {'1': 'REFERENCE', '5': 'WORKBENCH', '8': 'ECOSYSTEM'},
        'tools-docs': {'1': 'PREVIEW', '6': 'UPDATE'},
        'agent': {'1': 'ANALYSE', '5': 'STACK', '9': 'LOCAL'},
        'dev': {'1': 'PROMPTS', '2': 'MQLAUNCH', '4': 'FOLDERS', '5': 'REPO', '7': 'TOOLS', '10': 'MENUS'},
    }.get(state.menu.context, {})
    grouped = []
    for index, action in enumerate(state.menu.actions):
        heading = groups.get(action['key'])
        if heading:
            if grouped:
                grouped.append((None, ''))
            grouped.append((None, ' ' + heading))
        grouped.append((index, ''))
    budget = height - 11
    if len(grouped) <= budget:
        rows = grouped
        state.scroll = 0
    else:
        # Short windows prioritise reachable actions and the fixed command area.
        capacity = min(max(1, budget), len(state.menu.actions))
        state.scroll = min(state.scroll, max(0, len(state.menu.actions) - capacity))
        state.scroll = min(state.scroll, state.selected)
        state.scroll = max(state.scroll, state.selected - capacity + 1)
        rows = [(index, '') for index in range(state.scroll, state.scroll + capacity)]
    body_height = len(rows)
    selected_row = 4 + next(offset for offset, (index, _) in enumerate(rows)
                            if index == state.selected)
    details = []
    if wide:
        for paragraph in state.menu.details(state.selected).splitlines():
            details.extend(textwrap.wrap(paragraph, right_width - 2) or [''])
        # Small submenus still need enough room for the complete effect preview.
        rows += [(None, '')] * max(0, min(len(details), budget) - len(rows))
        body_height = len(rows)
    for offset, (index, row) in enumerate(rows):
        if index is not None:
            action = state.menu.actions[index]
            row = ' {} {}. {}'.format('▸' if index == state.selected else ' ', action['key'], action['label'])
        if wide:
            detail = details[offset] if offset < len(details) else ''
            lines[4 + offset] = ('│' + row[:left_width].ljust(left_width) + ' │ ' +
                                 detail[:right_width].ljust(right_width) + '│')
        else:
            lines[4 + offset] = boxed(row)
    bottom = 4 + body_height
    if wide:
        lines[bottom] = '└' + '─' * (left_width + 1) + '┴' + '─' * (right_width + 1) + '┘'
    else:
        lines[bottom] = edge(left='└', right='┘')
    count = '{} / {} actions'.format(state.selected + 1, len(state.menu.actions))
    preview = next((line for line in state.menu.details(state.selected).splitlines()[1:] if line), '')
    if state.menu.signals:
        readings = [line.removeprefix('Signals: ') for line in state.menu.signals if line.startswith('Signals:')]
        status = ' · '.join(readings) or ' · '.join(state.menu.signals)
    else:
        status = '' if wide else preview
    lines[height - 6] = textwrap.shorten(count + ('  ·  ' + status if status else ''), width=limit, placeholder='...')
    lines[height - 5] = edge('COMMAND')
    lines[height - 4] = boxed('> ' + state.text[-max(1, limit - 8):])
    lines[height - 3] = boxed(state.message or '↑/↓ Select  Enter Run  number / command + Enter')
    navigation = 'b Back  x Exit  / Palette  Esc Clear / Back'
    if state.menu.context == 'performance':
        navigation += '  ! Shell'
    lines[height - 2] = boxed(navigation)
    lines[height - 1] = edge(left='└', right='┘')
    return [line[:limit] for line in lines], selected_row


KEY_WAIT_MS = 250


def interact(screen, state):
    screen.keypad(True)
    screen.timeout(KEY_WAIT_MS)
    normal = green = cyan = 0
    coloured = not os.environ.get('NO_COLOR') and curses.has_colors()
    if coloured:
        curses.start_color()
        curses.use_default_colors()
        # Bright white, neon green and pale cyan match the classic launcher.
        palette = (15, 82, 159) if curses.COLORS >= 256 else (
            curses.COLOR_WHITE, curses.COLOR_GREEN, curses.COLOR_CYAN)
        for pair, foreground in enumerate(palette, 1):
            curses.init_pair(pair, foreground, -1)
        normal, green, cyan = (curses.color_pair(pair) for pair in (1, 2, 3))
    selected_style = (green if coloured else curses.A_REVERSE) | curses.A_BOLD
    try:
        curses.curs_set(0)
    except curses.error:
        pass
    while True:
        height, width = screen.getmaxyx()
        lines, selected_row = render(state, width, height)
        screen.erase()
        for row, line in enumerate(lines):
            try:
                screen.addstr(row, 0, line, normal)
                if coloured and row == 1:
                    screen.addstr(row, 2, '●', cyan | curses.A_BOLD)
                if coloured and row in (height - 4, height - 3, height - 2) and line.startswith('│'):
                    screen.addstr(row, 1, line[1:-1], green | curses.A_BOLD)
                heading = line[1:42].strip() if width >= 100 else line.strip('│ ')
                if coloured and heading in ('OBSERVE', 'HEALTH', 'MAINTAIN', 'DESKTOP', 'OPEN', 'MONITORING', 'STATUS', 'TOOLS', 'PROMPTS', 'MQLAUNCH', 'FOLDERS', 'REPO', 'MENUS', 'INSPECT', 'CONTROL', 'CURRENT', 'APPLY', 'RESET', 'REFERENCE', 'WORKBENCH', 'ECOSYSTEM', 'PREVIEW', 'UPDATE'):
                    end = 42 if width >= 100 else max(1, width - 3)
                    screen.addstr(row, 1, line[1:end], cyan | curses.A_BOLD)
                if row == selected_row and line.startswith('│'):
                    end = 42 if width >= 100 else max(1, width - 3)
                    screen.addstr(row, 1, line[1:end], selected_style)
            except curses.error:
                pass
        screen.refresh()
        # A signal that lands after Python's last check but before the blocking
        # read stays pending until the next key. A bounded wait lets it through.
        while True:
            started = time.monotonic()
            try:
                key = screen.get_wch()
                break
            except curses.error:
                if time.monotonic() - started < KEY_WAIT_MS / 2000:
                    raise  # A real read error, not an idle timeout.
        choice = state.feed(key)
        if choice is not None:
            return choice


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--context', required=True)
    parser.add_argument('--title', required=True)
    parser.add_argument('--source', required=True)
    parser.add_argument('--selected', type=int, default=0)
    parser.add_argument('--scroll', type=int, default=0)
    args = parser.parse_args()
    state = State(Menu(args.context, args.title, args.source, load_registry(args.root)),
                  args.selected, args.scroll)
    # Curses owns the controlling terminal; stdout remains a clean result channel.
    saved_in, saved_out = os.dup(0), os.dup(1)
    tty = os.open('/dev/tty', os.O_RDWR)
    old_handlers = {}
    def interrupted(signum, frame):
        raise KeyboardInterrupt
    choice = 'b'
    try:
        os.dup2(tty, 0)
        os.dup2(tty, 1)
        for signum in (signal.SIGTERM, signal.SIGHUP):
            old_handlers[signum] = signal.signal(signum, interrupted)
        try:
            choice = curses.wrapper(interact, state)
        except (KeyboardInterrupt, EOFError):
            choice = 'b'
    finally:
        for signum, handler in old_handlers.items():
            signal.signal(signum, handler)
        os.dup2(saved_in, 0)
        os.dup2(saved_out, 1)
        os.close(saved_in)
        os.close(saved_out)
        os.close(tty)
    print('{}\t{}\t{}'.format(state.selected, state.scroll, choice))


if __name__ == '__main__':
    try:
        main()
    except (curses.error, OSError, ValueError) as error:
        print('Menu renderer unavailable: {}'.format(error), file=sys.stderr)
        sys.exit(1)
