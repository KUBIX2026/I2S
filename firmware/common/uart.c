/* uart.c: salida de texto por perip_uart y control del LED */
#include "uart.h"

static uint32_t led_bit;            /* el LED comparte registro con tx_wr */

void led(uint32_t on)
{
    led_bit = on ? 4u : 0u;
    UART_CNTL = led_bit;
}

void uart_putc(char c)
{
    UART_DATA = (uint8_t)c;
    UART_CNTL = led_bit | 1u;       /* tx_wr */
    UART_CNTL = led_bit;
    while (UART_CNTL & (1u << 9)) { /* tx_busy */
    }
}

void uart_puts(const char *s)
{
    while (*s) {
        if (*s == '\n') uart_putc('\r');
        uart_putc(*s++);
    }
}

void uart_hex(uint32_t v)
{
    int i;
    for (i = 28; i >= 0; i -= 4)
        uart_putc("0123456789ABCDEF"[(v >> i) & 0xFu]);
}

/* Decimal sin division (RV32I): restas sucesivas de potencias de 10 */
void uart_dec(uint32_t v)
{
    static const uint32_t pot[10] = { 1000000000u, 100000000u, 10000000u, 1000000u,
                                      100000u, 10000u, 1000u, 100u, 10u, 1u };
    int i, empezo = 0;
    for (i = 0; i < 10; i++) {
        char d = '0';
        while (v >= pot[i]) { v -= pot[i]; d++; }
        if (d != '0' || empezo || i == 9) { uart_putc(d); empezo = 1; }
    }
}
