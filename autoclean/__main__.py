import argparse
import logging
import sys
from pathlib import Path

from .pipeline import BuildFailed, Pipeline


def main():
    parser = argparse.ArgumentParser(prog="autoclean", description="Clean new master data files.")
    parser.add_argument("command", choices=["run", "watch"],
                        help="run: process the inbox once; watch: process files as they arrive")
    parser.add_argument("--data-dir", type=Path, default=Path("data"))
    parser.add_argument("--interval", type=float, default=5.0, help="seconds between checks (watch)")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    pipeline = Pipeline(args.data_dir)
    try:
        if args.command == "watch":
            pipeline.watch(args.interval)
        return 1 if pipeline.run() else 0
    except BuildFailed as exc:
        logging.error("dbt build failed; output not updated:\n%s", exc)
        return 2
    except KeyboardInterrupt:
        return 0


if __name__ == "__main__":
    sys.exit(main())
