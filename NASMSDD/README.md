# NASMSDD

NASMSDD is an x86-64 NASM Linux command-line consumer for SDD. It uses the
existing CSDD parser and serializer, so SDD documents keep the same syntax and
behavior.

## Build

From the repository root, with NASM and GCC installed:

```sh
nasm -f elf64 NASMSDD/sdd.asm -o /tmp/sdd_nasm.o
gcc -std=c99 -I CSDD CSDD/sdd.c CSDD/sdd_lexer.c CSDD/sdd_parser.c \
    /tmp/sdd_nasm.o -o /tmp/sdd-nasm
```

## Use

Pass an SDD file to parse and print it in canonical SDD form:

```sh
/tmp/sdd-nasm PYSDD/tests/players.sdd
```

The program exits with status `0` on success, `1` when the file cannot be
loaded or parsed, and `2` when invoked without exactly one file argument.
