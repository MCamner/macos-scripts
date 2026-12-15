# DESIGN.md — MQ terminal surface

How mqlaunch, its menus, dashboards and tool scripts look in the terminal. Read this
before changing ANSI colours, box drawing, menus, prompts, spinners or status output.

`AGENTS.md` says how to build. This file says how it should look.

- **Source of truth:** `ui/terminal-ui/mq-ui.sh` (colours, surfaces, messages) and
  `terminal/themes/mq-theme-manager.sh` (themes). When this file and the code disagree,
  the code wins and this file gets fixed in the same change.
- **Sibling surface:** McAmner Journal has its own `DESIGN.md` for the web. §2 maps the
  shared roles.

---

## 1. Visual Theme & Atmosphere

A system console for thinking. Terminal dashboard, field notebook, sparse and durable.

- The terminal is the interface: no fake windows, no full-screen art.
- Dense, scannable, high contrast. Structure comes from frames and rules, not cards.
- The frame carries state: a border can tell you something before you read a row.
- No decoration for its own sake. Atmosphere is earned by content.

It should **not** feel like: a rainbow of ad-hoc colours, a different style per script,
or a decorative retro/cyberpunk skin with no structure behind it.

---

## 2. Color Palette & Roles

Defaults in `mq-ui.sh`, overridable per theme:

| Role | Variable | Default | Use |
| --- | --- | --- | --- |
| Title | `C_TITLE` / `MQ_COLOR_TITLE` | `1;33` bold yellow | Menu titles, prompt label |
| OK | `C_OK` / `MQ_COLOR_OK` | `0;32` green | `ui_ok`, PASS |
| Warn | `C_WARN` / `MQ_COLOR_WARN` | `0;33` yellow | `ui_warn`, WARN, INCOMPLETE |
| Error | `C_ERR` / `MQ_COLOR_ERR` | `0;31` red | `ui_err` (stderr), FAIL |
| Info | `C_INFO` / `MQ_COLOR_INFO` | `0;34` blue | `ui_info` |
| Panel | `C_PANEL` / `MQ_COLOR_PANEL` | `97` + `38;2;255;255;255` | Box frame |
| White | `C_WHITE` / `MQ_COLOR_WHITE` | same as panel | Banners (READY) |
| Bold | `C_BOLD` | `1` | Emphasis |

- White is spelled as `97` followed by truecolor `38;2;255;255;255`. `0;37` renders grey
  and is not white. Do not reintroduce it.
- Themes (`~/.mq-theme`, written by `mq-theme-manager.sh`): `classic` (default feel),
  `green`, `amber`, `ice`, `synth`. A theme changes values, never roles.
- Colour is off when stdout is not a tty or `NO_COLOR` is set. The guard lives in
  `mq-ui.sh` only (`MQ_DASHBOARD_FORCE_COLOR=1` for captured dashboards).

### Shared roles with the journal

| Role | Web | Terminal |
| --- | --- | --- |
| Accent / title | orange `#e57b4f` | `C_TITLE` |
| Positive / active | green `#59a14f` | `C_OK` |
| Frame | orange `--line` | `C_PANEL`, tinted by health |
| Secondary text | `--muted` | default foreground |

---

## 3. Typography Rules

- The user's terminal font. Never assume a specific one.
- Box drawing, two sets:
  - Light single line `┌ ─ ┐ │ └ ┘` for menu panels (everything drawn by `surface_*`).
  - Double line `╔ ═ ╗ ║ ╚ ╝` for banners and headers in the dashboard, REPL and login screens.
- Separators: a full-width `─` rule.
- Spinner: braille frames `⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏`, the same set `rich` uses in mq-agent.
- Width comes from `surface_terminal_width`. Padding uses `surface_visible_len`, so
  escape codes and multibyte glyphs never break alignment.

---

## 4. Component Stylings

| Component | Function | Shape |
| --- | --- | --- |
| Panel | `surface_panel_header` → `surface_row`… → `surface_bottom` | `┌─ Title ──┐` / `│ row │` / `└──┘` |
| Context row | inside `surface_panel_header` | `Host: … User: … Mode: … Git: …` (skipped under the dashboard header) |
| Split row | `surface_split_row` | Two columns inside one panel |
| Prompt block | see `.claude/templates/submenu-prompt-separator.sh` | `─` rule, `LABEL >` label in `C_TITLE`, `─` rule; input sits between the rules |
| Messages | `ui_ok` / `ui_warn` / `ui_err` / `ui_info` | One line, one colour; errors go to stderr |
| Progress | `ui_spinner "Label" cmd…` | Braille spinner for anything that shells out to gh, ollama or tests |

**Health tint:** the panel frame takes `C_ERR` on FAIL and `C_WARN` on WARN or INCOMPLETE
from the last fresh Pulse run (`MQ_HEALTH_MAX_AGE`, default 3600 s). PASS, a stale run or
`MQ_PANEL_HEALTH_TINT=0` leaves the theme's panel colour. Health Check is a result
panel: its frame uses its own observed failure state, with the theme panel
colour when all ten local checks pass.

---

## 5. Layout Principles

- One panel per screen: clear, header, rows, bottom, blank line, prompt block.
- Numbered options; `b`/`B` goes back. An invalid choice gets `ui_err` + `pause_enter`.
- Tools, System, Dev and Agent mark links to mqlaunch submenu panels with a
  trailing `>`; ordinary actions retain their labels and keys.
- Submenu titles show their canonical menu path, e.g. `MQlaunch / Dev / Prompts`.
  Titles stay stable when a menu is opened through a shortcut. Main Menu and
  the ASCII header retain their own titles.
- Panel functions end with `printf '\n'`, not a separator. The prompt block draws its own rules.
- Prompts offer only supported input. `read_menu_choice` and `read_main_choice`
  default to `option or shown key`; command, palette and shell hints are explicit
  arguments on screens that implement them. Back/quit keys stay visible in the panel.
- Interactive menus remember the last visible action key separately per panel
  during the current process. Its dot becomes a theme-accent `▸`, preserving
  column widths. Back, Exit and invalid input retain the previous selection;
  piped output and ASCII artwork stay unchanged.
- The command palette previews registry metadata only; it never invokes a
  selected handler before Enter. Wide terminals show a side preview; Ctrl-/
  toggles it, with a hidden lower preview on narrow terminals.
- Completed System checks and Dev/Tools actions use `ui_run_with_result` for a
  result card with exit code, measured monotonic time and next step. It preserves
  failures, skips cards for Back/Exit and leaves CLI/JSON output unchanged.
- Submenus end with a blank row and `surface_menu_navigation`: `b. Back` returns
  one level; `x. Exit mqlaunch` exits the whole launcher, including child menus.
  Status and command hints appear above this footer. Main Menu keeps its layout.
- Submenus buffer their panel rows until `surface_bottom`. Section headings are
  English and use `C_TITLE`. `surface_menu_section` headings appear when the actual
  panel, current header and prompt fit the terminal height. Wrapped rows count too.
- If space remains, optional decorative gaps also appear. Otherwise headings and
  then optional gaps are omitted together; all actions, context/warnings and the
  selected `surface_row` gaps remain. Header and prompt spacing still compact on
  low screens. Main Menu keeps its existing section behaviour and colours.

---

## 6. Depth & Elevation

Flat.

- No fills and no background colours. Hierarchy is frame → title colour → body text.
- The only depth cue is the health tint on the frame (§4).

---

## 7. Do's and Don'ts

### Do

- Use the `C_*` variables. Add a role before you add a colour.
- Source `mq-ui.sh` in every shell surface and use `ui_*` and `surface_*`.
- Keep indexes dense; one line per item where possible.
- Let state show in the frame (health tint) before it shows in text.
- Honour `NO_COLOR` and non-tty output (it already works if you go through `mq-ui.sh`).
- Wrap calls that take noticeable time (gh, ollama, test runs) in `ui_spinner`.

### Don't

- Don't define colours locally in a script (`RED='\033[0;31m'`, `NC=…`). That bypasses
  themes, `NO_COLOR` and the tty guard.
- Don't use `0;37` for white.
- Don't mix the two box sets inside one panel, and don't add a third (rounded `╭╮`, heavy `┏┓`).
- Don't hard-code a terminal width; use `surface_terminal_width`.

---

## 8. Responsive Behavior

- Panels follow the terminal width at draw time.
- Rows are padded to the visible width by `surface_pad`. `surface_row` wraps overflow
  without discarding text; a split row stacks its cells when either exceeds its column.
  Wrapped text drops inline ANSI styling so escape sequences cannot be split. Keep
  action labels short to preserve two columns at 60 columns.
- Standalone ASCII banners remain intact. Their colour aliases use the shared `C_*`
  roles, including the theme and `NO_COLOR` guard.
- The shared legacy header keeps its ghost figure and follows the panel width.

---

## 9. Agent Prompt Guide

### Quick reference

`┌─ Title ─┐` panels in bright white, title bold yellow, ok green, warn yellow, err red,
info blue, braille spinner, `LABEL >` label prompt between two `─` rules.

### Prompts

- "Build an mqlaunch submenu for X. Source mq-ui.sh, use surface_panel_header/surface_row/
  surface_bottom and the prompt block from §4. No local colour variables."
- "Review this diff against DESIGN.md §7 and list every violation with file:line."
