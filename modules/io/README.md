# io for Jai

`io` provides blocking, buffered file readers and writers. It uses
[`bstr`](../bstr/README.md) to find line endings. Follow the
[installation instructions](../../README.md#add-jaiverse-to-your-project)
to make both modules available, then import `io` with `Io :: #import "io";`.

## Read a file

```jai
#import "Basic";
Io :: #import "io";

main :: () {
    opened, reader := Io.reader_open("input.txt");
    assert(opened);
    defer Io.reader_free(*reader);

    while true {
        ok, has_line, line := Io.read_line(*reader);
        assert(ok);
        if !has_line break;
        print("% bytes\n", line.count);
    }
}
```

Check `ok` for a read error, then `has_line` for end of file. An empty line
has `has_line` set to true. `read_line` strips LF and CRLF, preserves bare CR,
NUL and invalid UTF-8, and returns any final line without a terminator.

A line borrows storage from the reader. To keep it past the next read, close
or free, use `copy_string(line)` and later `free` the copy. The default 4 KiB
buffer can handle longer lines. Set `reader.capacity` to a positive byte
count before the first read to change the refill size.

`read_bytes(*reader, destination, count)` reads into your own writable buffer
and returns a success flag and byte count. The count can be short at EOF.
Byte and line reads share one position in the file.

## Write a file

```jai
#import "Basic";
Io :: #import "io";

main :: () {
    opened, writer := Io.writer_open("output.txt");
    assert(opened);
    defer Io.writer_free(*writer);

    written := Io.write_line(*writer, "first record");
    assert(written);
    closed := Io.writer_close(*writer);
    assert(closed);
}
```

`writer_open` creates or truncates the file and defaults to a 4 KiB buffer.
`write_line` appends one LF to the supplied bytes. Use `write_string` or
`write_bytes` to write data unchanged. Call `writer_flush` to make pending
writes visible while keeping the file open.

Check each write and the result of `writer_close` to catch errors from the
final flush. The deferred `writer_free` releases storage even after closing.
Pass open readers and writers by pointer to avoid copying their handles.

See [the line-copy example](../../examples/io.jai) for a complete read and
write loop.
