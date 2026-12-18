// The unmodified Jacket module, called with the same arguments as bstr.
// Keep this adapter independent of the implementation being compared.
Stock :: #import "Extensions/Byte_Search";

Finder :: Stock.Finder;
FinderReverse :: Stock.Finder;
finder :: Stock.make_finder;
finder_reverse :: Stock.make_finder;
find :: Stock.find;
rfind :: Stock.find_last;
find_byte :: Stock.find;
rfind_byte :: Stock.find_last;

find_byteset :: inline (s: string, set: string) -> int {
    return Stock.find_any(s, cast([] u8) set);
}

rfind_byteset :: inline (s: string, set: string) -> int {
    return Stock.find_last_any(s, cast([] u8) set);
}

memchr :: inline (a: u8, h: string) -> int {
    return Stock.find(h, a);
}

memrchr :: inline (a: u8, h: string) -> int {
    return Stock.find_last(h, a);
}

memchr2 :: inline (a: u8, b: u8, h: string) -> int {
    return Stock.find_any(h, .[a, b]);
}

memrchr2 :: inline (a: u8, b: u8, h: string) -> int {
    return Stock.find_last_any(h, .[a, b]);
}

memchr3 :: inline (a: u8, b: u8, c: u8, h: string) -> int {
    return Stock.find_any(h, .[a, b, c]);
}

memrchr3 :: inline (a: u8, b: u8, c: u8, h: string) -> int {
    return Stock.find_last_any(h, .[a, b, c]);
}
