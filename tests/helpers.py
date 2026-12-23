import csv


def read(pipeline, name):
    with (pipeline.data / "output" / name).open(encoding="utf-8-sig", newline="") as fh:
        return list(csv.DictReader(fh))


def drop(pipeline, name, text, encoding="utf-8"):
    path = pipeline.inbox / name
    path.write_bytes(text.encode(encoding))
    return path
