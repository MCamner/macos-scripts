#!/usr/bin/env python3
"""Render palette metadata. Never import handlers or execute the chosen command."""
import argparse
import json
from pathlib import Path
import shlex
import sys

ROOT = Path(__file__).resolve().parents[2]
MENU_PATHS = {
    "main": "Main Menu", "system": "System", "git": "Git", "dev": "Dev",
    "tools": "Tools", "perf": "Performance", "workflows": "Workflows", "release": "Release",
    "login": "Login", "shortcuts": "Shortcuts", "hal": "HAL", "obsidian": "MQ Obsidian",
}


def preview(command: str, registry: dict) -> str:
    words = shlex.split(command)
    if not words:
        raise ValueError("No command selected")
    if words == ["main"]:
        entry = {"name": "main", "summary": "Return to the main menu", "safety": "read-only", "owner": "macos-scripts"}
    else:
        entry = next((c for c in registry["commands"] if words[0] in [c["name"]] + c.get("aliases", [])), None)
        if entry is None:
            raise ValueError("No registry entry for this selection")
    summary = entry["summary"]
    safety = entry.get("safety", "unknown")
    # Use more specific declared metadata when a routed subcommand supplies it.
    if len(words) > 1:
        sub = next((s for s in entry.get("subcommands", []) if words[1] in [s["name"]] + s.get("aliases", [])), {})
        summary = sub.get("summary", summary)
        safety = sub.get("safety", safety)
    name = entry["name"]
    menu = MENU_PATHS.get(name)
    path = ("Main Menu" if name == "main" else "MQlaunch / " + menu) if menu else "Direct command"
    effects = {"read-only": "Reads data; no writes declared",
               "local-write": "Can write local data",
               "destructive": "Can remove data or stop processes",
               "delegating": "Delegates to another tool; effects depend on the action"}
    return "\n".join((summary, "", "Command: mqlaunch " + shlex.join(words), "Menu: " + path,
                      "Class: " + safety, "Effects: " + effects.get(safety, "Not declared"),
                      "Owner: " + str(entry.get("owner", "unknown")), "",
                      "Class comes from the registry; menu actions may have other effects.",
                      "Preview reads metadata only. Enter runs the selection."))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command")
    args = parser.parse_args()
    try:
        registry = json.loads((ROOT / "mqlaunch/lib/command-registry.json").read_text(encoding="utf-8"))
        print(preview(args.command, registry))
    except (OSError, ValueError, KeyError) as exc:
        print("Preview unavailable: " + str(exc), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
