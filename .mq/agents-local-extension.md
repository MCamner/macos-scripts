## Local Extension

Repo-local additions for `macos-scripts`, layered on the canonical MQ contract above.
They add; they do not replace. Source: `.mq/agents-local-extension.md`.
Regenerate with:

```bash
python3 "$MQ_OBSIDIAN_DIR"/scripts/generate-agents-md.py --repo macos-scripts \
  --extension .mq/agents-local-extension.md --out AGENTS.md
```

### MQ Stack Architecture

Whole-stack architecture and the memory loop (this repo owns local shell
launchers / terminal UX) are documented in mqobsidian:

`https://github.com/MCamner/mqobsidian/blob/main/docs/architecture/mq-stack.md`

### Continuous Learning

Durable learning is owned by `mqobsidian`. This repo emits observations; it keeps
no separate learning store.

For corrections, successful patterns, anti-patterns, command scores, and repeated
observations, follow the skill:

`$MQ_OBSIDIAN_DIR/skills-src/mq-continuous-learning/SKILL.md`

Do not store durable learning in this repo unless explicitly required.

### Tests And Gates

Run from the repo root. The Python tests need the packages in
`requirements-dev.txt`:

```bash
python3 -m pytest tests/contracts tests/test_mq_dashboard.py mqlaunch/b2_tui/tests -q
./scripts/check-shell-syntax.sh
./scripts/check-skills.sh
./scripts/check-runtime-authority.sh
./release-check.sh          # full release gate, about 80 seconds
```

`tests/*-smoke.sh` cover individual commands and menus.
