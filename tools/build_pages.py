"""Build the GitHub Pages site with Jacket's matching browser runtime."""

import argparse
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / "target/pages"
BASE = "/jaiverse/"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runtime", type=Path, help="runtime/ from the Jacket docs archive")
    args = parser.parse_args()

    # Jacket 0.46.1 rejects project import paths in its browser test runner.
    # The workflow runs the examples with plain 'jacket doc' before this build.
    subprocess.run(
        [
            "jacket", "doc",
            "--site-url", "https://sstadick.github.io",
            "--base-url", BASE,
            "--repo", "https://github.com/sstadick/jaiverse",
            "--runtime", args.runtime.resolve(),
            "--no-test-examples",
            "--out", SITE,
        ],
        cwd=ROOT,
        check=True,
    )

    # Jacket 0.46.1 appends absolute paths to source links and example comments.
    # Root-relative links in the Markdown home page also need the Pages prefix.
    for path in [*SITE.rglob("*.html"), *SITE.rglob("*.json")]:
        text = path.read_text(encoding="utf-8")
        fixed = text.replace(f"modules/{ROOT}/modules/", "modules/")
        fixed = fixed.replace(f"stdlib/{ROOT}/modules/", "modules/")
        fixed = fixed.replace('href="/api/', f'href="{BASE}api/')
        if str(ROOT) in fixed:
            raise ValueError(f"Local checkout path in {path.relative_to(SITE)}")
        if fixed != text:
            path.write_text(fixed, encoding="utf-8")

    jacket = Path(shutil.which("jacket")).resolve().parent
    for notice in ("LICENSE", "LICENSE-EXCEPTION", "THIRD_PARTY.md", "THIRD_PARTY_RUST.txt"):
        shutil.copyfile(jacket / notice, SITE / "runtime" / notice)


if __name__ == "__main__":
    main()
