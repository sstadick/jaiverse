# Jaiverse

Jai modules for working with byte strings and files. Both modules accept
embedded NULs and invalid UTF-8.

| Module | What it does | Dependencies | Example |
| --- | --- | --- | --- |
| [`bstr`](modules/bstr/README.md) | Search, split and replace bytes, validate UTF-8 and convert text | Standard modules only | [Parse records](examples/bytes.jai) |
| [`io`](modules/io/README.md) | Read and write files with buffered line and byte operations | `bstr` | [Copy lines](examples/io.jai) |

## Add Jaiverse to your project

Choose [a Jacket dependency](#install-with-jacket) or [a source copy](#copy-the-source).
Run the commands from your application's root directory. For a new project
with Jacket 0.40.0, start here.

```sh
jacket new logscan
cd logscan
```

### Install with Jacket

Jacket uses a Git submodule. Run `git init` first if your project isn't
already a Git repository. To use **both modules**, run the following once.

```sh
jacket dep add sstadick/jaiverse --module modules/io
jacket dep check
```

The `--module` flag selects a module inside the repository. Jacket adds its
parent directory to the import path, so `io` and `bstr` are both available
from one checkout. If you only need **`bstr`**, use this command instead.

```sh
jacket dep add sstadick/jaiverse --module modules/bstr
```

Commit `jacket.toml`, `.gitmodules` and the `modules/jaiverse` submodule
reference with your project. After cloning your project, run `jacket dep sync`
to fetch the pinned revision.

### Copy the source

If you already have a checkout, replace `../jaiverse` with its path and skip
the clone. Copy the complete module directories, including their licenses
and notices.

```sh
git clone --depth 1 https://github.com/sstadick/jaiverse.git ../jaiverse
mkdir -p modules
cp -R ../jaiverse/modules/bstr modules/
cp -R ../jaiverse/modules/io modules/
```

For **`bstr` alone**, skip the last command. For **`io`**, keep both
`modules/bstr/` and `modules/io/` side by side. Jacket finds them under
`modules/` automatically. With the standalone compiler, pass
`-import_dir modules` to `jaic`.

## Use both modules

After either installation, put this in your application's `main.jai`.
It reads `input.txt` one line at a time and prints lines containing `ERROR`.

```jai
#import "Basic";
Bstr :: #import "bstr";
Io :: #import "io";

main :: () {
    opened, reader := Io.reader_open("input.txt");
    assert(opened);
    defer Io.reader_free(*reader);

    while true {
        ok, more, line := Io.read_line(*reader);
        assert(ok);
        if !more break;
        if Bstr.contains_str(line, "ERROR") print("%\n", line);
    }
}
```

Try it from the application directory.

```sh
printf 'OK\nERROR missing value\n' > input.txt
jacket run main.jai
```

With the copied modules you can also run `jaic -import_dir modules main.jai`
and then `./main`. The program prints `ERROR missing value`.

`read_line` borrows the line from the reader. Use `copy_string(line)` before
the next read if you need to keep it, and `free` the copy when you're done.
For a `bstr`-only program, see [`bytes.jai`](examples/bytes.jai).

## Develop Jaiverse

From the root of this repository, run the examples, tests and API docs
with Jacket 0.40.0.

```sh
jacket run examples/bytes.jai
jacket run examples/io.jai
jacket test
jacket doc
python3 tools/preview.py
```

The I/O example reads [`examples/example.txt`](examples/example.txt) and
creates or replaces `examples/example_output.txt`. With the preview running,
open the [`bstr` API](http://127.0.0.1:8000/api/bstr) or
[`io` API](http://127.0.0.1:8000/api/io).

See the [test guide](tests/README.md) and [benchmark guide](bench/README.md)
for more checks and [benchmark results](bench/results/2026-12-18/README.md).

[MIT license](LICENSE) · [`bstr` notices](modules/bstr/NOTICE)
