#!/usr/bin/env python3
"""Build the comparison runners from existing local checkouts on Linux."""

import argparse
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

from rebar.run import ENGINES, MEMCHR, REBAR, ROOT, archive, sha

HERE = ROOT / "bench"


def run(*args, cwd=ROOT):
    subprocess.run(args, cwd=cwd, check=True)


def version(*args):
    text = subprocess.check_output(args, text=True, cwd=ROOT, stderr=subprocess.STDOUT)
    return text.strip().splitlines()[0]


def revision(path):
    # Record the source used, including local modifications to these packages.
    state = subprocess.check_output(
        ["git", "--no-optional-locks", "-C", path, "status", "--porcelain", "--", "."]
    )
    return version("git", "-C", path, "rev-parse", "HEAD") + ("-dirty" if state else "")


def build_jai(out):
    run("jacket", "build", "bench/operations/bench_bytes.jai", "-o", "-exe", out / "jai-operations")
    for mode, source in (("rebar", "bench/rebar/main.jai"), ("search", "bench/search.jai")):
        for engine, defines in (("jai", []), ("jacket", ["-add", "STOCK :: true;"])):
            run("jacket", "build", source, "-o", *defines, "-exe", out / f"{engine}-{mode}")


def build_siblings(out, goose, mojo, prefix):
    obj = out / "opaque.o"
    run("clang", "-O3", "-c", goose / "bench/opaque.c", "-o", obj)
    for mode, source in (("rebar", "rebar/main"), ("search", "search")):
        c = out / f"goose-{mode}.c"
        run("goose", "--standalone", "-O2", "-o", c, goose / f"bench/{source}.goose")
        extra = [obj] if mode == "search" else []
        run("clang", "-O3", c, *extra, "-o", out / f"goose-{mode}", "-lm", "-pthread", "-ldl")
        includes = ["-I", mojo / "bench"] if mode == "rebar" else []
        run(
            *prefix,
            "build",
            "-O3",
            "-I",
            mojo,
            *includes,
            mojo / f"bench/{source}.mojo",
            "-o",
            out / f"mojo-{mode}",
        )

    run(
        *prefix,
        "build",
        "-O3",
        "-I",
        mojo,
        HERE / "operations/bench_bytes.mojo",
        "-o",
        out / "mojo-operations",
    )
    # Goose imports the parent directory. Copy just the package and reuse
    # its existing optimizer barrier without adding files to the checkout.
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        src = Path(tmp)
        (src / "bench").mkdir()
        for file in [*goose.glob("*.goose"), goose / "bstr.build"]:
            shutil.copy2(file, src)
        shutil.copytree(goose / "src", src / "src")
        for file in ["opaque.c", "opaque.h"]:
            shutil.copy2(goose / "bench" / file, src / "bench")
        shutil.copy2(goose / "bench/search.build", src / "bench/bench_bytes.build")
        shutil.copy2(HERE / "operations/bench_bytes.goose", src / "bench")
        c = out / "goose-operations.c"
        run("goose", "--standalone", "-O2", "-o", c, src / "bench/bench_bytes.goose")
        run("clang", "-O3", c, obj, "-o", out / "goose-operations", "-lm", "-pthread", "-ldl")

    # Use the same Rust bstr direct runner as goose-bstr.
    target = out / "rust-search-build"
    run(
        "cargo",
        "rustc",
        "--locked",
        "--release",
        "--target-dir",
        target,
        "--manifest-path",
        goose / "tests/oracle/Cargo.toml",
        "--features",
        "bench",
        "--bin",
        "search-bench",
        "--",
        "--check-cfg",
        "cfg(bench_external_barrier)",
        "-C",
        f"link-arg={obj}",
    )
    shutil.copy2(target / "release/search-bench", out / "rust-search")


def build_rebar(out, memchr, rebar):
    # Do not modify the source trees or their target directories.
    if revision(rebar) != REBAR:
        raise ValueError(f"expected a clean rebar checkout at {REBAR}")
    target = out / "rebar-build"
    run(
        "cargo",
        "build",
        "--locked",
        "--release",
        "--target-dir",
        target,
        "--manifest-path",
        rebar / "Cargo.toml",
        "-j",
        "4",
        cwd=rebar,
    )
    shutil.copy2(target / "release/rebar", out / "rebar")
    with tempfile.TemporaryDirectory(dir=out) as temp:
        archive(memchr, MEMCHR, temp)
        engines = Path(temp) / "benchmarks/engines"
        custom = engines / "rust-bstr"
        custom.mkdir()
        for file in ("Cargo.toml.in", "Cargo.lock", "bstr.rs"):
            shutil.copy2(HERE / "rebar" / file, custom / file.removesuffix(".in"))
        shutil.copy2(HERE / "operations/bench_bytes.rs", custom)

        for engine, path in (("rust", custom), ("memchr", engines / "rust-memchr")):
            # The upstream lockfile names an earlier path package. Cargo must
            # update that entry to build the exported memchr source.
            locked = ["--locked"] if engine == "rust" else []
            target = out / f"{engine}-rebar-build"
            run(
                "cargo",
                "build",
                "--release",
                *locked,
                "--manifest-path",
                path / "Cargo.toml",
                "--target-dir",
                target,
                cwd=path,
            )
            shutil.copy2(target / "release/main", out / f"{engine}-rebar")
            if engine == "rust":
                shutil.copy2(target / "release/operations", out / "rust-operations")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--goose", type=Path, required=True, help="goose-bstr package")
    parser.add_argument("--mojo", type=Path, required=True, help="mojo-bstr with its Pixi environment")
    parser.add_argument(
        "--memchr", type=Path, required=True, help="memchr checkout containing " + MEMCHR
    )
    parser.add_argument("--rebar", type=Path, required=True, help="clean rebar checkout at " + REBAR)
    parser.add_argument("--bin-dir", type=Path, default=ROOT / "target/compare")
    args = parser.parse_args()
    out = args.bin_dir.resolve()
    out.mkdir(exist_ok=True, parents=True)
    goose, mojo = args.goose.resolve(), args.mojo.resolve()
    prefix = ["pixi", "run", "--as-is", "--manifest-path", mojo / "pixi.toml", "mojo"]
    meta = {
        "goose-bstr": revision(goose),
        "mojo-bstr": revision(mojo),
        "memchr": MEMCHR,
        "rebar": REBAR,
        "tools": {
            "jacket": version("jacket", "--version"),
            "clang": version("clang", "--version"),
            "rustc": version("rustc", "-V"),
            "goose": version("goose", "--version"),
            "mojo": version(*prefix, "--version"),
            "pixi": version("pixi", "--version"),
        },
    }
    sources = [
        *sorted((ROOT / "modules/bstr").glob("*.jai")),
        *sorted(HERE.glob("*.jai")),
        HERE / "rebar/main.jai",
        HERE / "rebar/bstr.rs",
        HERE / "rebar/Cargo.toml.in",
        HERE / "rebar/Cargo.lock",
        HERE / "build.py",
        ROOT / "jacket.toml",
        *sorted((HERE / "operations").glob("bench_bytes.*")),
    ]
    meta["sources"] = {str(p.relative_to(ROOT)): sha(p) for p in sources}
    build_jai(out)
    build_siblings(out, goose, mojo, prefix)
    build_rebar(out, args.memchr.resolve(), args.rebar.resolve())
    if any(sha(ROOT / p) != digest for p, digest in meta["sources"].items()):
        raise ValueError("sources changed during the build, please rerun it")
    names = [f"{e}-rebar" for e in ENGINES] + [f"{e}-search" for e in ENGINES if e != "memchr"]
    names += [f"{e}-operations" for e in ("jai", "goose", "mojo", "rust")]
    meta["binaries"] = {name: sha(out / name) for name in ["rebar", *names]}
    (out / "build.json").write_text(json.dumps(meta, indent=2) + "\n")
    print(f"Built {len(names)} runners and rebar in {out}")


if __name__ == "__main__":
    main()
