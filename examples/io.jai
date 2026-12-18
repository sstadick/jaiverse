#import "Basic";
io :: #import "io";

EXAMPLE_IN :: "./examples/example.txt";
EXAMPLE_OUT :: "./examples/example_output.txt";

main :: () {
    ok, reader := io.reader_open(EXAMPLE_IN);
    assert(ok, "Failed to open file: %\n", EXAMPLE_IN);
    defer io.reader_free(*reader);

    ok_writer, writer := io.writer_open(EXAMPLE_OUT);
    assert(ok_writer, "Failed to open file: %\n", EXAMPLE_OUT);
    defer io.writer_free(*writer);

    while true {
        read_ok, has_line, line := io.read_line(*reader);
        assert(read_ok, "Failed to read %", EXAMPLE_IN);
        if !has_line break;

        written := io.write_line(*writer, line);
        assert(written, "Failed to write %", EXAMPLE_OUT);
    }

    closed := io.writer_close(*writer);
    assert(closed, "Failed to flush or close %", EXAMPLE_OUT);
    print("Wrote %\n", EXAMPLE_OUT);
}
