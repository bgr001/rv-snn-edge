.section .text.start
.global _start
_start:
    .option push
    .option norelax
    la gp, __global_pointer$
    .option pop
    la sp, __stack_top
    la t0, trap
    csrw mtvec, t0
    la t0, __bss_start
    la t1, __bss_end
1:
    bgeu t0, t1, 2f
    sw zero, 0(t0)
    addi t0, t0, 4
    j 1b
2:
    call main
    li t0, 0x20000004
    sw a0, 0(t0)
3:
    j 3b
.balign 4
trap:
    li t0, 0x20000004
    li t1, 1
    sw t1, 0(t0)
    j 3b
