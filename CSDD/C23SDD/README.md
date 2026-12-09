# C23SDD

C23SDD is the C23 implementation of the SDD 1.0 parser and serializer. Include
`sdd.h` to use its API; it exposes the `Value`, `SDDDocument`, and `SDDError`
types as well as file and string operations.

## Build

Compile the three C source files with a C23 compiler:

```sh
gcc -std=c23 -I C23SDD app.c \
    C23SDD/sdd.c C23SDD/sdd_lexer.c C23SDD/sdd_parser.c -o app
```

## Usage

The string APIs parse and serialize SDD data in memory:

```c
#include "sdd.h"

#include <stdio.h>
#include <stdlib.h>

int main(int argc, char* argv[]) {
    const char *source =
        "SDD 1.0\n"
        "name is string \"Source\"\n"
        "active is boolean true\n";
    SDDDocument document = {0};
    SDDError error = {0};

    if (!sdd_loads(source, &document, &error)) {
        fprintf(stderr, "%s\n", error.message);
        return 1;
    }

    char *serialized = NULL;
    if (!sdd_dumps(&document.values, &serialized, &error)) {
        fprintf(stderr, "%s\n", error.message);
        sdd_document_destroy(&document);
        return 1;
    }

    puts(serialized);
    free(serialized);
    sdd_document_destroy(&document);
    return 0;
}
```

Use `sdd_load` and `sdd_dump` to read from and write to files. File paths must
end in `.sdd` (case-insensitive). Parsed documents must be released with
`sdd_document_destroy`; the buffer returned by `sdd_dumps` is caller-owned and
must be released with `free`. Operations return nonzero on success and report
failures in `SDDError.type` and `SDDError.message`.

## Values

`Value` supports strings, integers, decimals, booleans, nulls, arrays, and
objects. Use `value_string`, `value_integer`, `value_decimal`,
`value_boolean`, `value_null`, `value_array`, and `value_object` to create
values. Add array items with `array_append` and object entries with
`object_set`; successful additions take ownership of the supplied value.
Release values built this way with `value_destroy`.
