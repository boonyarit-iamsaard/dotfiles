"""Tests for the macOS Antigravity CLI (agy) and Claude Code status lines."""

from __future__ import annotations

import json
import os
import re
import subprocess
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

MACOS_DIR = Path(__file__).resolve().parent.parent
AGY_STATUSLINE = MACOS_DIR / ".gemini" / "antigravity-cli" / "statusline.sh"
CLAUDE_STATUSLINE = MACOS_DIR / "claude" / ".claude" / "statusline.sh"
ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")


def strip_ansi(text: str) -> str:
    return ANSI_RE.sub("", text)


def run_statusline(
    payload: dict | str,
    *,
    command: tuple[str, ...] = (str(AGY_STATUSLINE),),
    env_overrides: dict[str, str] | None = None,
    keep_colors: bool = False,
) -> list[str]:
    raw = payload if isinstance(payload, str) else json.dumps(payload)
    env = os.environ.copy()
    env.setdefault("GIT_CONFIG_GLOBAL", "/dev/null")
    if env_overrides:
        env.update(env_overrides)
    result = subprocess.run(
        command,
        input=raw,
        capture_output=True,
        text=True,
        env=env,
        check=True,
    )
    text = result.stdout if keep_colors else strip_ansi(result.stdout)
    return text.split("\n")


class AgyStatusLineTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.project_dir = Path(self._tmp.name) / "project"
        self.project_dir.mkdir()

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_full_payload_with_rate_limits_and_gradient_bars(self) -> None:
        now = int(datetime.now(timezone.utc).timestamp())
        payload = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"display_name": "Gemini Neon (Medium)", "effort": "medium"},
            "context_window": {
                "used_percentage": 34.4,
                "total_input_tokens": 27000,
                "total_output_tokens": 1800,
                "context_window_size": 1000000,
            },
            "cost": {"total_cost_usd": 4.1},
            "rate_limits": {
                "five_hour": {"used_percentage": 38.2, "resets_at": now + 3750},
                "seven_day": {"used_percentage": 81, "resets_at": now + 61250},
            },
        }
        lines = run_statusline(payload)
        self.assertEqual(len(lines), 3)
        self.assertEqual(
            lines[0],
            "project │ Gemini Neon (Medium) │ 🔥 ██████████ 34% │ 28.8k/1.0M │ $4.10",
        )
        self.assertEqual(lines[1], "├ 5h ███████┃██  38%  ↺ 1h02m · 3h57m of 5h")
        self.assertEqual(lines[2], "└ 7d ████████┃█  81%  ↺ 17h00m · day 7 of 7")

        colored = run_statusline(payload, keep_colors=True)
        esc = "\x1b"
        empty_cells = colored[0].count(f"{esc}[38;5;236m█")
        self.assertEqual(empty_cells, 7)

        empty = f"{esc}[38;5;236m█"
        empty_marker = f"{esc}[48;5;236;38;5;231m┃{esc}[49m"
        five_hour_bar = (
            f"{esc}[38;5;77m█{esc}[38;5;113m█{esc}[38;5;149m█{esc}[38;5;185m█"
            + empty * 3
            + empty_marker
            + empty * 2
        )
        seven_day_bar = (
            f"{esc}[38;5;77m█{esc}[38;5;113m█{esc}[38;5;149m█{esc}[38;5;185m█"
            f"{esc}[38;5;221m█{esc}[38;5;220m█{esc}[38;5;214m█{esc}[38;5;208m█"
            + empty_marker
            + empty
        )
        self.assertIn(five_hour_bar, colored[1])
        self.assertIn(seven_day_bar, colored[2])

    def test_effort_appended_and_project_dir_fallback(self) -> None:
        payload = {
            "workspace": {"project_dir": str(self.project_dir)},
            "model": {"display_name": "Gemini Neon", "effort": "high"},
            "context_window": {
                "used_percentage": 12,
                "total_input_tokens": 12000,
                "total_output_tokens": 0,
                "context_window_size": 1000000,
            },
        }
        lines = run_statusline(payload)
        self.assertEqual(
            lines,
            ["project │ Gemini Neon high │ 🔥 ██████████ 12% │ 12.0k/1.0M"],
        )

    def test_git_branch_detection(self) -> None:
        env = os.environ.copy()
        env["GIT_CONFIG_GLOBAL"] = "/dev/null"
        subprocess.run(
            ["git", "init", "-q", "-b", "feat/statusline", str(self.project_dir)],
            env=env,
            check=True,
        )
        payload = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"display_name": "Gemini Helium"},
        }
        lines = run_statusline(payload)
        self.assertEqual(lines, ["feat/statusline │ Gemini Helium │ 🔥 ██████████ 0%"])

    def test_quota_gemini_with_iso_reset_time(self) -> None:
        reset_iso = (datetime.now(timezone.utc) + timedelta(seconds=61250)).isoformat()
        payload = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"id": "gemini-neon", "display_name": "Gemini Neon (Medium)"},
            "context_window": {
                "used_percentage": 20,
                "total_input_tokens": 5000,
                "total_output_tokens": 500,
                "context_window_size": 1000000,
            },
            "quota": {
                "gemini-5h": {"remaining_fraction": 0.62, "reset_in_seconds": 3750},
                "gemini-weekly": {"remaining_fraction": 0.19, "reset_time": reset_iso},
                "3p-5h": {"remaining_fraction": 0.90, "reset_in_seconds": 1800},
            },
        }
        lines = run_statusline(payload)
        self.assertEqual(len(lines), 3)
        self.assertEqual(lines[1], "├ 5h ███████┃██  38%  ↺ 1h02m · 3h57m of 5h")
        self.assertEqual(lines[2], "└ 7d ████████┃█  81%  ↺ 17h00m · day 7 of 7")

    def test_quota_claude_3p_buckets(self) -> None:
        payload = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"id": "claude-opus-4-6", "display_name": "Claude Opus 4.6"},
            "context_window": {
                "used_percentage": 10,
                "total_input_tokens": 1000,
                "total_output_tokens": 0,
                "context_window_size": 200000,
            },
            "quota": {
                "gemini-5h": {"remaining_fraction": 0.90, "reset_in_seconds": 1800},
                "3p-5h": {"remaining_fraction": 0.45, "reset_in_seconds": 600},
                "3p-weekly": {"remaining_fraction": 0.25, "reset_in_seconds": 86400},
            },
        }
        lines = run_statusline(payload)
        self.assertEqual(len(lines), 3)
        self.assertEqual(lines[1], "├ 5h █████████┃  55%  ↺ 10m · 4h50m of 5h")
        self.assertEqual(lines[2], "└ 7d ████████┃█  75%  ↺ 1d0h · day 7 of 7")

    def test_quota_prefix_fallback(self) -> None:
        payload = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"id": "claude-opus-4-6", "display_name": "Claude Opus 4.6"},
            "quota": {
                "gemini-5h": {"remaining_fraction": 0.80, "reset_in_seconds": 600},
            },
        }
        lines = run_statusline(payload)
        self.assertEqual(len(lines), 2)
        self.assertEqual(lines[1], "├ 5h █████████┃  20%  ↺ 10m · 4h50m of 5h")

    def test_elapsed_and_missing_resets(self) -> None:
        now = int(datetime.now(timezone.utc).timestamp())
        payload = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"display_name": "Gemini Neon"},
            "rate_limits": {
                "five_hour": {"used_percentage": 100},
                "seven_day": {"used_percentage": 5, "resets_at": now - 60},
            },
        }
        lines = run_statusline(payload)
        self.assertEqual(lines[1], "├ 5h ██████████ 100%")
        self.assertEqual(lines[2], "└ 7d ██████████   5%  ↺ now")

    def test_minimal_and_tokens_without_context_size(self) -> None:
        minimal = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"display_name": "Gemini Helium"},
            "context_window": {
                "used_percentage": 0,
                "total_input_tokens": 0,
                "total_output_tokens": 0,
                "context_window_size": 0,
            },
        }
        self.assertEqual(
            run_statusline(minimal),
            ["project │ Gemini Helium │ 🔥 ██████████ 0%"],
        )

        tokens_only = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"display_name": "Gemini Helium"},
            "context_window": {"total_input_tokens": 500, "context_window_size": 0},
        }
        self.assertEqual(
            run_statusline(tokens_only),
            ["project │ Gemini Helium │ 🔥 ██████████ 0% │ 500"],
        )

    def test_locale_independence(self) -> None:
        payload = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"display_name": "Gemini Neon (Medium)"},
            "context_window": {
                "used_percentage": 34.4,
                "total_input_tokens": 27000,
                "total_output_tokens": 1800,
                "context_window_size": 1000000,
            },
            "cost": {"total_cost_usd": 4.1},
        }
        lines = run_statusline(payload, env_overrides={"LC_ALL": "de_DE.UTF-8"})
        self.assertRegex(lines[0], r"28\.8k/1\.0M │ \$4\.10$")

    def test_malformed_and_invalid_json_fallbacks(self) -> None:
        malformed = {
            "workspace": {"current_dir": str(self.project_dir)},
            "model": {"display_name": "Gemini Neon", "effort": False},
            "context_window": {"used_percentage": -5, "total_input_tokens": "lots"},
            "cost": {"total_cost_usd": "abc"},
            "quota": {"gemini-5h": {"remaining_fraction": "high"}},
        }
        self.assertEqual(
            run_statusline(malformed),
            ["project │ Gemini Neon │ 🔥 ██████████ -5%"],
        )

        fallback = run_statusline("not json")
        self.assertEqual(len(fallback), 1)
        self.assertRegex(fallback[0], r"^\S+ │ \? │ 🔥 ██████████ 0%$")

    def test_marker_keeps_fill_color_and_distant_reset_clamps(self) -> None:
        now = int(datetime.now(timezone.utc).timestamp())
        esc = "\x1b"
        empty = f"{esc}[38;5;236m█"
        empty_marker = f"{esc}[48;5;236;38;5;231m┃{esc}[49m"
        ahead = {
            "workspace": {"current_dir": str(self.project_dir)},
            "rate_limits": {
                "five_hour": {"used_percentage": 80, "resets_at": now + 13000},
                "seven_day": {"used_percentage": 0, "resets_at": now + 9999999},
            },
        }
        lines = run_statusline(ahead, keep_colors=True)
        self.assertIn(
            f"{esc}[38;5;113m█{esc}[48;5;149;38;5;231m┃{esc}[49m{esc}[38;5;185m█",
            lines[1],
        )
        self.assertIn(empty_marker + empty * 9, lines[2])
        self.assertIn("day 1 of 7", lines[2])

    def test_pace_margin_colors(self) -> None:
        now = int(datetime.now(timezone.utc).timestamp())
        esc = "\x1b"
        pace = {
            "workspace": {"current_dir": str(self.project_dir)},
            "rate_limits": {
                "five_hour": {"used_percentage": 54, "resets_at": now + 9000},
                "seven_day": {"used_percentage": 56, "resets_at": now + 302400},
            },
        }
        lines = run_statusline(pace, keep_colors=True)
        self.assertIn(f" · {esc}[38;5;240m2h30m of 5h", lines[1])
        self.assertIn(f" · {esc}[38;5;214mday 4 of 7", lines[2])


class ClaudeStatusLineTest(unittest.TestCase):
    def limit_rows(self, five_hour: dict, seven_day: dict, **kwargs) -> list[str]:
        payload = {
            "model": {"display_name": "Opus 5.5"},
            "thinking": {"enabled": True},
            "rate_limits": {"five_hour": five_hour, "seven_day": seven_day},
        }
        lines = run_statusline(payload, command=("sh", str(CLAUDE_STATUSLINE)), **kwargs)
        self.assertEqual(len(lines), 3)
        return lines[1:]

    def test_elapsed_marker_and_text(self) -> None:
        now = int(datetime.now(timezone.utc).timestamp())
        rows = self.limit_rows(
            {"used_percentage": 38.2, "resets_at": now + 3750},
            {"used_percentage": 81, "resets_at": now + 61250},
        )
        self.assertEqual(rows[0], "├ 5h ███████┃██  38%  ↺ 1h02m · 3h57m of 5h")
        self.assertEqual(rows[1], "└ 7d ████████┃█  81%  ↺ 17h00m · day 7 of 7")

    def test_missing_and_expired_resets_have_no_marker(self) -> None:
        now = int(datetime.now(timezone.utc).timestamp())
        rows = self.limit_rows(
            {"used_percentage": 100},
            {"used_percentage": 5, "resets_at": now - 60},
        )
        self.assertEqual(rows[0], "├ 5h ██████████ 100%")
        self.assertEqual(rows[1], "└ 7d ██████████   5%  ↺ now")

    def test_marker_keeps_fill_color_and_distant_reset_clamps(self) -> None:
        now = int(datetime.now(timezone.utc).timestamp())
        rows = self.limit_rows(
            {"used_percentage": 80, "resets_at": now + 13000},
            {"used_percentage": 0, "resets_at": now + 9999999},
            keep_colors=True,
        )
        self.assertIn("\x1b[48;5;149;38;5;231m┃\x1b[49m", rows[0])
        self.assertIn("\x1b[48;5;236;38;5;231m┃\x1b[49m" + "\x1b[38;5;236m█" * 9, rows[1])
        self.assertIn("day 1 of 7", rows[1])

    def test_pace_margin_colors(self) -> None:
        now = int(datetime.now(timezone.utc).timestamp())
        rows = self.limit_rows(
            {"used_percentage": 54, "resets_at": now + 9000},
            {"used_percentage": 56, "resets_at": now + 302400},
            keep_colors=True,
        )
        self.assertIn(" · \x1b[38;5;240m2h30m of 5h", rows[0])
        self.assertIn(" · \x1b[38;5;214mday 4 of 7", rows[1])


if __name__ == "__main__":
    unittest.main()
