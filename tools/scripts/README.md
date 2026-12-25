# Scripts

System utilities, diagnostics, and workflow helpers for **macos-scripts**.

This directory contains **active runtime tools** used by both:

* direct CLI usage
* mqlaunch menus and workflows

---

## 🎯 Purpose

Provide fast, reliable tools for:

* system diagnostics
* observability
* troubleshooting
* workflow support

These scripts are designed to be:

* safe to run
* useful standalone
* easy to integrate into mqlaunch

---

## 📦 Contents

The main tools. See [More scripts](#more-scripts) for the rest.

```text
tools/scripts/
├── doctor.sh                # environment readiness check
├── mission-control.sh       # system overview (cockpit view)
├── overseer.sh              # system/process monitoring (interactive menu)
├── network-ghost.sh         # network diagnostics
├── port-scan.sh             # local TCP port listener scan
├── vault-scan.sh            # scan for secrets / config issues
├── system-check.sh          # basic system validation
├── create-debug-bundle.sh   # generate debug snapshot
├── document-functions.sh    # add comments above shell functions
├── brew-check.sh            # Homebrew health dashboard
├── cleanup.sh               # macOS cleanup (trash, downloads, caches)
├── focus.sh                 # Pomodoro focus timer with notifications
├── env-snap.sh              # environment snapshots (PATH, env, git, disk)
├── blackout.sh              # experimental focus / screen effect tool
├── test-*.sh                # test scripts
├── netpulse.sh              # network latency + WiFi diagnostic
└── README.md
```

---

## 🏷 Status

| Script | Category | Status | Description |
| ------- | -------- | -------- | ------------ |
| `doctor.sh` | Diagnostics | 🟢 Stable | Environment readiness check |
| `mission-control.sh` | Observability | 🟢 Stable | System overview |
| `overseer.sh` | Monitoring | 🟡 Beta | Process monitor |
| `network-ghost.sh` | Network | 🟢 Stable | Network diagnostics |
| `port-scan.sh` | Network | 🟢 Stable | Local TCP port listener scan |
| `vault-scan.sh` | Security | 🟢 Stable | Scan for secrets / config issues |
| `system-check.sh` | Diagnostics | 🟢 Stable | Basic system validation |
| `create-debug-bundle.sh` | Support | 🟢 Stable | Generate debug snapshot |
| `document-functions.sh` | Maintenance | 🟡 Beta | Add function comments |
| `brew-check.sh` | Maintenance | 🟢 Stable | Homebrew health dashboard |
| `cleanup.sh` | Maintenance | 🟢 Stable | macOS cleanup |
| `focus.sh` | Productivity | 🟢 Stable | Pomodoro focus timer |
| `env-snap.sh` | Observability | 🟡 Beta | Environment snapshots |
| `netpulse.sh` | Observability | 🟡 Beta | Network latency + WiFi diagnostic |
| `blackout.sh` | UX / Experimental | 🔴 Experimental | Focus effect tool |
| `test-*.sh` | Testing | 🟢 Stable | Test and validation scripts |

### More scripts

These are not rated in the table above. "Used by" names what starts the script.

#### Commands

| Script | Used by | Description |
| --- | --- | --- |
| `ask.sh` | `mqlaunch ask` | Answer a question about the repo with OpenAI |
| `auth.sh` | `mqlaunch auth` | Compare Keychain and process credentials, or test OpenAI access |
| `chat.sh` | `mqlaunch chat` | AI chat with memory of the conversation |
| `comfyui.sh` | `mqlaunch comfyui` | Start, stop and check ComfyUI on the MQ-AI drive |
| `excalidraw.sh` | `mqlaunch excalidraw` | Start the local Excalidraw frontend and AI proxy, then open it |
| `fix.sh` | `mqlaunch fix` | Get shell commands for an error or task from OpenAI |
| `hal-terminal-guide.sh` | `mqlaunch apps` | HAL terminal guide |
| `markdownlint.sh` | `mqlaunch markdownlint` | Lint Markdown in the current repo |
| `mq-repos.py` | `mqlaunch repos` | Inspect the local MQ repositories |
| `mq-skills.py` | `mqlaunch skills` | Audit, validate, browse and scaffold MQ skills |
| `next.sh` | `mqlaunch next` | Show the single next action |
| `ollama-document-review.py` | `mqlaunch ollama-review` | Suggest comment and docstring improvements with a local model; changes no files |
| `pulse.sh` | `mqlaunch pulse` | Read-only operator cockpit |
| `scan.sh` | `mqlaunch scan` | CPU and memory scan |

#### Menu actions and helpers

| Script | Used by | Description |
| --- | --- | --- |
| `git-restore-to-base.sh` | Git menu, `gitlaunch` | Return the checkout to the base branch after a PR-branch push |
| `mq-palette-preview.py` | `mqlaunch palette` | Render the palette preview; runs no commands |
| `rotate-openai-key.sh` | System menu, Maintenance | Replace the OpenAI key in Keychain, with verification and rollback |
| `start-vscode-mq.sh` | Main menu, `v` | Start VS Code with the OpenAI key from Keychain |

#### Setup and maintenance

| Script | Used by | Description |
| --- | --- | --- |
| `generate-help-list.py` | Run directly | Write the `mqlaunch help` list from the command registry; `--check` only compares |
| `generate-wiki-command-ref.sh` | `release.sh --publish-wiki` | Generate the wiki Command-Reference page |
| `install-godmode.sh` | Run directly | Install the shared `/godmode` prompt for Codex and Claude |
| `inventory-command-surfaces.py` | `scripts/check-runtime-authority.sh` | List how each menu action reaches a command |
| `validate-command-registry.py` | `tests/command-registry-smoke.sh` | Check the command registry against the dispatcher |

#### Checks

| Script | Used by | Description |
| --- | --- | --- |
| `install-smoke.sh` | Tools menu | Check that the `mqlaunch` installation is in place |
| `lint.sh` | `test-all.sh`, CI | ShellCheck gate |
| `normalize-performance-screen.py` | `tests/performance-screens-golden-smoke.sh` | Mask changing values in Performance screens |
| `shellcheck-report.sh` | Run directly | Show what a stricter ShellCheck level would report |

#### Not wired to a command or menu

| Script | Used by | Description |
| --- | --- | --- |
| `b2tui.py` | Run directly | Standalone B2 prompt interface; `mqlaunch b2tui` runs `mqlaunch/b2_tui` instead |
| `mq-mcp-review.py` | Run directly | Send selected scripts through the mq-mcp review engine; changes no files |
| `mq-prompt-preview.sh` | Run directly | Preview a terminal prompt header |
| `watch.sh` | Run directly | Refresh `scan.sh` continuously |

---

### Legend

* 🟢 **Stable** — safe to use, core functionality
* 🟡 **Beta** — works, but evolving
* 🔴 **Experimental** — unstable or exploratory

---

💡 Tip:
Stable tools are safe entry points.
Experimental tools are for exploration.

## 🚀 Usage

Run any script from repo root:

```bash
bash tools/scripts/SCRIPT_NAME.sh
```

Examples:

```bash
bash tools/scripts/doctor.sh
bash tools/scripts/mission-control.sh
bash tools/scripts/network-ghost.sh
```

### Command Cheat Sheet

```bash
# Check that the documentation helper has valid bash syntax
bash -n tools/scripts/document-functions.sh

# Preview which function comments would be added to one script
tools/scripts/document-functions.sh tools/scripts/scan.sh

# Flag generic function comments that should be rewritten by a human
tools/scripts/document-functions.sh --quality --check tools/scripts/scan.sh

# Replace old generated comments that only repeat function names
tools/scripts/document-functions.sh --rewrite-weak --write tools/scripts/scan.sh

# Add missing function comments to one script
tools/scripts/document-functions.sh --write tools/scripts/scan.sh

# Preview missing function comments for all scripts in this directory
tools/scripts/document-functions.sh tools/scripts

# Add missing function comments for all scripts in this directory
tools/scripts/document-functions.sh --write tools/scripts
```

`document-functions.sh` preserves existing comments. It only adds a generated
comment when a shell function has no comment directly above it.
Use `--quality` to catch comments that are present but too generic, such as
comments that simply repeat a function name.
Use `--rewrite-weak` for the known generated patterns that can be upgraded
mechanically.

---

## 🚦 Start here

These are the primary entry-point tools for this directory:

If you're new to `tools/scripts/`, start with these:

### 1. `doctor.sh`

Best first step.

Use it to:

* verify your environment
* detect missing tools
* check repo readiness

```bash
bash tools/scripts/doctor.sh
```

---

### 2. `mission-control.sh`

Best overview tool.

Use it to:

* get a live system snapshot
* review CPU, memory, disk, network, battery, and git status

```bash
bash tools/scripts/mission-control.sh
```

---

### 3. `network-ghost.sh`

Best for connectivity checks.

Use it to:

* inspect network basics
* troubleshoot IP, gateway, and connectivity issues

```bash
bash tools/scripts/network-ghost.sh
```

---

### 4. `vault-scan.sh`

Best before sharing or committing.

Use it to:

* detect sensitive files or risky config patterns
* reduce the chance of leaking secrets

```bash
bash tools/scripts/vault-scan.sh
```

---

### 5. `create-debug-bundle.sh`

Best when something is broken.

Use it to:

* capture a troubleshooting snapshot
* gather useful system and environment context

---

## 🧠 Key Tools

### 🩺 doctor

Checks environment readiness.

* validates tools (git, brew, etc.)
* checks repo state
* highlights issues with fixes

---

### 🖥 mission-control

Live system overview.

* CPU / memory / disk
* network / IP
* battery
* git status
* top processes

---

### 👁 overseer

Process and system monitoring.

* tracks resource usage
* helps identify bottlenecks

---

### 🌐 network-ghost

Network diagnostics tool.

* IP / gateway
* connectivity insights

---

### 🔐 vault-scan

Security-oriented scan.

* detects sensitive files / config issues
* useful before commits or sharing

---

### 📦 create-debug-bundle

Creates a snapshot for troubleshooting.

* system state
* logs / environment info

---

## 🧪 Tests

Scripts prefixed with `test-` are used for:

* validating mqlaunch flows
* smoke testing tools

Run all tests:

```bash
bash tools/scripts/test-all.sh
```

---

## ⚠️ Notes

* These scripts are part of the **active toolchain**
* Deprecated or one-off scripts are moved to:

```text
tools/legacy/
```

* CLI-style tools live in:

```text
tools/cli/
```

---

## 🔗 How it fits

* `tools/scripts/` → core runtime tools
* `tools/cli/` → user-facing commands
* `terminal/` → mqlaunch UI
* `automation/` → workflows

👉 Scripts power the system — mqlaunch exposes them.

---

## ⚡ Philosophy

* fast > complex
* observable > opaque
* reusable > one-off
* terminal-first

---

💡 Tip:
If a script is useful more than once, it belongs here.
