# Automation

Automation scripts and workflow surfaces for `macos-scripts`.

This directory contains higher-level automation that sits above one-off tools.
Some automation is personal and session-oriented, while some is project-oriented and repeatable across repos.

---

## Purpose

The `automation/` layer provides:

* structured automation for common tasks
* repeatable project setup routines
* session boot helpers
* macOS Shortcuts integration
* a place for multi-step scripts that don’t belong in simple tools

It sits between:

* `tools/` → small, reusable utilities
* `terminal/menus/` → interactive entry surfaces
* `mqlaunch` → top-level command launcher

---

## Structure

### `login/`

Personal session boot workflows.

Script:

* `mqlogin.sh`

Via `mqlaunch`:

* `mqlaunch login`

### `shortcuts/`

macOS Shortcuts automation and wrapper commands.

Script:

* `mqshortcuts.sh`

Via `mqlaunch`:

* `mqlaunch shortcuts`

### `workflows/`

Project-oriented automation flows.

Script:

* `project-boot.sh`

Via `mqlaunch`:

* `mqlaunch workflows`

### `follow-up/`

LaunchAgent `se.mq.follow-up` that runs `mq-agent follow-up run` on an
interval. mq-agent owns the follow-up state; this script only installs,
loads and unloads the agent.

Script:

* `follow-up-schedule.sh`

Via `mqlaunch`:

* `mqlaunch follow-up`

### `export-refresh/`

LaunchAgent `se.mq.export-refresh` that runs `mq-agent obsidian exports
refresh --confirm` on an interval, keeping mqobsidian's canonical export bundle
younger than its one-day max age. mqobsidian builds and validates the bundle;
this script only installs, loads and unloads the agent.

Script:

* `export-refresh-schedule.sh`

Via `mqlaunch`:

* `mqlaunch export-refresh`

---

## Usage

Run scripts directly from the repo root:

```bash
bash automation/login/mqlogin.sh
bash automation/shortcuts/mqshortcuts.sh list
bash automation/workflows/project-boot.sh
```

---

## Design Principles

Automation scripts should:

* be idempotent (safe to run multiple times)
* fail gracefully if dependencies are missing
* provide clear output
* avoid hardcoded paths when possible

---

## Relationship to mqlaunch

Automation can be:

* run directly from the terminal
* exposed via `mqlaunch` menus and commands

Current launcher-facing entrypoints include:

* `mqlaunch login`
* `mqlaunch shortcuts`
* `mqlaunch workflows`
* `mqlaunch follow-up`
* `mqlaunch export-refresh`

---

## Planned Workflow Expansions

* `project-check.sh` → validate project health
* `project-sync.sh` → pull, rebase, clean state
* `env-setup.sh` → bootstrap dev environment
* `workspace-reset.sh` → clean + restart session

---

## Summary

* `login` = start your session
* `shortcuts` = automate Shortcuts from the terminal
* `workflows` = automate project flows
* `tools` = build the pieces

Together they form a structured command system rather than a loose script collection.
