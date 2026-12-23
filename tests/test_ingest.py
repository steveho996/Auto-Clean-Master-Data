"""File handling. No dbt, so these are fast."""
import duckdb
import pytest

from autoclean.pipeline import Pipeline
from helpers import drop

HEAD = "MATNR;MAKTX;MEINS\n"


@pytest.fixture
def pipe(tmp_path):
    return Pipeline(tmp_path)


def raw(pipe, sql="select material_number, description, row_number from raw.materials"):
    with duckdb.connect(str(pipe.db)) as con:
        return con.execute(sql).fetchall()


def test_encoding_quotes_and_line_numbers(pipe):
    drop(pipe, "materials.csv", HEAD + '001;Säiliö 2";EA\n\n002;"a;b";EA\n', "cp1252")
    assert pipe.ingest(pipe.pending()) == 0
    assert raw(pipe) == [("001", 'Säiliö 2"', 2), ("002", "a;b", 4)]
    assert not pipe.pending()


def test_unusual_line_separator_stays_inside_the_value(pipe):
    drop(pipe, "materials.csv", HEAD + "1;pump\u2028part;EA\n")
    assert pipe.ingest(pipe.pending()) == 0
    assert raw(pipe)[0][1] == "pump\u2028part"


def test_same_content_is_loaded_once(pipe):
    for name in ("materials_a.csv", "materials_b.csv"):
        drop(pipe, name, HEAD + "1;X;EA\n")
    assert pipe.ingest(pipe.pending()) == 0
    assert len(raw(pipe)) == 1


@pytest.mark.parametrize("name,text,reason", [
    ("equipment.csv", HEAD + "1;X;EA\n", "must start with"),
    ("materials.csv", "MATNR;MEINS\n1;EA\n", "missing required column(s): description"),
    ("materials.csv", HEAD + "1;X;Y;EA\n", "more values than the header"),
    ("materials.csv", "MATNR;material;MAKTX;MEINS\n1;1;X;EA\n", "both map to"),
    ("materials.csv", HEAD, "no data rows"),
    ("materials.csv", "", "empty"),
    ("materials.xlsx", "not excel", "not a readable Excel"),
    ("materials.pdf", "x", "unsupported file type"),
])
def test_bad_file_is_set_aside_and_good_file_still_loads(pipe, name, text, reason):
    drop(pipe, name, text)
    drop(pipe, "material_good.csv", HEAD + "9;OK;EA\n")
    assert pipe.ingest(pipe.pending()) == 1
    assert len(raw(pipe)) == 1
    [note] = (pipe.data / "failed").glob("*.error.txt")
    assert reason in note.read_text()
