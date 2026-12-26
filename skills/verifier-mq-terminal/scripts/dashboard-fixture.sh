#!/usr/bin/env bash
# Build a temporary home and a fake launchctl for verifying the dashboard's
# Automation view. Writes only below the given directory.
#
# Usage: dashboard-fixture.sh <empty-directory>

set -euo pipefail

if [[ $# -ne 1 || ! -d "$1" ]]; then
  echo "usage: dashboard-fixture.sh <empty-directory>" >&2
  exit 2
fi
if [[ -n "$(ls -A "$1")" ]]; then
  echo "dashboard-fixture.sh: directory is not empty: $1" >&2
  exit 2
fi

root="$(cd "$1" && pwd)"
mkdir -p "$root/home/Library/LaunchAgents" "$root/bin"

/usr/bin/python3 - "$root/home/Library/LaunchAgents" <<'PY'
import pathlib
import plistlib
import sys

target = pathlib.Path(sys.argv[1])
calendars = {
    "hourly": {"Minute": 15},
    "daily": [{"Hour": 8, "Minute": 0}, {"Hour": 20, "Minute": 0}],
    "mixed": [{"Hour": 8, "Minute": 0}, {"Minute": 30}],
    "long": [{"Hour": hour, "Minute": 0} for hour in range(24)],
    "weekday": {"Weekday": 1, "Hour": 8, "Minute": 0},
    "invalid": {"Hour": 25, "Minute": 0},
}
jobs = {name: {"StartCalendarInterval": value} for name, value in calendars.items()}
jobs["interval"] = {"StartInterval": 300}
jobs["unloaded"] = {"StartInterval": 300}
for name, schedule in jobs.items():
    label = f"se.mq.fixture-{name}"
    job = {"Label": label, "ProgramArguments": ["/usr/bin/true"], **schedule}
    (target / f"{label}.plist").write_bytes(plistlib.dumps(job))
PY

# Prints the fields the dashboard reads. Every other subcommand fails.
cat > "$root/bin/launchctl" <<'SH'
#!/bin/sh
[ "$1" = "print" ] || { echo "fake launchctl: only print is supported" >&2; exit 64; }
case "$2" in
  *fixture-unloaded) exit 113 ;;
  *fixture-hourly) code="(never exited)" ;;
  *fixture-weekday) code=1 ;;
  *fixture-*) code=0 ;;
  *) exit 113 ;;
esac
printf 'job = {\n\tstate = not running\n\truns = 1\n\tlast exit code = %s\n}\n' "$code"
SH
chmod +x "$root/bin/launchctl"

echo "Fixture ready: $root"
