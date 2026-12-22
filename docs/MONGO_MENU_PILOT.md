# System / Performance / Network / Dev / Agent menu pilot

Enable the optional layout for one session:

```bash
MQ_MENU_STYLE=mongo mqlaunch system
MQ_MENU_STYLE=mongo mqlaunch perf
MQ_MENU_STYLE=mongo mqlaunch dev
MQ_MENU_STYLE=mongo mqlaunch agent
```

Or use `MQ_MENU_STYLE=mongo mqlaunch` and open System from the Main Menu.
The Main Menu and its ASCII art retain their existing layout. Dashboard 2.0
also keeps its existing layout. The ten System actions, ten Performance actions, nine Network actions and
Dev choices `1`–`10` plus `a` retain their keys and existing handlers.

## Keys

* Up/Down selects a row; Enter runs it when COMMAND is empty.
* Type `4` then Enter for Doctor in System. Type `10` then Enter for its tenth
  action; typing the first digit never runs an action.
* Type a registered command name such as `doctor` then Enter to use the
  existing dispatcher. This pilot accepts one command name, without arguments.
* Type `/` then Enter for the existing palette.
* Type `b` then Enter, or Esc with empty input, to return to the caller.
* Type `x` then Enter to exit the whole launcher.
* While typing, arrows retain the input and current selection. Esc clears the
  input first; a second Esc goes back. Backspace edits; Ctrl-D goes back.
* Performance also accepts the existing explicit `!command` shell prefix.
  Unknown input stays in COMMAND and never becomes shell input automatically.

System, Performance, Network and each Dev panel remember their own selection and scroll
position for this launcher process. Back from Performance or Network opened
through System returns to System; opening a menu outside System returns to its actual caller. Status readings
are taken by the existing renderer when entering/redrawing the menu, not when
moving the selection. Previews read descriptions and registry metadata only;
registry safety labels describe the command, not every possible submenu action.

## Complete System menu tree

All grouped System menus participate in the optional layout:

| System choice | Menu | Existing choices |
| --- | --- | --- |
| 1 | Performance | Ten monitoring and performance actions |
| 2 | Network | Nine status and network-tool actions |
| 3 | Processes / Overseer | List top processes, Search by name, Kill by PID, Search then kill |
| 5 | Checks | Self-check, System check, Vault scan, Credentials |
| 7 | Maintenance | Brew check, Cleanup, Rotate OpenAI API key |
| 8 | Desktop | Lock screen, Sleep display, Restart Finder, Show date and time |

Each panel has its own selection and scroll state, breadcrumb, COMMAND input,
palette access and Back/Exit handling. Back restores the caller's selection;
Exit leaves the launcher from any submenu. Small menus leave enough detail-panel
space for their effect descriptions. Maintenance previews describe file deletion
and Keychain changes; Desktop previews state which actions take effect on Enter.
The existing tools keep their confirmation prompts and action/output screens.
Selecting a row never runs a tool, locks the screen or rotates a key.

The remaining System choices (Doctor, Debug bundle, Repo folder and
Repo in browser) still invoke their existing handlers. Classic layout remains
the default across the entire System tree. Enable all pilot panels with:

```bash
MQ_MENU_STYLE=mongo mqlaunch system
```

## Processes / Overseer

System choice `3` opens the existing `mqlaunch reap` dispatcher route. With the
pilot enabled, Overseer shows `MQlaunch / System / Processes`, grouped under
Inspect and Control. All four actions remain. Back returns to System without
an extra pause; Exit propagates through the existing child-session protocol.
The legacy `q` + Enter shortcut also goes back in this panel.

Classic mode retains Overseer's ASCII banner, menu and action screens. Selecting
a process-control action opens its existing PID/search workflow. TERM requires
confirmation; KILL escalation requires a separate confirmation if the process
survives. Neither preview nor arrow movement sends a signal. Automated signal
tests replace `kill` with a stub and never terminate a real process.

## Network

System choice `2` opens Network with the breadcrumb
`MQlaunch / System / Network`. Other menu callers use `MQlaunch / Network`.
The existing `mqlaunch net` CLI command still prints its network report.
The existing nine actions are grouped under Status and Tools. Previews describe
network traffic, clipboard writes and ghost actions where applicable; arrows
never start diagnostics. Port scan opens the existing local TCP-listener tool.
Back returns to the caller and Exit uses the existing launcher session protocol.
Network accepts numbered choices, arrows, registered command names and palette;
it does not accept Performance's explicit shell shortcut.

## Dev

Direct `MQ_MENU_STYLE=mongo mqlaunch dev` opens the Dev pilot. The front menu
retains choices `1`–`10` and `a. B2 Atlas Prompt TUI`; `A` + Enter also selects
Atlas. Prompts, Folders and Menus use the same boxed layout with their own
selection and scroll state. Back restores the parent Dev selection; Exit uses
the existing launcher-wide session protocol. The existing handlers still own
editing, backups, repository workflows and service start/stop actions.

Short terminals show a scrollable list so the Atlas choice remains reachable.
Classic layout is still the default, including all Dev submenus. Network,
Themes and Tools reached through Dev/Menus now share the pilot presentation.
Their paths include `MQlaunch / Dev / Menus`; direct entry retains its own path.
Only Performance accepts `!shell`.

| Dev path | Pilot panels |
| --- | --- |
| Prompts | Prompt folder, file listing and backup choices |
| Folders | Project and launcher folders |
| Menus / Network | Existing nine Network choices |
| Menus / Themes | Current theme, five apply choices and reset; `0` still goes Back |
| Menus / Tools | Ten existing tool choices |
| Tools / Document Functions | Nine preview, check, update and delegated-review choices |
| Tools / Skills / Browse | Audit/validation menu and scrollable cached skill inventory |
| Tools / Repos | Summary, diff summary and status |
| Tools / Markdown | Existing lint and confirmed fix workflows |
| Comment scripts | The same Document Functions panel via its existing child-script route |

Each Tools panel remembers its own selection and scroll state. The Skills browser
loads its inventory once, shows cached descriptions in DETAILS, and opens the
selected SKILL.md through the existing reader. No audit, model review, theme
change or Markdown fix runs while moving the selection. Registered commands,
palette, Back and launcher-wide Exit remain available throughout these panels.

HAL Terminal Guide, B2 Atlas, Boot Maker and repository-creation wizards retain
their dedicated application/input flows. This pilot changes the mqlaunch menu
front doors; existing action screens, confirmations and ASCII layouts remain.
ComfyUI start/stop and Excalidraw still use their owning handlers.

## Agent

Direct `MQ_MENU_STYLE=mongo mqlaunch agent`, or Agent from the Main Menu, opens
the Agent panel. Its ten choices keep their keys and handlers, grouped as
ANALYSE, STACK and LOCAL. DETAILS states which actions write to mqobsidian
(Review to brain, Stack health sweep, Stack loop plan, promotions) and that
Environment's Doctor is `mq-agent doctor`, not `mqlaunch doctor`.

| Agent path | Pilot panels |
| --- | --- |
| Repo analysis | Score, signal assessment, repo summary, tool list |
| Review to brain | Review, signal and stack-truth exports to mqobsidian |
| Co-change and memory | Intake, Review submenu, learn promotion |
| Co-change and memory / Review | Review status, promote held proposal, resolve supersede |
| MCP server | Status, tool list, start, stop |
| Environment | mq-agent doctor, mq-agent TUI dashboard |

Each Agent panel remembers its own selection. Prompts for repo, file,
memory_id or learn slug appear after Enter, outside the panel, as before.

## Performance readings

The status row labels the one-minute load explicitly and keeps two decimal
places, for example:

```text
Load (1m): 2.37 · Disk: 36% · Battery: 95%
```

Decimal commas from `uptime` are normalised, so `2,37` remains `2.37` rather
than becoming `237`. A genuine load of `237` remains `237.00`. Missing or
invalid readings show `Unavailable`; percentages are accepted only from 0 to
100, without appending `%` to an unavailable value. The readings are cached
for the displayed menu frame; selection movement does not collect them again.

The pilot clears the underlying normal screen before entering its alternate
screen, so switching submenus does not briefly restore the old ASCII banner.
Returning to Main Menu redraws its normal header. Command output is acknowledged
by its existing handler before the pilot redraws.

## Terminal sizes and fallback

Header, action/detail panels and COMMAND have box borders. Only the selected
action is highlighted; its detail text retains normal styling. Where space permits, short group headings and a blank row separate groups.
Actions within a group remain adjacent. The list box fits the actions
rather than extending empty dividers to the bottom of a tall window.

The detail panel appears at 100 columns. Narrower terminals show a single list
and a compact preview. The action list scrolls when necessary; COMMAND stays at
the bottom. The pilot uses bright white text and borders, neon green selection/COMMAND,
and pale cyan accents to match the classic launcher. Selection remains visible
with `NO_COLOR=1`.

The pilot needs Python 3 with standard-library curses and an interactive terminal
of at least 60 columns and 20 rows. Missing Python, a small initial terminal,
`TERM=dumb`, `MQ_NO_TUI`, redirected input/output, or a renderer failure uses
the classic menu. During resize, input and selection are retained; an extremely
small window shows a resize hint. Esc and typed Back/Exit still work there.

Disable the pilot with `MQ_MENU_STYLE=classic`, or leave `MQ_MENU_STYLE` unset.
Direct commands and JSON retain their existing output.

## Example frame

Text capture generated by the renderer at 100x32, with Doctor selected:

```text
┌─ MQLAUNCH ──────────────────────────────────────────────────────────────────────────────────────┐
│ ●  MQlaunch / System                                                                            │
└─────────────────────────────────────────────────────────────────────────────────────────────────┘
┌─ ACTIONS ───────────────────────────────┬─ DETAILS ─────────────────────────────────────────────┐
│ OBSERVE                                 │ Doctor                                                │
│   1. Performance >                      │                                                       │
│   2. Network >                          │ Check the environment and dependencies                │
│   3. Processes                          │                                                       │
│                                         │ Target: mqlaunch doctor                               │
│ HEALTH                                  │ Safety: read-only                                     │
│ ▸ 4. Doctor                             │                                                       │
│   5. Checks >                           │ Enter to run.                                         │
│   6. Debug bundle                       │                                                       │
│                                         │                                                       │
│ MAINTAIN                                │                                                       │
│   7. Maintenance >                      │                                                       │
│                                         │                                                       │
│ DESKTOP                                 │                                                       │
│   8. Desktop >                          │                                                       │
│                                         │                                                       │
│ OPEN                                    │                                                       │
│   9. Repo folder                        │                                                       │
│   10. Repo in browser                   │                                                       │
└─────────────────────────────────────────┴───────────────────────────────────────────────────────┘


4 / 10 actions
┌─ COMMAND ───────────────────────────────────────────────────────────────────────────────────────┐
│ >                                                                                               │
│ ↑/↓ Select  Enter Run  number / command + Enter                                                 │
│ b Back  x Exit  / Palette  Esc Clear / Back                                                     │
└─────────────────────────────────────────────────────────────────────────────────────────────────┘
```

The selected row is also highlighted in the live terminal. The breadcrumb becomes
`MQlaunch / System / Performance` when opening Performance from System.

## Verification

`bash tests/panel-menu-smoke.sh` exercises the model, geometry and real PTYs.
System actions are stubbed during PTY tests so tests cannot run maintenance,
snapshots or Doctor probes. Existing menu, navigation, performance-output and
headless contract tests remain the guards for the owning handlers.

Changing the default layout remains a separate decision after review of
this pilot.
