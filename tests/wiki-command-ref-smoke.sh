#!/usr/bin/env bash
set -euo pipefail

# The published Command Reference carried a literal `$dashboard` as a script
# description. `extract_meta` rule 1 already refuses values containing `$` —
# the APP_NAME/APP_TITLE sed drops them — but rules 2 through 4 did not, so
# `print_dashboard_header "$dashboard"` in ui/terminal-ui/mq-ui.sh was matched
# by the `header "` rule and its unexpanded variable went straight to the wiki.
#
# An unexpanded shell variable is never a description. The check belongs to all
# four rules, not to the one that happened to have it.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GENERATOR="$ROOT/tools/scripts/generate-wiki-command-ref.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "SMOKE: wiki Command-Reference metadata"

# Marks a failing check.
fail() {
  echo "FAIL: $*" >&2
  exit 1
}

bash -n "$GENERATOR"

# Pull the two functions under test out of the generator. Sourcing the whole
# file would run it.
eval "$(awk '/^accept_title\(\) \{/,/^\}/' "$GENERATOR")"
eval "$(awk '/^extract_meta\(\) \{/,/^\}/' "$GENERATOR")"

echo "[1/3] a value holding a shell variable is refused by every rule"
# One fixture per rule, each offering nothing but an unexpanded variable.
printf 'APP_NAME="$title"\n' > "$WORK/rule1.sh"
printf 'print_dashboard_header "$dashboard"\n' > "$WORK/rule2.sh"
printf '# -- $BANNER --\n' > "$WORK/rule3.sh"
printf '# Usage:\n#   mqlaunch $cmd\n' > "$WORK/rule4.sh"

for fixture in rule1 rule2 rule3 rule4; do
  got="$(extract_meta "$WORK/$fixture.sh")"
  case "$got" in
    *'$'*)
      fail "$fixture.sh produced a description holding a shell variable: '$got'"
      ;;
  esac
done

echo "[2/3] real descriptions still survive"
printf 'APP_NAME="MQ Tools"\n' > "$WORK/ok1.sh"
printf 'header "Network Menu"\n' > "$WORK/ok2.sh"

[[ "$(extract_meta "$WORK/ok1.sh")" == "MQ Tools" ]] \
  || fail "APP_NAME description was lost: '$(extract_meta "$WORK/ok1.sh")'"
[[ "$(extract_meta "$WORK/ok2.sh")" == "Network Menu" ]] \
  || fail "header description was lost: '$(extract_meta "$WORK/ok2.sh")'"

# Rule 3 is asserted in step [2b] below rather than here, because it needs
# fixtures for what it must *not* match as well as what it must.

echo "[2b/3] the banner rule wins where it should, and stays out where it should not"
# Banners are printed by the script's own header art, not written as comments,
# so the fixture has to look like the real thing.
#
# The delimiter is assembled from a variable rather than written inline: this
# file is itself scanned by the generator in step [3/3], and a literal banner in
# the source would make the test's own row in the published page read
# "MACOS CLEANUP TOOL".
d="--"
printf 'printf "      %s MACOS CLEANUP TOOL %s%%b\\n" "$NC"\n' "$d" "$d" > "$WORK/banner1.sh"
printf 'echo -e "   %s NETWORK LATENCY & SIGNAL DIAGNOSTIC %s${NC}"\n' "$d" "$d" > "$WORK/banner2.sh"

[[ "$(extract_meta "$WORK/banner1.sh")" == "MACOS CLEANUP TOOL" ]] \
  || fail "printf banner was not picked up: '$(extract_meta "$WORK/banner1.sh")'"
[[ "$(extract_meta "$WORK/banner2.sh")" == "NETWORK LATENCY & SIGNAL DIAGNOSTIC" ]] \
  || fail "echo banner was not picked up: '$(extract_meta "$WORK/banner2.sh")'"

# Three-dash section separators and HTML markers are not titles. Before the
# delimiter was pinned to exactly two dashes these produced descriptions like
# "COLORS (subtle)" and "BEGIN GENERATED SKILLS TABLE".
printf '# --- COLORS (subtle) ---\n' > "$WORK/sep1.sh"
printf '# --- Path 1: direct command dispatch ---------------\n' > "$WORK/sep2.sh"
printf 'say "--- Version surfaces ---"\n' > "$WORK/sep3.sh"
printf 'BEGIN_MARK="<!-- BEGIN GENERATED SKILLS TABLE -->"\n' > "$WORK/sep4.sh"

for fixture in sep1 sep2 sep3 sep4; do
  got="$(extract_meta "$WORK/$fixture.sh")"
  [[ -z "$got" ]] \
    || fail "$fixture.sh should yield no description, got '$got'"
done

echo "[2c/3] a variable title falls back to the panel label, and ambiguous usage yields nothing"
# mq-dev-menu draws every panel through one panel-header call whose title is a
# variable and whose second argument is the literal label "Dev".
# The header rule took that first match, refused the variable, and gave up —
# so the Dev menu lost its description. The literal second argument is the
# panel label, and it names the menu.
#
# The call is assembled from a variable for the same reason as the banner in
# [2b/3]: a literal one would become this file's own description.
fn="surface_panel_header"
printf '%s "$title" "Dev" "$width" "$panel_color"\n' "$fn" > "$WORK/panel1.sh"
[[ "$(extract_meta "$WORK/panel1.sh")" == "Dev" ]] \
  || fail "panel label fallback was not used: '$(extract_meta "$WORK/panel1.sh")'"

# The breadcrumb form of the same call mixes literal text and a variable.
printf '%s "MQlaunch / Dev / $title" "Dev" "$width" "$panel_color"\n' "$fn" > "$WORK/panel2.sh"
[[ "$(extract_meta "$WORK/panel2.sh")" == "Dev" ]] \
  || fail "breadcrumb panel label was not used: '$(extract_meta "$WORK/panel2.sh")'"

# mqlaunch-command-mode prints help for every namespace. The usage rule took
# whichever came first, so the page described the whole dispatcher as
# "Usage: mqlaunch auth <command> [args]". Several different usage lines mean
# no single one describes the file.
printf 'Usage: mqlaunch auth <command> [args]\n\nUsage: mqlaunch agent <command> [args]\n' > "$WORK/usage-many.sh"
got="$(extract_meta "$WORK/usage-many.sh")"
[[ -z "$got" ]] || fail "ambiguous usage lines should yield no description, got '$got'"

printf 'Usage:\n  mqlaunch ask <question>\n' > "$WORK/usage-one.sh"
[[ "$(extract_meta "$WORK/usage-one.sh")" == "mqlaunch ask <question>" ]] \
  || fail "a single usage line was lost: '$(extract_meta "$WORK/usage-one.sh")'"

echo "[3/3] a full run over the real tree emits no variable in any description"
# HOME is redirected so the generator writes into the sandbox instead of the
# operator's actual wiki checkout; BASE_DIR still points at this repo, so the
# run covers every script the published page covers.
HOME="$WORK/home" MACOS_SCRIPTS_HOME="$ROOT" "$GENERATOR" >/dev/null 2>&1 \
  || fail "generator exited non-zero"

generated="$WORK/home/macos-scripts.wiki/Command-Reference.md"
[[ -f "$generated" ]] || fail "generator wrote no Command-Reference.md"

# Column 3 of the table rows is Description. Anything else in the file (usage
# snippets, paths) may legitimately contain a dollar sign.
offenders="$(awk -F'|' '/^\| `/ && $3 ~ /\$/ { print $2 $3 }' "$generated")"
[[ -z "$offenders" ]] || {
  echo "descriptions still holding shell variables:" >&2
  printf '%s\n' "$offenders" >&2
  exit 1
}

# A wiki page resolves `../path` to github.com/<repo>/path, which is a 404. Every
# row must link to the file on main, and the target must exist in this tree.
# An unescaped pipe in a cell splits the row, and a bare `<command>` is dropped
# from the rendered page as an unknown HTML tag.
python3 - "$generated" "$ROOT" <<'PY' || fail "generated table rows are malformed"
import os, re, sys

page, root = sys.argv[1:]
prefix = "https://github.com/MCamner/macos-scripts/blob/main/"
rows = [l for l in open(page, encoding="utf-8").read().splitlines() if l.startswith("| `")]
bad = [] if rows else ["no table rows at all"]
for row in rows:
    cells = re.split(r"(?<!\\)\|", row)[1:-1]
    if len(cells) != 4:
        bad.append(f"{len(cells)} cells instead of 4: {row}")
        continue
    if "<" in cells[1]:
        bad.append(f"raw < in description: {row}")
    link = re.search(r"\]\(([^)]+)\)", cells[3])
    if not link or not link[1].startswith(prefix):
        bad.append(f"link does not point at main: {row}")
    elif not os.path.isfile(os.path.join(root, link[1][len(prefix):])):
        bad.append(f"link target does not exist: {row}")
print("\n".join(bad[:10]), file=sys.stderr)
sys.exit(bool(bad))
PY

grep -Fq 'mq-ui' "$generated" || fail "generated page lost the mq-ui rows entirely"

# Boxing the six standalone menus (#323, #324, #328) put a
# surface_panel_header call in each, which the header rule matched first: the
# v2.8.0 page described cleanup as "Cleanup" instead of "MACOS CLEANUP TOOL".
# Each now declares APP_NAME, which its banner prints and rule 1 publishes.
while IFS='|' read -r script want; do
  got="$(awk -F'|' -v s=" \`$script\` " '$2 == s { gsub(/^ +| +$/, "", $3); print $3 }' "$generated")"
  [[ "$got" == "$want" ]] || fail "$script is described as '$got', expected '$want'"
done <<'ROWS'
mq-dev-menu|Dev
brew-check|HOMEBREW HEALTH CHECK
cleanup|MACOS CLEANUP TOOL
env-snap|ENVIRONMENT SNAPSHOT
focus|POMODORO FOCUS TIMER
overseer|SYSTEM PROCESS INTERROGATOR v2.0
port-scan|LOCAL PORT LISTENER SCAN
ROWS

bash -n "$0"
echo "OK: no unexpanded shell variable reaches a Command-Reference description"
