/* ============================================================================
 * start.S: arranque de los programas de prueba (femtoRV32, RV32I)
 * Pila al final de la RAM (__stack_top = __ram_size del linker: 0x1000 con la
 * BRAM de 4 KiB del curso), gp para datos cortos, .bss en 0, main().
 * Igual al panel_start.S del curso (test_peripherals/firmware/c).
 * ========================================================================== */
.option norvc
.option norelax
.section .text.start
.global _start
_start:
    lui  sp, %hi(__stack_top)            /* __stack_top es multiplo de 4 KiB */
    la   gp, __global_pointer$
    la   t0, __bss_start
    la   t1, __bss_end
1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:  call main
3:  j    3b
