"""
Unit tests for CLI commands.
Uses Click's test runner.
"""

import json
from datetime import datetime
from pathlib import Path
from unittest.mock import Mock, patch

import pytest
from click.testing import CliRunner

from system_monitor.cli import cli
from system_monitor.models import ProcessInfo


@pytest.fixture
def runner() -> CliRunner:
    """Create a Click test runner."""
    return CliRunner()


def _snapshot_stub(cpu_percent: float = 50.0, memory_percent: float = 60.0) -> Mock:
    """
    Build a snapshot stub that satisfies both exporter paths.

    The display exporter reads attributes directly while the JSON path calls
    to_dict(), so a bare Mock only covers the latter.
    """
    snapshot = Mock()
    snapshot.timestamp = datetime(2024, 1, 1, 12, 0, 0)
    snapshot.os = "Linux"
    snapshot.cpu_percent = cpu_percent
    snapshot.memory_percent = memory_percent
    snapshot.disk_usage = []
    snapshot.disk_io = []
    snapshot.top_processes = []
    snapshot.aggregated_totals = []
    snapshot.to_dict.return_value = {
        "timestamp": "2024-01-01T12:00:00",
        "os": "Linux",
        "cpu_percent": cpu_percent,
        "memory_percent": memory_percent,
        "disk_usage": [],
        "disk_io": [],
        "top_processes": [],
        "aggregated_totals": [],
    }
    return snapshot


class TestCLIVersion:
    """Tests for version command."""

    def test_version(self, runner: CliRunner) -> None:
        """Test version output."""
        result = runner.invoke(cli, ["--version"])
        assert result.exit_code == 0
        assert "system-monitor" in result.output


class TestCLIMonitor:
    """Tests for main monitoring command."""

    @patch("system_monitor.cli.SystemMonitor")
    def test_display_mode(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test display mode output."""
        mock_monitor = Mock()
        mock_snapshot = _snapshot_stub()
        mock_monitor.get_snapshot.return_value = mock_snapshot
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, [])

        # Should run without errors
        assert result.exit_code == 0
        assert "System Resource Monitor" in result.output
        # 50% CPU sits below the default 80% threshold, so it must not be flagged
        assert "(HIGH)" not in result.output

    @patch("system_monitor.cli.SystemMonitor")
    def test_json_output(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test JSON output format."""
        mock_monitor = Mock()
        mock_snapshot = _snapshot_stub()
        mock_monitor.get_snapshot.return_value = mock_snapshot
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["--format", "json"])

        assert result.exit_code == 0
        data = json.loads(result.output)
        assert data["os"] == "Linux"
        assert data["cpu_percent"] == 50.0

    @patch("system_monitor.cli.SystemMonitor")
    def test_csv_requires_export_and_exports_files(
        self, mock_monitor_class: Mock, runner: CliRunner, tmp_path: Path
    ) -> None:
        """Test CSV without --export exits 1, and --export writes JSON/CSV files."""
        mock_monitor_class.return_value = Mock(get_snapshot=Mock(return_value=_snapshot_stub()))
        assert runner.invoke(cli, ["--format", "csv"]).exit_code == 1

        csv_file, json_file = tmp_path / "out.csv", tmp_path / "out.json"
        assert runner.invoke(cli, ["--format", "csv", "--export", str(csv_file)]).exit_code == 0
        assert runner.invoke(cli, ["--format", "json", "--export", str(json_file)]).exit_code == 0
        assert csv_file.exists() and json.loads(json_file.read_text())["os"] == "Linux"

    @patch("system_monitor.cli.time.sleep")
    @patch("system_monitor.cli.SystemMonitor")
    def test_watch_mode_appends_json_array_and_csv(
        self, mock_monitor_class: Mock, mock_sleep: Mock, runner: CliRunner, tmp_path: Path
    ) -> None:
        """Test watch mode preserves all ticks instead of overwriting export files."""
        snap1, snap2 = _snapshot_stub(cpu_percent=10.0), _snapshot_stub(cpu_percent=20.0)
        snap2.aggregated_totals = [ProcessInfo("py", 0, 0.0, 64.0, instances=2)]
        mock_monitor = mock_monitor_class.return_value

        for fmt, ext in (("json", "json"), ("csv", "csv")):
            mock_monitor.get_snapshot.side_effect = [snap1, snap2]
            mock_sleep.side_effect = [None, None, KeyboardInterrupt()]
            out = tmp_path / f"watch.{ext}"
            assert runner.invoke(cli, ["--watch", "-f", fmt, "-e", str(out)]).exit_code == 0

        j_data = json.loads((tmp_path / "watch.json").read_text())
        assert [x["cpu_percent"] for x in j_data] == [10.0, 20.0]
        csv_lines = (tmp_path / "watch.csv").read_text().splitlines()
        assert sum(1 for line in csv_lines if line.startswith("timestamp,")) == 1
        assert any(",aggregate,py,,,64.0,2,,," in line for line in csv_lines)


class TestCLIThresholds:
    """Tests for the --cpu-threshold and --mem-threshold options."""

    @patch("system_monitor.cli.SystemMonitor")
    def test_cpu_threshold_flag_applies(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test that --cpu-threshold lowers the boundary for the HIGH marker."""
        mock_monitor = Mock()
        mock_snapshot = _snapshot_stub(cpu_percent=50.0)
        mock_monitor.get_snapshot.return_value = mock_snapshot
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["--cpu-threshold", "40"])

        assert result.exit_code == 0
        assert "(HIGH)" in result.output

    @patch("system_monitor.cli.SystemMonitor")
    def test_mem_threshold_flag_applies(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test that --mem-threshold lowers the boundary for the HIGH marker."""
        mock_monitor = Mock()
        mock_snapshot = _snapshot_stub(memory_percent=60.0)
        mock_monitor.get_snapshot.return_value = mock_snapshot
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["--mem-threshold", "50"])

        assert result.exit_code == 0
        assert "(HIGH)" in result.output

    @patch("system_monitor.cli.SystemMonitor")
    def test_default_threshold_marks_high(
        self, mock_monitor_class: Mock, runner: CliRunner
    ) -> None:
        """Test that the default 80% threshold still marks usage above it."""
        mock_monitor = Mock()
        mock_snapshot = _snapshot_stub(cpu_percent=85.0)
        mock_monitor.get_snapshot.return_value = mock_snapshot
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, [])

        assert result.exit_code == 0
        assert "(HIGH)" in result.output


class TestCLIKill:
    """Tests for kill command."""

    @patch("system_monitor.cli.SystemMonitor")
    def test_kill_by_pid(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test killing by PID."""
        mock_monitor = Mock()
        mock_monitor.kill_process.return_value = (True, "Process 1234 terminated")
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["kill", "1234"])

        assert result.exit_code == 0
        mock_monitor.kill_process.assert_called_once_with(1234, force=False)

    @patch("system_monitor.cli.SystemMonitor")
    def test_kill_by_name(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test killing by process name."""
        mock_monitor = Mock()
        mock_monitor.kill_process_by_name.return_value = (1, 1, "Killed 1/1 processes")
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["kill", "firefox"])

        assert result.exit_code == 0
        mock_monitor.kill_process_by_name.assert_called_once_with("firefox", force=False)

    @patch("system_monitor.cli.SystemMonitor")
    def test_kill_force(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test force kill."""
        mock_monitor = Mock()
        mock_monitor.kill_process.return_value = (True, "Process terminated")
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["kill", "1234", "--force"])

        assert result.exit_code == 0
        mock_monitor.kill_process.assert_called_once_with(1234, force=True)

    @patch("system_monitor.cli.SystemMonitor")
    def test_kill_missing_targets_exit_nonzero(
        self, mock_monitor_class: Mock, runner: CliRunner
    ) -> None:
        """Test missing PID and missing process name both exit with code 1."""
        mock_monitor = Mock()
        mock_monitor.kill_process.return_value = (False, "Process 99999 was not running")
        mock_monitor.kill_process_by_name.return_value = (0, 0, "No processes found")
        mock_monitor_class.return_value = mock_monitor

        assert runner.invoke(cli, ["kill", "99999"]).exit_code == 1
        assert runner.invoke(cli, ["kill", "nope"]).exit_code == 1


class TestCLIRestart:
    """Tests for restart command."""

    @patch("system_monitor.cli.SystemMonitor")
    def test_restart_by_pid(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test restarting by PID."""
        mock_monitor = Mock()
        mock_monitor.restart_process.return_value = (True, "Process restarted")
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["restart", "1234"])

        assert result.exit_code == 0
        mock_monitor.restart_process.assert_called_once_with(1234, None, force=False)

    @patch("system_monitor.cli.SystemMonitor")
    def test_restart_force_forwarded(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test restart forwards --force to SystemMonitor.restart_process."""
        mock_monitor = Mock(restart_process=Mock(return_value=(True, "Process restarted")))
        mock_monitor_class.return_value = mock_monitor
        assert runner.invoke(cli, ["restart", "1234", "--force"]).exit_code == 0
        mock_monitor.restart_process.assert_called_once_with(1234, None, force=True)

    @patch("system_monitor.cli.SystemMonitor")
    def test_restart_with_command(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test restart with custom command."""
        mock_monitor = Mock()
        mock_monitor.restart_process.return_value = (True, "Process restarted")
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["restart", "nginx", "--command", "nginx -c /etc/nginx.conf"])

        assert result.exit_code == 0
        mock_monitor.restart_process.assert_called_once_with(
            "nginx", "nginx -c /etc/nginx.conf", force=False
        )

    @patch("system_monitor.cli.SystemMonitor")
    def test_restart_failure_exits_1(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test failed restart exits with code 1."""
        mock_monitor = Mock(restart_process=Mock(return_value=(False, "No process found")))
        mock_monitor_class.return_value = mock_monitor
        assert runner.invoke(cli, ["restart", "ghost"]).exit_code == 1


class TestCLIKillLog:
    """Tests for kill-log command."""

    @patch("system_monitor.cli.SystemMonitor")
    def test_kill_log_empty(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test kill log when empty."""
        mock_monitor = Mock()
        mock_monitor.get_kill_log.return_value = []
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["kill-log"])

        assert result.exit_code == 0
        assert "No kill log found" in result.output

    @patch("system_monitor.cli.SystemMonitor")
    def test_kill_log_with_entries(self, mock_monitor_class: Mock, runner: CliRunner) -> None:
        """Test kill log with entries."""
        mock_monitor = Mock()
        mock_monitor.get_kill_log.return_value = [
            "[2024-01-01] [KILL] Target: 1234 | Result: SUCCESS\n",
        ]
        mock_monitor_class.return_value = mock_monitor

        result = runner.invoke(cli, ["kill-log"])

        assert result.exit_code == 0
        assert "KILL" in result.output


class TestCLIHelp:
    """Tests for help output."""

    def test_main_help(self, runner: CliRunner) -> None:
        """Test main help text."""
        result = runner.invoke(cli, ["--help"])

        assert result.exit_code == 0
        assert "System Resource Monitor" in result.output
        assert "--watch" in result.output
        assert "--format" in result.output

    def test_kill_help(self, runner: CliRunner) -> None:
        """Test kill command help."""
        result = runner.invoke(cli, ["kill", "--help"])

        assert result.exit_code == 0
        assert "Kill a process" in result.output
        assert "--force" in result.output
