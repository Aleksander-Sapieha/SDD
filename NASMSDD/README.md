# NASMSDD

NASMSDD is an x86-64 NASM Linux command-line consumer for SDD 1.0. Its
parser and serializer are implemented in NASM using assembly macros; it does
not depend on CSDD. The SDD document syntax remains unchanged.

## Build

From the repository root, with NASM and GCC installed:

```sh
nasm -f elf64 -I NASMSDD/ NASMSDD/sdd.asm -o /tmp/sdd_nasm.o
gcc /tmp/sdd_nasm.o -o /tmp/sdd-nasm
```

## Use

Pass an SDD file to parse and print it in canonical SDD form:

```sh
/tmp/sdd-nasm PYSDD/tests/players.sdd
```

The program exits with status `0` on success, `1` when the file cannot be
loaded or parsed, and `2` when invoked without exactly one file argument.
To limit stack usage, nesting is limited to 512 containers including the root
object.
