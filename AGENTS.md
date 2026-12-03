<!--
mq-template-lineage: superset-v1
Generated from mqobsidian agent-entrypoint templates for macos-scripts.
Do not hand-edit this file directly; edit the mqobsidian templates and regenerate.

Ownership model:
- mqobsidian owns the contract, templates, schemas, and generators.
- this repo owns this committed agent surface once published.

Paths use the portable ${MQ_OBSIDIAN_DIR:-$HOME/mqobsidian} shell fallback.
Regenerate with:
  MQ_OBSIDIAN_DIR=<path-to-mqobsidian> \
    python3 "$MQ_OBSIDIAN_DIR"/scripts/generate-agents-md.py --repo macos-scripts --out AGENTS.md
-->

# AGENTS.md

This repo is part of the MQ stack.

These instructions add MQ memory read-order rules. They do not replace
repo-specific build, test, safety, or release instructions.

## mqobsidian Location

Default local vault path: `$HOME/mqobsidian`. If `MQ_OBSIDIAN_DIR` is set,
prefer that value.

## Read First

For work related to `macos-scripts`:

1. Read `.mq/context/task-pack.md` if it exists and matches the task.
2. Read `.mq/context/repo-card.md` if it exists.
3. Read `.mq/context/integration-map.md` if it exists.
4. Read `${MQ_OBSIDIAN_DIR:-$HOME/mqobsidian}/memory/learn/agent/macos-scripts.md` if it exists.
5. Read `${MQ_OBSIDIAN_DIR:-$HOME/mqobsidian}/systems/macos-scripts/hot.md` if it exists.
6. Read `${MQ_OBSIDIAN_DIR:-$HOME/mqobsidian}/systems/macos-scripts/index.md` if it exists.
7. Read `${MQ_OBSIDIAN_DIR:-$HOME/mqobsidian}/memory/learn/repos/macos-scripts.md` if it exists.
8. Read individual pattern notes only if the compressed notes are insufficient.

Stop reading as soon as the task is grounded.

## Low-Token Rules

- Prefer task packs and agent views over full notes.
- Prefer hot/index over pattern notes.
- Do not scan the whole vault or several pattern notes by default.
- Summarize instead of replaying note bodies.

## Rules

- Do not duplicate logic owned by another MQ repo.
- Prefer JSON contracts over free-text coupling.
- Keep repo boundaries explicit; use `mqobsidian` as memory, not runtime truth.
- Verify current code, tests, contracts, and CLI behavior in this repo.

## Durable Memory

MQ-stack memory lives in `mqobsidian`; use context packs before large docs.

`mqobsidian` is durable memory, not live runtime truth. If the task depends on
current code behavior, tests, contracts, CLI behavior, or runtime state, verify
in this repo before making claims.

## Observation Emission

After evidence-backed work reveals a reusable pattern or finding, emit one observation:

```bash
uv --directory ${MQ_OBSIDIAN_DIR:-$HOME/mqobsidian}/memory run python commands/emit_observation.py \
  --producer codex --repository macos-scripts --workflow task-work --category pattern --confidence 0.70 \
  --title "Short reusable lesson" --observation "What was learned and when to reuse it" \
  --evidence-source codex --evidence-reference "commit, test run, review, or session reference" \
  --evidence-excerpt "Concrete evidence summary" --tag macos-scripts
```

Use `--producer claude` from Claude Code. Prefer `--dry-run` when uncertain.
Do not emit secrets, private paths, raw logs, chain-of-thought, or unevidenced opinions.

## Source Intelligence

If `.codegraph/` exists, use CodeGraph MCP before broad scans:
`codegraph_explore` first; use node/callers/callees/impact as the task requires.
Treat returned source as read; use targeted reads only for missing, stale, or
unsupported detail. Use `mqobsidian` for durable memory and repo boundaries.

## MQ Model Routing

Before a non-trivial change, call `mq_route_inspect`; for cross-repo work also
call `mq_context_pack`. Treat `mq_route_shadow` only as advisory evidence.
Codex or Claude stays authoritative for medium/high-risk work. Verify against
repo code/tests and escalate when the router reports an escalation condition.

## Writing Rules

When creating notes, summaries, or exports:

- separate facts, interpretation, and recommendation
- keep outputs compact; preserve timestamps and provenance when relevant
- prefer links over duplicated prose
- avoid raw dumps

Do not store or copy secrets, tokens, internal hostnames, raw enterprise logs,
or machine-specific private paths.

## MQ Skills

Use `.agents/skills/` (Codex) and `.claude/skills/` (Claude); route by frontmatter
`description`. Common: `mq-writing-plans`, `mq-worktree-safe`, `mq-secrets-public-safe`.

## Codex Governor

Default to Swedish, concise, direct, no hype. Be honest about uncertainty.
Make surgical changes; state assumptions, define success, and verify before done.
Do not invent facts, sources, APIs, or numbers. Ask only before destructive ops.

## Fallback Rule

If `mqobsidian` is missing, stale, or too weak for the task, say so and verify
in the repo. Do not invent continuity.

---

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
