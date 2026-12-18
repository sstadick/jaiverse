#import "Basic";
#import "Extensions/Testing";
#import "bstr";

find_missing :: (b: *Bench) {
    text := repeatn("alpha=1234 beta=5678\n", 32768);
    defer free(text);
    set_bytes(b, text.count);
    for b black_box(find(black_box(text), "gamma="));
} @bench

prepared_find_missing :: (b: *Bench) {
    text := repeatn("alpha=1234 beta=5678\n", 32768);
    defer free(text);
    f := finder("gamma=");
    set_bytes(b, text.count);
    for b black_box(find(*f, black_box(text)));
} @bench

reverse_missing :: (b: *Bench) {
    text := repeatn("\xFF\0\x02\x03\x04\x05\x06\x07", 65536);
    defer free(text);
    set_bytes(b, text.count);
    for b black_box(rfind(black_box(text), "\xFF\0\x02\x03\x04!"));
} @bench

skip_ascii_whitespace :: (b: *Bench) {
    text := repeatn(" \t\n\r", 131072);
    defer free(text);
    set_bytes(b, text.count);
    for b black_box(find_not_byteset(black_box(text), " \t\r\n"));
} @bench

skip_base64_alphabet :: (b: *Bench) {
    text := repeatn("Ynl0ZXM+", 65536);
    defer free(text);
    set_bytes(b, text.count);
    alphabet := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    for b black_box(find_not_byteset(black_box(text), black_box(alphabet)));
} @bench

byte_missing :: (b: *Bench) {
    text := repeatn("\0\xFF\x7F\x80data", 65536);
    defer free(text);
    set_bytes(b, text.count);
    for b black_box(find_byte(black_box(text), black_box(cast(u8) 10)));
} @bench

reverse_binary_set_missing :: (b: *Bench) {
    text := repeatn("\0\xFF\x7F\x80data", 65536);
    defer free(text);
    set_bytes(b, text.count);
    for b black_box(rfind_byteset(black_box(text), black_box("\x01\x81\xFE\x7E\r\n")));
} @bench

read_lines :: (b: *Bench) {
    text := repeatn("alpha=1234 beta=5678\r\n", 32768);
    defer free(text);
    set_bytes(b, text.count);
    for b {
        total := 0;
        for line: lines(black_box(text)) total += line.count;
        black_box(total);
    }
} @bench

read_lines_by_byte :: (b: *Bench) {
    text := repeatn("alpha=1234 beta=5678\r\n", 32768);
    defer free(text);
    set_bytes(b, text.count);
    for b {
        total := 0;
        for line: lines_by_byte(black_box(text)) total += line.count;
        black_box(total);
    }
} @bench

validate_ascii :: (b: *Bench) {
    text := repeatn("alpha=1234 beta=5678\n", 32768);
    defer free(text);
    set_bytes(b, text.count);
    for b black_box(is_utf8(black_box(text)));
} @bench

validate_multilingual :: (b: *Bench) {
    text := repeatn("café 雪 Grüße 🦆\n", 32768);
    defer free(text);
    set_bytes(b, text.count);
    for b black_box(is_utf8(black_box(text)));
} @bench

collect_fields :: (b: *Bench) {
    text := repeatn("hello\tαβ　世界\r\n", 32768);
    defer free(text);
    set_bytes(b, text.count);
    for b {
        total := 0;
        for field: fields(black_box(text)) total += field.count;
        black_box(total);
    }
} @bench

replace_all :: (b: *Bench) {
    text := repeatn("alpha=1234 beta=5678\n", 32768);
    defer free(text);
    set_bytes(b, text.count);
    for b {
        out := replace(black_box(text), "=", " = ");
        black_box(out);
        free(out);
    }
} @bench
