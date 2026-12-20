# Jaiverse

Jai modules for working with byte strings and files, including data with
embedded NULs and invalid UTF-8.

- [bstr](/api/bstr) searches, splits and replaces bytes, and validates UTF-8.
- [io](/api/io) reads and writes files in buffered chunks or one line at a time.

## Find matching lines

Try changing the search term from `ERROR` to `INFO`.

```jai editor
#import "Basic";
#import "bstr";

main :: () {
    log := "INFO start\nERROR timeout\n";
    term := "ERROR";
    for line: lines(log) {
        if contains_str(line, term) {
            print("%\n", line);
        }
    }
}
```

## Use Jaiverse

Follow the [installation guide](https://github.com/sstadick/jaiverse#add-jaiverse-to-your-project)
to add a Jacket dependency or copy the modules into your project.
The reference follows [main](https://github.com/sstadick/jaiverse).
For a specific toolchain, see the [tagged releases](https://github.com/sstadick/jaiverse/releases).

The playground runs [Jacket 0.47.0](https://github.com/matteopolak/jacket/tree/v0.47.0)
in your browser. [Compiler license](https://github.com/matteopolak/jacket/blob/v0.47.0/LICENSE)
