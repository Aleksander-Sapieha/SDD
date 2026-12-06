%macro open_file 2
    ; Arguments:
    ; 1 - file name
    ; 2 - file handle
    mov rax, 2          ; sys_open
    mov rdi, %1         ; file name
    mov rsi, 0          ; read-only
    syscall
    mov %2, rax
%endmacro

%macro close_file 1
    ; Arguments:
    ; 1 - file handle
    mov rax, 3          ; sys_close
    mov rdi, %1         ; file handle
    syscall
%endmacro

%macro read_file 3
    ; Arguments:
    ; 1 - file handle
    ; 2 - buffer
    ; 3 - number of bytes to read
    mov rax, 0          ; sys_read
    mov rdi, %1         ; file handle
    mov rsi, %2         ; buffer
    mov rdx, %3         ; number of bytes to read
    syscall
%endmacro

%macro write_file 3
    ; Arguments:
    ; 1 - file handle
    ; 2 - buffer
    ; 3 - number of bytes to write
    mov rax, 1          ; sys_write
    mov rdi, %1         ; file handle
    mov rsi, %2         ; buffer
    mov rdx, %3         ; number of bytes to write
    syscall
%endmacro