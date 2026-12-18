#!/usr/bin/env python3
"""Check the two sibling packages' public names against Jacket's documented API."""

import argparse
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--goose", type=Path, required=True, help="goose-bstr package directory")
    parser.add_argument("--mojo", type=Path, required=True, help="mojo-bstr package directory")
    args = parser.parse_args()
    output = subprocess.check_output(["jaic", "-doc_gaps", "modules/bstr"], text=True, cwd=ROOT)
    public = set()
    for row in output.splitlines():
        path, line, kind, name, documented, _ = row.split("\t", 5)
        if documented != "1":
            raise SystemExit(f"{path}:{line} missing documentation for {name or kind}")
        if name:
            public.add(name)

    goose = (args.goose / "api.txt").read_text()
    mojo = (args.mojo / "bstr/__init__.mojo").read_text()
    # Goose's API manifest and Mojo's grouped imports list one name per line.
    for label, names in (
        ("Goose", set(re.findall(r"^bstr::(\w+)", goose, re.MULTILINE))),
        ("Mojo", set(re.findall(r"^    (\w+),", mojo, re.MULTILINE))),
    ):
        if not names:
            raise SystemExit(f"could not read the {label} API")
        if missing := names - public:
            raise SystemExit(f"missing {label} exports: {sorted(missing)}")
        print(f"All {len(names)} {label} names present")
    print(f"{len(public)} documented Jai names with overloads counted once")


if __name__ == "__main__":
    main()
