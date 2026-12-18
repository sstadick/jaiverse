#load "../common.jai";
File :: #import "File";

operation :: (s: string, n: string, $mode: string) -> int {
    #if mode == "non-ascii" return find_non_ascii_byte(s);
    #if mode == "valid" return cast(int) is_utf8(s);
    total := 0;
    #if mode == "chars" for cp: chars(s) total += cp;
    #if mode == "fields" for field: fields(s) total += field.count + 3;
    #if mode == "lines" for line: lines(s) total += line.count + 3;
    #if mode == "split" for piece: split_str(s, n) total += piece.count + 3;
    #if mode == "lower" || mode == "replace" || mode == "lossy" || mode == "escape" {
        out: string;
        #if mode == "lower" out = to_ascii_lowercase(s);
        #if mode == "replace" out = replace(s, n, " = ");
        #if mode == "lossy" out = to_str_lossy(s);
        #if mode == "escape" out = escape_bytes(s);
        defer free(out);
        return Testing.black_box(out).count;
    }
    return total;
}

measure :: (s: string, n: string, iterations: int, $mode: string) {
    for pass: 1..2 {
        checksum := 0;
        start := now_ns();
        for i: 1..iterations {
            checksum += operation(Testing.black_box(s), Testing.black_box(n), mode) + 1;
        }
        elapsed := now_ns() - start;
        if pass == 2 print("% %\n", elapsed, checksum);
        else Testing.black_box(checksum);
    }
}

main :: () {
    args := get_command_line_arguments();
    defer array_free(args);
    assert(args.count == 5);
    h, ok := File.read_entire_file(args[1]);
    assert(ok);
    defer free(h);
    n, read_ok := File.read_entire_file(args[2]);
    assert(read_ok);
    defer free(n);
    iterations := number(args[4]);
    assert(iterations > 0);
    mode := args[3];
    if mode == "non-ascii" measure(h, n, iterations, "non-ascii");
    else if mode == "valid" measure(h, n, iterations, "valid");
    else if mode == "chars" measure(h, n, iterations, "chars");
    else if mode == "fields" measure(h, n, iterations, "fields");
    else if mode == "lines" measure(h, n, iterations, "lines");
    else if mode == "split" measure(h, n, iterations, "split");
    else if mode == "lower" measure(h, n, iterations, "lower");
    else if mode == "replace" measure(h, n, iterations, "replace");
    else if mode == "lossy" measure(h, n, iterations, "lossy");
    else if mode == "escape" measure(h, n, iterations, "escape");
    else assert(false, "unknown mode");
}
