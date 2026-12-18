"""Compare Jaiverse, stock Jacket, Goose, Mojo, Rust bstr and upstream memchr."""

import argparse
import csv
import hashlib
import json
import os
import platform
import re
import subprocess
import tempfile
import tomllib
from datetime import UTC, datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MEMCHR = "5fdb40c054e1fff359a2f7bdf7f87a13b34b465d"
REBAR = "463d00f31887e84c38467805b9e3122c314b9521"
ENGINES = {
    "jai": "jai/bstr",
    "jacket": "jacket/byte-search",
    "goose": "goose/bstr",
    "mojo": "mojo/bstr",
    "rust": "rust/bstr",
    "memchr": "rust/memchr",
}
MODES = (
    "memchr/oneshot",
    "memrchr",
    "memchr2",
    "memrchr2",
    "memchr3",
    "memrchr3",
    "memmem/oneshot",
    "memmem/prebuilt",
)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def default_cpu():
    available = os.sched_getaffinity(0)
    return 4 if 4 in available else min(available)


def cpu_name(cpu):
    # Linux on ARM64 often reports implementer and part instead of model name.
    # Read the selected core since one machine can have several kinds of core.
    for entry in Path("/proc/cpuinfo").read_text().split("\n\n"):
        fields = dict(line.split(":", 1) for line in entry.splitlines() if ":" in line)
        fields = {k.strip(): v.strip() for k, v in fields.items()}
        if fields.get("processor") != str(cpu):
            continue
        if "model name" in fields:
            return fields["model name"]
        if "CPU implementer" in fields and "CPU part" in fields:
            return f"{platform.machine()} {fields['CPU implementer']}/{fields['CPU part']}"
    return platform.machine()


def archive(repo, rev, dest):
    """Export the pinned files without changing the original checkout."""
    with tempfile.TemporaryFile() as file:
        subprocess.run(["git", "-C", repo, "archive", rev], stdout=file, check=True)
        file.seek(0)
        subprocess.run(["tar", "xf", "-", "-C", dest], stdin=file, check=True)


def install_engines(root, binaries, order):
    """Register matching modes only. Compare every definition with its original."""
    config = root / "engines.toml"
    settings = config.read_text()
    extras = [e for e in order if e != "memchr"]
    for engine in extras:
        path = root / "engines" / f"{engine}-runner"
        path.mkdir()
        exe = binaries / f"{engine}-rebar"
        (path / "main").symlink_to(exe)
        (path / "version.txt").write_text(sha(exe)[:16] + "\n")
        for mode in MODES:
            settings += f'''
[[engine]]
name = "{ENGINES[engine]}/{mode}"
cwd = "./engines/{path.name}"
[engine.version]
bin = "cat"
args = ["version.txt"]
[engine.run]
bin = "./main"
args = ["{mode.replace("/", "-")}"]
'''
    tomllib.loads(settings)
    config.write_text(settings)


def arrange(root, fixtures, order, round_index):
    """Rotate within each matched operation while leaving upstream inputs untouched."""
    extras = [engine for engine in order if engine != "memchr"]
    all_engines = order if "memchr" in order else [*order, "memchr"]
    position = round_index * max(1, len(all_engines) // 3)

    def add(match):
        nonlocal position
        mode = match[1]
        if mode not in MODES:
            return match[0]
        shift = position % len(all_engines)
        position += 1
        rotated = all_engines[shift:] + all_engines[:shift]
        return ",\n  ".join(f'"{ENGINES[e]}/{mode}"' for e in rotated)

    pairs = set()
    for path, before in fixtures.items():
        after = re.sub(r'"rust/memchr/([^"]+)"', add, before)
        stripped = tomllib.loads(after)
        for case in stripped["bench"]:
            case["engines"] = [
                name
                for name in case["engines"]
                if not any(name.startswith(ENGINES[e] + "/") for e in extras)
            ]
            for mode in MODES:
                if f"rust/memchr/{mode}" in case["engines"]:
                    name = path.relative_to(root / "definitions").with_suffix("").as_posix()
                    pairs.add((name + "/" + case["name"], mode))
        if stripped != tomllib.loads(before):
            raise ValueError(f"unexpected fixture edit in {path}")
        if before != after:
            path.write_text(after)
    if len(pairs) != 189 or len({key for key, mode in pairs}) != 96:
        raise ValueError("expected 189 operations across 96 upstream fixtures")
    return {(name, f"{ENGINES[e]}/{mode}") for name, mode in pairs for e in order}


def check_csv(path, expected):
    seen = set()
    with path.open(newline="") as handle:
        for row in csv.DictReader(handle):
            key = row["name"], row["engine"]
            if key in seen or row["err"] or not row["median"] or int(row["iters"]) < 1:
                raise ValueError(f"{path}: {row}")
            seen.add(key)
    if expected != seen:
        raise ValueError(
            f"{path}: missing {sorted(expected - seen)[:5]}, extra {sorted(seen - expected)[:5]}"
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--memchr", type=Path, required=True, help="existing memchr checkout with 2.8.3")
    parser.add_argument("--bin-dir", type=Path, default=ROOT / "target/compare")
    parser.add_argument("--output", type=Path, required=True, help="new directory for measurements")
    parser.add_argument("--cpu", type=int, default=default_cpu())
    parser.add_argument("--rounds", type=int, default=3, help="0 for verification only")
    parser.add_argument("--time-ms", type=int, default=100)
    parser.add_argument("--warmup-ms", type=int, default=50)
    parser.add_argument("--max-iters", type=int, default=20000)
    parser.add_argument("--engines", nargs="+", choices=ENGINES, default=list(ENGINES))
    args = parser.parse_args()
    if (
        args.cpu not in os.sched_getaffinity(0)
        or args.rounds < 0
        or min(args.time_ms, args.warmup_ms, args.max_iters) < 1
    ):
        parser.error("invalid CPU, rounds, time or iteration budget")
    if len(set(args.engines)) != len(args.engines):
        parser.error("engines must be unique")
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    binaries = args.bin_dir.resolve()
    os.sched_setaffinity(0, {args.cpu})
    names = [ENGINES[engine] for engine in args.engines]
    include = "^(" + "|".join(names) + ")/(" + "|".join(MODES) + ")$"
    flags = [
        "-e",
        include,
        "--max-time",
        f"{args.time_ms}ms",
        "--max-warmup-time",
        f"{args.warmup_ms}ms",
        "--max-iters",
        str(args.max_iters),
        "--timeout",
        "30s",
    ]
    meta = {
        "time_utc": datetime.now(UTC).isoformat(),
        "platform": platform.platform(),
        "cpu": cpu_name(args.cpu),
        "affinity": args.cpu,
        "rounds": args.rounds,
        "memchr": MEMCHR,
        "rebar": REBAR,
        "flags": flags,
        "engines": names,
        "binaries": {e: sha(binaries / f"{e}-rebar") for e in args.engines},
        "rebar_sha256": sha(binaries / "rebar"),
    }
    if (binaries / "build.json").exists():
        build = json.loads((binaries / "build.json").read_text())
        for engine in args.engines:
            if build["binaries"][engine + "-rebar"] != meta["binaries"][engine]:
                raise ValueError(f"rebuild {engine} before timing, build.json is stale")
        if build["binaries"]["rebar"] != meta["rebar_sha256"]:
            raise ValueError("rebar does not match build.json")
        meta["build"] = build
    with tempfile.TemporaryDirectory(dir=binaries) as tmp:
        archive(args.memchr, MEMCHR, tmp)
        root = Path(tmp) / "benchmarks"
        meta["driver_sha256"] = sha(Path(__file__))
        meta["fixtures"] = {
            str(p.relative_to(root)): sha(p)
            for folder in ("definitions", "haystacks", "regexes")
            for p in sorted((root / folder).rglob("*"))
            if p.is_file()
        }
        (out / "environment.json").write_text(json.dumps(meta, indent=2) + "\n")
        native = root / "engines/rust-memchr/target/release"
        native.mkdir(parents=True)
        (native / "main").symlink_to(binaries / "memchr-rebar")
        install_engines(root, binaries, args.engines)
        fixtures = {p: p.read_text() for p in sorted((root / "definitions").rglob("*.toml"))}
        expected = arrange(root, fixtures, args.engines, 0)
        measure = [binaries / "rebar", "measure", "-d", root, *flags]
        print(f"Verifying {len(expected)} measurements on CPU {args.cpu}", flush=True)
        subprocess.run([*measure, "--verify"], check=True)
        for i in range(1, args.rounds + 1):
            if i > 1 and arrange(root, fixtures, args.engines, i - 1) != expected:
                raise ValueError("engine rotation changed the measured pairs")
            path = out / f"round-{i}.csv"
            print(f"Measuring round {i}/{args.rounds}", flush=True)
            with path.open("x") as dest:
                subprocess.run(measure, stdout=dest, check=True)
            check_csv(path, expected)
            meta.setdefault("results", {})[path.name] = sha(path)
            (out / "environment.json").write_text(json.dumps(meta, indent=2) + "\n")
            print(f"Checked {len(expected)} results in {path}", flush=True)


if __name__ == "__main__":
    main()
