#!/usr/bin/env bash
# Pulse state collectors — memory, Git/GitHub, quality.
#
# Split from collectors.sh along the line the roadmap's PR sequence draws: the
# core three describe what the machine and the repos *are*, these three describe
# what is *going on* — what memory knows, what is in flight on GitHub, and
# whether the repo's own gates still hold.
#
# The rule is the same one, and it is the whole design: a collector reports what
# its owner actually knows. It never fills a gap with a conclusion of its own.
# That is why the review queue is read from its JSON rather than parsed out of
# a screen, and why QUALITY runs the real gates rather than counting green
# tests — "some checks passed" is a verdict this repo would be inventing.

# shellcheck source=/dev/null
source "${BASH_SOURCE[0]%/*}/collectors.sh"

# GitHub answers in about 800 ms per call, measured. The budget is ten times
# that: enough for a bad connection, short enough that an operator on a plane
# gets the local half of the run without wondering whether it hung.
PULSE_GH_TIMEOUT="${PULSE_GH_TIMEOUT:-8}"

# Runs mq-agent with the same invocation the agent bridge uses.
#
# Prints nothing and returns non-zero when mq-agent is not installed, so each
# caller can report the gap in its own area rather than sharing one message.
pulse_agent_json() {
  local agent_home="${MQ_AGENT_BIN:-$HOME/mq-agent}"
  [[ -d "$agent_home" ]] || return 1
  pulse_run_bounded "$PULSE_STACK_TIMEOUT" \
    env -u VIRTUAL_ENV UV_NO_CONFIG=1 \
    uv --project "$agent_home" run mq-agent "$@" 2>/dev/null
}

# Runs one mq-agent read in the background and writes what happened to a file,
# in the same three-part format as pulse_gh_probe, so pulse_gh_probe_read turns
# it back into a status, a duration and a body. Like the other probes it runs in
# a subshell and must not touch PULSE_ITEMS.
pulse_agent_probe() {
  local out="$1"
  shift

  local started ended output read_status=0
  started="$(pulse_now_ms)"
  output="$(pulse_agent_json "$@")" || read_status=$?
  ended="$(pulse_now_ms)"

  {
    printf '%s\n' "$read_status"
    printf '%s\n' "$((ended - started))"
    printf '%s' "$output"
  } > "$out"
}

# MEMORY — what mq-agent reports about semantic memory and stack truth.
#
# Three readings, each published by its owner as JSON:
#
#   mq-agent memory status --json          semantic store, vector store, repo-signal
#   mq-agent memory review-status --json   held/review queues (mqobsidian.memory-status.v1)
#   mq-agent stack cockpit --json          brain_export.status — stack-truth freshness
#
# The review queue is read only through `--json`. Before it existed the queue was
# left out rather than parsed off the human screen, which would have made that
# layout a contract this repo depends on.
#
# The three reads run concurrently and are emitted in list order. Each is its
# own mq-agent process, and mq-agent spends ~430 ms starting before it does any
# work, so serially the area paid that three times. Concurrent `uv run` against
# the same, already synced project was checked before this changed: uv locks the
# environment while it syncs. The stack collector still runs before this one, in
# the same lane.
pulse_collect_memory() {
  local agent_work
  agent_work="$(mktemp -d)"
  pulse_agent_probe "$agent_work/memory" memory status "$BASE_DIR" --json &
  pulse_agent_probe "$agent_work/review" memory review-status --json &
  pulse_agent_probe "$agent_work/truth" stack cockpit --json &
  # The probes report through their files, as in the Git collector.
  wait 2>/dev/null || true

  local document read_status memory_ms review review_status review_ms
  local cockpit truth_status truth_ms
  pulse_gh_probe_read "$agent_work/memory"
  document="$PULSE_GH_BODY" read_status="$PULSE_GH_STATUS" memory_ms="$PULSE_GH_MS"
  pulse_gh_probe_read "$agent_work/review"
  review="$PULSE_GH_BODY" review_status="$PULSE_GH_STATUS" review_ms="$PULSE_GH_MS"
  pulse_gh_probe_read "$agent_work/truth"
  cockpit="$PULSE_GH_BODY" truth_status="$PULSE_GH_STATUS" truth_ms="$PULSE_GH_MS"
  rm -rf "$agent_work"

  # The status is captured rather than swallowed by `if !`, so that a spent
  # budget can be named as one. mq-agent that is not installed returns 1 and
  # keeps the fallback wording.
  if [[ $read_status -ne 0 || -z "$document" ]]; then
    pulse_item_add memory memory UNAVAILABLE "Semantic memory" \
      "$(pulse_gap_reason "$read_status" "mq-agent did not report memory status" \
         "$PULSE_STACK_TIMEOUT")" \
      next_command="mqlaunch srm inspect" \
      duration_ms="$memory_ms"
  else
    local parsed
    parsed="$(printf '%s' "$document" | python3 -c '
import json, sys

try:
    doc = json.load(sys.stdin)
except json.JSONDecodeError:
    print("PARSE")
    raise SystemExit(0)

state = doc.get("status")
store = doc.get("vector_store_id") or ""
# The owner publishes the word. Anything other than the one word it uses for
# working is reported as it came, not translated into a verdict here.
status = {"ready": "PASS", "skipped": "SKIPPED"}.get(state, "UNAVAILABLE" if not state else "WARN")
summary = f"semantic store {state}" if state else "semantic store state not reported"
if state == "skipped":
    summary = "cloud check skipped (local provider)"
if state != "skipped" and not doc.get("repo_signal_available", True):
    summary += ", repo-signal unavailable"
    if status == "PASS":
        status = "WARN"
print(status)
print(summary)
print(store)
')"
    if [[ "$parsed" == PARSE* ]]; then
      pulse_item_add memory memory UNAVAILABLE "Semantic memory" \
        "memory status output was not readable" \
        next_command="mqlaunch srm inspect" \
        duration_ms="$memory_ms"
    else
      local mem_status summary store
      {
        read -r mem_status || true
        read -r summary || true
        read -r store || true
      } <<< "$parsed"
      local -a extra=(duration_ms="$memory_ms")
      # The vector store id is the source, which the roadmap asks for where it
      # is already exposed. It is evidence rather than summary: an operator
      # scanning the screen wants the state, not a 32-character id.
      [[ -n "$store" ]] && extra+=(evidence="vector store $store")
      [[ "$mem_status" != "PASS" && "$mem_status" != "SKIPPED" ]] && extra+=(next_command="mqlaunch srm inspect")
      pulse_item_add memory memory "$mem_status" "Semantic memory" "$summary" "${extra[@]}"
    fi
  fi

  pulse_collect_review_queue "$review" "$review_status" "$review_ms"

  # Stack truth freshness, from the cockpit's brain_export block.
  if [[ $truth_status -ne 0 || -z "$cockpit" ]]; then
    pulse_item_add memory memory UNAVAILABLE "Stack truth" \
      "$(pulse_gap_reason "$truth_status" "mq-agent did not report stack-truth freshness" \
         "$PULSE_STACK_TIMEOUT")" \
      next_command="mqlaunch stack cockpit" \
      duration_ms="$truth_ms"
    return 0
  fi

  local truth
  truth="$(printf '%s' "$cockpit" | python3 -c '
import json, sys

try:
    doc = json.load(sys.stdin)
except json.JSONDecodeError:
    print("PARSE")
    raise SystemExit(0)

export = doc.get("brain_export") or {}
state = export.get("status")
age = export.get("age_days")
if not state:
    print("UNAVAILABLE")
    print("stack-truth freshness not reported")
    raise SystemExit(0)

# "fresh" is the owners word for fine. Every other word it may use is a reason
# to look, and the age it published says how much of one.
status = "PASS" if state == "fresh" else "WARN"
suffix = ""
if isinstance(age, int):
    suffix = ", 1 day old" if age == 1 else f", {age} days old"
print(status)
print(f"stack truth {state}{suffix}")
')"

  if [[ "$truth" == PARSE* ]]; then
    pulse_item_add memory memory UNAVAILABLE "Stack truth" \
      "cockpit output was not readable" \
      next_command="mqlaunch stack cockpit" \
      duration_ms="$truth_ms"
    return 0
  fi

  local truth_summary
  {
    read -r truth_status || true
    read -r truth_summary || true
  } <<< "$truth"

  local -a truth_extra=(duration_ms="$truth_ms")
  [[ "$truth_status" != "PASS" ]] && truth_extra+=(next_command="mqlaunch stack truth-export")
  pulse_item_add memory memory "$truth_status" "Stack truth" "$truth_summary" "${truth_extra[@]}"
}

# The held/review queues, as mqobsidian counts them and mq-agent forwards them.
#
# mq-agent exits 1 when mqobsidian fails but still prints one JSON document, so
# the output is read whatever the exit status; only an empty answer is a gap by
# status. The delegate's error text is not shown: it can name a local path.
#
# Takes the probe's body, exit status and duration; pulse_collect_memory runs
# the read alongside the other two.
pulse_collect_review_queue() {
  local document="$1" read_status="$2" duration="$3"
  if [[ -z "$document" ]]; then
    pulse_item_add memory memory UNAVAILABLE "Review queue" \
      "$(pulse_gap_reason "$read_status" "mq-agent did not report the review queue" \
         "$PULSE_STACK_TIMEOUT")" \
      next_command="mqlaunch memory review-status" \
      duration_ms="$duration"
    return 0
  fi

  local parsed
  parsed="$(printf '%s' "$document" | python3 -c '
import json, sys

try:
    doc = json.load(sys.stdin)
except json.JSONDecodeError:
    print("UNAVAILABLE")
    print("review-status output was not readable")
    raise SystemExit(0)

status = doc.get("status") if isinstance(doc, dict) else None
if not isinstance(status, dict) or not doc.get("ok"):
    print("UNAVAILABLE")
    print("mqobsidian did not report the review queue")
    raise SystemExit(0)
schema = status.get("schema")
if schema != "mqobsidian.memory-status.v1":
    print("UNAVAILABLE")
    print(f"review queue schema not understood: {schema}")
    raise SystemExit(0)

held = status.get("held") or {}
total = held.get("total")
if not isinstance(total, int):
    print("UNAVAILABLE")
    print("review queue size not reported")
elif total == 0:
    print("PASS")
    print("review queue empty")
else:
    queues = ", ".join(f"{k} {held[k]}" for k in
                       ("conflicting", "risky", "superseding", "promotion-review")
                       if isinstance(held.get(k), int) and held[k] > 0)
    print("WARN")
    print(f"{total} held for review" + (f" ({queues})" if queues else ""))
')"

  local queue_status queue_summary
  {
    read -r queue_status || true
    read -r queue_summary || true
  } <<< "$parsed"
  local -a extra=(duration_ms="$duration")
  [[ "$queue_status" != "PASS" ]] && extra+=(next_command="mqlaunch memory review-status")
  pulse_item_add memory memory "$queue_status" "Review queue" "$queue_summary" "${extra[@]}"
}

# GIT / GITHUB — what is in flight for the repo mqlaunch is running from.
#
# Two halves, and the split matters. The local half — a dirty worktree, commits
# that are not pushed — is git in this checkout and always runs. The GitHub half
# needs the network and the `gh` credential, so it is skippable and reports
# UNAVAILABLE rather than silence when `gh` is missing or refuses.
#
# Read-only throughout: `git status`, `git rev-list`, `gh pr list`, `gh run
# list`. No push, no merge, no checkout, no branch mutation, and nothing that
# writes to the repo at all.
# Runs one bounded `gh` read in the background and writes what happened to a
# file: exit status on line 1, duration in ms on line 2, and the answer from
# line 3 on.
#
# It runs in a subshell, so like pulse_quality_probe it must not touch
# PULSE_ITEMS — an array appended to in a child is lost when the child exits,
# and a collector that quietly dropped its findings is the failure this contract
# is about. The parent turns the file into items.
#
# The body starts on line 3 rather than being a separate file because `gh --json`
# answers with one line of JSON, and a two-file format would have to keep the
# pair consistent for no gain. The reader below rejoins everything past line 2,
# so a multi-line answer survives anyway.
pulse_gh_probe() {
  local out="$1"
  shift

  local started ended output read_status=0
  started="$(pulse_now_ms)"
  output="$(pulse_run_bounded "$PULSE_GH_TIMEOUT" "$@" 2>/dev/null)" || read_status=$?
  ended="$(pulse_now_ms)"

  {
    printf '%s\n' "$read_status"
    printf '%s\n' "$((ended - started))"
    printf '%s' "$output"
  } > "$out"
}

# Reads one probe file into PULSE_GH_STATUS, PULSE_GH_MS and PULSE_GH_BODY.
#
# Through globals rather than stdout because the body is JSON and the status is
# a number: returning both from one function would mean encoding them together
# and splitting them again at every call site.
#
# A file that is not there is status 0 with an empty body, which is what the
# caller already treats as "GitHub did not answer" — the probe not having run is
# not a different fact from it having answered nothing.
pulse_gh_probe_read() {
  local file="$1"

  PULSE_GH_STATUS=0
  PULSE_GH_MS=0
  PULSE_GH_BODY=""

  [[ -s "$file" ]] || return 0

  local line_no=0 line
  while IFS= read -r line || [[ -n "$line" ]]; do
    line_no=$((line_no + 1))
    case "$line_no" in
      1) PULSE_GH_STATUS="$line" ;;
      2) PULSE_GH_MS="$line" ;;
      # The newline is put back. `gh --json` answers on one line today, so
      # joining without a separator happened to work — and would have merged two
      # tokens into one the day it wrapped, turning valid JSON into a number
      # nobody wrote. Rejoining correctly costs one branch.
      3) PULSE_GH_BODY="$line" ;;
      *) PULSE_GH_BODY+=$'\n'"$line" ;;
    esac
  done < "$file"
}

# Adds pulse items for the worktree, unpushed commits and GitHub, and says
# UNAVAILABLE outside a repository rather than "clean".
pulse_collect_git() {
  local skip_network="${1:-0}"
  local started ended
  started="$(pulse_now_ms)"

  # Ask whether this is a repository before reading anything out of it.
  #
  # Without this, `git status --short` fails, its output is empty, and empty is
  # indistinguishable from a clean tree — so a directory that is not a
  # repository at all reported "Worktree: clean". That is the failure mode this
  # whole contract exists to prevent, arrived at through a silent error rather
  # than a wrong reading. The branch lookup fails the same way, and an empty
  # branch name passed to `gh run list --branch ''` answers about the whole
  # repository, which is worse than answering nothing.
  if ! git -C "$BASE_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    pulse_item_add git git UNAVAILABLE "Worktree" \
      "not a git repository" evidence="$BASE_DIR"
    return 0
  fi

  # The repositories collector walks the MQ repos and sees this checkout among
  # them; this one reads the same worktree from the other end. Both label the
  # observation `worktree:<repo>` so the attention list raises one dirty tree
  # once instead of twice.
  # Parameter expansion, not `basename`: one less external command on a path
  # that already reports what it cannot reach, and the collector should not be
  # the thing that fails when PATH is thin.
  local repo_name="${BASE_DIR%/}"
  repo_name="${repo_name##*/}"

  local changes modified untracked
  # `|| true` for the same reason as everywhere else in these collectors: an
  # assignment from a failing command ends the run under `set -e`. The guard
  # above catches the common cause, but a repository can fail `git status` for
  # reasons of its own — a broken index, a lock — and that is a reading this
  # collector should report, not a crash it should take.
  changes="$(git -C "$BASE_DIR" status --short 2>/dev/null || true)"
  if [[ -z "$changes" ]]; then
    pulse_item_add git git PASS "Worktree" "clean"
  else
    modified="$(printf '%s\n' "$changes" | grep -cv '^??' || true)"
    untracked="$(printf '%s\n' "$changes" | grep -c '^??' || true)"
    pulse_item_add git git WARN "Worktree" \
      "$modified modified, $untracked untracked" \
      next_command="mqlaunch git" \
      dedupe_key="worktree:$repo_name"
  fi

  local ahead
  ahead="$(git -C "$BASE_DIR" rev-list --count '@{u}..HEAD' 2>/dev/null || printf '')"
  if [[ -z "$ahead" ]]; then
    # No upstream is a normal state for a fresh branch, not a failure — and not
    # something to report as healthy either.
    pulse_item_add git git UNAVAILABLE "Unpushed commits" \
      "this branch has no upstream" \
      next_command="mqlaunch git"
  elif [[ "$ahead" -gt 0 ]]; then
    pulse_item_add git git WARN "Unpushed commits" \
      "$ahead ahead of upstream" \
      next_command="mqlaunch git"
  else
    pulse_item_add git git PASS "Unpushed commits" "none"
  fi

  if [[ "$skip_network" -eq 1 ]]; then
    pulse_item_add git git SKIPPED "GitHub" "skipped by --no-network"
    return 0
  fi

  if ! command -v gh >/dev/null 2>&1; then
    pulse_item_add git git UNAVAILABLE "GitHub" \
      "gh is not installed, so pull requests and CI cannot be read" \
      evidence="brew install gh"
    return 0
  fi

  # The two GitHub reads run concurrently. They ask different questions and
  # neither feeds the other — the branch the CI query needs comes from
  # `git rev-parse`, not from the pull request list — so serially the second one
  # waited on the first for no reason, and a `gh pr list` that hung took the CI
  # verdict with it. That was the roadmap's "do not let one slow GitHub request
  # block all other output".
  #
  # This is not the six collectors going parallel, which stays ruled out: two of
  # those shell into mq-agent through the same uv project. These are two `gh`
  # calls inside one collector, and the ordering problem is already solved the
  # way the quality gates solved it — launch, wait, then emit in list order.
  #
  # The branch is read before the launch because the CI probe needs it, and it
  # is local git rather than network.
  local branch
  branch="$(git -C "$BASE_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || printf '')"

  local gh_work
  gh_work="$(mktemp -d)"

  pulse_gh_probe "$gh_work/pr" \
    gh pr list --state open --limit 30 --json number,isDraft,mergeable &
  if [[ -n "$branch" ]]; then
    pulse_gh_probe "$gh_work/ci" \
      gh run list --branch "$branch" --limit 10 \
      --json status,conclusion,workflowName &
  fi
  # The probes report through their files; a non-zero job status here would be
  # the shell's opinion about a read whose outcome has already been written.
  wait 2>/dev/null || true

  local prs pr_read=0 pr_ms=0
  pulse_gh_probe_read "$gh_work/pr"
  prs="$PULSE_GH_BODY"
  pr_read="$PULSE_GH_STATUS"
  pr_ms="$PULSE_GH_MS"
  ended=$((started + pr_ms))

  if [[ -z "$prs" ]]; then
    pulse_item_add git git UNAVAILABLE "Pull requests" \
      "$(pulse_gap_reason "$pr_read" "GitHub did not answer" "$PULSE_GH_TIMEOUT")" \
      next_command="mqlaunch git" \
      duration_ms="$((ended - started))"
  else
    local pr_line
    pr_line="$(printf '%s' "$prs" | python3 -c '
import json, sys

try:
    prs = json.load(sys.stdin)
except json.JSONDecodeError:
    print("PARSE")
    raise SystemExit(0)

if not prs:
    print("PASS")
    print("none open")
    raise SystemExit(0)

# Mergeability is reported where GitHub reports it. UNKNOWN means the merge
# commit is still being computed, which is a fact about GitHub rather than
# about the PR, so it is named instead of counted as a conflict.
conflicting = [p for p in prs if p.get("mergeable") == "CONFLICTING"]
unknown = [p for p in prs if p.get("mergeable") not in ("MERGEABLE", "CONFLICTING")]
drafts = [p for p in prs if p.get("isDraft")]

summary = f"{len(prs)} open"
if drafts:
    summary += f", {len(drafts)} draft"
if conflicting:
    summary += f", {len(conflicting)} conflicting"
if unknown:
    summary += f", {len(unknown)} mergeability unknown"

print("WARN" if conflicting else "PASS")
print(summary)
')"
    if [[ "$pr_line" == PARSE* ]]; then
      pulse_item_add git git UNAVAILABLE "Pull requests" \
        "pull request list was not readable" \
        duration_ms="$((ended - started))"
    else
      local pr_status pr_summary
      {
        read -r pr_status || true
        read -r pr_summary || true
      } <<< "$pr_line"
      local -a pr_extra=(duration_ms="$((ended - started))")
      [[ "$pr_status" != "PASS" ]] && pr_extra+=(next_command="mqlaunch git")
      pulse_item_add git git "$pr_status" "Pull requests" "$pr_summary" "${pr_extra[@]}"
    fi
  fi

  # CI for the branch that is checked out, which is the run an operator is
  # waiting on. A branch with no runs is not a pass — nothing ran.
  #
  # Emitted after the pull request item and never before it: the probes finish in
  # whatever order the network decides, and the Git area is read top to bottom.
  if [[ -z "$branch" ]]; then
    pulse_item_add git git UNAVAILABLE "CI" "no branch to ask about"
    rm -rf "$gh_work"
    return 0
  fi
  local runs ci_read=0 ci_ms=0
  pulse_gh_probe_read "$gh_work/ci"
  runs="$PULSE_GH_BODY"
  ci_read="$PULSE_GH_STATUS"
  ci_ms="$PULSE_GH_MS"
  rm -rf "$gh_work"
  started=0
  ended="$ci_ms"

  if [[ -z "$runs" ]]; then
    pulse_item_add git git UNAVAILABLE "CI" \
      "$(pulse_gap_reason "$ci_read" "GitHub did not answer for $branch" \
         "$PULSE_GH_TIMEOUT")" \
      duration_ms="$((ended - started))"
    return 0
  fi

  local ci_line
  ci_line="$(printf '%s' "$runs" | BRANCH="$branch" python3 -c '
import json, os, sys

branch = os.environ["BRANCH"]
try:
    runs = json.load(sys.stdin)
except json.JSONDecodeError:
    print("PARSE")
    raise SystemExit(0)

if not runs:
    print("UNAVAILABLE")
    print(f"no runs for {branch}")
    raise SystemExit(0)

pending = [r for r in runs if r.get("status") != "completed"]
failed = [r for r in runs if r.get("conclusion") in ("failure", "timed_out", "cancelled")]

if failed:
    names = ", ".join(sorted({r.get("workflowName", "?") for r in failed}))
    print("FAIL")
    print(f"failing on {branch}: {names}")
elif pending:
    print("WARN")
    print(f"{len(pending)} run(s) still going on {branch}")
else:
    print("PASS")
    print(f"passing on {branch}")
')"

  if [[ "$ci_line" == PARSE* ]]; then
    pulse_item_add git git UNAVAILABLE "CI" \
      "run list was not readable" \
      duration_ms="$((ended - started))"
    return 0
  fi

  local ci_status ci_summary
  {
    read -r ci_status || true
    read -r ci_summary || true
  } <<< "$ci_line"

  local -a ci_extra=(duration_ms="$((ended - started))")
  [[ "$ci_status" != "PASS" ]] && ci_extra+=(next_command="gh run list --branch $branch")
  pulse_item_add git git "$ci_status" "CI" "$ci_summary" "${ci_extra[@]}"
}

# QUALITY — the repo's own gates, run and reported one by one.
#
# The temptation this avoids is "some checks passed, so quality is fine". That
# verdict does not exist anywhere in this repo, so Pulse would be inventing it.
# Each gate below already answers for itself with an exit code; the collector
# runs it and reports what it said, as its own item, so a failure names the gate
# an operator has to go and read.
#
# The five run concurrently and are reported in the order they are listed, never
# the order they finish in. They are independent and read-only, so concurrency
# changes what the area costs and nothing about what it says: serially the gates
# were 1196 ms of a 1562 ms local-only run, at roughly 240 ms each.
#
# Deliberately not parallel: the six collectors themselves. Two of them shell
# into mq-agent through the same uv project, and the item order is the screen's
# order — the gates are the case where independence is actually true.

# Runs one gate and writes what happened to a file, as three lines: exit status,
# duration in ms, and the gate's own last line.
#
# It runs in a background subshell, so it must not touch PULSE_ITEMS: an array
# appended to in a child is lost when the child exits, and a collector that
# quietly dropped its findings is the failure this whole contract is about. The
# parent turns these files into items.
pulse_quality_probe() {
  local out="$1"
  shift

  # A failing gate is the interesting case, so the failure has to survive being
  # read. `output="$(cmd)"` on its own ends the run under `set -e` in a caller,
  # and `gate_status=$?` on the next line never executes — the collector would
  # take the whole Pulse down precisely when it had something to report.
  local started ended output gate_status=0
  started="$(pulse_now_ms)"
  output="$(pulse_run_bounded "$PULSE_COLLECTOR_TIMEOUT" "$@" 2>&1)" || gate_status=$?
  ended="$(pulse_now_ms)"

  {
    printf '%s\n' "$gate_status"
    printf '%s\n' "$((ended - started))"
    printf '%s\n' "$(printf '%s' "$output" | tail -1 | cut -c1-120)"
  } > "$out"
}

# Turns one probe's file into one item.
pulse_quality_emit() {
  local subject="$1" command_path="$2" file="$3"

  if [[ ! -s "$file" ]]; then
    # The probe never wrote, which is not a verdict about the gate.
    pulse_item_add quality quality UNAVAILABLE "$subject" \
      "gate did not report" evidence="$command_path"
    return 0
  fi

  local gate_status duration detail
  {
    read -r gate_status || true
    read -r duration || true
    read -r detail || true
  } < "$file"

  if [[ "$gate_status" -eq 0 ]]; then
    pulse_item_add quality quality PASS "$subject" "passing" duration_ms="$duration"
    return 0
  fi

  # A gate that was killed at its budget did not fail — it did not finish, and
  # nobody has a verdict about it. Reporting FAIL here would be Pulse deciding
  # that a slow machine means broken code, and it would put "run mqlaunch
  # selftest" in front of an operator whose selftest is exactly what timed out.
  if [[ "$gate_status" -eq "$PULSE_TIMEOUT_STATUS" ]]; then
    pulse_item_add quality quality UNAVAILABLE "$subject" \
      "timed out after ${PULSE_COLLECTOR_TIMEOUT}s" \
      evidence="$command_path" duration_ms="$duration"
    return 0
  fi

  # The gate's own last line is the evidence. It is what a contributor would
  # read first when running the command by hand, and carrying it means the
  # operator does not have to run it again to learn what broke.
  pulse_item_add quality quality FAIL "$subject" "failing" \
    evidence="${detail:-exit $gate_status}" \
    next_command="mqlaunch selftest" \
    duration_ms="$duration"
}

# Runs the five quality gates in parallel and adds one pulse item per gate; a
# missing gate is UNAVAILABLE.
pulse_collect_quality() {
  local -a subjects=(
    "Command registry"
    "Runtime authority"
    "Skills"
    "Docs parity"
    "Test inventory"
  )
  local -a paths=(
    "$BASE_DIR/tools/scripts/validate-command-registry.py"
    "$BASE_DIR/scripts/check-runtime-authority.sh"
    "$BASE_DIR/scripts/check-skills.sh"
    "$BASE_DIR/tests/registry-consumer-parity-smoke.sh"
    "$BASE_DIR/tests/test-inventory-smoke.sh"
  )
  local -a runners=(python3 bash bash bash bash)

  local work
  work="$(mktemp -d)"

  local index=0
  while [[ $index -lt ${#subjects[@]} ]]; do
    # A gate that is not there is not a gate that passed, and it is also not
    # something to launch: it is reported below, from the missing file.
    if [[ -e "${paths[$index]}" ]]; then
      pulse_quality_probe "$work/$index" "${runners[$index]}" "${paths[$index]}" &
    fi
    index=$((index + 1))
  done
  # The probes report through their files; a non-zero job status here would only
  # be the shell's opinion about a gate whose verdict has already been written.
  wait 2>/dev/null || true

  index=0
  while [[ $index -lt ${#subjects[@]} ]]; do
    if [[ ! -e "${paths[$index]}" ]]; then
      pulse_item_add quality quality UNAVAILABLE "${subjects[$index]}" \
        "gate is missing" evidence="${paths[$index]}"
    else
      pulse_quality_emit "${subjects[$index]}" "${paths[$index]}" "$work/$index"
    fi
    index=$((index + 1))
  done

  rm -rf "$work"
}
