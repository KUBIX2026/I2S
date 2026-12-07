/* RAM del SoC en 0x0000. Por defecto 4 KiB: la BRAM del curso
 * (cores/bram/bram.v, MEM[0:1023]). Un programa que necesita mas (por ejemplo
 * musica, con 8.6 KB de muestras del efecto) pone RAM_KIB en su config.mk; el
 * Makefile pasa -Wl,--defsym=__ram_size=<bytes> y el SoC se sintetiza con el
 * mismo tamano (SOC.v, parametro RAM_KIB).
 * Se reservan al menos 256 bytes al final para la pila: la cadena mas profunda
 * (main -> audio_play -> audio_service -> flash_leer) usa unos 200 bytes
 * (medido con -fstack-usage). */
ENTRY(_start)
PROVIDE(__ram_size = 0x1000);
SECTIONS
{
    . = 0x0000;
    .text : {
        KEEP(*(.text.start))
        *(.text .text.*)
        *(.rodata .rodata.* .srodata .srodata.*)
    }
    .data : {
        . = ALIGN(4);
        *(.data .data.* .sdata .sdata.*)
    }
    .bss (NOLOAD) : {
        . = ALIGN(4);
        __bss_start = .;
        *(.bss .bss.* .sbss .sbss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    }
    PROVIDE(__global_pointer$ = 0x800);
    __stack_top = __ram_size;
    ASSERT(__bss_end <= __ram_size - 256, "El programa deja menos de 256 bytes de pila")
    ASSERT((__ram_size & 0xFFF) == 0, "RAM_KIB debe ser multiplo de 4 (start.S carga sp con un solo lui)")
    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.eh_frame*) }
}
