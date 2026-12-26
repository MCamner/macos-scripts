---
name: verifier-mq-terminal
description: Verify a macos-scripts terminal change by running it in an isolated tmux session and capturing the screen, instead of rerunning tests. Use when asked to verify that a change to mqlaunch, its menus, the panel layout or Dashboard 2.0 really works, before committing such a change, or when a terminal fix needs before-and-after evidence.
---

# Verify MQ terminal changes

Run the program, drive it to the changed code and capture what the screen
shows. Passing tests are CI's evidence, not this skill's: a filter bug in the
dashboard once passed all 195 Python tests and was found by typing in the filter.

Report only. If something is wrong, say so with the capture. Fix it only when
the task includes fixing.

## Evals

### Should trigger

* "verify that the dashboard change works"
* "does the new System menu row really work?"
* "show me before and after for this terminal fix"

### Should not trigger

* "run the tests" → the commands under Tests And Gates in `AGENTS.md`
* "audit every menu and script" → use `audit-macos-scripts-menus`
* "make this menu look better" → use `terminal-ui-polisher`

## 1. Find the change

```bash
git status -sb
git log --oneline origin/main..HEAD
git diff origin/main --stat      # committed and uncommitted, not untracked
```

The diff decides what to verify. A description that disagrees with it is a
finding. For a change with nothing to run, such as docs or tests only, report
SKIP with the reason and stop.

## 2. Start it in an isolated tmux

Use a private tmux server, so the operator's sessions are never touched. Run
from the repo root:

```bash
t() { command tmux -L mq-verify -f /dev/null "$@"; }

t new-session -d -s app -x 120 -y 40 './bin/mqlaunch dashboard; echo EXIT=$?; sleep 300'
sleep 10
t send-keys -t app 0             # 0 opens Automation
sleep 1
t capture-pane -p -t app         # add -e to see colour codes
```

| Surface | Command | Leave with |
| --- | --- | --- |
| Dashboard 2.0 | `./bin/mqlaunch dashboard` | `q` |
| Classic menu | `./bin/mqlaunch system` | `x` then Enter |
| Panel layout | `MQ_MENU_STYLE=mongo ./bin/mqlaunch system` | `x` then Enter |

`mqlaunch` on `PATH` may point at another checkout. `./bin/mqlaunch` runs this one.

If the agent sandbox blocks the tmux socket, ask for permission to run tmux. If
that is refused, report BLOCKED. Do not fall back to calling functions directly.
Codex's `workspace-write` sandbox blocks it, and `codex exec` cannot ask, so run
this skill from an interactive Codex session.

## 3. Use fixture jobs for the dashboard

Real launchd jobs cover few cases. This script builds a temporary home with
hourly, daily, mixed, long, weekday and invalid schedules, and a fake
`launchctl` that only prints. It never reads or changes real jobs:

```bash
D="$(mktemp -d)"
skills/verifier-mq-terminal/scripts/dashboard-fixture.sh "$D"
t new-session -d -s fixture -x 180 -y 40 \
  "env HOME='$D/home' PATH='$D/bin':\"\$PATH\" PYTHONDONTWRITEBYTECODE=1 \
   /usr/bin/python3 terminal/dashboard/mq_dashboard.py; echo EXIT=\$?; sleep 300"
```

Sources that need the real home show UNAVAILABLE there. That is expected.

For a before-and-after comparison, extract the old version and start its
dashboard with the same environment:

```bash
mkdir "$D/before"
git archive origin/main | tar -x -C "$D/before"
```

## 4. Try to break it

Do at least one probe next to the change, not only the expected path:

* **Size:** `t resize-window -t app -x 80 -y 24`, then 60x20 and 50x15. Columns
  disappear when narrow; check that the details pane still has the value.
* **Filter:** `/`, a text, Enter. Search for a value the table has shortened.
* **Input:** an unknown key, Esc, Ctrl-C, quick repeated arrows.
* **Data:** missing, invalid and very long values.
* **Colour:** agent shells may set `NO_COLOR=1`, and tmux passes it on. Start the
  program with `env -u NO_COLOR` and capture with `-e`. Then run once with
  `NO_COLOR=1`; that capture should have no colour codes.

Moving the selection is safe. Enter can run an action. Never confirm one that
deletes, kills, rotates keys, publishes, sleeps the display or calls a paid API.
Name the paths left untested for that reason.

## 5. Clean up and report

```bash
t kill-server                    # only the mq-verify server started above
git status --short               # must match the state before the run
```

Report in this order:

1. **Verdict**
   * PASS: it ran and did what the diff intends.
   * FAIL: it did not, it broke something else, or the output is ambiguous.
   * BLOCKED: the changed code could not be reached. Say where it stopped.
   * SKIP: there is nothing to run.
2. **Claim:** what the change should do.
3. **Steps:** each action and what the screen showed, with the captured lines
   that prove it. Mark the probes.
4. **Findings:** anything surprising, including older faults, and what was not
   tested.

Say which steps used fixture data. Remove private paths and host names from
captures that go into a pull request.
