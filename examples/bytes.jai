#import "Basic";
#import "bstr";

main :: () {
    data := "name=Jai\xFF\r\ncount=42\n";
    for line: lines(data) {
        key, value, found := split_once_str(line, "=");
        if !found continue;

        clean := to_str_lossy(value);
        defer free(clean);
        print("%: %\n", key, clean);
    }

    joined := replace("a\0b\0c", "\0", " / ");
    defer free(joined);
    print("%\n", joined);
}
