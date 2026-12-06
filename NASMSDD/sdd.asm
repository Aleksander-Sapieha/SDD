bits 64
default rel

global main
extern sdd_load
extern sdd_dumps
extern sdd_document_destroy
extern free
extern printf
extern dprintf

section .rodata
usage_message: db "Usage: sdd-nasm <file.sdd>", 10, 0
error_format: db "%s", 10, 0
output_format: db "%s", 0

section .text
main:
    push rbp
    mov rbp, rsp
    sub rsp, 592

    mov [rbp - 584], rdi

    lea rdi, [rbp - 40]
    xor eax, eax
    mov ecx, 5
    rep stosq

    lea rdi, [rbp - 560]
    xor eax, eax
    mov ecx, 65
    rep stosq

    mov qword [rbp - 568], 0

    cmp qword [rbp - 584], 2
    jne .usage

    mov qword [rbp - 584], 0
    mov rax, [rsi + 8]
    mov [rbp - 576], rax

    mov rdi, rax
    lea rsi, [rbp - 40]
    lea rdx, [rbp - 560]
    call sdd_load wrt ..plt
    test eax, eax
    jz .load_error

    lea rdi, [rbp - 32]
    lea rsi, [rbp - 568]
    lea rdx, [rbp - 560]
    call sdd_dumps wrt ..plt
    test eax, eax
    jz .dump_error

    lea rdi, [rel output_format]
    mov rsi, [rbp - 568]
    xor eax, eax
    call printf wrt ..plt
    mov rdi, [rbp - 568]
    call free wrt ..plt
    jmp .cleanup

.usage:
    lea rsi, [rel usage_message]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov qword [rbp - 584], 2
    jmp .cleanup

.load_error:
.dump_error:
    lea rdx, [rbp - 556]
    lea rsi, [rel error_format]
    mov edi, 2
    xor eax, eax
    call dprintf wrt ..plt
    mov qword [rbp - 584], 1

.cleanup:
    lea rdi, [rbp - 40]
    call sdd_document_destroy wrt ..plt
    mov eax, [rbp - 584]
    leave
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
