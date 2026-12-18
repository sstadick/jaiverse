"""Exercise the Jai runners on binary payloads outside the upstream corpus."""

import argparse
import resource
import subprocess
import tempfile
from pathlib import Path

from direct import ROOT, expected


def klv(model, haystack, patterns):
    pairs = [("model", model.encode()), ("haystack", haystack)]
    pairs.extend(("pattern", p) for p in patterns)
    pairs.extend(
        [
            ("max-iters", b"3"),
            ("max-warmup-iters", b"1"),
            ("max-time", b"1000000"),
            ("max-warmup-time", b"1000000"),
        ]
    )
    return b"".join(f"{k}:{len(v)}:".encode() + v + b"\n" for k, v in pairs)


def check_klv(exe):
    def check(engine, model, data, needles, count):
        got = subprocess.check_output(
            [exe, engine, "--verify"], input=klv(model, data, needles), timeout=10
        )
        if got != f"0,{count}\n".encode():
            raise AssertionError((engine, model, got, count))

    for data in [b"", b"a\0a\xffb\n:\x00\xffa", b"aba" * 70, b"x" * 257]:
        for width in (1, 2, 3):
            for mode in [
                ["memchr-oneshot", "memrchr"],
                ["memchr2", "memrchr2"],
                ["memchr3", "memrchr3"],
            ][width - 1]:
                check(
                    mode,
                    "count-bytes",
                    data,
                    [b"a", b"\\xFF", b"\\0"][:width],
                    sum(b in b"a\xff\0"[:width] for b in data),
                )
        for mode in ["memmem-oneshot", "memmem-prebuilt"]:
            for p in [b"a", b"aba", b"x" * 33, b"\\xFF", b"\\n:"]:
                want = {b"\\xFF": b"\xff", b"\\n:": b"\n:"}.get(p, p)
                check(mode, "count", data, [p], data.count(want))
        needles = [b"aba", b"a", b"xyz", b"a", b"baba"]
        check("memmem-prebuilt", "needles-in-haystack", data, needles, sum(n in data for n in needles))
        check(
            "memmem-prebuilt",
            "needles-in-needles",
            data,
            needles,
            sum(n in h for i, n in enumerate(needles) for h in needles[i:]),
        )

    # These are expected to fail the runner's input assertions.
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    for mode, payload in [
        ("memmem-oneshot", klv("count", b"a", [b""])),
        ("memchr2", klv("count-bytes", b"a", [b"a"])),
        ("memchr3", klv("count-bytes", b"a", [b"a", b"bb", b"c"])),
        ("memmem-oneshot", b"haystack:99:short\n"),
        ("memmem-oneshot", b"haystack:18446744073709551616:x\n"),
        ("memmem-oneshot", b"model:5:count!"),
    ]:
        result = subprocess.run(
            [exe, mode, "--verify"], input=payload, capture_output=True, timeout=5, check=False
        )
        if result.returncode == 0 or b"assert" not in result.stderr.lower():
            raise AssertionError((mode, payload, result.returncode, result.stderr[:200]))


def check_files(exe, tmp):
    h, n = tmp / "text", tmp / "needle"
    for text, needle in [
        (b"", b""),
        (b"abc", b""),
        (b"ababa", b"aba"),
        (b"\0a\xff\na|bc\r\n|tail", b"\xff\n"),
        (b"a" * 255, b"a" * 33),
    ]:
        h.write_bytes(text)
        n.write_bytes(needle)
        modes = [
            "find",
            "rfind",
            "prepared-find",
            "prepared-rfind",
            "count",
            "rcount",
            "find-set",
            "rfind-set",
            "records",
        ]
        if exe.name == "jai-search":
            modes.extend(["find-not-set", "rfind-not-set"])
        for mode in modes:
            out = subprocess.check_output([exe, h, n, mode, "3"], timeout=5)
            elapsed, checksum = map(int, out.split())
            if elapsed < 0 or checksum != 3 * (expected(text, needle, mode) + 1):
                raise AssertionError((mode, text, needle, out))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin-dir", type=Path, default=ROOT / "target/compare")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        for engine in ["jai", "jacket"]:
            check_klv(args.bin_dir / f"{engine}-rebar")
            check_files(args.bin_dir / f"{engine}-search", Path(temp))
    print("Both Jai runners passed binary input, count, multi-pattern and protocol checks.")


if __name__ == "__main__":
    main()
