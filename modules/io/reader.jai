F :: #import "File";

// Owns a file and the buffers used to read it. Pass the reader by pointer after opening it;
// copying it would give two readers the same handle and allocations.
// Set `capacity` to a positive byte count before the first read to change the 4 KiB refill size.
// This is not a line-length limit: lines spanning refills use a separate, reusable buffer.
BufferedReader :: struct {
    fh: F.File;
    buffer: [..] u8;
    line_spill: [..] u8; // Reused for lines that cross a refill.
    eof: bool = false;
    offset: s64 = 0;
    length: s64 = 0;
    capacity: s64 = 1024 * 4;
}

// Close the file and release both buffers. Use `defer reader_free(*reader);` after opening.
// It is safe to call this after [reader_close] or more than once on the same reader.
reader_free :: (r: *BufferedReader) {
    reader_close(r);
    array_reset(*r.buffer);
    array_reset(*r.line_spill);
    r.eof = true;
    r.length = 0;
    r.offset = 0;
}

// Open `path` for reading. Returns `true` and an owning reader on success, or `false`
// and an empty reader on failure. Buffer storage is allocated as needed.
reader_open :: (path: string) -> bool, BufferedReader {
    fh, ok := F.file_open(path);
    if !ok return false, .{};

    return true, .{
        fh = fh,
    }
}

// Close the file and discard unread bytes. Subsequent reads report EOF.
// Closing again is harmless. The buffers remain allocated until [reader_free].
reader_close :: (r: *BufferedReader) {
    F.file_close(*r.fh);
    r.eof = true;
    r.length = 0;
    r.offset = 0;
}

// Copy up to `bytes_to_read` bytes into caller-owned writable storage of at least that size.
// Returns `true` and the count copied, which may be short at EOF. A zero-byte request succeeds
// without consuming input. On a read error, returns `false, 0`; a prefix of the destination
// may already have been written.
read_bytes :: (r: *BufferedReader, vdata: *void, bytes_to_read: s64) -> (success: bool, total_read: s64) {

    count := 0;
    while count < bytes_to_read {
        if r.offset == r.length {
            if r.eof break;
            fill_ok, filled_bytes := reader_fill(r);
            if !fill_ok return false, 0;
            if filled_bytes == 0 break;
        }

        take := min(bytes_to_read - count, r.length - r.offset);
        memcpy(vdata + count, r.buffer.data + r.offset, take);
        r.offset += take;
        count += take;
    }
    return true, count;
}

// Borrow the next line, stripping LF or CRLF. A bare CR, NUL, and non-UTF-8 bytes are data.
// A final unterminated line is returned as-is; a final newline does not add an extra line.
//
// Check `success` for a read error, then `has_line` for EOF. An empty line has `has_line` true.
// Do not free the returned string. Copy it before the next read, close or free if you need to keep it.
read_line :: (r: *BufferedReader) -> (success: bool, has_line: bool, line: string) {
    array_reset_keeping_memory(*r.line_spill);
    while true {
        if r.offset == r.length {
            if !r.eof {
                ok, _ := reader_fill(r);
                if !ok return false, false, "";
            }
            if r.eof return true, r.line_spill.count != 0, to_string(r.line_spill.data, r.line_spill.count);
        }

        chunk := to_string(r.buffer.data + r.offset, r.length - r.offset);
        lf := Bstr.memchr(#char "\n", chunk);
        if lf >= 0 chunk.count = lf;
        r.offset += chunk.count;

        if lf < 0 || r.line_spill.count != 0 {
            array_add(*r.line_spill, ..cast([] u8) chunk);
            if lf < 0 continue;
            chunk = to_string(r.line_spill.data, r.line_spill.count);
        }

        r.offset += 1; // Consume LF; strip CR only when immediately followed by LF.
        if chunk.count > 0 && chunk[chunk.count - 1] == #char "\r" chunk.count -= 1;
        return true, true, chunk;
    }
}

// Iterate over the lines in the reader.
//
// Note that there is no guarantee around the lifetime of the `line` outside
// of each loop iteration. Use `copy_string` if needed.
//
// Check the `reader_ok` for errors after loop termination. If an error was hit
// it will be recorded there and the loop will have broken early.
//
// This requires the whole `io` namespace to be either impported or `using`.
lines :: (r: *BufferedReader, reader_ok: *bool) -> LineReader {
    reader_ok.* = true;
    return .{ r, reader_ok };
}

LineReader :: struct {
    reader: *BufferedReader;
    reader_ok: *bool;
}

for_expansion :: (lr: *LineReader, body: Code, flags: For_Flags, iterators: Scope, body_scope: Scope) #expand {
    #assert flags == 0 "lines iterates forward by value";
    line_count := 0;
    while true {
        defer line_count += 1;
        ok, has_line, line := read_line(lr.reader);
        if !ok {
            lr.reader_ok.* = false;
            break;
        }
        if !has_line break;
        it := line;
        it_index := line_count;
        #scope_bind(iterators)(it, it_index);
        #insert,scope(body_scope) body;
    }
}

#scope_file
Bstr :: #import "bstr";

reader_fill :: (r: *BufferedReader) -> (success: bool, total_read: s64) {
    array_resize(*r.buffer, r.capacity);
    ok, bytes_read := F.file_read(r.fh, r.buffer.data, r.buffer.count);
    if !ok return ok, 0;
    r.eof = bytes_read == 0;
    r.length = bytes_read;
    r.offset = 0;
    return true, bytes_read;

}
