.section .data
input_string:  .asciz "Hello world!"

.align 8
tohost:   .byte 0
.align 8
fromhost: .byte 0

.section .text
.globl _start

_start:
    la a0, input_string

loop:
    lb t1, 0(a0)
    beqz t1, end_program

    li t2, 97
    blt t1, t2, next_char
    li t2, 122
    bgt t1, t2, next_char

    addi t1, t1, -32
    sb t1, 0(a0)

next_char:
    addi a0, a0, 1
    j loop

end_program:
    j end_program