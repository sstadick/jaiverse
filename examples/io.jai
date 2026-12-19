#import "Basic";
#import "io";

EXAMPLE_IN :: "./examples/example.txt";
EXAMPLE_OUT :: "./examples/example_output.txt";

main :: () {
    ok, reader := reader_open(EXAMPLE_IN);
    assert(ok, "Failed to open file: %\n", EXAMPLE_IN);
    defer reader_free(*reader);

    ok_writer, writer := writer_open(EXAMPLE_OUT);
    assert(ok_writer, "Failed to open file: %\n", EXAMPLE_OUT);
    defer writer_free(*writer);

    reader_ok: bool;
    for lines(*reader, *reader_ok) {
        written := write_line(*writer, it);
        assert(written, "Failed to write %", EXAMPLE_OUT);
    }
    assert(reader_ok, "Error when reading from: %", EXAMPLE_IN);

    closed := writer_close(*writer);
    assert(closed, "Failed to flush or close %", EXAMPLE_OUT);
    print("Wrote %\n", EXAMPLE_OUT);
}
