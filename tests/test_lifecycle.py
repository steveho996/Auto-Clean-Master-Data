"""What happens to a record when newer files arrive."""
import pytest

from autoclean.pipeline import Pipeline
from helpers import drop, read

HEAD = "MATNR;MAKTX;MEINS;BRGEW;GEWEI\n"
WEIGHTS = {"1,234,567": "1234567.000", "1.234,5": "1234.500", "1,234.5": "1234.500",
           "0,125": "0.125", "1 250,5": "1250.500", "12.500": "12.500", "-5": "", "0": ""}


@pytest.fixture(scope="module")
def pipe(tmp_path_factory):
    p = Pipeline(tmp_path_factory.mktemp("lifecycle"))
    drop(p, "materials_1.csv", HEAD + "1;GOOD;EA;;\n2;FIXED LATER;??;;\n" + "".join(
        f"W{i};WEIGHT ITEM {i};EA;{w};KG\n" for i, w in enumerate(WEIGHTS)))
    p.ingest(p.pending())
    # Material 1 gets a broken update, material 2 a corrected one.
    drop(p, "materials_2.csv", HEAD + "0001;BROKEN UPDATE;??;;\n2;FIXED;EA;;\n")
    assert p.run() == 0
    return p


def test_broken_update_keeps_last_good_version(pipe):
    clean = {r["material_number"]: r["description"] for r in read(pipe, "clean/materials.csv")}
    assert (clean["1"], clean["2"]) == ("GOOD", "FIXED")


def test_only_the_open_problem_is_rejected(pipe):
    assert [r["material_number"] for r in read(pipe, "review/rejected_materials.csv")] == ["0001"]


def test_weights(pipe):
    got = {r["material_number"]: r["gross_weight_kg"] for r in read(pipe, "clean/materials.csv")}
    assert [got[f"W{i}"] for i in range(len(WEIGHTS))] == list(WEIGHTS.values())
    flagged = {r["raw_value"] for r in read(pipe, "review/data_quality_issues.csv")
               if r["rule"] == "ambiguous_decimal"}
    assert flagged == {"12.500"}
