"""Run checked, rotating batches for search, byte sets and byte transformations."""

import argparse
import csv
import fnmatch
import hashlib
import json
import os
import platform
import runpy
import statistics
import subprocess
import tempfile
from datetime import UTC, datetime
from pathlib import Path

from rebar.run import cpu_name, default_cpu, sha

ROOT = Path(__file__).resolve().parents[1]


OPERATIONS = (
    "non-ascii",
    "valid",
    "chars",
    "fields",
    "lines",
    "split",
    "lower",
    "replace",
    "lossy",
    "escape",
)


def operation_cases():
    text = b"Name=Jai\tCount=42\r\n" * 4096
    yield "ascii", text, b"="
    yield "multilingual", "café=雪\tBlau=🦆　β\n".encode() * 4096, b"="
    yield "malformed", b"Name=\xff\0\x80\tkey=\xe2\x82!\r\n" * 4096, b"="
    yield "late-error", text + b"\xf0\x9f", b"="


def operation_result(s, n, mode):
    if mode == "non-ascii":
        return next((i for i, b in enumerate(s) if b >= 128), -1)
    if mode == "valid":
        try:
            s.decode()
            return 1
        except UnicodeDecodeError:
            return 0
    if mode == "chars":
        return sum(map(ord, s.decode(errors="replace")))
    if mode == "fields":
        return sum(
            len(v.encode(errors="surrogateescape")) + 3
            for v in s.decode(errors="surrogateescape").split()
        )
    if mode == "lines":
        return sum(len(v) + 3 for v in s.splitlines())
    if mode == "split":
        return sum(len(v) + 3 for v in s.split(n))
    if mode == "lower":
        return len(s.lower())
    if mode == "replace":
        return len(s.replace(n, b" = "))
    if mode == "lossy":
        return len(s.decode(errors="replace").encode())
    if mode == "escape":

        def width(c):
            if c in "\0\t\n\r\\":
                return 2
            if 0xDC80 <= ord(c) <= 0xDCFF or ord(c) <= 32 or ord(c) == 127:
                return 4
            return len(c.encode())

        return sum(map(width, s.decode(errors="surrogateescape")))
    raise ValueError(mode)


def expected(s, n, mode):
    if mode in OPERATIONS:
        return operation_result(s, n, mode)
    if "set" in mode:
        positions = reversed(range(len(s))) if mode.startswith("r") else range(len(s))
        members = set(n)
        return next((i for i in positions if (s[i] in members) != ("-not-" in mode)), -1)
    if mode == "count":
        return s.count(n)
    if mode == "rcount":
        return s[::-1].count(n[::-1])
    if mode == "records":
        return sum(line.find(b"|") + 1 for line in s.split(b"\n"))
    return s.rfind(n) if mode.endswith("rfind") else s.find(n)


def workloads(args):
    source = runpy.run_path(str(args.goose / "bench/compare.py"))
    for suite in args.suites:
        if suite == "records":
            cases = [("records", args.records.read_bytes(), b"|")]
            modes = ["records"]
        elif suite == "operations":
            cases = operation_cases()
            modes = OPERATIONS
        elif suite == "byteset":
            cases = source["byteset_cases"]()
            modes = source["BYTESET_MODES"]
        else:
            cases = source["cases" if suite == "substring" else "boundary_cases"]()
            modes = source["SUBSTRING_MODES"] + source["COUNT_MODES"]
        for name, s, n in cases:
            if args.case and not any(fnmatch.fnmatchcase(name, p) for p in args.case):
                continue
            for mode in modes:
                if suite == "operations":
                    if name == "late-error" and mode not in ("non-ascii", "valid"):
                        continue
                    if name == "multilingual" and mode == "non-ascii":
                        continue
                    if name == "malformed" and mode in ("valid", "non-ascii"):
                        continue
                if not args.modes or mode in args.modes:
                    yield suite, name, mode, s, n


def measure(args, suite, mode, name, h, n, want, checked):
    target = args.sample_ms * 1_000_000
    driver = "operations" if suite == "operations" else "search"

    def run(engine, count):
        command = [args.bin_dir / f"{engine}-{driver}", h, n, mode, str(count)]
        elapsed, checksum = map(int, subprocess.check_output(command, timeout=30).split())
        if checksum != (want + 1) * count or elapsed < 0:
            raise ValueError((engine, name, mode, checksum, want, elapsed))
        return elapsed

    engines = [
        e for e in args.engines if not (e == "jacket" and ("-not-" in mode or suite == "operations"))
    ]
    if not engines:
        return {}, {}
    counts = {}
    samples = {e: [] for e in engines}
    for e in engines:
        elapsed = run(e, 1)
        count = 1
        if args.samples:
            while elapsed < target and count < 100_000_000:
                count = min(100_000_000, count * min(100, max(2, target // max(1, elapsed))))
                elapsed = run(e, count)
        counts[e] = count
    for i in range(args.samples):
        start = (checked + i) % len(engines)
        for e in engines[start:] + engines[:start]:
            samples[e].append(run(e, counts[e]))
    return counts, samples


def provenance(args):
    files = {f"{e}-search" for e in args.engines if set(args.suites) - {"operations"}}
    if "operations" in args.suites:
        files.update(f"{e}-operations" for e in args.engines if e != "jacket")
    digests = {name: sha(args.bin_dir / name) for name in sorted(files)}
    config = {
        "time_utc": datetime.now(UTC).isoformat(),
        "platform": platform.platform(),
        "python": platform.python_version(),
        "cpu": cpu_name(args.cpu),
        "affinity": args.cpu,
        "engines": args.engines,
        "suites": args.suites,
        "samples": args.samples,
        "sample_ms": args.sample_ms,
        "fixtures_sha256": sha(args.goose / "bench/compare.py"),
        "driver_sha256": sha(Path(__file__)),
        "binaries": digests,
    }
    build = args.bin_dir / "build.json"
    if build.exists():
        metadata = json.loads(build.read_text())
        for name, digest in digests.items():
            if metadata["binaries"][name] != digest:
                raise ValueError(f"{name} does not match build.json")
        config["build"] = metadata
    return config


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--goose", type=Path, required=True, help="goose-bstr checkout")
    parser.add_argument("--bin-dir", type=Path, default=ROOT / "target/compare")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--cpu", type=int, default=default_cpu())
    parser.add_argument("--engines", nargs="+", default=["jai", "jacket", "goose", "mojo", "rust"])
    parser.add_argument(
        "--suites",
        nargs="+",
        default=["substring", "byteset"],
        choices=["substring", "byteset", "boundary", "records", "operations"],
    )
    parser.add_argument("--records", type=Path, help="uncompressed newline/pipe records")
    parser.add_argument("--case", action="append", help="case name glob")
    parser.add_argument("--modes", nargs="+")
    parser.add_argument("--samples", type=int, default=5, help="0 for verification only")
    parser.add_argument("--sample-ms", type=int, default=10)
    args = parser.parse_args()
    if args.samples < 0 or args.sample_ms < 1 or args.cpu not in os.sched_getaffinity(0):
        parser.error("invalid samples, batch time or CPU")
    if "records" in args.suites and not args.records:
        parser.error("--records is required for the records suite")
    os.sched_setaffinity(0, {args.cpu})
    args.output.parent.mkdir(parents=True, exist_ok=True)
    meta = provenance(args)
    checked = 0
    with tempfile.TemporaryDirectory() as tmp, args.output.open("x", newline="") as out:
        writer = csv.writer(out)
        writer.writerow(
            [
                "suite",
                "case",
                "mode",
                "engine",
                "expected",
                "bytes",
                "haystack_sha256",
                "needle_sha256",
                "iterations",
                "median_ns",
            ]
            + [f"elapsed_ns_{i + 1}" for i in range(args.samples)]
        )
        h, n = Path(tmp) / "haystack", Path(tmp) / "needle"
        for suite, name, mode, data, needle in workloads(args):
            h.write_bytes(data)
            n.write_bytes(needle)
            want = expected(data, needle, mode)

            counts, samples = measure(args, suite, mode, name, h, n, want, checked)
            if not counts:
                continue
            medians = {}
            for e in counts:
                medians[e] = round(statistics.median(samples[e]) / counts[e], 4) if args.samples else ""
                writer.writerow(
                    [
                        suite,
                        name,
                        mode,
                        e,
                        want,
                        len(data),
                        hashlib.sha256(data).hexdigest(),
                        hashlib.sha256(needle).hexdigest(),
                        counts[e],
                        medians[e],
                        *samples[e],
                    ]
                )
            checked += 1
            if args.samples:
                print(name, mode, medians, flush=True)
            out.flush()
    if not checked:
        parser.error("no cases selected")
    meta["workloads"] = checked
    meta["csv_sha256"] = sha(args.output)
    with args.output.with_suffix(".json").open("x") as stream:
        json.dump(meta, stream, indent=2)
        stream.write("\n")
    print(f"{checked} workloads verified")


if __name__ == "__main__":
    main()
