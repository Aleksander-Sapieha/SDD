bits 64
default rel

%include "sdd.asm"

section .rodata
expected_title: db 'hello', 10, 'world'

section .bss
alignb 8
document: resb SDD_DOC_SIZE

section .text
global _start
_start:
    cmp qword [rsp], 3
    jne .usage
    mov rdi, [rsp+16]
    lea rsi, [rel document]
    call sdd_read
    test eax, eax
    jnz .read_error

    mov rax, [rel document+SDD_DOC_ROOT]
    test rax, rax
    jz .root_error
    cmp dword [rax+SDD_NODE_TYPE], SDD_OBJECT
    jne .root_error

    mov rax, [rax+SDD_NODE_FIRST]
    test rax, rax
    jz .value_error
    cmp dword [rax+SDD_NODE_TYPE], SDD_STRING
    jne .value_error
    cmp qword [rax+SDD_NODE_LENGTH], 11
    jne .value_error
    mov rsi, [rax+SDD_NODE_VALUE]
    lea rdi, [rel expected_title]
    mov ecx, 11
    repe cmpsb
    jne .value_error

    mov rdi, [rsp+24]
    lea rsi, [rel document]
    call sdd_write
    test eax, eax
    jnz .write_error
    lea rdi, [rel document]
    call sdd_destroy
    xor edi, edi
    jmp .exit
.usage:
    mov edi, 20
    jmp .exit
.read_error:
    mov edi, 21
    jmp .exit
.tree_error:
    lea rdi, [rel document]
    call sdd_destroy
    mov edi, 22
    jmp .exit
.root_error:
    mov rsi, [rel document+SDD_DOC_ROOT]
    mov eax, 1
    mov edi, 1
    mov edx, 8
    syscall
    lea rdi, [rel document]
    call sdd_destroy
    mov edi, 24
    jmp .exit
.value_error:
    lea rdi, [rel document]
    call sdd_destroy
    mov edi, 25
    jmp .exit
.write_error:
    lea rdi, [rel document]
    call sdd_destroy
    mov edi, 23
.exit:
    mov eax, 60
    syscall
