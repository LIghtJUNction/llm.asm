#! llm.asm build driver. Run it from the repository root and pass Make targets
#! or variable assignments as arguments.

.section .rodata
env_path: .asciz "/usr/bin/env"
make_name: .asciz "make"
exec_error: .ascii "llm-asm: could not start /usr/bin/env\n"
.set exec_error_len, . - exec_error

.section .text
.globl _start
.type _start, @function
_start:
    # Reuse the initial argv array. Prefix "env", "make" in place of argc
    # and argv[0], retaining the caller's arguments, terminator and environment.
    movq (%rsp), %rax
    leaq 16(%rsp,%rax,8), %rdx
    leaq env_path(%rip), %rdi
    leaq make_name(%rip), %rax
    movq %rdi, (%rsp)
    movq %rax, 8(%rsp)
    movq %rsp, %rsi
    movl $59, %eax                  # execve
    syscall

    movl $2, %edi                   # stderr
    leaq exec_error(%rip), %rsi
    movl $exec_error_len, %edx
    movl $1, %eax                   # write
    syscall
    movl $127, %edi
    movl $60, %eax                  # exit
    syscall
.size _start, . - _start

.section .note.GNU-stack,"",@progbits
