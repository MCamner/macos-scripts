"""MQ Dashboard 2.0 checks: truth rules, sources, layout and keys (no terminal, no network)."""
import ast
import re
import curses
import json
import sys
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

DASH = Path(__file__).resolve().parents[1] / "terminal" / "dashboard"
sys.path.insert(0, str(DASH))

import dashboard_sources as sources  # noqa: E402
import dashboard_views as views  # noqa: E402
import mq_dashboard as dashboard  # noqa: E402


def env(data):
    return {"ok": True, "data": data, "error": "", "elapsed_ms": 1, "at": "2026-10-17 01:00:00"}


def failed(error):
    return {"ok": False, "data": None, "error": error, "elapsed_ms": 1, "at": "2026-10-17 01:00:00"}


def scope(name, status="PASS"):
    return {"name": name, "status": status, "completed_at": "2026-10-16T19:00:00Z", "details_url": "u"}


CONTRACT = ("## Orchestration contract validation — FAIL\n\nChecks: 8 passed, 1 failed, 0 warnings\n"
            "[PASS] profiles/read-only.json: all 6 tools valid\n"
            "[FAIL] profiles/codex.json:mq_route_shadow\n"
            "Profile 'codex' is restricted to Class A/B but includes 'mq_route_shadow' which is Class C.\n")


def export_status(*, ready, age, reason=None):
    """Shaped like `mq-agent obsidian exports status --json` (mq.obsidian-export-status.v1)."""
    return {"schema": "mq.obsidian-export-status.v1", "checked_at": "2026-12-23T02:22:46Z",
            "consumer_ready": ready, "reason": reason, "max_manifest_age_seconds": 86400,
            "surfaces": [{"key": key, "generated_at": "2026-12-23T00:33:46Z", "age_seconds": age}
                         for key in ("index", "inbox", "scores", "evidence", "promotion-policy")],
            "last_refresh": {"state": "recorded", "error": None, "record": {
                "schema": "export-refresh-status.v1", "source": "mqobsidian-export",
                "attempted_at": "2026-12-23T00:33:46Z", "ok": True, "problems": [],
                "bundle_generated_at": "2026-12-23T00:33:46Z"}}}


def fixture():
    """A realistic snapshot shaped like the real mq-agent / launchd / Ollama output."""
    return {
        "stack": env({"overall": "STALE", "checked_at": "2026-10-16T23:00:00Z", "max_age_seconds": 86400, "repos": [
            {"name": "mqlaunch", "github_repo": "macos-scripts", "version": "2.2.0", "branch": "main",
             "commit": "e9bb7f5a" * 5, "dirty": False,
             "verification": {"status": "VERIFIED", "reason": "all-required-checks-passed",
                              "scopes": [scope("Shell syntax check"), scope("Python tests")]}},
            {"name": "mqobsidian", "github_repo": "mqobsidian", "version": "0.4.0", "branch": "main",
             "commit": "6236ffc0" * 5, "dirty": True,
             "verification": {"status": "STALE", "reason": "evidence-older-than-86400s",
                              "scopes": [scope("lint")]}},
        ]}),
        "provenance": env({"components": [
            {"name": "mq-agent", "status": "PASS", "reasons": [], "checkout": {"path": "/x/mq-agent"}},
            {"name": "mq-mcp", "status": "WARN", "reasons": ["RTP001_DIRTY_WORKTREE"], "checkout": {"path": "/x/mq-mcp"}},
        ]}),
        "compatibility": env({"status": "WARN", "mode": "static", "next_action": "",
                              "relationships": [
                                  {"producer": "mq-image-analyze", "consumer": "mq-mcp", "subject": "mcp", "status": "PASS"},
                                  {"producer": "mq-mcp", "consumer": "mq-agent", "subject": "mcp", "status": "WARN"}],
                              "findings": [{"status": "WARN", "detail": "mq-agent pins mcp outside mq-mcp's range"}]}),
        "routing": env({"invalid_records": 0, "automatic_routing_enabled": False, "operator_approval_required": True,
                        "thresholds": {"minimum_observations": 20},
                        "task_classes": {"docs-review": {
                            "recommendation": "AWAITING_OPERATOR_APPROVAL", "eligible": True,
                            "actual": {"observations": 28, "candidate_routes": 2, "window_days": 45.7,
                                       "minimum_samples_per_route": 12},
                            "routes": {"local-shadow": 16, "deterministic-local": 12},
                            "gates": {"minimum_observations": True}}}}),
        "services": env([
            {"label": "se.mq.mcp", "name": "mq-mcp", "port": 8765, "state": "RUNNING", "launchd_state": "running",
             "listening": True, "pid": "77600", "runs": "4", "last_exit": "143", "started": "", "launch_agent": "",
             "program": "", "stdout": "", "stderr": ""},
        ]),
        "on_demand": env([
            {"name": "mq-image-analyze", "command": "mq-image", "state": "ON DEMAND",
             "binary": "/home/u/mq-image-analyze/.venv/bin/mq-image"},
        ]),
        "mcp": env({"servers": {"mq-mcp": {"available": True, "endpoint": "http://127.0.0.1:8765", "tools": 3,
                                           "contract": CONTRACT, "tool_specs": [
                                               {"name": "read_repo_file", "safety_class": "read-only",
                                                "write_capable": False, "dangerous": False},
                                               {"name": "shell_exec", "safety_class": "subprocess",
                                                "write_capable": True, "dangerous": True}]}}}),
        "jobs": env([
            {"label": "se.mq.mcp", "last_exit": "143", "state": "running", "calendar": None, "interval": None,
             "keep_alive": True, "stderr": ""},
            {"label": "se.mq.evaluate", "last_exit": "1", "state": "not running",
             "calendar": [{"Hour": 8, "Minute": 0}, {"Hour": 20, "Minute": 0}], "interval": None,
             "keep_alive": False, "stderr": ""},
        ]),
        "ollama": env({"version": "0.40.5", "running": [],
                       "models": [{"name": "qwen3:4b-instruct", "size": 2 * 1024 ** 3,
                                   "details": {"parameter_size": "4.0B", "context_length": 262144}}]}),
        "auth": env({"status": "ok", "effective_source": "keychain", "consistency": "not-comparable",
                     "keychain": {"status": "present"}, "process": {"status": "missing"}}),
        "doctor": env({"status": "warn", "source": {"checks": [], "summary": {"ok": 1, "warn": 1, "fail": 0}},
                       "actions": [{"check": "OPENAI_API_KEY", "observed_status": "warn", "observed_detail": "missing",
                                    "command": "mqlaunch auth status", "verify": "mqlaunch doctor --json"}]}),
        "inbox": failed("canonical surface is stale: inbox"),
        "gh_auth": env({"status": "AUTHENTICATED"}),
        "github": env({"owner": "MCamner", "repos": [
            {"repo": "macos-scripts", "prs": [{"number": 282, "title": "layout", "state": "OPEN", "isDraft": False,
                                               "updatedAt": "2026-10-16T20:44:44Z"}],
             "releases": [{"tagName": "v2.2.0", "publishedAt": "2026-10-10T10:00:00Z", "isLatest": True}]},
            {"repo": "mqobsidian", "prs": [], "releases": []}]}),
        "_pending": [],
        "_collected_at": "2026-10-17 01:00:00",
    }


class FakeScreen:
    """Enough of a curses window to render into a character grid."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.grid = [[" "] * w for _ in range(h)]

    def getmaxyx(self):
        return self.h, self.w

    def erase(self):
        self.grid = [[" "] * self.w for _ in range(self.h)]

    def refresh(self):
        pass

    def addnstr(self, y, x, text, n, attr=0):
        if not (0 <= y < self.h and 0 <= x < self.w):
            raise curses.error("out of bounds")
        for i, ch in enumerate(text[:n]):
            if x + i >= self.w:
                raise curses.error("past right edge")
            self.grid[y][x + i] = ch

    def text(self):
        return "\n".join("".join(row) for row in self.grid)


class FakeCollector:
    def __init__(self):
        self.actions, self.refreshes = [], 0

    def run_action(self, key, fn):
        self.actions.append(key)

    def start(self):
        self.refreshes += 1

    def snapshot(self):
        return fixture()


class RecentResults(unittest.TestCase):
    def setUp(self):
        # CI runs in UTC, where the bug is invisible; pin a zone with an offset.
        import os
        import time
        self._tz = os.environ.get("TZ")
        os.environ["TZ"] = "Europe/Stockholm"
        time.tzset()

    def tearDown(self):
        import os
        import time
        if self._tz is None:
            os.environ.pop("TZ", None)
        else:
            os.environ["TZ"] = self._tz
        time.tzset()

    def test_local_timestamps_are_not_shifted(self):
        # Snapshot mtimes and envelope "at" stamps are local wall time without a
        # zone; reading them as UTC moved every row by the UTC offset.
        data = {"snapshots": env({"stack-status": [{"file": "a.json", "status": "PASS", "mtime": "2026-10-16T20:00"}]}),
                "_pending": []}
        when, task, _ = views.recent_rows(data)[0]
        self.assertEqual(task, "Stack Status")
        self.assertEqual(views.short_time(when), "10-16 20:00")


class QuickActions(unittest.TestCase):
    def test_reference_numbering(self):
        expected = {"1": ("Repair Planner", "Issues"), "2": ("Repositories", "Overview"),
                    "3": ("MCP Services", "Overview"), "4": ("AI Models", "Overview"),
                    "5": ("Evidence & Learning", "Overview"), "6": ("Evidence & Learning", "Memory"),
                    "7": ("GitHub & Releases", "Overview"), "8": ("MCP Services", "Tool Surface"),
                    "9": ("Repair Planner", "Overview"), "0": ("Automation", "Overview")}
        for key, (section, tab) in expected.items():
            n, t = views.quick_target(key)
            self.assertEqual((views.SECTION_NAMES[n], views.SECTIONS[n][1][t]), (section, tab), key)

    def test_section_bar_keys_open_their_section(self):
        for n, name in enumerate(views.SECTION_NAMES):
            key = views.section_key(n)
            if key.isdigit():
                self.assertEqual(views.quick_target(key), (n, 0), name)

    def test_icons_are_single_cell(self):
        import unicodedata
        glyphs = "".join(views.ICONS.values()) + "".join(views._MARK.values()) + "●⌂◆▤⇄" + "".join(dashboard.LOGO)
        for ch in set(glyphs) - {" "}:
            self.assertNotIn(unicodedata.east_asian_width(ch), ("W", "F"), repr(ch))


class Python39Compatibility(unittest.TestCase):
    def test_dashboard_parses_as_python_39(self):
        # /usr/bin/python3 on macOS is 3.9; CI runs a newer Python.
        for path in DASH.glob("*.py"):
            ast.parse(path.read_text(), filename=str(path), feature_version=(3, 9))


class StructureTests(unittest.TestCase):
    def test_sections_and_required_tabs(self):
        names = views.SECTION_NAMES
        for required in ("Repositories", "MCP Services", "AI Models", "Evidence & Learning",
                         "Repair Planner", "GitHub & Releases", "Automation", "Help"):
            self.assertIn(required, names)
        tabs = dict(views.SECTIONS)
        self.assertEqual(tabs["Evidence & Learning"],
                         ("Overview", "Routing", "Hybrid Retrieval", "Memory", "History", "Export"))
        self.assertEqual(tabs["Repair Planner"],
                         ("Overview", "Issues", "Analysis", "Fix Plan", "History", "Settings"))
        self.assertEqual(len(tabs["MCP Services"]), 6)
        self.assertEqual(len(tabs["AI Models"]), 6)
        self.assertEqual(len(tabs["GitHub & Releases"]), 6)
        self.assertLessEqual(len(names), 10)

    def test_every_tab_has_a_builder(self):
        for name, tabs in views.SECTIONS:
            for tab in tabs:
                self.assertIn((name, tab), views._BUILDERS, f"{name}/{tab}")


class TruthRules(unittest.TestCase):
    def test_no_data_never_claims_pass(self):
        data = {"_pending": []}
        for title, _value, status, _sub in views.health_cards(data):
            self.assertNotEqual(status, "PASS", title)
        for n, (name, tabs) in enumerate(views.SECTIONS):
            if name == "Help":
                continue  # Help lists the status vocabulary itself
            for t in range(len(tabs)):
                view = views.build_view(n, t, data)
                text = "\n".join(views.text_of(line) for line in view.lines)
                text += "\n".join(views.text_of(cells) for cells, _ in view.rows)
                self.assertNotIn("PASS", text, f"{name}/{tabs[t]}")

    def test_empty_data_is_unverified_not_healthy(self):
        issues = views.detect_issues({"_pending": []})
        self.assertTrue(issues)
        self.assertTrue(all(i["severity"] == "UNVERIFIED" for i in issues))

    def test_pending_sources_show_loading(self):
        data = {"_pending": ["stack", "ollama"]}
        cards = {c[0]: c[2] for c in views.health_cards(data)}
        self.assertEqual(cards["Repositories"], "LOADING")
        self.assertEqual(cards["Local AI"], "LOADING")
        self.assertFalse(any(i["component"] == "source:stack" for i in views.detect_issues(data)))

    def test_stale_repo_turns_green_checks_stale(self):
        rows = views.scope_rows(fixture())
        lint = next(r for r in rows if r["scope"] == "lint")
        self.assertEqual(lint["status"], "STALE")
        cards = {c[0]: c for c in views.health_cards(fixture())}
        self.assertEqual(cards["GitHub CI"][2], "STALE")
        self.assertEqual(cards["Repositories"][1:3], ("1/2", "STALE"))

    def test_installed_model_is_not_running(self):
        cards = {c[0]: c for c in views.health_cards(fixture())}
        self.assertEqual(cards["Local AI"][1], "0 loaded")
        view = views.build_view(3, 2, fixture())
        self.assertIn("not running", views.text_of(view.lines[-1]))

    def test_openai_is_untested_until_explicit_test(self):
        data = fixture()
        self.assertEqual(views.openai_state(data)[0], "UNTESTED")
        data["openai_test"] = env({"status": "ok", "http_status": 200, "round_trip_ms": 300})
        self.assertEqual(views.openai_state(data)[0], "OK")

    def test_security_counts_dangerous_tools_and_contract_failures(self):
        warnings = views.security_warnings(fixture())
        self.assertTrue(any("shell_exec" in w for w in warnings))
        self.assertTrue(any("mq_route_shadow" in w and "Class C" in w for w in warnings))
        cards = {c[0]: c for c in views.health_cards(fixture())}
        self.assertEqual(cards["Security"][2], "WARN")

    def test_compatibility_card_uses_stack_compatibility(self):
        cards = {c[0]: c for c in views.health_cards(fixture())}
        self.assertEqual(cards["Compatibility"][1:3], ("1/2", "WARN"))

    def test_compatibility_findings_become_issues(self):
        issues = [i for i in views.detect_issues(fixture()) if i["component"] == "stack compatibility"]
        self.assertEqual(len(issues), 1)
        self.assertIn("mcp", issues[0]["analysis"])


class RepairPlanner(unittest.TestCase):
    def setUp(self):
        self.issues = views.detect_issues(fixture())

    def find(self, component):
        return [i for i in self.issues if i["component"] == component]

    def test_down_service_gets_manual_restart_with_risk(self):
        data = fixture()
        data["services"]["data"][0].update(state="DOWN", launchd_state="not running", listening=False)
        issue = [i for i in views.detect_issues(data) if i["component"] == "mq-mcp"][0]
        self.assertEqual(issue["severity"], "FAIL")
        self.assertIn("launchctl kickstart -k", issue["command"])
        self.assertIn("medium", issue["risk"])

    def test_an_on_demand_cli_is_never_offered_a_service_restart(self):
        # mq-image-analyze runs per call; restarting its old LaunchAgent would
        # bring back the server the stack stopped using.
        self.assertFalse(self.find("mq-image-analyze"))
        self.assertFalse([i for i in self.issues if "se.mq.image" in str(i.get("command"))])

    def test_a_missing_on_demand_cli_suggests_installing_it(self):
        data = fixture()
        data["on_demand"]["data"][0].update(state="MISSING", binary="")
        issue = [i for i in views.detect_issues(data) if i["component"] == "mq-image-analyze"][0]
        self.assertEqual(issue["severity"], "WARN")
        self.assertIn("uv sync", issue["command"])
        self.assertNotIn("launchctl", issue["command"])

    def test_keychain_explains_doctor_env_warning(self):
        issue = self.find("doctor:OPENAI_API_KEY")[0]
        self.assertEqual(issue["severity"], "INFO")
        self.assertIn("Keychain", issue["analysis"])

    def test_sigterm_exit_is_not_a_job_failure(self):
        self.assertFalse(self.find("se.mq.mcp"))
        self.assertTrue(self.find("se.mq.evaluate"))

    def test_sorted_by_severity_and_stale_inbox_reported(self):
        order = [views._SEVERITY[i["severity"]] for i in self.issues]
        self.assertEqual(order, sorted(order))
        self.assertTrue(any(i["severity"] == "STALE" and i["component"] == "mqobsidian" for i in self.issues))

    def test_rejected_export_bundle_is_stale_with_manual_refresh(self):
        data = fixture()
        data["exports"] = env(export_status(ready=False, age=90000, reason="canonical surface is stale: index"))
        all_issues = views.detect_issues(data)
        issues = [i for i in all_issues if i["component"] == "mqobsidian exports"]
        self.assertEqual(len(issues), 1)
        # The inbox failure is a consequence of the rejected bundle, not a second issue.
        self.assertFalse([i for i in all_issues if i["evidence"] == "mq-agent obsidian inbox list --json"])
        self.assertEqual(issues[0]["severity"], "STALE")
        self.assertIn("canonical surface is stale: index", issues[0]["title"])
        self.assertEqual(issues[0]["command"], "mq-agent obsidian exports refresh --confirm")
        self.assertEqual(issues[0]["verify"], "mq-agent obsidian exports status --json")

    def test_export_past_half_its_max_age_warns_before_it_expires(self):
        data = fixture()
        data["inbox"] = env({"count": 0, "candidates": []})
        data["exports"] = env(export_status(ready=True, age=50000))
        issue = [i for i in views.detect_issues(data) if i["component"] == "mqobsidian exports"][0]
        self.assertEqual(issue["severity"], "WARN")
        self.assertIn("expires in 10 h", issue["title"])
        self.assertIn("export-refresh", issue["command"])

    def test_fresh_export_raises_no_issue(self):
        data = fixture()
        data["inbox"] = env({"count": 0, "candidates": []})
        data["exports"] = env(export_status(ready=True, age=6540))
        self.assertFalse([i for i in views.detect_issues(data) if i["component"] == "mqobsidian exports"])

    def test_failed_last_refresh_warns_even_while_bundle_is_valid(self):
        data = fixture()
        data["inbox"] = env({"count": 0, "candidates": []})
        status = export_status(ready=True, age=6540)
        status["last_refresh"]["record"].update(ok=False, problems=["memory_cli export exited 1"])
        data["exports"] = env(status)
        issue = [i for i in views.detect_issues(data) if i["component"] == "mqobsidian exports"][0]
        self.assertEqual(issue["severity"], "WARN")
        self.assertIn("memory_cli export exited 1", issue["title"])

    def test_inbox_failure_with_a_valid_bundle_is_still_reported(self):
        data = fixture()
        data["inbox"] = failed("TimeoutExpired")
        data["exports"] = env(export_status(ready=True, age=6540))
        issues = [i for i in views.detect_issues(data) if i["evidence"] == "mq-agent obsidian inbox list --json"]
        self.assertEqual(len(issues), 1)

    def test_export_status_source_is_read_only_json(self):
        self.assertEqual(sources.source_table()["exports"][0], "mq-agent obsidian exports status --json")

    def test_fix_plan_only_proposes_never_executes(self):
        view = views.build_view(5, 3, fixture())
        self.assertTrue(view.rows)
        action = view.enter(view.rows[0][1])
        self.assertEqual(action["kind"], "copy")


REVIEW_STATUS = {"ok": True, "vault": "v", "rc": 0, "error": "", "status": {
    "schema": "mqobsidian.memory-status.v1",
    "observations": {"total": 21, "valid": 21, "invalid": 0}, "memories": 9,
    "tiers": {"observed": 5, "candidate": 3, "promoted": 1, "deprecated": 0},
    "held": {"total": 2, "conflicting": 0, "risky": 0, "superseding": 1, "promotion-review": 1},
    "quarantined": 0, "tier_changes": 0}}


class MemoryReview(unittest.TestCase):
    """The review queue is read from mq-agent's JSON, never from its screen."""

    def test_source_asks_for_json(self):
        self.assertIn("--json", sources.source_table()["memory_review"][0])

    def test_counts_come_from_the_schema(self):
        counts = views.memory_counts(REVIEW_STATUS)
        self.assertEqual((counts["observations"], counts["candidate"], counts["promoted"], counts["held"]),
                         (21, 3, 1, 2))

    def test_unknown_schema_gives_no_numbers(self):
        doc = {"ok": True, "status": {"schema": "mqobsidian.memory-status.v2", "held": {"total": 5}}}
        self.assertEqual(views.memory_counts(doc), {})
        self.assertEqual(views.memory_counts(None), {})

    def test_views_show_the_counts(self):
        data = fixture()
        data["memory_review"] = env(REVIEW_STATUS)
        overview = "\n".join(views.text_of(line) for line in views.build_view(4, 0, data).lines)
        self.assertRegex(overview, r"Held for review\s+2")
        memory = "\n".join(views.text_of(line) for line in views.build_view(4, 3, data).lines)
        self.assertRegex(memory, r"Held for review\s+2")
        self.assertIn("superseding 1, promotion-review 1", memory)

    def test_unknown_schema_is_unavailable_in_the_memory_tab(self):
        data = fixture()
        data["memory_review"] = env({"ok": True, "status": {"schema": "mqobsidian.memory-status.v2"}})
        memory = "\n".join(views.text_of(line) for line in views.build_view(4, 3, data).lines)
        self.assertIn("schema not understood: mqobsidian.memory-status.v2", memory)


class Sources(unittest.TestCase):
    def test_redaction_masks_credentials(self):
        # Built at runtime so no credential-shaped literal sits in the repo.
        secrets = ("sk" + "-proj-" + "a1b2c3d4" * 3, "gh" + "p_" + "e5f6g7h8" * 3,
                   "eyJhbGciOiJIUzI1NiJ9.payload.sig", "Zx9Qw8Er7Ty6Ui5Op4As")
        text = sources.redact(f"key {secrets[0]} gh {secrets[1]} Authorization: Bearer {secrets[2]} "
                              f'"api_key": "{secrets[3]}"')
        for secret in secrets:
            self.assertNotIn(secret, text)
        self.assertIn('"api_key": "[REDACTED]', text)

    def test_redaction_leaves_ordinary_text_alone(self):
        for text in ("task-runner-for-docs-review-flows", "feat/risk-review-dashboard-layout",
                     "OPENAI_API_KEY: missing", "context_tokens: unavailable",
                     "export OPENAI_API_KEY=$(/usr/bin/security find-generic-password -w)"):
            self.assertEqual(sources.redact(text), text)

    def test_missing_command_does_not_crash(self):
        ok, output = sources.run_readonly(["/definitely/missing/mq-command"])
        self.assertFalse(ok)
        self.assertTrue(output)

    def test_json_is_read_on_non_zero_exit(self):
        value = sources.run_json([sys.executable, "-c", "import json;print(json.dumps({'status':'warn'}));raise SystemExit(1)"])
        self.assertEqual(value["status"], "warn")

    def test_json_error_payload_is_an_error(self):
        with self.assertRaises(sources.SourceError):
            sources.run_json([sys.executable, "-c", "print('{\"ok\": false, \"error\": \"stale\"}')"])

    def test_image_analyze_is_not_a_launchd_service(self):
        self.assertEqual([name for _, name, _ in sources.SERVICES], ["mq-mcp"])

    def test_on_demand_cli_resolves_override_then_path_then_checkout_venv(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            venv_bin = home / "mq-image-analyze" / ".venv" / "bin"
            venv_bin.mkdir(parents=True)
            exe = venv_bin / "mq-image"
            exe.write_text("#!/bin/sh\n")
            exe.chmod(0o755)
            found = sources.collect_on_demand(env={}, which=lambda name: None, home=home)
            self.assertEqual(found, [{"name": "mq-image-analyze", "command": "mq-image",
                                      "state": "ON DEMAND", "binary": str(exe)}])
            on_path = sources.collect_on_demand(env={}, which=lambda name: "/opt/bin/mq-image", home=home)
            self.assertEqual(on_path[0]["binary"], "/opt/bin/mq-image")
            override = sources.collect_on_demand(env={"MQ_IMAGE_BIN": str(exe)},
                                                 which=lambda name: "/opt/bin/mq-image", home=home)
            self.assertEqual(override[0]["binary"], str(exe))
            missing = sources.collect_on_demand(env={}, which=lambda name: None, home=home / "none")
            self.assertEqual(missing[0]["state"], "MISSING")
            self.assertEqual(missing[0]["binary"], "")

    def test_on_demand_is_a_registered_source(self):
        self.assertIn("on_demand", sources.source_table())

    def test_envelope_contains_exceptions(self):
        result = sources.envelope(lambda: 1 / 0)
        self.assertFalse(result["ok"])
        self.assertIn("ZeroDivisionError", result["error"])

    def test_collector_with_injected_sources(self):
        collector = sources.Collector({"a": ("a", lambda: {"x": 1}), "b": ("b", lambda: (_ for _ in ()).throw(sources.SourceError("down")))},
                                      github=False)
        collector.start()
        data = collector.wait(10)
        self.assertTrue(data["a"]["ok"])
        self.assertEqual(data["b"]["error"], "down")
        self.assertEqual(data["_pending"], [])

    def test_launchctl_fields_first_level_only(self):
        out = "gui/501/se.mq.mcp = {\n\tstate = running\n\tpid = 77\n\t\tstate = active\n}"
        self.assertEqual(sources.launchctl_fields(out), {"state": "running", "pid": "77"})

    def test_export_writes_json_and_markdown_without_host(self):
        with tempfile.TemporaryDirectory() as tmp:
            original = sources.EXPORT_DIR
            sources.EXPORT_DIR = Path(tmp)
            try:
                data = fixture()
                data["host"] = env({"host": "secret-host"})
                paths = sources.export_evidence(data, views.export_markdown(data))
            finally:
                sources.EXPORT_DIR = original
            exported = json.loads(Path(paths["json"]).read_text())
            self.assertEqual(exported["schema"], "mq.dashboard-export.v1")
            self.assertNotIn("host", exported["sources"])
            self.assertIn("## Issues", Path(paths["markdown"]).read_text())


class Formatting(unittest.TestCase):
    def test_columns_dropped_by_priority_to_fit(self):
        cols = [views.Col("A", 10), views.Col("B", 10, 2), views.Col("C", 10, 1)]
        cells = [views.S("a"), views.S("b"), views.S("c")]
        row = views.text_of(views.format_row(cols, cells, 25))
        self.assertEqual(row, "a" + " " * 10 + "c")  # B (lowest priority) dropped; last column unpadded
        self.assertEqual(views.text_of(views.format_row(cols, cells, 40)).split(), ["a", "b", "c"])
        for width in (5, 25, 40):
            self.assertLessEqual(len(views.text_of(views.format_row(cols, cells, width))), width)

    def test_next_run(self):
        now = datetime(2026, 10, 17, 9, 30)
        self.assertEqual(views.next_run([{"Hour": 8, "Minute": 0}, {"Hour": 20, "Minute": 0}], now), "10-17 20:00")
        self.assertEqual(views.next_run({"Hour": 8, "Minute": 0}, now), "10-18 08:00")
        self.assertEqual(views.next_run({"Weekday": 1, "Hour": 8}, now), "see plist")

    def test_schedule_labels_distinguish_hourly_daily_and_complex(self):
        self.assertEqual(views.schedule_text({"calendar": {"Minute": 15}}), "hourly *:15")
        self.assertEqual(views.schedule_text({"calendar": {"Hour": 8, "Minute": 0}}), "daily 08:00")
        for calendar in ({"Weekday": 1, "Hour": 8}, {"Hour": 8}, {"Hour": 25, "Minute": 0},
                         {"Minute": "15"}, [None], "invalid"):
            with self.subTest(calendar=calendar):
                self.assertEqual(views.schedule_text({"calendar": calendar}), "see plist")
                self.assertEqual(views.next_run(calendar), "see plist")

    def test_long_schedule_drops_whole_times_in_the_table(self):
        at = lambda *hours: [{"Hour": h, "Minute": 0} for h in hours]
        for calendar, expected in ((at(8, 20), "daily 08:00,20:00"),
                                   (at(8, 12, 20), "daily 08:00,…"),
                                   ([{"Hour": 8, "Minute": 0}, {"Minute": 30}], "calendar 08:00,…"),
                                   ([{"Minute": m} for m in (0, 15, 30, 45)], "hourly *:00,*:15,…")):
            with self.subTest(expected=expected):
                data = fixture()
                data["jobs"]["data"][0]["calendar"] = calendar
                cols, rows = views._auto_rows(data)
                full = views.schedule_text(rows[0][1])
                self.assertEqual(views.format_row(cols, rows[0][0], 100)[2][0], expected.ljust(cols[1].width))
                self.assertTrue(views.text_of(views._job_detail(rows[0][1])[0]).endswith(full))
                # The filter must still find a time the table has no room for.
                last = full.rpartition(",")[2]
                view = views.View([], cols, rows[:1], views._job_detail)
                self.assertEqual(len(dashboard.filtered_rows(view, last)), 1)

    def test_hourly_next_run_rolls_over(self):
        self.assertEqual(views.next_run({"Minute": 15}, datetime(2026, 12, 31, 23, 30)), "01-01 00:15")

    def test_job_details_keep_schedule_when_columns_are_hidden(self):
        job = fixture()["jobs"]["data"][1]
        lines = [views.text_of(line) for line in views._job_detail(job)]
        self.assertIn("Schedule              daily 08:00,20:00", lines)
        self.assertTrue(any(line.startswith("Next run ") for line in lines))

    def test_automation_exit_codes_preserve_zero_and_unknown(self):
        for code, expected, kind in ((0, "0", "pass"), ("0", "0", "pass"),
                                     (None, "-", "muted"), ("", "-", "muted"),
                                     ("(never exited)", "(never exited)", "muted"), (1, "1", "fail")):
            with self.subTest(code=code):
                data = fixture()
                data["jobs"]["data"][0]["last_exit"] = code
                _, rows = views._auto_rows(data)
                self.assertEqual(rows[0][0][3], (expected, kind))

    def test_parse_time_variants(self):
        for value in ("2026-10-15T10:02:34.792776437+02:00", "2026-10-16T19:00:00Z", "2026-10-16T19:00:00.03Z"):
            self.assertIsNotNone(views.parse_time(value), value)

    def test_wrap_line_keeps_width(self):
        line = views.L("Label  ", "a very long value that will certainly not fit in the box")
        for part in dashboard.wrap_line(line, 20):
            self.assertLessEqual(len(views.text_of(part)), 20)


class Rendering(unittest.TestCase):
    def render(self, w, h, st):
        screen = FakeScreen(w, h)
        dashboard.draw(screen, dashboard.Theme(False), fixture(), st)
        return screen.text()

    def test_full_home_has_cards_and_panels(self):
        text = self.render(160, 48, dashboard.State())
        for label in ("DASHBOARD 2.0", "MQ CONTROL CENTER", "Repositories", "GitHub CI", "MCP Services",
                      "Local AI", "OpenAI API", "Security", "Compatibility", "REPOSITORIES", "MCP SERVICES",
                      "AI MODELS", "EVIDENCE & LEARNING", "RECENT RESULTS", "GITHUB & RELEASES", "QUICK ACTIONS",
                      "Doctor", "Check & diagnose", "Automation"):
            self.assertIn(label, text)

    def test_mcp_panel_shows_image_analyze_as_an_on_demand_cli(self):
        text = self.render(160, 48, dashboard.State())
        self.assertIn("ON DEMAND", text)
        self.assertNotIn("8766", text)

    def test_rich_header_only_when_tall_enough(self):
        self.assertIn("MQ CONTROL CENTER", self.render(160, 48, dashboard.State()))
        short = self.render(130, 40, dashboard.State())
        self.assertNotIn("MQ CONTROL CENTER", short)
        self.assertIn("QUICK ACTIONS", short)

    def test_no_quick_action_is_cut_at_any_full_width(self):
        for w in (120, 130, 150):
            text = self.render(w, 40, dashboard.State())
            for key, title, *_ in views.QUICK_ACTIONS:
                self.assertIn(f" {key} {title}", text, (w, title))

    def test_reference_layout_cuts_no_label_at_120x46(self):
        # 120x46 is the documented reference size for the rich layout.
        data = fixture()
        data["routing"]["data"]["task_classes"]["docs-review"]["actual"]["window_days"] = 66.652
        data["routing"]["data"]["thresholds"]["minimum_window_days"] = 14
        screen = FakeScreen(120, 46)
        dashboard.draw(screen, dashboard.Theme(False), data, dashboard.State())
        text = screen.text()
        self.assertIn("MQ CONTROL CENTER", text)
        for key, title, sub, *_ in views.QUICK_ACTIONS:
            self.assertRegex(text, rf" {key} +{re.escape(title)} ", title)
            self.assertIn(sub, text, sub)
        self.assertRegex(text, r"OBSERVE ?· ?MANAGE ?· ?ANALYZE ?· ?IMPROVE")
        # Panel rows must fit on one line, not wrap a value onto the next row.
        self.assertIn("66 / 14 days", text)
        self.assertIn("Response time         – AI > OpenAI", text)
        self.assertNotIn("│   days", text)

    def test_compact_panel_hint_names_its_section_not_an_index(self):
        # Section indexes look like quick-action keys: "→ 1" read as Doctor.
        for focus, name in ((0, "Repositories"), (1, "MCP Services"), (5, "GitHub & Releases")):
            st = dashboard.State()
            st.home_focus = focus
            lines, _ = dashboard.home_compact_lines(fixture(), st, 76)
            joined = "\n".join(views.text_of(x) for x in lines)
            self.assertIn("Enter → " + name, joined)
            self.assertNotRegex(joined, r"Enter → \d")

    def test_missing_host_data_shows_dashes_not_values(self):
        data = fixture()
        screen = FakeScreen(160, 48)
        dashboard.draw(screen, dashboard.Theme(False), data, dashboard.State())
        self.assertIn("monochrome", screen.text())

    def test_compact_home_keeps_every_panel(self):
        st = dashboard.State()
        screen = FakeScreen(80, 24)
        dashboard.draw(screen, dashboard.Theme(False), fixture(), st)
        self.assertIn("HOME (compact)", screen.text())
        lines, starts = dashboard.home_compact_lines(fixture(), st, 76)
        joined = "\n".join(views.text_of(x) for x in lines)
        for label in ("REPOSITORIES", "MCP SERVICES", "AI MODELS", "EVIDENCE & LEARNING", "RECENT RESULTS",
                      "GITHUB & RELEASES", "QUICK ACTIONS"):
            self.assertIn(label, joined)

    def test_every_tab_renders_at_full_and_compact_sizes(self):
        for w, h in ((160, 48), (120, 36), (80, 24), (60, 20)):
            for n, (_name, tabs) in enumerate(views.SECTIONS[1:], start=1):
                for t in range(len(tabs)):
                    st = dashboard.State()
                    dashboard.open_section(st, n, t)
                    self.render(w, h, st)  # raises curses.error on any out-of-bounds write

    def test_too_small_asks_for_resize(self):
        self.assertIn("needs 60x20", self.render(50, 15, dashboard.State()))


class Keys(unittest.TestCase):
    def setUp(self):
        self.st, self.c, self.data = dashboard.State(), FakeCollector(), fixture()

    def press(self, *keys):
        result = True
        for key in keys:
            result = dashboard.handle_key(ord(key) if isinstance(key, str) else key, self.st, self.data, self.c)
        return result

    def test_number_tab_escape_and_quit(self):
        self.press("4")
        self.assertEqual((self.st.level, self.st.section), ("section", 3))
        self.press(curses.KEY_RIGHT, curses.KEY_RIGHT)
        self.assertEqual(self.st.tab, 2)
        self.press(27)
        self.assertEqual(self.st.level, "home")
        self.assertFalse(self.press("q"))

    def test_m_and_l_open_mongo_and_mqlaunch(self):
        calls = []
        original = dashboard.open_program
        dashboard.open_program = lambda scr, name, path: calls.append((name, path)) or f"Back from {name}"
        try:
            dashboard.handle_key(ord("m"), self.st, self.data, self.c, scr=object())
            dashboard.handle_key(ord("L"), self.st, self.data, self.c, scr=object())
        finally:
            dashboard.open_program = original
        self.assertEqual([name for name, _ in calls], ["mongoTerminal", "mqlaunch"])
        self.assertEqual(calls[1][1], str(sources.REPO_ROOT / "bin" / "mqlaunch"))
        self.assertEqual(self.st.note, "Back from mqlaunch")

    def test_home_grid_navigation_and_enter(self):
        self.press(curses.KEY_DOWN)
        self.assertEqual(self.st.home_focus, 3)
        self.press(curses.KEY_DOWN)
        self.assertEqual(self.st.home_focus, 6)
        self.press(curses.KEY_RIGHT, 10)
        self.assertEqual(self.st.section, views.SECTION_NAMES.index("Repositories"))

    def test_search_from_home_opens_section(self):
        self.press("/", *"repair", 10)
        self.assertEqual(self.st.section, views.SECTION_NAMES.index("Repair Planner"))

    def test_search_filters_rows_and_escape_clears(self):
        self.press("2", "/", *"obsidian", 10)
        view = dashboard.current_view(self.data, self.st)
        self.assertEqual(len(dashboard.filtered_rows(view, self.st.search)), 1)
        self.press(27)
        self.assertEqual(self.st.search, "")
        self.assertEqual(self.st.level, "section")

    def test_export_requires_confirmation(self):
        self.press("5", *[curses.KEY_RIGHT] * 5, 10)
        self.assertIsNotNone(self.st.confirm)
        self.press("n")
        self.assertEqual(self.c.actions, [])
        self.press(10, "y")
        self.assertEqual(self.c.actions, ["export"])

    def test_openai_test_requires_confirmation(self):
        self.press("4", curses.KEY_RIGHT, curses.KEY_RIGHT, curses.KEY_RIGHT, 10)
        self.assertIn("OpenAI", self.st.confirm["prompt"])
        self.press("y")
        self.assertEqual(self.c.actions, ["openai_test"])

    def test_refresh_and_help(self):
        self.press("r")
        self.assertEqual(self.c.refreshes, 1)
        self.press("h")
        self.assertEqual(views.SECTION_NAMES[self.st.section], "Help")

    def test_tab_switches_detail_focus(self):
        self.press("1", 9)
        self.assertEqual(self.st.focus, "detail")
        self.press(27)
        self.assertEqual(self.st.focus, "rows")



class RefreshAndRepairHistory(unittest.TestCase):
    def test_refresh_tiers_and_manual_requests_do_not_overlap(self):
        import threading
        from unittest import mock
        calls = []
        gate = threading.Event()
        c = sources.Collector({"services": ("local", lambda: calls.append("local") or {}),
                               "stack": ("agent", lambda: calls.append("agent") or {})}, github=False)
        with mock.patch.object(sources.time, "monotonic", return_value=100):
            c.start()
            c.wait()
        with mock.patch.object(sources.time, "monotonic", return_value=116):
            c.refresh_due()
            c.wait()
        self.assertEqual(calls.count("local"), 2)
        self.assertEqual(calls.count("agent"), 1)
        with mock.patch.object(sources.time, "monotonic", return_value=161):
            c.refresh_due()
            c.wait()
        self.assertEqual(calls.count("agent"), 2)
        slow = sources.Collector({"slow": ("slow", lambda: gate.wait(2) or {})}, github=False)
        slow.start()
        generation = slow.generation
        slow.start()  # coalesce repeated R requests, never duplicate a running probe
        slow.refresh_due()
        self.assertEqual(slow.generation, generation)
        gate.set()
        slow.wait()
        slow.refresh_due()
        slow.wait()
        self.assertEqual(slow.generation, generation + 1)
        self.assertEqual(sources.refresh_interval("github"), 300)

    def test_repair_history_requires_fresh_successful_evidence(self):
        from unittest import mock
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(sources, "REPAIR_DIR", Path(tmp)):
            issue = {"component": "mq-mcp", "evidence": "launchctl print + lsof",
                     "title": "service down", "severity": "FAIL", "command": "launchctl kickstart"}
            data = {"services": env([])}
            record = sources.record_repair_plan(issue, ["services"], data)
            self.assertEqual(record["execution"], "UNVERIFIED")
            unchanged = sources.follow_up_repairs(data, [])
            self.assertEqual(unchanged["records"][0]["after"]["status"], "UNVERIFIED")
            bad = {"services": dict(failed("down"), sample_id="failed-new")}
            self.assertEqual(sources.follow_up_repairs(bad, [])["records"][0]["after"]["status"], "UNVERIFIED")
            good = {"services": dict(env([]), sample_id="measured-new")}
            observed = sources.follow_up_repairs(good, [issue])["records"][0]
            self.assertEqual(observed["after"]["status"], "STILL_PRESENT")
            fixed = {"services": dict(env([]), sample_id="measured-again")}
            observed = sources.follow_up_repairs(fixed, [])["records"][0]
            self.assertEqual(observed["after"]["status"], "NO_LONGER_DETECTED")
            self.assertEqual(observed["execution"], "UNVERIFIED")
            self.assertEqual(observed["before"]["severity"], "FAIL")
            self.assertEqual(len(sources.collect_repair_history()["records"]), 1)

    def test_repair_history_is_redacted_and_malformed_records_are_reported(self):
        from unittest import mock
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(sources, "REPAIR_DIR", Path(tmp)):
            issue = {"component": "test", "title": "sk-proj-" + "a" * 40,
                     "evidence": "test", "severity": "WARN", "command": "echo test"}
            sources.record_repair_plan(issue, [], {})
            self.assertNotIn(issue["title"], "".join(p.read_text() for p in Path(tmp).glob("*.json")))
            (Path(tmp) / "broken.json").write_text("{")
            self.assertEqual(len(sources.collect_repair_history()["errors"]), 1)

    def test_confirmed_copy_records_history_but_failed_copy_does_not(self):
        from unittest import mock
        issue = {"component": "mq-mcp", "evidence": "launchctl print + lsof", "title": "down",
                 "severity": "FAIL", "command": "launchctl kickstart"}
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(sources, "REPAIR_DIR", Path(tmp)):
            data = {"services": env([])}
            c = sources.Collector({}, github=False)
            st = dashboard.State()
            st.confirm = {"kind": "copy", "text": issue["command"], "repair": issue,
                          "source_keys": ["services"], "before_sources": data}
            with mock.patch.object(sources, "copy_to_clipboard", return_value={"copied": issue["command"]}):
                dashboard.run_confirmed(st, c, data)
                result = c.wait()
            self.assertTrue(result["copy"]["ok"])
            self.assertEqual(len(sources.collect_repair_history()["records"]), 1)
            st.confirm = {"kind": "copy", "text": "false", "repair": issue, "source_keys": ["services"]}
            with mock.patch.object(sources, "copy_to_clipboard", side_effect=sources.SourceError("clipboard unavailable")):
                dashboard.run_confirmed(st, c, data)
                c.wait()
            self.assertFalse(c.snapshot()["copy"]["ok"])
            self.assertEqual(len(sources.collect_repair_history()["records"]), 1)
            with mock.patch.object(sources, "record_repair_plan", side_effect=PermissionError("denied")), \
                    mock.patch.object(sources, "copy_to_clipboard", return_value={"copied": "test"}):
                st.confirm = {"kind": "copy", "text": "test", "repair": issue}
                dashboard.run_confirmed(st, c, data)
                dashboard.resolve_action_note(st, c.wait())
                self.assertIn("history could not be saved", st.note)

    def test_fix_plan_keeps_its_original_evidence_and_history_renders(self):
        from unittest import mock
        data = fixture()
        data["services"]["data"][0]["state"] = "DOWN"
        plan = views.build_view(5, 3, data)
        issue = next(payload for _, payload in plan.rows if payload["evidence"] == "launchctl print + lsof")
        action = plan.enter(issue)
        self.assertEqual(action["source_keys"], ["services"])
        original = action["before_sources"]["services"]
        data["services"] = dict(env([]), sample_id="replacement")
        self.assertIs(action["before_sources"]["services"], original)
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(sources, "REPAIR_DIR", Path(tmp)):
            record = sources.record_repair_plan(issue, action["source_keys"], action["before_sources"])
            history = views.build_view(5, 4, {"repair_history": env(sources.collect_repair_history())})
            self.assertEqual(len(history.rows), 1)
            self.assertIn("UNVERIFIED", views.text_of(history.detail(record)[0]))
            # External modifications are redacted on read, not only on write.
            path = next(Path(tmp).glob("*.json"))
            record["before"]["command"] = "sk-proj-" + "a" * 40
            path.write_text(json.dumps(record))
            self.assertNotIn(record["before"]["command"], json.dumps(sources.collect_repair_history()))

    def test_interactive_loop_ticks_refresh_without_a_keypress(self):
        from unittest import mock
        c, scr = mock.Mock(), mock.Mock()
        c.sources = {}
        c.snapshot.return_value = {}
        scr.getch.side_effect = [-1, ord("q")]
        with mock.patch.object(dashboard.curses, "curs_set"), mock.patch.object(dashboard.curses, "mousemask"), \
                mock.patch.object(dashboard.Theme, "init", return_value=lambda _: 0), mock.patch.object(dashboard, "draw"):
            dashboard.interactive(scr, c)
        self.assertEqual(c.refresh_due.call_count, 2)

    def test_github_refresh_uses_its_own_interval(self):
        from unittest import mock
        c = sources.Collector({"stack": ("agent", lambda: {"repos": [{"name": "macos-scripts"}]})})
        with mock.patch.object(sources, "collect_github", return_value={}) as github:
            with mock.patch.object(sources.time, "monotonic", return_value=100):
                c.start()
                c.wait()
            with mock.patch.object(sources.time, "monotonic", return_value=161):
                c.refresh_due()
                c.wait()
            self.assertEqual(github.call_count, 1)
            with mock.patch.object(sources.time, "monotonic", return_value=401):
                c.refresh_due()
                c.wait()
            self.assertEqual(github.call_count, 2)

    def test_malformed_stack_does_not_leave_github_pending_forever(self):
        c = sources.Collector({"stack": ("bad stack", lambda: {"repos": ["not a repository object"]})})
        c.start()
        result = c.wait(timeout=0.5)
        self.assertEqual(result["_pending"], [])
        self.assertFalse(result["github"]["ok"])

    def test_repair_history_rejects_an_id_outside_its_directory(self):
        from unittest import mock
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(sources, "REPAIR_DIR", Path(tmp)):
            (Path(tmp) / "bad.json").write_text(json.dumps({"schema": "mq.dashboard-repair.v1", "id": "../escape",
                                                          "before": {}, "sources": {}, "after": {}}))
            history = sources.collect_repair_history()
            self.assertEqual(history["records"], [])
            self.assertEqual(len(history["errors"]), 1)



class ReviewRegressions(unittest.TestCase):
    """Defects found in review of the control-center PR."""

    def test_results_are_stored_as_they_finish(self):
        import time
        collector = sources.Collector({"slow": ("slow", lambda: time.sleep(2) or {}),
                                       "fast": ("fast", lambda: {"x": 1})}, github=False)
        collector.start()
        deadline = time.monotonic() + 1.0
        while "fast" not in collector.snapshot() and time.monotonic() < deadline:
            time.sleep(0.05)
        data = collector.snapshot()
        self.assertIn("fast", data)
        self.assertIn("slow", data["_pending"])

    def test_quitting_does_not_wait_for_running_sources(self):
        import subprocess
        import time
        script = ("import sys, time; sys.path.insert(0, %r); import dashboard_sources as s; "
                  "c = s.Collector({'slow': ('slow', lambda: time.sleep(6))}, github=False); c.start(); time.sleep(0.3)"
                  % str(DASH))
        started = time.monotonic()
        subprocess.run([sys.executable, "-c", script], timeout=20, check=True)
        self.assertLess(time.monotonic() - started, 3)

    def test_same_minute_snapshots_do_not_crash_history(self):
        data = {"snapshots": env({"stack-status": [{"file": "a.json", "status": "PASS", "mtime": "2026-10-17T10:00"},
                                                   {"file": "b.json", "status": "PASS", "mtime": "2026-10-17T10:00"}]}),
                "_pending": []}
        self.assertEqual(len(views.build_view(7, 2, data).rows), 2)

    def test_view_errors_render_instead_of_crashing(self):
        original = views._BUILDERS[("Automation", "Jobs")]
        views._BUILDERS[("Automation", "Jobs")] = lambda d, u: 1 / 0
        try:
            st = dashboard.State()
            dashboard.open_section(st, 7, 1)
            view = dashboard.current_view(fixture(), st)
        finally:
            views._BUILDERS[("Automation", "Jobs")] = original
        self.assertIn("ZeroDivisionError", views.text_of(view.lines[0]))

    def test_security_without_mcp_is_not_pass(self):
        data = fixture()
        data["mcp"] = failed("timeout")
        cards = {c[0]: c for c in views.health_cards(data)}
        self.assertNotEqual(cards["Security"][2], "PASS")

    def test_failed_openai_test_is_fail(self):
        data = fixture()
        data["openai_test"] = failed("TimeoutExpired")
        self.assertEqual(views.openai_state(data)[0], "FAIL")

    def test_action_note_reports_the_real_outcome(self):
        st, c = dashboard.State(), FakeCollector()
        st.confirm = {"kind": "export", "prompt": "?"}
        dashboard.run_confirmed(st, c, fixture())
        self.assertNotIn("written", st.note)
        dashboard.resolve_action_note(st, {"export": failed("PermissionError"), "_pending": []})
        self.assertIn("PermissionError", st.note)
        st.confirm = {"kind": "copy", "text": "ls", "prompt": "?"}
        dashboard.run_confirmed(st, c, fixture())
        dashboard.resolve_action_note(st, {"copy": env({"copied": "ls"}), "_pending": []})
        self.assertIn("Copied", st.note)

    def test_compact_home_arrows_follow_the_column(self):
        st = dashboard.State()
        st.home_compact = True
        dashboard.home_key(curses.KEY_DOWN, st)
        self.assertEqual(st.home_focus, 1)
        dashboard.home_key(curses.KEY_UP, st)
        self.assertEqual(st.home_focus, 0)

    def test_compact_home_shows_last_line_when_focused(self):
        st = dashboard.State()
        st.home_focus = 6
        screen = FakeScreen(60, 20)
        dashboard.draw(screen, dashboard.Theme(False), fixture(), st)
        self.assertIn("Quit", screen.text())

    def test_json_mode_reports_timed_out_sources(self):
        data = dashboard.finalize_for_json({"stack": env({}), "_pending": ["github"]})
        self.assertFalse(data["github"]["ok"])
        self.assertTrue(any(i["component"] == "source:github" for i in views.detect_issues(data)))


class EntryPoint(unittest.TestCase):
    def test_non_tty_exits_2_without_json(self):
        import subprocess
        result = subprocess.run([sys.executable, str(DASH / "mq_dashboard.py")], stdin=subprocess.DEVNULL,
                                capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 2)
        self.assertIn("--json", result.stderr)

    def test_json_mode_prints_sources_and_derived_summary(self):
        # Covers `mqlaunch dashboard --json` for tests/output-mode-parity-smoke.sh:
        # the real sources reach mq-agent, gh and doctor, so collection is stubbed.
        import io
        from contextlib import redirect_stdout
        from unittest import mock

        class FakeCollector:
            def start(self):
                pass

            def wait(self):
                return {**fixture(), "_pending": ["github"]}

        out = io.StringIO()
        with mock.patch.object(dashboard.sources, "Collector", FakeCollector), \
                mock.patch.object(sys, "argv", ["mq_dashboard.py", "--json"]), redirect_stdout(out):
            code = dashboard.main()
        self.assertEqual(code, 0)
        doc = json.loads(out.getvalue())
        self.assertIn("stack", doc)
        self.assertFalse(doc["github"]["ok"])
        self.assertIn("overall", doc["derived"])
        self.assertFalse([key for key in doc if key.startswith("_")])


if __name__ == "__main__":
    unittest.main()
