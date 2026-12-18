"""Preview Jacket's generated site with its extensionless page links."""

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

SITE = Path(__file__).resolve().parents[1] / "target/doc-site"


class Docs(SimpleHTTPRequestHandler):
    def translate_path(self, path):
        # /api/bstr is both a page (bstr.html) and a folder of symbol pages.
        target = Path(super().translate_path(path))
        page = Path(f"{target}.html")
        if target != SITE and page.is_file():
            return str(page)
        return str(target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8000)
    args = parser.parse_args()
    if not (SITE / ".jacket-doc").is_file():
        parser.error("run 'jacket doc' to build target/doc-site first")
    handler = partial(Docs, directory=str(SITE))
    with ThreadingHTTPServer(("127.0.0.1", args.port), handler) as server:
        print(f"Serving Jaiverse at http://127.0.0.1:{server.server_port}/", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
