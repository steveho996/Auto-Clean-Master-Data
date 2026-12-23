# Auto-Clean-Master-Data

A pipeline that cleans new master data as it arrives. Drop a CSV or Excel file
into `data/inbox/`; it is loaded, cleaned and checked, and the results appear in
`data/output/`.

It covers **materials (spare parts), vendors and customers** in SAP style, as
used by industrial equipment companies such as Metso. All sample data is made
up. This project has no connection to Metso and contains none of its data.

```
data/inbox/*.csv, *.xlsx
   -> raw tables      as received, all text           (Python)
   -> staging         trimmed, placeholders removed   (dbt)
   -> intermediate    codes mapped, rules checked     (dbt)
   -> marts           clean / rejected / issues       (dbt)
   -> data/output/*.csv
```

The database is DuckDB, a single file, so there is no server to install.

## Start

```bash
python -m venv .venv && source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r requirements.txt

python -m autoclean watch      # leave running; cleans each file that arrives
cp samples/* data/inbox/       # in another terminal: try it
```

`python -m autoclean run` processes the inbox once and stops.

## Input

The file name decides the type: `materials_*.csv`, `vendors_*.xlsx`,
`customers_*.csv`. SAP field names (`MATNR`, `LIFNR`, `LAND1`) and plain English
headers both work. Add prefixes and header names in `config/entities.yml`.
Excel: the first worksheet is read.

Loaded files move to `data/archive/`. A file that cannot be loaded moves to
`data/failed/` with an `.error.txt` that says why. Content that was already
loaded is skipped.

## Output

| File | Contents |
|---|---|
| `clean/*.csv` | Latest valid version of each record |
| `review/rejected_*.csv` | Rows with an error, as received, with reasons. Correct and send again |
| `review/data_quality_issues.csv` | Every open error and warning with the original value |
| `review/possible_duplicates.csv` | Different keys that look like the same item or company. Nothing is merged |
| `run_summary.csv` | Row counts per type |

## Rules

**Errors** reject the row: missing key, name or description; missing or unknown
unit of measure (materials) or country (vendors, customers); net weight above
gross weight.

**Warnings** keep the row. An invalid value is left empty and the original is
listed in the issues file: tax ID, email, phone, payment terms, currency,
weights and other codes.

Good to know:

- The newest row for a key wins, but an invalid row never replaces a valid one.
- Leading zeros in numeric keys are removed (`0000100234` = `100234`).
- `NA` means "missing", except in country columns, where it is Namibia.
- `1,250` and `1.250` are read as 1.25 and flagged `ambiguous_decimal`.
- Weights are converted to kg. Without a known unit the weight is left empty.
- Tax IDs are checked for format only, for the countries that have a pattern in
  `ref_countries.csv`. Check digits are not verified.
- A row without a key stays in the rejected list, because a corrected row
  cannot be matched to it.

## Change the rules

| To change | Edit |
|---|---|
| Accepted codes and spellings (units, material groups, terms, currencies) | `dbt/seeds/ref_codes.csv` |
| Countries, dialling codes, tax ID patterns | `dbt/seeds/ref_countries.csv` |
| Material rules | `dbt/models/intermediate/int_materials_issues.sql` |
| Vendor and customer rules | `dbt/macros/partners.sql` |
| Duplicate name sensitivity | `name_similarity` in `dbt/dbt_project.yml` |

The material groups are examples; replace them with your own. Changes apply to
all data received so far on the next run.

If a dbt test fails, the output files are left as they were. Fix the cause, then
use `python -m autoclean run`.

Everything in `data/` is ignored by git, because real master data is confidential.

## Tests

```bash
pytest
```
