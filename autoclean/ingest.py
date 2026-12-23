"""Load CSV/Excel files into the raw tables, unchanged and as text.

No cleaning happens here: every rule lives in dbt, so a raw value can always be
compared with its cleaned version.
"""
import csv
import datetime as dt
import hashlib
import io
import re
import zipfile
from dataclasses import dataclass, field
from pathlib import Path

import openpyxl
import yaml
from openpyxl.utils.exceptions import InvalidFileException

CONFIG = Path(__file__).resolve().parent.parent / "config" / "entities.yml"
SUFFIXES = {".csv", ".xlsx", ".xlsm"}


class FileRejected(Exception):
    """The file as a whole cannot be loaded."""


@dataclass
class LoadResult:
    entity: str
    rows: int
    duplicate: bool = False
    ignored_columns: list = field(default_factory=list)


def load_config():
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


def _norm(header):
    return re.sub(r"[^a-z0-9]", "", str(header or "").lower())


def entity_for(path, config):
    name = _norm(path.stem)
    for entity, spec in config.items():
        if any(name.startswith(_norm(p)) for p in spec["file_prefixes"]):
            return entity
    prefixes = ", ".join(p for s in config.values() for p in s["file_prefixes"])
    raise FileRejected(f"file name must start with one of: {prefixes}")


def _read_csv(path):
    data = path.read_bytes()
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        text = data.decode("utf-16", errors="replace")
    else:
        try:
            text = data.decode("utf-8-sig")
        except UnicodeDecodeError:
            text = data.decode("cp1252", errors="replace")
    header = next((line for line in text.splitlines() if line.strip()), "")
    delimiter = max(";,\t|", key=header.count)
    reader = csv.reader(io.StringIO(text, newline=""), delimiter=delimiter)
    try:
        for row in reader:
            yield reader.line_num, row
    except csv.Error as exc:
        raise FileRejected(f"line {reader.line_num}: {exc}") from exc


def _cell(value):
    if value is None:
        return ""
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    if isinstance(value, dt.datetime):
        return value.isoformat(sep=" ")
    return str(value)


def _read_excel(path):
    """Reads the first worksheet."""
    try:
        book = openpyxl.load_workbook(path, read_only=True, data_only=True)
    except (InvalidFileException, zipfile.BadZipFile, KeyError, ValueError) as exc:
        raise FileRejected(f"not a readable Excel file: {exc}") from exc
    try:
        rows = book.worksheets[0].iter_rows(values_only=True)
        for number, row in enumerate(rows, start=1):
            yield number, [_cell(v) for v in row]
    finally:
        book.close()


def read_file(path, spec):
    """Return (column names, [(row number, values)], ignored headers)."""
    if path.suffix.lower() not in SUFFIXES:
        raise FileRejected(f"unsupported file type '{path.suffix}'; use .csv or .xlsx")
    source = _read_csv(path) if path.suffix.lower() == ".csv" else _read_excel(path)
    rows = [(n, r) for n, r in source if any(v.strip() for v in r)]
    if not rows:
        raise FileRejected("file is empty")

    lookup = {_norm(a): c for c, names in spec["columns"].items() for a in [c, *names]}
    header = rows.pop(0)[1]
    positions, ignored = {}, []
    for i, title in enumerate(header):
        column = lookup.get(_norm(title))
        if column is None:
            if title.strip():
                ignored.append(title.strip())
        elif column in positions:
            raise FileRejected(f"two columns both map to '{column}'")
        else:
            positions[column] = i
    missing = [c for c in spec["required"] if c not in positions]
    if missing:
        raise FileRejected(f"missing required column(s): {', '.join(missing)}")
    if not rows:
        raise FileRejected("file has a header but no data rows")

    columns = list(spec["columns"])
    out = []
    for number, row in rows:
        # A surplus value means an unquoted delimiter shifted the columns.
        if any(v.strip() for v in row[len(header):]):
            raise FileRejected(f"line {number} has more values than the header")
        out.append((number, [
            row[positions[c]] if c in positions and positions[c] < len(row) else None
            for c in columns
        ]))
    return columns, out, ignored


def ensure_tables(con, config):
    con.execute("create schema if not exists raw")
    con.execute("""
        create table if not exists raw.ingested_files (
            batch_id integer primary key, entity varchar, file_name varchar,
            sha256 varchar, row_count integer, ignored_columns varchar,
            loaded_at timestamp)""")
    for entity, spec in config.items():
        columns = ", ".join(f"{c} varchar" for c in spec["columns"])
        con.execute(f"create table if not exists raw.{entity} "
                    f"(batch_id integer, row_number integer, {columns})")


def load_file(con, path, config):
    entity = entity_for(path, config)
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    seen = con.execute(
        "select row_count from raw.ingested_files where entity = ? and sha256 = ?",
        [entity, digest]).fetchone()
    if seen:
        return LoadResult(entity, seen[0], duplicate=True)

    try:
        columns, rows, ignored = read_file(path, config[entity])
    except (FileRejected, OSError):
        raise
    except Exception as exc:  # a damaged file must not stop the others
        raise FileRejected(f"could not be read: {exc}") from exc
    con.execute("begin")
    try:
        batch = con.execute(
            "select coalesce(max(batch_id), 0) + 1 from raw.ingested_files").fetchone()[0]
        con.execute(
            "insert into raw.ingested_files values (?, ?, ?, ?, ?, ?, ?)",
            [batch, entity, path.name, digest, len(rows), ", ".join(ignored),
             dt.datetime.now(dt.timezone.utc).replace(tzinfo=None)])
        # One list per column keeps this fast for large files.
        data = [[n for n, _ in rows]] + [list(c) for c in zip(*(v for _, v in rows))]
        select = ", ".join(["unnest(?::integer[])"] + ["unnest(?::varchar[])"] * len(columns))
        con.execute(
            f"insert into raw.{entity} (batch_id, row_number, {', '.join(columns)}) "
            f"select {batch}, {select}", data)
        con.execute("commit")
    except BaseException:
        con.execute("rollback")
        raise
    return LoadResult(entity, len(rows), ignored_columns=ignored)
