bits 64
default rel

%include "files.asm"

%define SDD_STRING 1
%define SDD_INTEGER 2
%define SDD_DECIMAL 3
%define SDD_BOOLEAN 4
%define SDD_NULL 5
%define SDD_ARRAY 6
%define SDD_OBJECT 7

%define SDD_NODE_TYPE 0
%define SDD_NODE_VALUE 8
%define SDD_NODE_LENGTH 16
%define SDD_NODE_FIRST 24
%define SDD_NODE_LAST 32
%define SDD_NODE_NEXT 40
%define SDD_NODE_KEY 48
%define SDD_NODE_KEY_LENGTH 56
%define SDD_NODE_SIZE 64

%define SDD_DOC_ROOT 0
%define SDD_DOC_ARENA 8
%define SDD_DOC_SOURCE 16
%define SDD_DOC_SOURCE_LENGTH 24
%define SDD_DOC_SIZE 32

%define TK_EOF 0
%define TK_NL 1
%define TK_IDENT 2
%define TK_STRING 3
%define TK_INT 4
%define TK_DEC 5
%define TK_SDD 6
%define TK_IS 7
%define TK_CONTAINS 8
%define TK_END 9
%define TK_STRING_T 10
%define TK_INTEGER_T 11
%define TK_DECIMAL_T 12
%define TK_BOOLEAN_T 13
%define TK_NULL_T 14
%define TK_ARRAY_T 15
%define TK_TRUE 16
%define TK_FALSE 17

global sdd_parse
global sdd_read
global sdd_write
global sdd_destroy

section .bss
align 8
p_source: resq 1
p_length: resq 1
p_pos: resq 1
p_kind: resd 1
p_start: resq 1
p_toklen: resq 1
p_doc: resq 1
p_outdoc: resq 1
p_root: resq 1
p_error: resd 1
p_depth: resd 1
p_tmp: resq 1
p_ser_char: resb 1
p_num_buf: resb 32

section .rodata
kw_sdd: db 'SDD'
kw_is: db 'is'
kw_contains: db 'contains'
kw_end: db 'end'
kw_string: db 'string'
kw_integer: db 'integer'
kw_decimal: db 'decimal'
kw_boolean: db 'boolean'
kw_null: db 'null'
kw_array: db 'array'
kw_true: db 'true'
kw_false: db 'false'
ext_sdd: db '.sdd'
out_header: db 'SDD 1.0', 10
out_contains: db ' contains', 10
out_is: db ' is '
out_array: db 'array', 10
out_end: db 'end', 10
out_string: db 'string "'
out_integer: db 'integer '
out_decimal: db 'decimal '
out_boolean: db 'boolean '
out_null: db 'null'
out_true: db 'true'
out_false: db 'false'
out_contains_item: db 'contains', 10
out_quote: db '"'
out_slash_quote: db '\"'
out_slash: db '\\'
out_escape_newline: db '\n'
out_tab: db '\t'
out_linefeed: db 10
out_spaces: times 64 db ' '

section .text

; A document owns page-sized anonymous mappings. Each mapping starts with
; its link and length, followed by the returned allocation.
alloc:
    push rbx
    push r12
    lea rbx, [rdi+16]
    add rbx, 4095
    and rbx, -4096
    mov eax, 9
    xor edi, edi
    mov rsi, rbx
    mov edx, 3
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    syscall
    test rax, rax
    js .bad
    mov rcx, [p_doc]
    mov rdx, [rcx+SDD_DOC_ARENA]
    mov [rax], rdx
    mov [rax+8], rbx
    mov [rcx+SDD_DOC_ARENA], rax
    add rax, 16
    pop r12
    pop rbx
    ret
.bad:
    xor eax, eax
    pop r12
    pop rbx
    ret

new_node:
    push rdi
    mov edi, SDD_NODE_SIZE
    call alloc
    pop rdi
    test rax, rax
    jz .done
    mov [rax+SDD_NODE_TYPE], edi
.done:
    ret

copy_span:
    ; rdi=source, rsi=length; returns NUL-terminated copy in rax.
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [rsi+1]
    call alloc
    test rax, rax
    jz .fail
    mov rcx, r12
    mov rsi, rbx
    mov rdi, rax
    rep movsb
    mov byte [rdi], 0
    sub rdi, r12
    mov rax, rdi
    jmp .done
.fail:
    xor eax, eax
.done:
    pop r12
    pop rbx
    ret

decode_string:
    ; Decode an SDD string token. rdi=escaped bytes, rsi=length.
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [rsi+1]
    call alloc
    test rax, rax
    jz .fail
    mov r13, rax
    xor r14d, r14d
    xor ecx, ecx
.loop:
    cmp rcx, r12
    jae .done
    mov al, [rbx+rcx]
    inc rcx
    cmp al, 92
    jne .store
    mov al, [rbx+rcx]
    inc rcx
    cmp al, 'n'
    jne .not_n
    mov al, 10
    jmp .store
.not_n:
    cmp al, 't'
    jne .store
    mov al, 9
.store:
    mov [r13+r14], al
    inc r14
    jmp .loop
.done:
    mov byte [r13+r14], 0
    mov [p_tmp], r14
    mov rax, r13
    jmp .return
.fail:
    xor eax, eax
.return:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

parse_int64:
    ; Parse a validated integer token; returns CF=1 on overflow.
    mov r8, rdi
    mov r9, rsi
    xor r10d, r10d
    xor eax, eax
    xor ecx, ecx
    cmp byte [r8], '-'
    jne .digits
    mov r10d, 1
    inc ecx
.digits:
    cmp rcx, r9
    jae .done
    movzx edx, byte [r8+rcx]
    sub edx, '0'
    imul rax, rax, 10
    jo .overflow
    test r10d, r10d
    jnz .negative
    add rax, rdx
    jo .overflow
    jmp .next
.negative:
    sub rax, rdx
    jo .overflow
.next:
    inc rcx
    jmp .digits
.done:
    clc
    ret
.overflow:
    stc
    ret

span_eq:
    ; rdi=literal, rsi=literal length. Compare current token.
    cmp [p_toklen], rsi
    jne .no
    mov rdx, [p_source]
    add rdx, [p_start]
    xor ecx, ecx
.loop:
    cmp rcx, rsi
    jae .yes
    mov al, [rdi+rcx]
    cmp al, [rdx+rcx]
    jne .no
    inc rcx
    jmp .loop
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

lex_next:
    mov rax, [p_pos]
.skip:
    cmp rax, [p_length]
    jae .eof
    mov rdx, [p_source]
    movzx ecx, byte [rdx+rax]
    cmp cl, 0
    je .invalid
    cmp cl, ' '
    je .space
    cmp cl, 9
    je .space
    cmp cl, '#'
    je .comment
    cmp cl, 10
    je .newline
    cmp cl, 13
    je .newline
    mov [p_start], rax
    cmp cl, '"'
    je .string
    cmp cl, '-'
    je .number
    cmp cl, '0'
    jb .identifier
    cmp cl, '9'
    jbe .number
    jmp .identifier
.space:
    inc rax
    jmp .skip
.comment:
    inc rax
.comment_loop:
    cmp rax, [p_length]
    jae .eof
    mov rdx, [p_source]
    movzx ecx, byte [rdx+rax]
    cmp cl, 10
    je .newline
    cmp cl, 13
    je .newline
    inc rax
    jmp .comment_loop
.newline:
    mov rdx, [p_source]
    movzx ecx, byte [rdx+rax]
    inc rax
    cmp cl, 13
    jne .nl_done
    cmp rax, [p_length]
    jae .nl_done
    cmp byte [rdx+rax], 10
    jne .nl_done
    inc rax
.nl_done:
    mov [p_pos], rax
    mov qword [p_start], 0
    mov qword [p_toklen], 0
    mov dword [p_kind], TK_NL
    ret
.string:
    inc rax
    mov r8, rax
.str_loop:
    cmp rax, [p_length]
    jae .invalid
    mov rdx, [p_source]
    movzx ecx, byte [rdx+rax]
    cmp cl, '"'
    je .str_end
    cmp cl, 10
    je .invalid
    cmp cl, 13
    je .invalid
    cmp cl, 92
    jne .str_advance
    inc rax
    cmp rax, [p_length]
    jae .invalid
    movzx ecx, byte [rdx+rax]
    cmp cl, '"'
    je .str_advance
    cmp cl, 92
    je .str_advance
    cmp cl, 'n'
    je .str_advance
    cmp cl, 't'
    jne .invalid
.str_advance:
    inc rax
    jmp .str_loop
.str_end:
    mov [p_pos], rax
    mov [p_start], r8
    sub rax, r8
    mov [p_toklen], rax
    inc qword [p_pos]
    mov dword [p_kind], TK_STRING
    ret
.number:
    mov r8, rax
    cmp cl, '-'
    jne .num_digits
    inc rax
.num_digits:
    mov rdx, [p_source]
    cmp rax, [p_length]
    jae .invalid
    movzx ecx, byte [rdx+rax]
    cmp cl, '0'
    jb .invalid
    cmp cl, '9'
    ja .invalid
.digits:
    cmp rax, [p_length]
    jae .num_kind
    mov rdx, [p_source]
    movzx ecx, byte [rdx+rax]
    cmp cl, '0'
    jb .decimal_point
    cmp cl, '9'
    ja .decimal_point
    inc rax
    jmp .digits
.decimal_point:
    cmp cl, '.'
    jne .num_kind
    inc rax
    mov rdx, [p_source]
    cmp rax, [p_length]
    jae .invalid
    movzx ecx, byte [rdx+rax]
    cmp cl, '0'
    jb .invalid
    cmp cl, '9'
    ja .invalid
.dec_digits:
    inc rax
    cmp rax, [p_length]
    jae .dec_done
    mov rdx, [p_source]
    movzx ecx, byte [rdx+rax]
    cmp cl, '0'
    jb .dec_done
    cmp cl, '9'
    jbe .dec_digits
.dec_done:
    mov dword [p_kind], TK_DEC
    jmp .num_finish
.num_kind:
    mov dword [p_kind], TK_INT
.num_finish:
    mov [p_pos], rax
    mov [p_start], r8
    sub rax, r8
    mov [p_toklen], rax
    ret
.identifier:
    mov r8, rax
.id_loop:
    cmp rax, [p_length]
    jae .id_classify
    mov rdx, [p_source]
    movzx ecx, byte [rdx+rax]
    cmp cl, 'A'
    jb .id_lower
    cmp cl, 'Z'
    jbe .id_advance
.id_lower:
    cmp cl, 'a'
    jb .id_digit
    cmp cl, 'z'
    jbe .id_advance
.id_digit:
    cmp cl, '0'
    jb .id_under
    cmp cl, '9'
    jbe .id_advance
.id_under:
    cmp cl, '_'
    je .id_advance
    cmp cl, 128
    jb .id_classify
.id_advance:
    inc rax
    jmp .id_loop
.id_classify:
    test rax, rax
    jz .invalid
    mov [p_pos], rax
    mov [p_start], r8
    sub rax, r8
    mov [p_toklen], rax
    mov dword [p_kind], TK_IDENT
    lea rdi, [rel kw_sdd]
    mov esi, 3
    call span_eq
    test eax, eax
    jnz .set_sdd
    lea rdi, [rel kw_is]
    mov esi, 2
    call span_eq
    test eax, eax
    jnz .set_is
    lea rdi, [rel kw_contains]
    mov esi, 8
    call span_eq
    test eax, eax
    jnz .set_contains
    lea rdi, [rel kw_end]
    mov esi, 3
    call span_eq
    test eax, eax
    jnz .set_end
    lea rdi, [rel kw_string]
    mov esi, 6
    call span_eq
    test eax, eax
    jnz .set_string
    lea rdi, [rel kw_integer]
    mov esi, 7
    call span_eq
    test eax, eax
    jnz .set_integer
    lea rdi, [rel kw_decimal]
    mov esi, 7
    call span_eq
    test eax, eax
    jnz .set_decimal
    lea rdi, [rel kw_boolean]
    mov esi, 7
    call span_eq
    test eax, eax
    jnz .set_boolean
    lea rdi, [rel kw_null]
    mov esi, 4
    call span_eq
    test eax, eax
    jnz .set_null
    lea rdi, [rel kw_array]
    mov esi, 5
    call span_eq
    test eax, eax
    jnz .set_array
    lea rdi, [rel kw_true]
    mov esi, 4
    call span_eq
    test eax, eax
    jnz .set_true
    lea rdi, [rel kw_false]
    mov esi, 5
    call span_eq
    test eax, eax
    jnz .set_false
    ret
.set_sdd: mov dword [p_kind], TK_SDD
    ret
.set_is: mov dword [p_kind], TK_IS
    ret
.set_contains: mov dword [p_kind], TK_CONTAINS
    ret
.set_end: mov dword [p_kind], TK_END
    ret
.set_string: mov dword [p_kind], TK_STRING_T
    ret
.set_integer: mov dword [p_kind], TK_INTEGER_T
    ret
.set_decimal: mov dword [p_kind], TK_DECIMAL_T
    ret
.set_boolean: mov dword [p_kind], TK_BOOLEAN_T
    ret
.set_null: mov dword [p_kind], TK_NULL_T
    ret
.set_array: mov dword [p_kind], TK_ARRAY_T
    ret
.set_true: mov dword [p_kind], TK_TRUE
    ret
.set_false: mov dword [p_kind], TK_FALSE
    ret
.eof:
    mov [p_pos], rax
    mov qword [p_start], 0
    mov qword [p_toklen], 0
    mov dword [p_kind], TK_EOF
    ret
.invalid:
    mov dword [p_error], 1
    mov dword [p_kind], TK_EOF
    ret

next_non_newline:
    call lex_next
.loop:
    cmp dword [p_kind], TK_NL
    jne .done
    call lex_next
    jmp .loop
.done:
    ret

skip_nl_current:
    cmp dword [p_kind], TK_NL
    jne .done
    call lex_next
    jmp skip_nl_current
.done:
    ret

append_child:
    ; rdi=parent, rsi=child
    test rdi, rdi
    jz .done
    cmp qword [rdi+SDD_NODE_FIRST], 0
    jne .tail
    mov [rdi+SDD_NODE_FIRST], rsi
    mov [rdi+SDD_NODE_LAST], rsi
    ret
.tail:
    mov rax, [rdi+SDD_NODE_LAST]
    mov [rax+SDD_NODE_NEXT], rsi
    mov [rdi+SDD_NODE_LAST], rsi
.done:
    ret

parse_object:
    ; rdi=node, esi=nested
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov [rbp-8], rdi
    mov [rbp-12], esi
    inc dword [p_depth]
    cmp dword [p_depth], 512
    ja .fail
.loop:
    call skip_nl_current
    cmp dword [p_error], 0
    jne .fail
    cmp dword [p_kind], TK_EOF
    je .eof
    cmp dword [p_kind], TK_END
    je .end
    cmp dword [p_kind], TK_IDENT
    jne .fail
    mov rdi, [p_source]
    add rdi, [p_start]
    mov rsi, [p_toklen]
    call copy_span
    test rax, rax
    jz .fail
    mov [rbp-24], rax
    mov rax, [p_toklen]
    mov [rbp-32], rax
    ; Reject duplicate names within this object.
    mov rax, [rbp-8]
    mov rax, [rax+SDD_NODE_FIRST]
.dup_loop:
    test rax, rax
    jz .key_ready
    mov rdx, [rax+SDD_NODE_KEY_LENGTH]
    cmp rdx, [rbp-32]
    jne .dup_next
    mov rdi, [rax+SDD_NODE_KEY]
    mov rsi, [rbp-24]
    mov rcx, rdx
    repe cmpsb
    je .fail
.dup_next:
    mov rax, [rax+SDD_NODE_NEXT]
    jmp .dup_loop
.key_ready:
    call next_non_newline
    cmp dword [p_kind], TK_CONTAINS
    je .object_value
    cmp dword [p_kind], TK_IS
    jne .fail
    call next_non_newline
    call parse_value
    test rax, rax
    jz .fail
    jmp .attach
.object_value:
    call next_non_newline
    mov edi, SDD_OBJECT
    call new_node
    test rax, rax
    jz .fail
    mov [rbp-16], rax
    mov rdi, rax
    mov esi, 1
    call parse_object
    cmp dword [p_error], 0
    jne .fail
    mov rax, [rbp-16]
.attach:
    mov rdx, [rbp-24]
    mov [rax+SDD_NODE_KEY], rdx
    mov rdx, [rbp-32]
    mov [rax+SDD_NODE_KEY_LENGTH], rdx
    mov rdi, [rbp-8]
    mov rsi, rax
    call append_child
    jmp .loop
.end:
    cmp dword [p_depth], 1
    jbe .fail
    call lex_next
    jmp .done
.eof:
    cmp dword [p_depth], 1
    ja .fail
    jmp .done
.fail:
    mov dword [p_error], 1
.done:
    dec dword [p_depth]
    leave
    ret

parse_value:
    ; Current token must be a value type; returns node in rax.
    cmp dword [p_kind], TK_ARRAY_T
    je .array
    cmp dword [p_kind], TK_STRING_T
    je .string
    cmp dword [p_kind], TK_INTEGER_T
    je .integer
    cmp dword [p_kind], TK_DECIMAL_T
    je .decimal
    cmp dword [p_kind], TK_BOOLEAN_T
    je .boolean
    cmp dword [p_kind], TK_NULL_T
    je .null
    mov dword [p_error], 1
    xor eax, eax
    ret
.array:
    call lex_next
    mov edi, SDD_ARRAY
    call new_node
    test rax, rax
    jz .bad
    push rax
    inc dword [p_depth]
    cmp dword [p_depth], 512
    ja .array_bad
    call skip_nl_current
.array_loop:
    cmp dword [p_kind], TK_END
    je .array_end
    cmp dword [p_kind], TK_EOF
    je .array_bad
    cmp dword [p_kind], TK_CONTAINS
    je .array_object
    call parse_value
    test rax, rax
    jz .array_bad
    mov rdi, [rsp]
    mov rsi, rax
    call append_child
    cmp dword [p_kind], TK_NL
    je .array_next
    cmp dword [p_kind], TK_END
    jne .array_bad
    jmp .array_loop
.array_object:
    call lex_next
    mov edi, SDD_OBJECT
    call new_node
    test rax, rax
    jz .array_bad
    push rax
    mov rdi, rax
    mov esi, 1
    call parse_object
    pop rax
    cmp dword [p_error], 0
    jne .array_bad
    mov rdi, [rsp]
    mov rsi, rax
    call append_child
    cmp dword [p_kind], TK_NL
    je .array_next
    cmp dword [p_kind], TK_END
    jne .array_bad
    jmp .array_loop
.array_next:
    call skip_nl_current
    jmp .array_loop
.array_end:
    call lex_next
    dec dword [p_depth]
    pop rax
    ret
.array_bad:
    dec dword [p_depth]
    add rsp, 8
.bad:
    mov dword [p_error], 1
    xor eax, eax
    ret
.string:
    call lex_next
    cmp dword [p_kind], TK_STRING
    jne .bad
    mov rdi, [p_source]
    add rdi, [p_start]
    mov rsi, [p_toklen]
    call decode_string
    test rax, rax
    jz .bad
    mov [p_start], rax
    mov rax, [p_tmp]
    mov [p_toklen], rax
    mov edi, SDD_STRING
    call new_node
    test rax, rax
    jz .bad
    mov rdx, [p_start]
    mov [rax+SDD_NODE_VALUE], rdx
    mov rdx, [p_tmp]
    mov [rax+SDD_NODE_LENGTH], rdx
    push rax
    call lex_next
    pop rax
    ret
.integer:
    call lex_next
    cmp dword [p_kind], TK_INT
    jne .bad
    mov rdi, [p_source]
    add rdi, [p_start]
    mov rsi, [p_toklen]
    call parse_int64
    jc .bad
    mov [p_tmp], rax
    mov edi, SDD_INTEGER
    call new_node
    test rax, rax
    jz .bad
    mov rdx, [p_tmp]
    mov [rax+SDD_NODE_VALUE], rdx
    push rax
    call lex_next
    pop rax
    ret
.decimal:
    call lex_next
    cmp dword [p_kind], TK_DEC
    jne .bad
    mov rdi, [p_source]
    add rdi, [p_start]
    mov rsi, [p_toklen]
    call copy_span
    test rax, rax
    jz .bad
    mov [p_tmp], rax
    mov edi, SDD_DECIMAL
    call new_node
    test rax, rax
    jz .bad
    mov rdx, [p_tmp]
    mov [rax+SDD_NODE_VALUE], rdx
    mov rdx, [p_toklen]
    mov [rax+SDD_NODE_LENGTH], rdx
    push rax
    call lex_next
    pop rax
    ret
.boolean:
    call lex_next
    cmp dword [p_kind], TK_TRUE
    je .true
    cmp dword [p_kind], TK_FALSE
    jne .bad
    mov edi, SDD_BOOLEAN
    call new_node
    test rax, rax
    jz .bad
    mov qword [rax+SDD_NODE_VALUE], 0
    push rax
    call lex_next
    pop rax
    ret
.true:
    mov edi, SDD_BOOLEAN
    call new_node
    test rax, rax
    jz .bad
    mov qword [rax+SDD_NODE_VALUE], 1
    push rax
    call lex_next
    pop rax
    ret
.null:
    mov edi, SDD_NULL
    call new_node
    test rax, rax
    jz .bad
    push rax
    call lex_next
    pop rax
    ret

sdd_parse:
    ; int sdd_parse(const char *source, size_t length, SDDDocument *out)
    test rdi, rdi
    jz .bad_args
    test rdx, rdx
    jz .bad_args
    mov qword [rdx], 0
    mov qword [rdx+8], 0
    mov qword [rdx+16], 0
    mov qword [rdx+24], 0
    mov [p_source], rdi
    mov [p_length], rsi
    mov qword [p_pos], 0
    mov [p_doc], rdx
    mov dword [p_error], 0
    mov dword [p_depth], 0
    call lex_next
    cmp dword [p_kind], TK_SDD
    jne .bad
    call lex_next
    cmp dword [p_kind], TK_DEC
    jne .bad
    cmp qword [p_toklen], 3
    jne .bad
    mov rax, [p_start]
    mov rdx, [p_source]
    cmp byte [rdx+rax], '1'
    jne .bad
    cmp byte [rdx+rax+1], '.'
    jne .bad
    cmp byte [rdx+rax+2], '0'
    jne .bad
    call next_non_newline
    mov edi, SDD_OBJECT
    call new_node
    test rax, rax
    jz .bad
    mov [p_root], rax
    mov rdi, rax
    xor esi, esi
    call parse_object
    cmp dword [p_kind], TK_EOF
    jne .bad
    cmp dword [p_error], 0
    jne .bad
    mov rax, [p_root]
    mov rdx, [p_doc]
    mov [rdx+SDD_DOC_ROOT], rax
    mov rdi, [p_source]
    mov rsi, [p_length]
    call copy_span
    test rax, rax
    jz .bad
    mov rdx, [p_doc]
    mov [rdx+SDD_DOC_SOURCE], rax
    mov rax, [p_length]
    mov [rdx+SDD_DOC_SOURCE_LENGTH], rax
    xor eax, eax
    ret
.bad:
    mov dword [p_error], 1
    mov rdi, [p_doc]
    call sdd_destroy
    mov eax, 1
    ret
.bad_args:
    mov eax, 1
    ret

sdd_destroy:
    ; void sdd_destroy(SDDDocument *document)
    test rdi, rdi
    jz .done
    mov r8, rdi
    mov r9, [r8+SDD_DOC_ARENA]
.loop:
    test r9, r9
    jz .clear
    mov r10, [r9]
    mov rsi, [r9+8]
    mov rdi, r9
    mov eax, 11
    syscall
    mov r9, r10
    jmp .loop
.clear:
    xor eax, eax
    mov [r8], rax
    mov [r8+8], rax
    mov [r8+16], rax
    mov [r8+24], rax
.done:
    ret

check_extension:
    ; rdi=path; return 0 when suffix is .sdd, case-insensitive.
    mov rsi, rdi
    xor ecx, ecx
.len:
    cmp byte [rsi+rcx], 0
    je .check
    inc rcx
    jmp .len
.check:
    cmp rcx, 4
    jb .bad
    sub rsi, rsi
    ; recover path from rdi, length from rcx
    mov rsi, rdi
    add rsi, rcx
    sub rsi, 4
    mov al, [rsi]
    or al, 32
    cmp al, '.'
    jne .bad
    mov al, [rsi+1]
    or al, 32
    cmp al, 's'
    jne .bad
    mov al, [rsi+2]
    or al, 32
    cmp al, 'd'
    jne .bad
    mov al, [rsi+3]
    or al, 32
    cmp al, 'd'
    jne .bad
    xor eax, eax
    ret
.bad:
    mov eax, 1
    ret

sdd_read:
    ; int sdd_read(const char *path, SDDDocument *out)
    test rdi, rdi
    jz .bad_args
    test rsi, rsi
    jz .bad_args
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r14, rsi
    mov [p_outdoc], rsi
    call check_extension
    test eax, eax
    jnz .fail
    mov eax, 2
    mov rdi, rbx
    xor esi, esi
    xor edx, edx
    syscall
    test rax, rax
    js .fail
    mov r15, rax
    mov eax, 9
    xor edi, edi
    mov esi, 16777216
    mov edx, 3
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    mov eax, 9
    syscall
    test rax, rax
    js .close_fail
    mov rbx, rax
    xor r12d, r12d
.read:
    mov eax, 0
    mov rdi, r15
    lea rsi, [rbx+r12]
    mov rdx, 16777216
    sub rdx, r12
    syscall
    test rax, rax
    js .unmap_fail
    jz .parsed
    add r12, rax
    cmp r12, 16777216
    jb .read
    jmp .unmap_fail
.parsed:
    mov rdi, r15
    mov eax, 3
    syscall
    mov rdi, rbx
    mov rsi, r12
    mov rdx, [p_outdoc]
    call sdd_parse
    mov r13d, eax
    mov rdi, rbx
    mov esi, 16777216
    mov eax, 11
    syscall
    mov eax, r13d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.unmap_fail:
    mov rdi, rbx
    mov esi, 16777216
    mov eax, 11
    syscall
.close_fail:
    mov rdi, r15
    mov eax, 3
    syscall
.fail:
    mov eax, 1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.bad_args:
    mov eax, 1
    ret

sdd_write:
    ; Serialize a document tree to an SDD file.
    push rbx
    push r12
    push r13
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    mov rbx, rdi
    mov r12, rsi
    cmp qword [r12+SDD_DOC_ROOT], 0
    je .bad
    mov rax, [r12+SDD_DOC_ROOT]
    cmp dword [rax+SDD_NODE_TYPE], SDD_OBJECT
    jne .bad
    call check_extension
    test eax, eax
    jnz .bad
    mov eax, 2
    mov rdi, rbx
    mov esi, 577
    mov edx, 420
    syscall
    test rax, rax
    js .bad
    mov r13, rax
    mov rdi, r13
    lea rsi, [rel out_header]
    mov edx, 8
    call fd_write_all
    test eax, eax
    jnz .write_error
    mov rdi, r13
    mov rsi, [r12+SDD_DOC_ROOT]
    xor edx, edx
    call serialize_members
    test eax, eax
    jnz .write_error
.close:
    mov eax, 3
    mov rdi, r13
    syscall
    test rax, rax
    js .bad
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.write_error:
    mov eax, 3
    mov rdi, r13
    syscall
.bad:
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret

fd_write_all:
    ; rdi=fd, rsi=buffer, rdx=size
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
.loop:
    test r13, r13
    jz .ok
    mov eax, 1
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    syscall
    cmp rax, -4
    je .loop
    test rax, rax
    jle .error
    add r12, rax
    sub r13, rax
    jmp .loop
.ok:
    xor eax, eax
    jmp .done
.error:
    mov eax, 1
.done:
    pop r13
    pop r12
    pop rbx
    ret

write_indent:
    ; rdi=fd, rsi=number of spaces
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
.loop:
    test r12, r12
    jz .ok
    mov rdx, r12
    cmp rdx, 64
    jbe .chunk
    mov edx, 64
.chunk:
    push rdx
    mov rdi, rbx
    lea rsi, [rel out_spaces]
    mov rdx, [rsp]
    call fd_write_all
    pop rdx
    test eax, eax
    jnz .error
    sub r12, rdx
    jmp .loop
.ok:
    xor eax, eax
    jmp .done
.error:
    mov eax, 1
.done:
    pop r12
    pop rbx
    ret

serialize_scalar:
    ; rdi=fd, rsi=node; emits a value without trailing newline.
    push rbx
    push r12
    push r13
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov [rbp-8], rdi
    mov [rbp-16], rsi
    mov eax, [rsi+SDD_NODE_TYPE]
    cmp eax, SDD_STRING
    je .string
    cmp eax, SDD_INTEGER
    je .integer
    cmp eax, SDD_DECIMAL
    je .decimal
    cmp eax, SDD_BOOLEAN
    je .boolean
    cmp eax, SDD_NULL
    je .null
    mov eax, 1
    jmp .done
.string:
    mov rdi, [rbp-8]
    lea rsi, [rel out_string]
    mov edx, 8
    call fd_write_all
    test eax, eax
    jnz .done
    mov rax, [rbp-16]
    mov rbx, [rax+SDD_NODE_VALUE]
    mov r12, [rax+SDD_NODE_LENGTH]
    xor r13d, r13d
.string_loop:
    cmp r13, r12
    jae .string_end
    movzx eax, byte [rbx+r13]
    cmp al, '"'
    je .quote
    cmp al, 92
    je .backslash
    cmp al, 10
    je .newline
    cmp al, 9
    je .tab
    mov [p_ser_char], al
    mov rdi, [rbp-8]
    lea rsi, [rel p_ser_char]
    mov edx, 1
    call fd_write_all
    test eax, eax
    jnz .done
    inc r13
    jmp .string_loop
.quote:
    lea rsi, [rel out_slash_quote]
    mov edx, 2
    jmp .escaped
.backslash:
    lea rsi, [rel out_slash]
    mov edx, 2
    jmp .escaped
.newline:
    lea rsi, [rel out_escape_newline]
    mov edx, 2
    jmp .escaped
.tab:
    lea rsi, [rel out_tab]
    mov edx, 2
.escaped:
    mov rdi, [rbp-8]
    call fd_write_all
    test eax, eax
    jnz .done
    inc r13
    jmp .string_loop
.string_end:
    mov rdi, [rbp-8]
    lea rsi, [rel out_quote]
    mov edx, 1
    call fd_write_all
    jmp .done
.integer:
    mov rax, [rsi+SDD_NODE_VALUE]
    lea r8, [rel p_num_buf+32]
    xor r9d, r9d
    test rax, rax
    jns .int_digits
    mov r9d, 1
    neg rax
.int_digits:
    mov rbx, 10
.int_loop:
    xor edx, edx
    div rbx
    add dl, '0'
    dec r8
    mov [r8], dl
    test rax, rax
    jnz .int_loop
    test r9d, r9d
    jz .int_emit
    dec r8
    mov byte [r8], '-'
.int_emit:
    mov rdi, [rbp-8]
    lea rsi, [rel out_integer]
    mov edx, 8
    call fd_write_all
    test eax, eax
    jnz .done
    mov rdi, [rbp-8]
    mov rsi, r8
    lea rdx, [rel p_num_buf+32]
    sub rdx, r8
    call fd_write_all
    jmp .done
.decimal:
    mov rdi, [rbp-8]
    lea rsi, [rel out_decimal]
    mov edx, 8
    call fd_write_all
    test eax, eax
    jnz .done
    mov rax, [rbp-16]
    mov rdi, [rbp-8]
    mov rsi, [rax+SDD_NODE_VALUE]
    mov rdx, [rax+SDD_NODE_LENGTH]
    call fd_write_all
    jmp .done
.boolean:
    mov rax, [rbp-16]
    cmp qword [rax+SDD_NODE_VALUE], 0
    je .bool_false
    mov rdi, [rbp-8]
    lea rsi, [rel out_boolean]
    mov edx, 8
    call fd_write_all
    test eax, eax
    jnz .done
    lea rsi, [rel out_true]
    mov edx, 4
    mov rdi, [rbp-8]
    call fd_write_all
    jmp .done
.bool_false:
    mov rdi, [rbp-8]
    lea rsi, [rel out_boolean]
    mov edx, 8
    call fd_write_all
    test eax, eax
    jnz .done
    mov rdi, [rbp-8]
    lea rsi, [rel out_false]
    mov edx, 5
    call fd_write_all
    jmp .done
.null:
    mov rdi, [rbp-8]
    lea rsi, [rel out_null]
    mov edx, 4
    call fd_write_all
.done:
    leave
    pop r13
    pop r12
    pop rbx
    ret

serialize_members:
    ; rdi=fd, rsi=object node, rdx=indent
    push rbp
    mov rbp, rsp
    sub rsp, 64
    mov [rbp-8], rdi
    mov [rbp-16], rsi
    mov [rbp-24], rdx
    mov rax, [rsi+SDD_NODE_FIRST]
    mov [rbp-32], rax
.loop:
    mov rax, [rbp-32]
    test rax, rax
    jz .ok
    mov rdi, [rbp-8]
    mov rsi, [rbp-24]
    call write_indent
    test eax, eax
    jnz .error
    mov rax, [rbp-32]
    mov rdi, [rbp-8]
    mov rsi, [rax+SDD_NODE_KEY]
    mov rdx, [rax+SDD_NODE_KEY_LENGTH]
    call fd_write_all
    test eax, eax
    jnz .error
    mov rax, [rbp-32]
    cmp dword [rax+SDD_NODE_TYPE], SDD_OBJECT
    je .object
    cmp dword [rax+SDD_NODE_TYPE], SDD_ARRAY
    je .array
    mov rdi, [rbp-8]
    lea rsi, [rel out_is]
    mov edx, 4
    call fd_write_all
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    mov rsi, [rbp-32]
    call serialize_scalar
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    lea rsi, [rel out_linefeed]
    mov edx, 1
    call fd_write_all
    test eax, eax
    jnz .error
    jmp .next
.object:
    mov rdi, [rbp-8]
    lea rsi, [rel out_contains]
    mov edx, 10
    call fd_write_all
    test eax, eax
    jnz .error
    mov rax, [rbp-32]
    mov rdi, [rbp-8]
    mov rsi, rax
    mov rdx, [rbp-24]
    add rdx, 4
    call serialize_members
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    mov rsi, [rbp-24]
    call write_indent
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    lea rsi, [rel out_end]
    mov edx, 4
    call fd_write_all
    test eax, eax
    jnz .error
    jmp .next
.array:
    mov rdi, [rbp-8]
    lea rsi, [rel out_is]
    mov edx, 4
    call fd_write_all
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    lea rsi, [rel out_array]
    mov edx, 6
    call fd_write_all
    test eax, eax
    jnz .error
    mov rax, [rbp-32]
    mov rdi, [rbp-8]
    mov rsi, rax
    mov rdx, [rbp-24]
    add rdx, 4
    call serialize_array
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    mov rsi, [rbp-24]
    call write_indent
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    lea rsi, [rel out_end]
    mov edx, 4
    call fd_write_all
    test eax, eax
    jnz .error
.next:
    mov rax, [rbp-32]
    mov rax, [rax+SDD_NODE_NEXT]
    mov [rbp-32], rax
    jmp .loop
.ok:
    xor eax, eax
    leave
    ret
.error:
    mov eax, 1
    leave
    ret

serialize_array:
    ; rdi=fd, rsi=array node, rdx=indent
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov [rbp-8], rdi
    mov [rbp-16], rsi
    mov [rbp-24], rdx
    mov rax, [rsi+SDD_NODE_FIRST]
    mov [rbp-32], rax
.loop:
    mov rax, [rbp-32]
    test rax, rax
    jz .ok
    mov rdi, [rbp-8]
    mov rsi, [rbp-24]
    call write_indent
    test eax, eax
    jnz .error
    mov rax, [rbp-32]
    cmp dword [rax+SDD_NODE_TYPE], SDD_OBJECT
    je .object
    cmp dword [rax+SDD_NODE_TYPE], SDD_ARRAY
    je .array
    mov rdi, [rbp-8]
    mov rsi, [rbp-32]
    call serialize_scalar
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    lea rsi, [rel out_linefeed]
    mov edx, 1
    call fd_write_all
    test eax, eax
    jnz .error
    jmp .next
.object:
    mov rdi, [rbp-8]
    lea rsi, [rel out_contains_item]
    mov edx, 9
    call fd_write_all
    test eax, eax
    jnz .error
    mov rax, [rbp-32]
    mov rdi, [rbp-8]
    mov rsi, rax
    mov rdx, [rbp-24]
    add rdx, 4
    call serialize_members
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    mov rsi, [rbp-24]
    call write_indent
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    lea rsi, [rel out_end]
    mov edx, 4
    call fd_write_all
    test eax, eax
    jnz .error
    jmp .next
.array:
    mov rdi, [rbp-8]
    lea rsi, [rel out_array]
    mov edx, 6
    call fd_write_all
    test eax, eax
    jnz .error
    mov rax, [rbp-32]
    mov rdi, [rbp-8]
    mov rsi, rax
    mov rdx, [rbp-24]
    add rdx, 4
    call serialize_array
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    mov rsi, [rbp-24]
    call write_indent
    test eax, eax
    jnz .error
    mov rdi, [rbp-8]
    lea rsi, [rel out_end]
    mov edx, 4
    call fd_write_all
    test eax, eax
    jnz .error
.next:
    mov rax, [rbp-32]
    mov rax, [rax+SDD_NODE_NEXT]
    mov [rbp-32], rax
    jmp .loop
.ok:
    xor eax, eax
    leave
    ret
.error:
    mov eax, 1
    leave
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
