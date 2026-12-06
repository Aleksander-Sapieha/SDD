bits 64
default rel

global main
extern fopen, fclose, fseek, ftell, fread, ferror, malloc, realloc, free
extern strndup, strcmp, strcasecmp, strlen, strtoll, memchr, __errno_location
extern open_memstream, fwrite, fputc, fflush, dprintf, snprintf

%define EOF_T 0
%define NL 1
%define IDENT 2
%define STR 3
%define INT 4
%define DEC 5
%define SDD 6
%define IS 7
%define CONTAINS 8
%define END 9
%define TYPE 10
%define STRING_T 11
%define INTEGER_T 12
%define DECIMAL_T 13
%define BOOLEAN_T 14
%define NULL_T 15
%define ARRAY_T 16
%define BOOL 17
%define TOKSIZE 32

; All functions use an aligned frame. These macros centralize the ABI and
; parser's error propagation rather than relying on C implementation code.
%macro frame 1
    push rbp
    mov rbp, rsp
    sub rsp, %1
%endmacro
%macro done 0
    leave
    ret
%endmacro
%macro current 0
    mov rax, [rel index_]
    shl rax, 5
    add rax, [rel tokens]
%endmacro
%macro expect 1
    mov edi, %1
    call require
    test eax, eax
    jz .fail
%endmacro
%macro text 1
    lea rdi, [rel %1]
    call emit
%endmacro
%macro char 1
    mov edi, %1
    call emit_char
%endmacro

section .rodata
usage: db 'Usage: sdd-nasm <file.sdd>',10,0
ext: db '.sdd',0
mode: db 'rb',0
fmt_error: db '%s',10,0
fmt_open: db 'Could not open file: %s',10,0
fmt_loc: db '%s at %d:%d',10,0
fmt_expected: db 'Expected %s, got %s at %d:%d',10,0
fmt_version: db 'Unsupported SDD version: %s',10,0
fmt_dup: db 'Duplicate key: %s at %d:%d',10,0
fmt_unexpected: db "Unexpected character '%c' at %d:%d",10,0
fmt_int: db '%lld',0
msg_ext: db 'Please use a .sdd file extension',0
msg_read: db 'Could not read file',0
msg_write: db 'Could not write output',0
msg_mem: db 'Out of memory',0
msg_bom: db 'UTF-8 BOM is not permitted',0
msg_nul: db 'Embedded NUL byte is not permitted',0
msg_decimal: db 'Invalid decimal',0
msg_multi: db 'Multiline strings are forbidden',0
msg_escape: db 'Invalid escape sequence',0
msg_unterm_escape: db 'Unterminated escape',0
msg_unterm: db 'Unterminated string',0
msg_type: db 'Unknown or unsupported type',0
msg_integer: db 'Invalid integer value',0
msg_nest: db 'Nesting limit exceeded',0
msg_object_end: db "Expected 'end'",0
msg_array_end: db "Expected 'end' to close array",0
msg_root_end: db "Unexpected 'end'",0
msg_is: db "Expected 'is' or 'contains'",0
msg_array_sep: db "Expected a new line or 'end' after array item",0
header: db 'SDD 1.0',10,0
version: db '1.0',0
out_is: db ' is ',0
out_contains: db ' contains',10,0
out_contains_item: db 'contains',10,0
out_array: db 'array',10,0
out_end: db 'end',0
out_string: db 'string ',0
escaped_tab: db 92,'t',0
out_integer: db 'integer ',0
out_decimal: db 'decimal ',0
out_boolean: db 'boolean ',0
out_null: db 'null',0
kw_sdd: db 'SDD',0
kw_is: db 'is',0
kw_contains: db 'contains',0
kw_end: db 'end',0
kw_type: db 'type',0
kw_string: db 'string',0
kw_integer: db 'integer',0
kw_decimal: db 'decimal',0
kw_boolean: db 'boolean',0
kw_null: db 'null',0
kw_array: db 'array',0
kw_true: db 'true',0
kw_false: db 'false',0
keyword_types: dd SDD,IS,CONTAINS,END,TYPE,STRING_T,INTEGER_T,DECIMAL_T,BOOLEAN_T,NULL_T,ARRAY_T,BOOL,BOOL
n_eof: db 'EOF',0
n_nl: db 'NEWLINE',0
n_ident: db 'IDENTIFIER',0
n_str: db 'STRING',0
n_int: db 'INTEGER',0
n_dec: db 'DECIMAL',0
n_sdd: db 'SDD',0
n_is: db 'IS',0
n_contains: db 'CONTAINS',0
n_end: db 'END',0
n_type: db 'TYPE',0
n_string_t: db 'STRING_TYPE',0
n_integer_t: db 'INTEGER_TYPE',0
n_decimal_t: db 'DECIMAL_TYPE',0
n_boolean_t: db 'BOOLEAN_TYPE',0
n_null_t: db 'NULL_TYPE',0
n_array_t: db 'ARRAY_TYPE',0
n_bool: db 'BOOLEAN',0

section .data.rel.ro
keywords: dq kw_sdd,kw_is,kw_contains,kw_end,kw_type,kw_string,kw_integer,kw_decimal,kw_boolean,kw_null,kw_array,kw_true,kw_false
names: dq n_eof,n_nl,n_ident,n_str,n_int,n_dec,n_sdd,n_is,n_contains,n_end,n_type,n_string_t,n_integer_t,n_decimal_t,n_boolean_t,n_null_t,n_array_t,n_bool

section .bss
source: resq 1
pos: resq 1
line_: resd 1
column_: resd 1
start: resq 1
start_line: resd 1
start_col: resd 1
tokens: resq 1
count: resq 1
capacity: resq 1
index_: resq 1
output: resq 1
out_buf: resq 1
out_size: resq 1
failed: resd 1
depth: resd 1

section .text
; Report a non-positional fatal error.
fatal:
    frame 16
    mov rdx, rdi
    lea rsi, [rel fmt_error]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov dword [rel failed], 1
    done

; Diagnostic at the current token.
parse_error:
    frame 16
    mov rsi, rdi
    current
    mov edx, [rax+16]
    mov ecx, [rax+20]
    lea rdi, [rel fmt_loc]
    mov r8d, ecx
    mov ecx, edx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov dword [rel failed], 1
    done

; Diagnostic at the current lexer position (rdi message).
lex_error:
    frame 16
    mov rdx, rdi
    mov ecx, [rel line_]
    mov r8d, [rel column_]
    lea rsi, [rel fmt_loc]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov dword [rel failed], 1
    done

; advance one source byte, accounting for LF as CSDD does.
advance:
    mov rax, [rel source]
    mov rcx, [rel pos]
    movzx edx, byte [rax+rcx]
    inc rcx
    mov [rel pos], rcx
    cmp dl, 10
    jne .column
    inc dword [rel line_]
    mov dword [rel column_], 1
    ret
.column:
    inc dword [rel column_]
    ret

; Add token of type edi, spanning start..pos. Strings retain their original
; escaped spelling; the lexer has validated that it is already canonical.
add_token:
    frame 32
    mov [rbp-4], edi
    mov rax, [rel count]
    cmp rax, [rel capacity]
    jb .space
    mov rsi, [rel capacity]
    test rsi, rsi
    jnz .grow
    mov esi, 16
    jmp .allocate
.grow:
    cmp rsi, 0x7ffffff
    jae .memory
    shl rsi, 1
.allocate:
    mov [rbp-16], rsi
    shl rsi, 5
    mov rdi, [rel tokens]
    call realloc wrt ..plt
    test rax, rax
    jz .memory
    mov [rel tokens], rax
    mov rax, [rbp-16]
    mov [rel capacity], rax
.space:
    mov rdi, [rel source]
    add rdi, [rel start]
    mov rsi, [rel pos]
    sub rsi, [rel start]
    call strndup wrt ..plt
    test rax, rax
    jz .memory
    mov [rbp-24], rax
    mov rax, [rel count]
    shl rax, 5
    add rax, [rel tokens]
    mov edx, [rbp-4]
    mov [rax], edx
    mov rdx, [rbp-24]
    mov [rax+8], rdx
    mov edx, [rel start_line]
    mov [rax+16], edx
    mov edx, [rel start_col]
    mov [rax+20], edx
    inc qword [rel count]
    mov eax, 1
    done
.memory:
    lea rdi, [rel msg_mem]
    call fatal
    xor eax, eax
    done

; Convert the most recently added identifier to a keyword, if applicable.
keyword:
    frame 16
    mov dword [rbp-4], 0
.loop:
    mov eax, [rbp-4]
    cmp eax, 13
    jae .end
    lea rcx, [rel keywords]
    mov rsi, [rcx+rax*8]
    mov rax, [rel count]
    dec rax
    shl rax, 5
    add rax, [rel tokens]
    mov rdi, [rax+8]
    call strcmp wrt ..plt
    test eax, eax
    jz .found
    inc dword [rbp-4]
    jmp .loop
.found:
    mov eax, [rbp-4]
    lea rcx, [rel keyword_types]
    mov edx, [rcx+rax*4]
    mov rax, [rel count]
    dec rax
    shl rax, 5
    add rax, [rel tokens]
    mov [rax], edx
.end:
    done

; Lexer tokenizes the complete input before parsing, so even late lexical
; errors cannot produce partial output.
lex:
    frame 32
    mov rax, [rel source]
    cmp byte [rax], 0xef
    jne .loop
    cmp byte [rax+1], 0xbb
    jne .loop
    cmp byte [rax+2], 0xbf
    jne .loop
    lea rdi, [rel msg_bom]
    call fatal
    jmp .fail
.loop:
    mov rax, [rel pos]
    mov [rel start], rax
    mov ecx, [rel line_]
    mov [rel start_line], ecx
    mov ecx, [rel column_]
    mov [rel start_col], ecx
    mov rdx, [rel source]
    movzx eax, byte [rdx+rax]
    test al, al
    jz .eof
    cmp al, ' '
    je .skip
    cmp al, 9
    je .skip
    cmp al, 10
    je .newline
    cmp al, 13
    je .newline
    cmp al, '#'
    je .comment
    cmp al, '"'
    je .string
    cmp al, '-'
    je .number
    cmp al, '0'
    jb .identifier_check
    cmp al, '9'
    jbe .number
.identifier_check:
    cmp al, '_'
    je .identifier
    cmp al, 'A'
    jb .unexpected
    cmp al, 'Z'
    jbe .identifier
    cmp al, 'a'
    jb .unexpected
    cmp al, 'z'
    jbe .identifier
.unexpected:
    movzx edx, al
    mov ecx, [rel line_]
    mov r8d, [rel column_]
    lea rsi, [rel fmt_unexpected]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov dword [rel failed], 1
    jmp .fail
.skip:
    call advance
    jmp .loop
.newline:
    mov [rbp-4], al
    call advance
    cmp byte [rbp-4], 13
    jne .newline_add
    mov rax, [rel source]
    add rax, [rel pos]
    cmp byte [rax], 10
    jne .newline_add
    call advance
.newline_add:
    mov edi, NL
    call add_token
    test eax, eax
    jz .fail
    jmp .loop
.comment:
    call advance
    mov rax, [rel source]
    add rax, [rel pos]
    cmp byte [rax], 0
    je .loop
    cmp byte [rax], 10
    je .loop
    cmp byte [rax], 13
    jne .comment
    jmp .loop
.string:
    call advance
.string_loop:
    mov rax, [rel source]
    add rax, [rel pos]
    movzx eax, byte [rax]
    test al, al
    jz .unterminated
    cmp al, 10
    je .multiline
    cmp al, 13
    je .multiline
    cmp al, '"'
    je .string_done
    cmp al, 92
    jne .string_advance
    call advance
    mov rax, [rel source]
    add rax, [rel pos]
    movzx eax, byte [rax]
    test al, al
    jz .unterminated_escape
    cmp al, '"'
    je .string_advance
    cmp al, 92
    je .string_advance
    cmp al, 'n'
    je .string_advance
    cmp al, 't'
    je .string_advance
    lea rdi, [rel msg_escape]
    call lex_error
    jmp .fail
.string_advance:
    call advance
    jmp .string_loop
.string_done:
    call advance
    mov edi, STR
    call add_token
    test eax, eax
    jz .fail
    jmp .loop
.unterminated_escape:
    lea rdi, [rel msg_unterm_escape]
    call lex_error
    jmp .fail
.unterminated:
    lea rdi, [rel msg_unterm]
    jmp .string_start_error
.multiline:
    lea rdi, [rel msg_multi]
.string_start_error:
    mov eax, [rel start_line]
    mov [rel line_], eax
    mov eax, [rel start_col]
    mov [rel column_], eax
    call lex_error
    jmp .fail
.number:
    cmp al, '-'
    jne .digits
    call advance
.digits:
    mov rax, [rel source]
    add rax, [rel pos]
    movzx eax, byte [rax]
    cmp al, '0'
    jb .number_end
    cmp al, '9'
    ja .number_end
    call advance
    jmp .digits
.number_end:
    cmp al, '.'
    je .fraction
    mov edi, INT
    call add_token
    test eax, eax
    jz .fail
    jmp .loop
.fraction:
    call advance
    mov rax, [rel source]
    add rax, [rel pos]
    movzx eax, byte [rax]
    cmp al, '0'
    jb .invalid_decimal
    cmp al, '9'
    ja .invalid_decimal
.fraction_loop:
    call advance
    mov rax, [rel source]
    add rax, [rel pos]
    movzx eax, byte [rax]
    cmp al, '0'
    jb .fraction_end
    cmp al, '9'
    jbe .fraction_loop
.fraction_end:
    mov edi, DEC
    call add_token
    test eax, eax
    jz .fail
    jmp .loop
.invalid_decimal:
    lea rdi, [rel msg_decimal]
    jmp .string_start_error
.identifier:
    call advance
    mov rax, [rel source]
    add rax, [rel pos]
    movzx eax, byte [rax]
    cmp al, '_'
    je .identifier
    cmp al, '0'
    jb .identifier_end
    cmp al, '9'
    jbe .identifier
    cmp al, 'A'
    jb .identifier_end
    cmp al, 'Z'
    jbe .identifier
    cmp al, 'a'
    jb .identifier_end
    cmp al, 'z'
    jbe .identifier
.identifier_end:
    mov edi, IDENT
    call add_token
    test eax, eax
    jz .fail
    call keyword
    jmp .loop
.eof:
    mov edi, EOF_T
    call add_token
    done
.fail:
    xor eax, eax
    done

require:
    frame 16
    mov [rbp-4], edi
    current
    cmp [rax], edi
    jne .error
    inc qword [rel index_]
    mov eax, 1
    done
.error:
    lea rcx, [rel names]
    mov edx, [rbp-4]
    mov rdx, [rcx+rdx*8]
    mov esi, [rax]
    mov rcx, [rcx+rsi*8]
    mov r8d, [rax+16]
    mov r9d, [rax+20]
    lea rsi, [rel fmt_expected]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov dword [rel failed], 1
    xor eax, eax
    done

skip_newlines:
    current
    cmp dword [rax], NL
    jne .end
    inc qword [rel index_]
    jmp skip_newlines
.end:
    ret

emit:
    cmp qword [rel output], 0
    je .disabled
    frame 16
    mov [rbp-8], rdi
    call strlen wrt ..plt
    mov rdx, rax
    mov rdi, [rbp-8]
    mov esi, 1
    mov rcx, [rel output]
    call fwrite wrt ..plt
    done
.disabled:
    ret
emit_char:
    cmp qword [rel output], 0
    je .disabled
    frame 0
    mov rsi, [rel output]
    call fputc wrt ..plt
    done
.disabled:
    ret
emit_string:
    cmp qword [rel output], 0
    je .disabled
    frame 16
    mov [rbp-8], rdi
.loop:
    mov rax, [rbp-8]
    movzx edi, byte [rax]
    test edi, edi
    jz .end
    cmp edi, 9
    jne .character
    text escaped_tab
    jmp .next
.character:
    call emit_char
.next:
    inc qword [rbp-8]
    jmp .loop
.end:
    done
.disabled:
    ret
indent:
    cmp qword [rel output], 0
    je .disabled
    frame 16
    mov [rbp-4], edi
.loop:
    cmp dword [rbp-4], 0
    jle .end
    char ' '
    dec dword [rbp-4]
    jmp .loop
.end:
    done
.disabled:
    ret

; object(nested, indentation). Each object has its own linked list of keys;
; nodes point into the token array, whose strings live until program exit.
object:
    frame 48
    mov [rbp-4], edi
    mov [rbp-8], esi
    mov qword [rbp-16], 0
    inc dword [rel depth]
    cmp dword [rel depth], 512
    ja .too_deep
.loop:
    call skip_newlines
    current
    cmp dword [rax], EOF_T
    je .eof
    cmp dword [rax], END
    je .end_token
    expect IDENT
    current
    sub rax, TOKSIZE
    mov rax, [rax+8]
    mov [rbp-24], rax
    mov rax, [rbp-16]
.duplicate_loop:
    test rax, rax
    jz .add_key
    mov [rbp-32], rax
    mov rdi, [rax+8]
    mov rsi, [rbp-24]
    call strcmp wrt ..plt
    test eax, eax
    jz .duplicate
    mov rax, [rbp-32]
    mov rax, [rax]
    jmp .duplicate_loop
.add_key:
    mov edi, 16
    call malloc wrt ..plt
    test rax, rax
    jz .memory
    mov rdx, [rbp-16]
    mov [rax], rdx
    mov rdx, [rbp-24]
    mov [rax+8], rdx
    mov [rbp-16], rax
    call skip_newlines
    current
    cmp dword [rax], CONTAINS
    je .contains
    cmp dword [rax], IS
    jne .expected_is
    inc qword [rel index_]
    mov edi, [rbp-8]
    call indent
    mov rdi, [rbp-24]
    call emit
    text out_is
    xor edi, edi
    call value
    cmp dword [rel failed], 0
    jne .fail
    char 10
    jmp .loop
.contains:
    inc qword [rel index_]
    mov edi, [rbp-8]
    call indent
    mov rdi, [rbp-24]
    call emit
    text out_contains
    mov edi, 1
    mov esi, [rbp-8]
    add esi, 4
    call object
    cmp dword [rel failed], 0
    jne .fail
    mov edi, [rbp-8]
    call indent
    text out_end
    char 10
    jmp .loop
.eof:
    cmp dword [rbp-4], 0
    je .finish
    lea rdi, [rel msg_object_end]
    call parse_error
    jmp .fail
.end_token:
    cmp dword [rbp-4], 0
    je .root_end
    inc qword [rel index_]
    jmp .finish
.root_end:
    lea rdi, [rel msg_root_end]
    call parse_error
    jmp .fail
.expected_is:
    lea rdi, [rel msg_is]
    call parse_error
    jmp .fail
.duplicate:
    current
    mov r8d, [rax+20]
    mov ecx, [rax+16]
    mov rdx, [rbp-24]
    lea rsi, [rel fmt_dup]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov dword [rel failed], 1
    jmp .fail
.too_deep:
    lea rdi, [rel msg_nest]
    call parse_error
    jmp .fail
.memory:
    lea rdi, [rel msg_mem]
    call fatal
.fail:
.finish:
    mov rax, [rbp-16]
.free_loop:
    test rax, rax
    jz .return
    mov rdx, [rax]
    mov [rbp-32], rdx
    mov rdi, rax
    call free wrt ..plt
    mov rax, [rbp-32]
    jmp .free_loop
.return:
    dec dword [rel depth]
    done

; value(indentation): consume a type token and emit it. In array contexts
; indentation follows the original serializer, including its extra indent.
value:
    frame 64
    mov [rbp-4], edi
    current
    mov eax, [rax]
    mov [rbp-8], eax
    cmp eax, EOF_T
    je .unknown
    inc qword [rel index_]
    cmp eax, ARRAY_T
    je .array
    cmp eax, STRING_T
    je .string
    cmp eax, INTEGER_T
    je .integer
    cmp eax, DECIMAL_T
    je .decimal
    cmp eax, BOOLEAN_T
    je .boolean
    cmp eax, NULL_T
    je .null
.unknown:
    lea rdi, [rel msg_type]
    call parse_error
    jmp .fail
.string:
    expect STR
    mov edi, [rbp-4]
    call indent
    text out_string
    current
    mov rdi, [rax-TOKSIZE+8]
    call emit_string
    jmp .end
.integer:
    expect INT
    call __errno_location wrt ..plt
    mov dword [rax], 0
    current
    mov rdi, [rax-TOKSIZE+8]
    lea rsi, [rbp-24]
    mov edx, 10
    call strtoll wrt ..plt
    mov [rbp-32], rax
    call __errno_location wrt ..plt
    cmp dword [rax], 34
    je .invalid_int
    mov rax, [rbp-24]
    cmp byte [rax], 0
    jne .invalid_int
    cmp qword [rel output], 0
    je .end
    lea rdi, [rbp-64]
    mov esi, 32
    lea rdx, [rel fmt_int]
    mov rcx, [rbp-32]
    xor eax, eax
    call snprintf wrt ..plt
    mov edi, [rbp-4]
    call indent
    text out_integer
    lea rdi, [rbp-64]
    call emit
    jmp .end
.invalid_int:
    lea rdi, [rel msg_integer]
    call parse_error
    jmp .fail
.decimal:
    expect DEC
    mov edi, [rbp-4]
    call indent
    text out_decimal
    current
    mov rdi, [rax-TOKSIZE+8]
    call emit
    jmp .end
.boolean:
    expect BOOL
    mov edi, [rbp-4]
    call indent
    text out_boolean
    current
    mov rdi, [rax-TOKSIZE+8]
    call emit
    jmp .end
.null:
    mov edi, [rbp-4]
    call indent
    text out_null
    jmp .end
.array:
    mov edi, [rbp-4]
    call indent
    text out_array
    inc dword [rel depth]
    cmp dword [rel depth], 512
    ja .deep
    call skip_newlines
.array_loop:
    current
    cmp dword [rax], END
    je .array_end
    cmp dword [rax], EOF_T
    je .array_eof
    mov edi, [rbp-4]
    add edi, 4
    call indent
    current
    cmp dword [rax], CONTAINS
    jne .array_value
    inc qword [rel index_]
    mov edi, [rbp-4]
    add edi, 4
    call indent
    text out_contains_item
    mov edi, 1
    mov esi, [rbp-4]
    add esi, 8
    call object
    cmp dword [rel failed], 0
    jne .array_fail
    mov edi, [rbp-4]
    add edi, 4
    call indent
    text out_end
    jmp .array_item_end
.array_value:
    mov edi, [rbp-4]
    add edi, 4
    call value
    cmp dword [rel failed], 0
    jne .array_fail
.array_item_end:
    char 10
    current
    cmp dword [rax], NL
    je .array_next
    cmp dword [rax], END
    je .array_next
    lea rdi, [rel msg_array_sep]
    call parse_error
    jmp .array_fail
.array_next:
    call skip_newlines
    jmp .array_loop
.array_eof:
    lea rdi, [rel msg_array_end]
    call parse_error
    jmp .array_fail
.deep:
    lea rdi, [rel msg_nest]
    call parse_error
.array_fail:
    dec dword [rel depth]
    jmp .fail
.array_end:
    inc qword [rel index_]
    dec dword [rel depth]
    mov edi, [rbp-4]
    call indent
    text out_end
.end:
.fail:
    done

main:
    frame 80
    cmp edi, 2
    jne .usage
    mov rax, [rsi+8]
    mov [rbp-8], rax
    mov rdi, rax
    call strlen wrt ..plt
    cmp rax, 4
    jb .bad_ext
    mov rdi, [rbp-8]
    lea rdi, [rdi+rax-4]
    lea rsi, [rel ext]
    call strcasecmp wrt ..plt
    test eax, eax
    jnz .bad_ext
    mov rdi, [rbp-8]
    lea rsi, [rel mode]
    call fopen wrt ..plt
    test rax, rax
    jz .open_error
    mov [rbp-16], rax
    mov rdi, rax
    xor esi, esi
    mov edx, 2
    call fseek wrt ..plt
    test eax, eax
    jnz .read_error
    mov rdi, [rbp-16]
    call ftell wrt ..plt
    test rax, rax
    js .read_error
    mov [rbp-24], rax
    mov rdi, [rbp-16]
    xor esi, esi
    xor edx, edx
    call fseek wrt ..plt
    test eax, eax
    jnz .read_error
    mov rdi, [rbp-24]
    inc rdi
    jz .read_memory
    call malloc wrt ..plt
    test rax, rax
    jz .read_memory
    mov [rel source], rax
    mov rdi, rax
    mov esi, 1
    mov rdx, [rbp-24]
    mov rcx, [rbp-16]
    call fread wrt ..plt
    cmp rax, [rbp-24]
    jne .read_error
    mov rdi, [rbp-16]
    call ferror wrt ..plt
    test eax, eax
    jnz .read_error
    mov rax, [rel source]
    mov rdx, [rbp-24]
    mov byte [rax+rdx], 0
    mov rdi, [rbp-16]
    call fclose wrt ..plt
    ; The lexer uses a terminating NUL, so reject NULs in the file itself
    ; before tokenizing; otherwise a suffix could escape validation.
    mov rdi, [rel source]
    xor esi, esi
    mov rdx, [rbp-24]
    call memchr wrt ..plt
    test rax, rax
    jnz .embedded_nul
    mov dword [rel line_], 1
    mov dword [rel column_], 1
    call lex
    test eax, eax
    jz .cleanup_error
    ; Validate the entire token stream before allocating or producing output.
    ; A null output stream makes all emission and indentation calls no-ops.
    call skip_newlines
    expect SDD
    expect DEC
    current
    mov rdi, [rax-TOKSIZE+8]
    lea rsi, [rel version]
    call strcmp wrt ..plt
    test eax, eax
    jnz .version_error
    xor edi, edi
    xor esi, esi
    call object
    cmp dword [rel failed], 0
    jne .close_error
    expect EOF_T
    mov qword [rel index_], 0
    lea rdi, [rel out_buf]
    lea rsi, [rel out_size]
    call open_memstream wrt ..plt
    test rax, rax
    jz .memory
    mov [rel output], rax
    call skip_newlines
    expect SDD
    expect DEC
    text header
    xor edi, edi
    xor esi, esi
    call object
    cmp dword [rel failed], 0
    jne .close_error
    expect EOF_T
    mov rdi, [rel output]
    call ferror wrt ..plt
    test eax, eax
    jnz .serialization_error
    mov rdi, [rel output]
    call fclose wrt ..plt
    mov qword [rel output], 0
    test eax, eax
    jnz .memory
    mov rdi, [rel out_buf]
    mov esi, 1
    mov rdx, [rel out_size]
    mov rcx, [rel stdout wrt ..got]
    mov rcx, [rcx]
    call fwrite wrt ..plt
    cmp rax, [rel out_size]
    jne .write_error
    mov rax, [rel stdout wrt ..got]
    mov rdi, [rax]
    call fflush wrt ..plt
    test eax, eax
    jnz .write_error
    mov dword [rbp-28], 0
    jmp .cleanup
.usage:
    lea rdi, [rel usage]
    ; usage already includes a newline
    lea rsi, [rel usage]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov eax, 2
    done
.bad_ext:
    lea rdi, [rel msg_ext]
    call fatal
    jmp .cleanup_error
.embedded_nul:
    lea rdi, [rel msg_nul]
    call fatal
    jmp .cleanup_error
.open_error:
    mov rdx, [rbp-8]
    lea rsi, [rel fmt_open]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    jmp .cleanup_error
.read_memory:
    lea rdi, [rel msg_mem]
    call fatal
    jmp .read_close
.read_error:
    lea rdi, [rel msg_read]
    call fatal
.read_close:
    mov rdi, [rbp-16]
    call fclose wrt ..plt
    jmp .cleanup_error
.version_error:
    current
    mov rdx, [rax-TOKSIZE+8]
    lea rsi, [rel fmt_version]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    jmp .close_error
.serialization_error:
    lea rdi, [rel msg_mem]
    call fatal
    jmp .close_error
.fail:
.close_error:
    mov rdi, [rel output]
    test rdi, rdi
    jz .cleanup_error
    call fclose wrt ..plt
    mov qword [rel output], 0
    jmp .cleanup_error
.write_error:
    lea rdi, [rel msg_write]
    call fatal
    jmp .cleanup_error
.memory:
    lea rdi, [rel msg_mem]
    call fatal
.cleanup_error:
    mov dword [rbp-28], 1
.cleanup:
    mov qword [rbp-40], 0
.free_tokens:
    mov rax, [rbp-40]
    cmp rax, [rel count]
    jae .free_rest
    shl rax, 5
    add rax, [rel tokens]
    mov rdi, [rax+8]
    call free wrt ..plt
    inc qword [rbp-40]
    jmp .free_tokens
.free_rest:
    mov rdi, [rel tokens]
    call free wrt ..plt
    mov rdi, [rel source]
    call free wrt ..plt
    mov rdi, [rel out_buf]
    call free wrt ..plt
    mov eax, [rbp-28]
    done

extern stdout
section .note.GNU-stack noalloc noexec nowrite progbits
