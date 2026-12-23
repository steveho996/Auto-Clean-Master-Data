import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).parent.parent


def test_dropped_file_is_processed_without_a_command(tmp_path):
    proc = subprocess.Popen([sys.executable, "-m", "autoclean", "watch", "--interval", "0.5",
                             "--data-dir", str(tmp_path)], cwd=ROOT)
    try:
        inbox = tmp_path / "inbox"
        deadline = time.time() + 90
        while not inbox.exists() and time.time() < deadline:
            time.sleep(0.1)
        (inbox / "vendors.csv").write_text("LIFNR,NAME1,LAND1\n7,Example Oy,FI\n")
        summary = tmp_path / "output" / "run_summary.csv"  # written last
        while not summary.exists() and time.time() < deadline:
            assert proc.poll() is None
            time.sleep(0.2)
        assert "Example Oy" in (tmp_path / "output/clean/vendors.csv").read_text(encoding="utf-8-sig")
    finally:
        proc.terminate()
        proc.wait(10)
