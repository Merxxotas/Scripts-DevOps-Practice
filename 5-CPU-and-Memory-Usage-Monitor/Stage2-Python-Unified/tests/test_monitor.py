"""
Unit tests for SystemMonitor class.
Uses mocking to avoid actual system calls.
"""

from pathlib import Path
from unittest.mock import Mock, patch

import psutil
import pytest

from system_monitor.monitor import SystemMonitor


class TestSystemMonitorInit:
    """Tests for SystemMonitor initialization."""

    def test_init(self) -> None:
        """Test monitor initialization."""
        monitor = SystemMonitor()
        assert monitor.os is not None
        assert isinstance(monitor.kill_log_path, Path)


class TestSystemMonitorMetrics:
    """Tests for metric collection methods."""

    @patch("system_monitor.monitor.psutil.cpu_percent")
    def test_get_cpu_usage(self, mock_cpu: Mock) -> None:
        """Test CPU usage retrieval."""
        mock_cpu.return_value = 50.0
        monitor = SystemMonitor()

        result = monitor.get_cpu_usage()

        assert result == 50.0
        mock_cpu.assert_called_once_with(interval=1)

    @patch("system_monitor.monitor.psutil.cpu_percent")
    def test_get_cpu_usage_error(
        self, mock_cpu: Mock, caplog: pytest.LogCaptureFixture, capsys: pytest.CaptureFixture[str]
    ) -> None:
        """Test CPU usage error handling uses structured logging instead of print."""
        mock_cpu.side_effect = psutil.Error("CPU error")
        with caplog.at_level("WARNING"):
            assert SystemMonitor().get_cpu_usage() is None
        assert any("CPU usage" in rec.message for rec in caplog.records)
        assert capsys.readouterr().err == ""

    @patch("system_monitor.monitor.psutil.virtual_memory")
    def test_get_memory_usage(self, mock_mem: Mock) -> None:
        """Test memory usage retrieval."""
        mock_mem.return_value = Mock(percent=60.0)
        monitor = SystemMonitor()

        result = monitor.get_memory_usage()

        assert result == 60.0

    @patch("system_monitor.monitor.psutil.disk_partitions")
    @patch("system_monitor.monitor.psutil.disk_usage")
    def test_get_disk_usage(self, mock_usage: Mock, mock_parts: Mock) -> None:
        """Test disk usage retrieval."""
        mock_parts.return_value = [
            Mock(mountpoint="/", fstype="ext4"),
        ]
        mock_usage.return_value = Mock(
            total=100 * 1024**3,  # 100 GB
            used=50 * 1024**3,  # 50 GB
            free=50 * 1024**3,  # 50 GB
        )
        monitor = SystemMonitor()

        result = monitor.get_disk_usage()

        assert len(result) == 1
        assert result[0].mount_point == "/"
        assert result[0].percent_used == 50.0

    @patch("system_monitor.monitor.psutil.disk_io_counters")
    def test_get_disk_io(self, mock_io: Mock) -> None:
        """Test disk I/O retrieval."""
        mock_io.return_value = {
            "sda": Mock(
                read_count=1000,
                write_count=500,
                read_sectors=8000,
                write_sectors=4000,
            ),
        }
        monitor = SystemMonitor()

        result = monitor.get_disk_io()

        assert len(result) == 1
        assert result[0].device == "sda"
        assert result[0].reads_completed == 1000

    @patch("system_monitor.monitor.psutil.process_iter")
    def test_get_process_data_and_aggregated_instances(self, mock_iter: Mock) -> None:
        """Test top process sorting and aggregated instance counting."""
        rows = [("python", 10, 5.0, 100), ("python", 11, 3.0, 200), ("bash", 12, 1.0, 50)]
        mock_iter.return_value = [
            Mock(
                info={"name": n, "pid": pid, "cpu_percent": c, "memory_info": Mock(rss=r * 1024**2)}
            )
            for n, pid, c, r in rows
        ]
        monitor = SystemMonitor()
        assert [p.pid for p in monitor.get_process_data(top_n=2)] == [11, 10]
        agg = monitor.get_aggregated_data()
        assert (agg[0].name, agg[0].ram_mb, agg[0].instances) == ("python", 300.0, 2)
        assert (agg[1].name, agg[1].instances) == ("bash", 1)

    @patch("system_monitor.monitor.psutil.virtual_memory", side_effect=OSError("mem err"))
    @patch("system_monitor.monitor.psutil.disk_partitions", side_effect=OSError("disk err"))
    @patch("system_monitor.monitor.psutil.disk_io_counters", side_effect=psutil.Error("io err"))
    def test_metric_errors_return_safe_defaults(self, *_: Mock) -> None:
        """Test memory, disk, and disk I/O errors return safe defaults."""
        monitor = SystemMonitor()
        assert monitor.get_memory_usage() is None
        assert monitor.get_disk_usage() == []
        assert monitor.get_disk_io() == []


class TestSystemMonitorSnapshot:
    """Tests for snapshot functionality."""

    @patch.object(SystemMonitor, "get_cpu_usage")
    @patch.object(SystemMonitor, "get_memory_usage")
    @patch.object(SystemMonitor, "get_disk_usage")
    @patch.object(SystemMonitor, "get_disk_io")
    @patch.object(SystemMonitor, "get_process_data")
    @patch.object(SystemMonitor, "get_aggregated_data")
    def test_get_snapshot(
        self,
        mock_agg: Mock,
        mock_proc: Mock,
        mock_disk_io: Mock,
        mock_disk: Mock,
        mock_mem: Mock,
        mock_cpu: Mock,
    ) -> None:
        """Test getting a complete snapshot."""
        mock_cpu.return_value = 50.0
        mock_mem.return_value = 60.0
        mock_disk.return_value = []
        mock_disk_io.return_value = []
        mock_proc.return_value = []
        mock_agg.return_value = []

        monitor = SystemMonitor()
        snapshot = monitor.get_snapshot(top_n=10)

        assert snapshot.os == monitor.os
        assert snapshot.cpu_percent == 50.0
        assert snapshot.memory_percent == 60.0
        mock_proc.assert_called_once_with(top_n=10)


class TestSystemMonitorKill:
    """Tests for kill functionality."""

    @patch("system_monitor.monitor.psutil.Process")
    def test_kill_process_success(self, mock_proc_class: Mock) -> None:
        """Test successful process kill."""
        mock_proc = Mock()
        mock_proc.name.return_value = "python"
        mock_proc_class.return_value = mock_proc

        monitor = SystemMonitor()
        success, message = monitor.kill_process(1234)

        assert success is True
        assert "1234" in message
        assert "python" in message
        mock_proc.terminate.assert_called_once()

    @patch("system_monitor.monitor.psutil.Process")
    def test_kill_process_force(self, mock_proc_class: Mock) -> None:
        """Test force kill."""
        mock_proc = Mock()
        mock_proc.name.return_value = "python"
        mock_proc_class.return_value = mock_proc

        monitor = SystemMonitor()
        success, message = monitor.kill_process(1234, force=True)

        assert success is True
        mock_proc.kill.assert_called_once()

    @patch("system_monitor.monitor.psutil.Process")
    def test_kill_process_not_found(self, mock_proc_class: Mock, tmp_path: Path) -> None:
        """Test kill returns failure when process does not exist."""
        mock_proc_class.side_effect = psutil.NoSuchProcess(1234)
        monitor = SystemMonitor()
        monitor.kill_log_path = tmp_path / "kill.log"
        success, message = monitor.kill_process(1234)
        assert success is False
        assert "not running" in message
        assert "FAILED" in monitor.get_kill_log()[0]

    @patch("system_monitor.monitor.psutil.process_iter")
    def test_kill_process_by_name(self, mock_iter: Mock, tmp_path: Path) -> None:
        """Test kill_process_by_name handles missing and matching processes."""
        monitor = SystemMonitor()
        monitor.kill_log_path = tmp_path / "kill.log"
        mock_iter.return_value = []
        assert monitor.kill_process_by_name("ghost")[:2] == (0, 0)
        mock_iter.return_value = [Mock(pid=42, info={"name": "worker", "pid": 42})]
        with patch.object(monitor, "kill_process", return_value=(True, "ok")) as mock_kill:
            assert monitor.kill_process_by_name("worker", force=True)[:2] == (1, 1)
        mock_kill.assert_called_once_with(42, True)

    @patch("subprocess.Popen")
    @patch("time.sleep")
    @patch("system_monitor.monitor.psutil.Process")
    def test_restart_process_force_and_kill_failure(
        self, mock_proc: Mock, _sleep: Mock, mock_popen: Mock, tmp_path: Path
    ) -> None:
        """Test restart_process forwards force=True and aborts when kill fails."""
        mock_proc.return_value = Mock(cmdline=Mock(return_value=["nginx", "-g", "daemon off;"]))
        monitor = SystemMonitor()
        monitor.kill_log_path = tmp_path / "kill.log"
        with patch.object(monitor, "kill_process", return_value=(True, "ok")) as mock_kill:
            assert monitor.restart_process(1234, force=True)[0] is True
        mock_kill.assert_called_once_with(1234, force=True)
        mock_popen.assert_called_once()
        with patch.object(monitor, "kill_process", return_value=(False, "denied")):
            assert monitor.restart_process(1234, force=True) == (False, "denied")


class TestSystemMonitorLogging:
    """Tests for kill log functionality."""

    def test_get_kill_log_empty(self) -> None:
        """Test getting kill log when file doesn't exist."""
        monitor = SystemMonitor()
        # Use a non-existent path
        monitor.kill_log_path = Path("/nonexistent/path/log.txt")

        result = monitor.get_kill_log()

        assert result == []
