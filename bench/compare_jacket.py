"""Compare bstr and stock Jacket on a native CPU using separate optimized executables."""

import argparse
import os
import platform
import statistics
import subprocess
import tempfile
from pathlib import Path

from direct import ROOT, expected, measure
from rebar.run import default_cpu


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=int, default=5)
    parser.add_argument("--sample-ms", type=int, default=10)
    parser.add_argument("--cpu", type=int, help="pin to this logical CPU on Linux")
    args = parser.parse_args()
    if min(args.samples, args.sample_ms) < 1:
        parser.error("samples and sample-ms must be positive")
    if args.cpu is not None and (
        not hasattr(os, "sched_getaffinity") or args.cpu not in os.sched_getaffinity(0)
    ):
        parser.error("requested CPU unavailable")

    with tempfile.TemporaryDirectory(prefix="bstr-jacket-") as tmp:
        args.bin_dir = Path(tmp)
        args.engines = ["jai", "jacket"]
        for engine in args.engines:
            output = args.bin_dir / f"{engine}-search"
            flags = ["-add", "STOCK :: true;"] if engine == "jacket" else []
            subprocess.run(
                ["jacket", "build", "bench/search.jai", "-o", *flags, "-exe", output],
                cwd=ROOT,
                check=True,
            )

        if hasattr(os, "sched_setaffinity"):
            os.sched_setaffinity(0, {default_cpu() if args.cpu is None else args.cpu})
        h, n = args.bin_dir / "text", args.bin_dir / "needle"
        data = b"\0\xff\x7f\x80data" * 65536
        h.write_bytes(data)
        print(f"{platform.machine()}   {len(data) // 1024} KiB   median microseconds per scan")
        print("Direction   Set size       Jai    Jacket    Jai/Jacket")
        for width in (1, 2, 3, 4, 6):
            members = b"\n\r\x01\x81\xfe\x7e"[:width]
            n.write_bytes(members)
            for i, mode in enumerate(("find-set", "rfind-set")):
                want = expected(data, members, mode)
                counts, samples = measure(args, "byteset", mode, "binary-miss", h, n, want, i)
                jai, stock = (statistics.median(samples[e]) / counts[e] / 1000 for e in args.engines)
                direction = "reverse" if i else "forward"
                print(f"{direction:<10}  {width:>7}  {jai:>8.2f}  {stock:>8.2f}    {jai / stock:>8.2f}x")


if __name__ == "__main__":
    main()
