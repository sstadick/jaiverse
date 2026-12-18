"""Validate a complete comparison directory and print a paired Markdown report."""

import argparse
import csv
import json
import re
from collections import Counter, defaultdict
from pathlib import Path
from statistics import geometric_mean, median

from rebar.run import ENGINES, ROOT, sha

NAMES = {
    "goose": "Goose",
    "mojo": "Mojo",
    "rust": "Rust bstr",
    "memchr": "Rust memchr",
    "jacket": "Jacket",
}
MAIN = ("substring", "byteset", "operations")
DIRECT_ENGINES = ("jai", "jacket", "goose", "mojo", "rust")
SET_MISSES = [f"large-{width}-miss" for width in ("one", "two", "three", "four")]
RECORDS_SHA256 = "94d895dd9be5e5c38c786b7056d2aba8c7066444c259af043a4f990b35525be5"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def duration(value):
    amount, unit = re.fullmatch(r"([0-9.]+)(ns|us|µs|ms|s)", value).groups()
    return float(amount) * {"ns": 1, "us": 1000, "µs": 1000, "ms": 1e6, "s": 1e9}[unit]


def rows(path, digest):
    require(sha(path) == digest, f"{path} checksum mismatch")
    with path.open(newline="") as file:
        yield from csv.DictReader(file)


def read_rebar(folder, meta, spreads=None):
    times = defaultdict(lambda: defaultdict(list))
    rounds = meta["rounds"]
    for i in range(1, rounds + 1):
        filename = f"round-{i}.csv"
        seen = set()
        for row in rows(folder / filename, meta["results"][filename]):
            language, lib, mode = row["engine"].split("/", 2)
            engine = "memchr" if lib == "memchr" else language
            key = ("rebar", mode, row["name"])
            require(not row["err"] and int(row["iters"]) > 0, row)
            require(ENGINES[engine] == f"{language}/{lib}" and (key, engine) not in seen, row)
            seen.add((key, engine))
            times[key][engine].append(duration(row["median"]))
        require(len(seen) == 189 * len(ENGINES), filename)
    for key, data in times.items():
        require(
            set(data) == ENGINES.keys() and all(len(values) == rounds for values in data.values()), key
        )
        if spreads is not None:
            for engine, samples in data.items():
                require(min(samples) > 0, key)
                spreads[engine].append(max(samples) / min(samples))
        yield key, {e: median(values) for e, values in data.items()}


def read_direct(folder, name, env, check_sources):
    meta = json.loads((folder / f"{name}.json").read_text())
    for key in ("build", "affinity", "cpu", "platform"):
        require(meta[key] == env[key], f"{name} and rebar differ on {key}")
    if check_sources:
        require(sha(ROOT / "bench/direct.py") == meta["driver_sha256"], "direct driver changed")
    times = defaultdict(dict)
    inputs = {}
    for row in rows(folder / f"{name}.csv", meta["csv_sha256"]):
        key = (row["suite"], row["mode"], row["case"])
        identity = tuple(row[k] for k in ("expected", "bytes", "haystack_sha256", "needle_sha256"))
        require(inputs.setdefault(key, identity) == identity, key)
        if key[0] == "byteset" and key[1] in ("find-set", "rfind-set") and key[2] in SET_MISSES:
            require(int(row["bytes"]) == 1 << 20 and int(row["expected"]) == -1, key)
        if name == "records":
            require(key == ("records", "records", "records"), key)
            require(row["haystack_sha256"] == RECORDS_SHA256, "unexpected find-memchr corpus")
            require(int(row["expected"]) == 720242, "record prefix checksum")
        engine = row["engine"]
        samples = [int(row[f"elapsed_ns_{i + 1}"]) for i in range(meta["samples"])]
        ns = round(median(samples) / int(row["iterations"]), 4)
        require(ns == float(row["median_ns"]) and engine not in times[key], row)
        times[key][engine] = ns
    require(len(times) == meta["workloads"], name)
    for key, data in times.items():
        engines = set(ENGINES) - {"memchr"}
        if key[0] == "operations" or "-not-" in key[1]:
            engines.remove("jacket")
        require(set(data) == engines, key)
        yield key, data


def load(folder, check_sources):
    meta = json.loads((folder / "rebar/environment.json").read_text())
    if check_sources:
        for file, digest in meta["build"]["sources"].items():
            require(sha(ROOT / file) == digest, f"{file} changed")
        require(sha(ROOT / "bench/rebar/run.py") == meta["driver_sha256"], "rebar driver changed")
    spreads = defaultdict(list)
    data = dict(read_rebar(folder / "rebar", meta, spreads))
    for name in ("direct", "boundary"):
        data.update(read_direct(folder, name, meta, check_sources))
    expected = {"rebar": 189, "substring": 186, "byteset": 52, "operations": 29, "boundary": 804}
    if (folder / "records.csv").exists() or (folder / "records.json").exists():
        data.update(read_direct(folder, "records", meta, check_sources))
        expected["records"] = 1
    require(Counter(k[0] for k in data) == expected, "suite counts differ")
    for key, values in data.items():
        require(min(values.values()) > 0, key)
        values["best"] = min(values["goose"], values["mojo"])
    return meta, data, spreads


def ratio(values, engine, numerator="jai"):
    matched = [v[numerator] / v[engine] for v in values if engine in v and numerator in v]
    return f"{median(matched):.2f}×" if matched else "—"


def comparison(title, groups):
    print(f"## {title}\n")
    print("| Group | Cases | " + " | ".join(NAMES.values()) + " | Faster sibling |")
    print("| --- |" + " ---: |" * 7)
    for label, values in groups:
        columns = [ratio(values, e) for e in (*NAMES, "best")]
        print(f"| {label} | {len(values)} | " + " | ".join(columns) + " |")
    print()


def report(meta, data, spreads):
    suites = {s: [v for k, v in data.items() if k[0] == s] for s in ("rebar", *MAIN, "boundary")}
    primary = [v for s in MAIN for v in suites[s]]
    groups = {"Rebar": suites["rebar"], "Main direct": primary, "Boundary": suites["boundary"]}

    print(f"# bstr measurements on {meta['time_utc'][:10]}\n")
    print(f"{meta['cpu']}, logical CPU {meta['affinity']}, {meta['platform']}.\n")
    print(
        "The overall table gives the median of paired Jai time divided by the named engine’s time. "
        "Smaller is better for Jai. A value of 0.80× means 20% less time. "
        "The faster sibling is the lower time of Goose and Mojo on each workload. "
        "Rebar uses the median of each engine’s round medians. Direct uses the median of calibrated batches.\n"
    )
    print(
        "Jacket covers 212 of the 267 main direct workloads. It has no inverted byte-set or "
        "transformation entry in this comparison. Boundary cases are reported separately. "
        "Very short timings are sensitive to harness overhead and clock resolution.\n"
    )
    comparison("Overall", [*groups.items(), *((s, suites[s]) for s in MAIN)])

    print("## Spread across workloads\n")
    print("Cases within the thresholds include every faster result. Each case has equal weight.\n")
    print("| Group | Reference | Cases | Geometric mean | Faster or tied | ≤1.10× | ≤1.25× |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: |")
    for label, values in groups.items():
        for engine, name in (*NAMES.items(), ("best", "Faster sibling")):
            ratios = [v["jai"] / v[engine] for v in values if engine in v]
            if ratios:
                counts = [str(sum(r <= bound for r in ratios)) for bound in (1, 1.10, 1.25)]
                print(
                    f"| {label} | {name} | {len(ratios)} | {geometric_mean(ratios):.2f}× | "
                    + " | ".join(counts)
                    + " |"
                )

    print("\n## Rebar repeatability\n")
    print(
        f"Spread compares the slowest round median with the fastest for each workload "
        f"across {meta['rounds']} rounds. The count includes workloads where the difference "
        "was at most 5% of the fastest time.\n"
    )
    print("| Engine | Median spread | Within 5% |")
    print("| --- | ---: | ---: |")
    for engine, label in (("jai", "Jai"), *NAMES.items()):
        values = spreads[engine]
        print(
            f"| {label} | {median(values) - 1:.2%} | {sum(r <= 1.05 for r in values)} / {len(values)} |"
        )

    print("\n## Stock Jacket byte search\n")
    print(
        "This table uses Jacket time as the numerator, so a value above 1.00× means Jacket took longer.\n"
    )
    print("| Group | Cases | Jacket / Jai | Jacket / Goose | Jacket / Mojo | Jacket / Rust bstr |")
    print("| --- | ---: | ---: | ---: | ---: | ---: |")
    rebar = [(mode, v) for (suite, mode, _), v in data.items() if suite == "rebar"]
    byte_modes = sorted({mode for mode, _ in rebar if not mode.startswith("memmem/")})
    stock = {
        "Rebar": suites["rebar"],
        "Rebar bytes and small sets": [v for mode, v in rebar if mode in byte_modes],
        **{f"Rebar {m}": [v for mode, v in rebar if mode == m] for m in byte_modes},
        "Rebar one-shot substrings": [v for mode, v in rebar if mode == "memmem/oneshot"],
        "Rebar prepared substrings": [v for mode, v in rebar if mode == "memmem/prebuilt"],
        "Direct substrings": suites["substring"],
        "Direct byte sets": suites["byteset"],
        "Main direct": primary,
        "Boundary": suites["boundary"],
    }
    for label, values in stock.items():
        columns = [ratio(values, e, "jacket") for e in ("jai", "goose", "mojo", "rust")]
        print(f"| {label} | {sum('jacket' in v for v in values)} | " + " | ".join(columns) + " |")

    print("\n## Scanning 1 MiB for absent bytes\n")
    print(
        "Median microseconds to scan the entire input once through the byte-set API. "
        "Each row searches for any of the indicated number of distinct bytes. "
        "Lower times are faster.\n"
    )
    print("| Direction | Set size | Jai | Jacket | Goose | Mojo | Rust bstr |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    for mode, direction in (("find-set", "Forward"), ("rfind-set", "Reverse")):
        for width, case in enumerate(SET_MISSES, 1):
            times = data[("byteset", mode, case)]
            cells = [f"{times[e] / 1000:.2f}" for e in DIRECT_ENGINES]
            print(f"| {direction} | {width} | " + " | ".join(cells) + " |")

    records = data.get(("records", "records", "records"))
    if records:
        print("\n## Short records\n")
        print(
            "Find the newline and the first pipe in each of 14,972 dictionary records, in memory. "
            "The [record results](records.csv) are separate from the aggregate ratios.\n"
        )
        print("| Engine | µs per pass | ns per record | Time relative to Jai |")
        print("| --- | ---: | ---: | ---: |")
        for engine in DIRECT_ENGINES:
            ns = records[engine]
            print(
                f"| {NAMES.get(engine, 'Jai')} | {ns / 1000:.2f} | {ns / 14972:.2f} "
                f"| {ns / records['jai']:.2f}× |"
            )
    print("\nThe following ratio tables return to Jai time as the numerator.\n")
    for suite in suites:
        modes = sorted({k[1] for k in data if k[0] == suite})
        comparison(
            suite.capitalize(),
            [(mode, [v for k, v in data.items() if k[:2] == (suite, mode)]) for mode in modes],
        )

    print("## Where Jai took longer\n")
    print(
        "Times are nanoseconds per operation. Each group includes the five largest absolute gaps "
        "against the faster sibling. Also included are all gaps above 10% when the faster sibling "
        "took at least 1 µs. This keeps ratios on very short calls from dominating the list. "
        "A Rebar operation can include many searches.\n"
    )
    print("| Suite | Case | Mode | Jai | Goose | Mojo | Rust bstr | Jacket | Jai / faster sibling |")
    print("| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    for selection in (("rebar",), MAIN, ("boundary",)):
        items = [(k, v) for k, v in data.items() if k[0] in selection and v["jai"] > v["best"]]
        items.sort(key=lambda pair: pair[1]["best"] - pair[1]["jai"])
        for rank, ((suite, mode, name), values) in enumerate(items):
            if rank >= 5 and (values["best"] < 1000 or values["jai"] <= 1.10 * values["best"]):
                continue
            cells = [
                f"{values[e]:,.1f}" if e in values else "—"
                for e in ("jai", "goose", "mojo", "rust", "jacket")
            ]
            print(
                f"| {suite} | {name} | {mode} | " + " | ".join(cells) + f" | {ratio([values], 'best')} |"
            )
    rounds = " · ".join(f"[Round {i}](rebar/round-{i}.csv)" for i in range(1, meta["rounds"] + 1))
    print(
        "\n[Method and reproduction commands](../../README.md) · "
        f"[Rebar metadata](rebar/environment.json) · {rounds} · "
        "[Direct CSV](direct.csv) · [Boundary CSV](boundary.csv)"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("results", type=Path)
    parser.add_argument("--check-sources", action="store_true", help="also verify the local source tree")
    args = parser.parse_args()
    report(*load(args.results, args.check_sources))
