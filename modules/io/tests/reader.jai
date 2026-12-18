#import "Basic";
#import "Extensions/Testing";
F :: #import "File";
Io :: #import "io";

lines_across_refills :: (t: *Test) {
    path := tprint("%/lines.bin", temp_dir(t));
    assert(F.write_entire_file(path, "ab\r\n\n\xFF\0x\ny\rz\r"));
    // Vary the alignment of every delimiter, including CR and LF in separate fills.
    for capacity: 1..16 {
        opened, r := Io.reader_open(path);
        assert(opened);
        defer Io.reader_free(*r);
        r.capacity = capacity;
        for want: string.["ab", "", "\xFF\0x", "y\rz\r"] {
            ok, has_line, line := Io.read_line(*r);
            expect(ok && has_line && line == want);
        }
        for 1..2 {
            ok, has_line, _ := Io.read_line(*r);
            expect(ok && !has_line);
        }
    }
} @test

line_and_byte_reads_share_position :: (t: *Test) {
    path := tprint("%/mixed.bin", temp_dir(t));
    assert(F.write_entire_file(path, "ab\ncd\n\n"));
    opened, r := Io.reader_open(path);
    assert(opened);
    defer Io.reader_free(*r);

    ok, has_line, line := Io.read_line(*r);
    expect(ok && has_line && line == "ab" && line.data == r.buffer.data);
    byte: u8;
    read_ok, n := Io.read_bytes(*r, *byte, 1);
    expect(read_ok && n == 1 && byte == #char "c");
    ok, has_line, line = Io.read_line(*r);
    expect(ok && has_line && line == "d");
    ok, has_line, line = Io.read_line(*r);
    expect(ok && has_line && line.count == 0);
    ok, has_line, line = Io.read_line(*r);
    expect(ok && !has_line);
} @test

empty_input_and_read_error :: (t: *Test) {
    path := tprint("%/empty.bin", temp_dir(t));
    assert(F.write_entire_file(path, ""));
    opened, r := Io.reader_open(path);
    assert(opened);
    defer Io.reader_free(*r);
    ok, has_line, _ := Io.read_line(*r);
    expect(ok && !has_line);

    invalid: Io.BufferedReader;
    defer Io.reader_free(*invalid);
    ok, has_line, _ = Io.read_line(*invalid);
    expect(!ok && !has_line);
} @test
