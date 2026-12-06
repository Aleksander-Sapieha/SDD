# NASMSDD library API

`sdd.asm` is an x86-64 NASM library for Linux. Include it in a NASM source file
and link the resulting object directly; it uses Linux syscalls and does not
require libc:

```nasm
bits 64
default rel
%include "sdd.asm"

section .bss
alignb 8
document: resb SDD_DOC_SIZE
```

Assemble and link without a C runtime:

```sh
nasm -f elf64 -I NASMSDD/ app.asm -o app.o
ld app.o -o app
```

All functions use the System V AMD64 calling convention. `sdd_parse`,
`sdd_read`, and `sdd_write` return `0` on success and `1` on failure.
`sdd_destroy` returns no value.

| Function | Arguments |
|---|---|
| `sdd_parse` | `rdi=source`, `rsi=byte length`, `rdx=SDDDocument *` |
| `sdd_read` | `rdi=NUL-terminated path`, `rsi=SDDDocument *` |
| `sdd_write` | `rdi=NUL-terminated path`, `rsi=const SDDDocument *` |
| `sdd_destroy` | `rdi=SDDDocument *` |

File operations require a `.sdd` extension, case-insensitive. `sdd_write`
serializes the value tree in canonical SDD 1.0 syntax. The reader accepts files
up to 16 MiB minus one byte. Initialize the document structure to zero before
calling `sdd_parse` or `sdd_read`; destroy it before reusing it.

## Tree layout

The `%define` constants in `sdd.asm` describe the public layouts. A document
contains a root object pointer at `SDD_DOC_ROOT`; each node is `SDD_NODE_SIZE`
bytes. Object keys and array/object children form singly-linked lists using
`SDD_NODE_NEXT`, with `SDD_NODE_FIRST` and `SDD_NODE_LAST` on containers.

Node types are `SDD_STRING`, `SDD_INTEGER`, `SDD_DECIMAL`, `SDD_BOOLEAN`,
`SDD_NULL`, `SDD_ARRAY`, and `SDD_OBJECT`. `SDD_NODE_VALUE` stores an `int64`
for integer and boolean values, and a pointer for strings and decimals.
`SDD_NODE_LENGTH` is the byte length for strings and decimals. String values
are decoded; decimal text is preserved exactly. Object-child nodes also carry
their key pointer and byte length in `SDD_NODE_KEY` and
`SDD_NODE_KEY_LENGTH`.

All tree and string storage belongs to the document. Call `sdd_destroy` once
the document is no longer needed. Library operations use shared internal state
and are not reentrant.
