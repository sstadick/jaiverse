#import "Basic";
#import "Extensions/Testing";
#scope_file
F :: #import "File";
Io :: #import "io";
#scope_export

expect_contents :: (path: string, wanted: string) {
    actual, ok := F.read_entire_file(path);
    defer free(actual);
    expect(ok && actual == wanted);
}

writer_preserves_bytes_and_order :: (t: *Test) {
    path := tprint("%/output.bin", temp_dir(t));
    for capacity: 1..16 {
        ok, w := Io.writer_open(path, capacity);
        assert(ok);
        defer Io.writer_free(*w);
        bytes := u8.[0, 255, 97];
        expect(Io.write_bytes(*w, bytes.data, bytes.count));
        bytes[0] = 42; // the writer must not retain the caller's storage
        expect(Io.write_string(*w, "0123456789abcdefghijklmnop"));
        expect(Io.write_line(*w, "\r"));
        expect(Io.write_line(*w, ""));
        expect(Io.write_string(*w, "tail"));
        expect(Io.writer_close(*w));
        expect_contents(path, "\0\xFFa0123456789abcdefghijklmnop\r\n\ntail");
    }
} @test

writer_flush_and_cleanup :: (t: *Test) {
    path := tprint("%/flush.bin", temp_dir(t));
    assert(F.write_entire_file(path, "stale output"));
    ok, w := Io.writer_open(path);
    assert(ok);
    defer Io.writer_free(*w);
    expect(Io.write_bytes(*w, null, 0));
    expect(Io.write_string(*w, "first"));
    expect(Io.writer_flush(*w));
    expect(Io.writer_flush(*w));
    expect_contents(path, "first"); // visible to another reader before close
    expect(Io.write_string(*w, " second"));
    Io.writer_free(*w); // also flushes pending data
    expect(Io.writer_close(*w));
    expect(!Io.writer_flush(*w));
    expect(!Io.write_string(*w, ""));
    expect_contents(path, "first second");
} @test

writer_rejects_invalid_inputs :: (t: *Test) {
    path := tprint("%/keep.bin", temp_dir(t));
    assert(F.write_entire_file(path, "keep"));
    for capacity: s64.[0, -1] {
        opened, invalid := Io.writer_open(path, capacity);
        expect(!opened);
        Io.writer_free(*invalid);
    }
    expect_contents(path, "keep");
    ok, w := Io.writer_open(path);
    assert(ok);
    defer Io.writer_free(*w);
    expect(!Io.write_bytes(*w, null, 1));
    expect(!Io.write_bytes(*w, null, -1));
    expect(Io.writer_close(*w));
    expect_contents(path, "");
} @test

writer_io_failure_is_sticky :: (t: *Test) {
    path := tprint("%/read-only.bin", temp_dir(t));
    assert(F.write_entire_file(path, "original"));
    for capacity: s64.[1, 16] {
        // A read-only handle fails on output on every platform. Exercise both a direct
        // write and a small write whose failure is only observable when flushed.
        fh, opened := F.file_open(path);
        assert(opened);
        w := Io.BufferedWriter.{ fh = fh, capacity = capacity };
        defer Io.writer_free(*w);
        accepted := Io.write_string(*w, "x");
        expect(accepted == (capacity > 1));
        expect(!Io.writer_flush(*w));
        expect(!Io.write_string(*w, "retry"));
        expect(!Io.writer_close(*w));
        expect(!Io.writer_close(*w));
    }
    expect_contents(path, "original");
} @test
