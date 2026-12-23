"""The sample files, end to end."""
import shutil
from pathlib import Path

import pytest

from autoclean.pipeline import Pipeline
from helpers import read

SAMPLES = Path(__file__).parent.parent / "samples"


@pytest.fixture(scope="module")
def pipe(tmp_path_factory):
    p = Pipeline(tmp_path_factory.mktemp("samples"))
    for f in SAMPLES.iterdir():
        shutil.copy(f, p.inbox)
    assert p.run() == 0
    return p


def test_counts(pipe):
    rows = {r["entity"]: [int(r[c]) for c in ("received", "clean", "rejected", "superseded")]
            for r in read(pipe, "run_summary.csv")}
    assert rows == {"materials": [12, 7, 4, 1], "vendors": [6, 5, 1, 0], "customers": [6, 4, 2, 0]}


def test_material_values(pipe):
    m = {r["material_number"]: r for r in read(pipe, "clean/materials.csv")}
    assert m["10004501"]["gross_weight_kg"] == "1250.500"
    assert m["10004501"]["base_uom"] == "EA"
    assert m["10004504"]["gross_weight_kg"] == "1000.171"  # pounds
    assert m["10004507"]["country_of_origin"] == "NA"  # Namibia, not "missing"
    assert m["10004508"]["gross_weight_kg"] == ""  # no unit, so not guessed
    assert m["10004509"]["description"].endswith("10.9")  # last row in the file wins


def test_partner_values(pipe):
    v = {r["vendor_number"]: r for r in read(pipe, "clean/vendors.csv")}
    assert (v["100001"]["tax_id"], v["100001"]["phone"]) == ("FI12345671", "+358401234567")
    assert v["100003"]["tax_id"] == ""
    c = {r["customer_number"]: r for r in read(pipe, "clean/customers.csv")}
    assert c["500003"]["country"] == "NA"
    assert (c["500004"]["phone"], c["500004"]["email"]) == ("+12145550123", "")


def test_rejection_reasons(pipe):
    assert {r["reasons"] for r in read(pipe, "review/rejected_materials.csv")} == {
        "net_exceeds_gross", "missing_description", "unknown_uom", "missing_key"}


def test_possible_duplicates(pipe):
    assert {(r["key_a"], r["key_b"]) for r in read(pipe, "review/possible_duplicates.csv")} == {
        ("10004501", "10004502"), ("100001", "100002")}
