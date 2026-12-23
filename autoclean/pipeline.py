"""Inbox -> raw tables -> dbt build -> output files."""
import csv
import logging
import os
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

import duckdb

from . import ingest

log = logging.getLogger("autoclean")
DBT_DIR = Path(__file__).resolve().parent.parent / "dbt"

EXPORTS = {
    "clean/materials.csv": "clean_materials",
    "clean/vendors.csv": "clean_vendors",
    "clean/customers.csv": "clean_customers",
    "review/rejected_materials.csv": "rejected_materials",
    "review/rejected_vendors.csv": "rejected_vendors",
    "review/rejected_customers.csv": "rejected_customers",
    "review/data_quality_issues.csv": "data_quality_issues",
    "review/possible_duplicates.csv": "possible_duplicates",
    "run_summary.csv": "run_summary",
}


class BuildFailed(Exception):
    pass


class Pipeline:
    def __init__(self, data_dir):
        self.data = Path(data_dir).resolve()
        self.inbox = self.data / "inbox"
        self.db = self.data / "warehouse.duckdb"
        self.config = ingest.load_config()
        self.inbox.mkdir(parents=True, exist_ok=True)

    def pending(self):
        return sorted(
            p for p in self.inbox.iterdir()
            if p.is_file() and not p.name.startswith((".", "~$"))
            and p.suffix.lower() not in {".tmp", ".part", ".crdownload"})

    def _move(self, path, folder):
        target_dir = self.data / folder
        target_dir.mkdir(exist_ok=True)
        target = target_dir / f"{datetime.now():%Y%m%d-%H%M%S-%f}_{path.name}"
        shutil.move(path, target)
        return target

    def ingest(self, files):
        """Load files. Returns the number that failed."""
        failed = 0
        with duckdb.connect(str(self.db)) as con:
            ingest.ensure_tables(con, self.config)
            for path in files:
                try:
                    result = ingest.load_file(con, path, self.config)
                except ingest.FileRejected as exc:
                    failed += 1
                    target = self._move(path, "failed")
                    target.with_name(target.name + ".error.txt").write_text(f"{exc}\n", encoding="utf-8")
                    log.error("%s: not loaded: %s", path.name, exc)
                    continue
                except OSError as exc:
                    failed += 1
                    log.error("%s: cannot be opened, left in the inbox: %s", path.name, exc)
                    continue
                self._move(path, "archive")
                if result.duplicate:
                    log.warning("%s: identical file already loaded, skipped", path.name)
                else:
                    log.info("%s: %d rows into %s", path.name, result.rows, result.entity)
                if result.ignored_columns:
                    log.warning("%s: ignored unknown column(s): %s",
                                path.name, ", ".join(result.ignored_columns))
        return failed

    def build(self):
        env = {**os.environ, "AUTOCLEAN_DB": str(self.db)}
        done = subprocess.run(
            [sys.executable, "-m", "dbt.cli.main", "--quiet", "build",
             "--project-dir", str(DBT_DIR), "--profiles-dir", str(DBT_DIR),
             "--target-path", str(self.data / "dbt_target"),
             "--log-path", str(self.data / "logs")],
            env=env, capture_output=True, text=True)
        if done.returncode:
            raise BuildFailed((done.stdout + done.stderr).strip())

    def export(self):
        out = self.data / "output"
        with duckdb.connect(str(self.db), read_only=True) as con:
            for name, table in EXPORTS.items():
                target = out / name
                target.parent.mkdir(parents=True, exist_ok=True)
                cur = con.execute(f"select * from marts.{table} order by all")
                tmp = target.with_suffix(".tmp")
                # utf-8-sig so that Excel shows ä, ö and ñ correctly.
                with tmp.open("w", newline="", encoding="utf-8-sig") as fh:
                    writer = csv.writer(fh)
                    writer.writerow([d[0] for d in cur.description])
                    writer.writerows(cur.fetchall())
                tmp.replace(target)
            return con.execute(
                "select entity, received, clean, rejected, superseded, warnings "
                "from marts.run_summary order by entity").fetchall()

    def run(self, files=None):
        """Process the inbox once. Returns the number of files that failed."""
        failed = self.ingest(self.pending() if files is None else files)
        self.build()
        for row in self.export():
            log.info("%s: %d received, %d clean, %d rejected, %d superseded, %d warnings", *row)
        log.info("output written to %s", self.data / "output")
        return failed

    def watch(self, interval=5.0):
        """Poll the inbox and run when files stop changing.

        Polling also works on network shares, where file events often do not.
        """
        log.info("watching %s", self.inbox)
        previous = {}
        while True:
            current = {}
            for path in self.pending():
                try:
                    stat = path.stat()
                except FileNotFoundError:
                    continue
                current[path] = (stat.st_size, stat.st_mtime_ns)
            # Unchanged since the last poll: the copy has finished.
            ready = [p for p, state in current.items() if previous.get(p) == state]
            previous = current
            if ready:
                try:
                    self.run(ready)
                except BuildFailed as exc:
                    log.error("build failed; output not updated:\n%s", exc)
                except (OSError, duckdb.Error) as exc:
                    log.error("run failed; will retry files still in the inbox: %s", exc)
            time.sleep(interval)
