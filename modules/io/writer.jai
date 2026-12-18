// Owns an output file and its reusable buffer. Pass an open writer by pointer; do not
// copy it or close its file separately. Use [writer_open] to choose the buffer size.
BufferedWriter :: struct {
    fh: F.File;
    buffer: [..] u8; // count is the number of pending bytes
    capacity: s64 = 4 * 1024;
    failed: bool;
}

// Create or truncate `path`. Returns false without opening the file if `capacity` is
// not positive. On success, defer [writer_free] and check [writer_close] for flush errors.
writer_open :: (path: string, capacity: s64 = 4 * 1024) -> bool, BufferedWriter {
    if capacity <= 0 return false, .{};
    fh, ok := F.file_open(path, for_writing = true);
    if !ok return false, .{};
    return true, .{ fh = fh, capacity = capacity };
}

// Write exactly `count` bytes from `data`. The caller may reuse the source immediately.
// Small writes are buffered; large writes can bypass the buffer. A zero-byte write is a
// no-op on an open writer. After an I/O failure, an unknown prefix may have been written;
// subsequent writes and flushes return false rather than retrying that prefix.
write_bytes :: (w: *BufferedWriter, data: *void, count: s64) -> bool {
    if w.failed || !F.is_valid(w.fh) || w.capacity <= 0 return false;
    if count < 0 || (count > 0 && !data) return false;

    if count == 0 return true;

    // Drain older bytes first if the incoming write would overflow the buffer.
    if count > w.capacity - w.buffer.count && !writer_drain(w) return false;
    if count >= w.capacity {
        w.failed = !F.file_write(*w.fh, data, count);
        return !w.failed;
    }

    part: [] u8 = .{ count, cast(*u8) data };
    array_add(*w.buffer, ..part);
    return w.buffer.count < w.capacity || writer_drain(w);
}

// Write the bytes of `text` unchanged, including embedded NULs. Does not add a newline.
write_string :: (w: *BufferedWriter, text: string) -> bool {
    return write_bytes(w, text.data, text.count);
}

// Write `line` unchanged followed by one LF byte, even if it already ends with a newline.
write_line :: (w: *BufferedWriter, line: string) -> bool {
    return write_string(w, line) && write_string(w, "\n");
}

// Send all pending bytes to the file and flush the underlying file buffers. Success
// makes the data visible to readers; it does not guarantee durable storage.
writer_flush :: (w: *BufferedWriter) -> bool {
    if w.failed || !F.is_valid(w.fh) return false;
    if !writer_drain(w) return false;
    w.failed = !F.file_flush(w.fh);
    return !w.failed;
}

// Flush and close the file, even if an earlier write failed. Returns false on a write
// or flush failure. Repeated closes preserve that result; call [writer_free] to release storage.
writer_close :: (w: *BufferedWriter) -> bool {
    if F.is_valid(w.fh) {
        writer_flush(w);
        F.file_close(*w.fh);
        if F.is_valid(w.fh) w.failed = true;
    }
    return !w.failed;
}

// Close the file and release the buffer; safe to repeat. This cleanup ignores flush
// errors, so call [writer_close] explicitly when the success of the output matters.
writer_free :: (w: *BufferedWriter) {
    writer_close(w);
    array_reset(*w.buffer);
}

#scope_file
// Drain only this writer's buffer. Ordinary block writes need not flush the OS file.
writer_drain :: (w: *BufferedWriter) -> bool {
    if w.buffer.count != 0 {
        w.failed = !F.file_write(*w.fh, w.buffer.data, w.buffer.count);
        array_reset_keeping_memory(*w.buffer);
    }
    return !w.failed;
}
