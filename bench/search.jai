// File-based protocol shared with mojo-bstr and goose-bstr.
#load "common.jai";
File :: #import "File";

count_reverse :: (text: string, needle: string) -> int {
    s := text;
    count := 0;
    while s.count >= 0 {
        at := rfind(s, needle);
        if at < 0 break;
        count += 1;
        s.count = ifx needle.count > 0 then at else at - 1;
    }
    return count;
}

record_prefixes :: (text: string) -> int {
    s := text;
    checksum := 0;
    while s.count > 0 {
        end := find_byte(s, 10);
        if end < 0 end = s.count;
        checksum += find_byte(string.{ end, s.data }, 124) + 1;
        if end == s.count break;
        s.data += end + 1;
        s.count -= end + 1;
    }
    return checksum;
}

measure :: (s: string, n: string, iterations: int, $mode: string) {
    #if mode == "prepared-find" f := finder(n);
    #if mode == "prepared-rfind" r := finder_reverse(n);

    // Like the other engines, discard the first full pass.
    for pass: 1..2 {
        checksum := 0;
        start := now_ns();
        for i: 1..iterations {
            h := Testing.black_box(s);
            #if mode == "prepared-find" {
                checksum += find(*f, h) + 1;
            } else #if mode == "prepared-rfind" {
                checksum += rfind(*r, h) + 1;
            } else #if mode == "records" {
                checksum += record_prefixes(h) + 1;
            } else {
                needle := Testing.black_box(n);
                #if mode == "find" checksum += find(h, needle) + 1;
                #if mode == "rfind" checksum += rfind(h, needle) + 1;
                #if mode == "count" checksum += count_matches(h, needle) + 1;
                #if mode == "rcount" checksum += count_reverse(h, needle) + 1;
                #if mode == "find-set" checksum += find_byteset(h, needle) + 1;
                #if mode == "rfind-set" checksum += rfind_byteset(h, needle) + 1;
                #if mode == "find-not-set" checksum += find_not_byteset(h, needle) + 1;
                #if mode == "rfind-not-set" checksum += rfind_not_byteset(h, needle) + 1;
            }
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
    if mode == "find" measure(h, n, iterations, "find");
    else if mode == "rfind" measure(h, n, iterations, "rfind");
    else if mode == "prepared-find" measure(h, n, iterations, "prepared-find");
    else if mode == "prepared-rfind" measure(h, n, iterations, "prepared-rfind");
    else if mode == "count" measure(h, n, iterations, "count");
    else if mode == "rcount" measure(h, n, iterations, "rcount");
    else if mode == "records" measure(h, n, iterations, "records");
    else if mode == "find-set" measure(h, n, iterations, "find-set");
    else if mode == "rfind-set" measure(h, n, iterations, "rfind-set");
    else {
        #if !#exists(STOCK) {
            if mode == "find-not-set" measure(h, n, iterations, "find-not-set");
            else if mode == "rfind-not-set" measure(h, n, iterations, "rfind-not-set");
            else assert(false, "unknown mode");
        } else assert(false, "stock Byte_Search has no inverted byte set operation");
    }
}
