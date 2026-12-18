// Blocking, buffered file I/O. Use [BufferedReader] to read lines or byte chunks, and
// [BufferedWriter] to write bytes, strings, or LF-terminated lines. Check [writer_close]
// to catch errors from the final flush.
// [read_line] and [read_bytes] share a cursor, so either can resume where the other stopped.
//
// Count the lines in this source file, including empty lines:
//
// ```jai
// opened, reader := reader_open(#file);
// assert(opened);
// defer reader_free(*reader);
// count := 0;
// while true {
//     ok, has_line, _ := read_line(*reader);
//     assert(ok);
//     if !has_line break;
//     count += 1;
// }
// assert(count > 0);
// ```

#import "Basic";

#load "reader.jai";
#load "writer.jai";

// Print `Hi ` followed by `name` and a newline.
hello :: (name: string) {
    print("Hi %\n", name);
}
