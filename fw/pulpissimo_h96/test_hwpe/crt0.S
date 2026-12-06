.section .vectors, "ax"
.option norvc
.global __vector_table
__vector_table:
    j default_trap_handler  /* 0  */
    j default_trap_handler  /* 1  */
    j default_trap_handler  /* 2  */
    j default_trap_handler  /* 3  */
    j default_trap_handler  /* 4  */
    j default_trap_handler  /* 5  */
    j default_trap_handler  /* 6  */
    j default_trap_handler  /* 7  */
    j default_trap_handler  /* 8  */
    j default_trap_handler  /* 9  */
    j default_trap_handler  /* 10 */
    j default_trap_handler  /* 11 */
    j default_trap_handler  /* 12 */
    j default_trap_handler  /* 13 */
    j default_trap_handler  /* 14 */
    j default_trap_handler  /* 15 */
    j default_trap_handler  /* 16 */
    j default_trap_handler  /* 17 */
    j default_trap_handler  /* 18 */
    j default_trap_handler  /* 19 */
    j default_trap_handler  /* 20 */
    j default_trap_handler  /* 21 */
    j default_trap_handler  /* 22 */
    j default_trap_handler  /* 23 */
    j default_trap_handler  /* 24 */
    j default_trap_handler  /* 25 */
    j irq26_trampoline      /* 26: soc_event_generator FIFO IRQ */
    j default_trap_handler  /* 27 */
    j default_trap_handler  /* 28 */
    j default_trap_handler  /* 29 */
    j default_trap_handler  /* 30 */
    j default_trap_handler  /* 31 */

.section .text.start, "ax"
.option rvc
.global _start
_start:
    la sp, _stack_top
    /* Zero .bss */
    la t0, __bss_start
    la t1, __bss_end
1:
    bgeu t0, t1, 2f
    sw zero, 0(t0)
    addi t0, t0, 4
    j 1b
2:
    /* Set mtvec = __vector_table | 1 (vectored mode) */
    la t0, __vector_table
    ori t0, t0, 1
    csrw mtvec, t0

    call main
3:
    wfi
    j 3b

.global irq26_trampoline
irq26_trampoline:
    addi sp, sp, -64
    sw ra,  0(sp)
    sw t0,  4(sp)
    sw t1,  8(sp)
    sw t2, 12(sp)
    sw a0, 16(sp)
    sw a1, 20(sp)
    sw a2, 24(sp)
    sw a3, 28(sp)
    sw a4, 32(sp)
    sw a5, 36(sp)
    sw a6, 40(sp)
    sw a7, 44(sp)
    sw t3, 48(sp)
    sw t4, 52(sp)
    sw t5, 56(sp)
    sw t6, 60(sp)
    call irq26_handler
    lw ra,  0(sp)
    lw t0,  4(sp)
    lw t1,  8(sp)
    lw t2, 12(sp)
    lw a0, 16(sp)
    lw a1, 20(sp)
    lw a2, 24(sp)
    lw a3, 28(sp)
    lw a4, 32(sp)
    lw a5, 36(sp)
    lw a6, 40(sp)
    lw a7, 44(sp)
    lw t3, 48(sp)
    lw t4, 52(sp)
    lw t5, 56(sp)
    lw t6, 60(sp)
    addi sp, sp, 64
    mret

.global default_trap_handler
default_trap_handler:
    /* Write EOC with exit code 99 on unexpected trap */
    li t0, 0x1A1040A0
    li t1, 0x80000063
    sw t1, 0(t0)
4:
    j 4b
