/* ============================================================================
 * uart.h: salida de texto por la UART del curso (perip_uart, 0x0040_0000)
 * ----------------------------------------------------------------------------
 *   0x08 DATA  W: byte a transmitir  R: byte recibido
 *   0x10 CNTL  W: [0] tx_wr  [1] rx_ack  [2] LED
 *              R: [9] tx_busy  [8] rx_avail  [7] rx_error
 * 57600 baudios, 8N1 (parametro baud de perip_uart en SOC.v).
 * ========================================================================== */
#ifndef UART_H
#define UART_H

#include <stdint.h>

#define UART_BASE   0x00400000u
#define UART_DATA   (*(volatile uint32_t *)(UART_BASE + 0x08u))
#define UART_CNTL   (*(volatile uint32_t *)(UART_BASE + 0x10u))

void uart_putc(char c);
void uart_puts(const char *s);
void uart_hex(uint32_t v);          /* 8 digitos */
void uart_dec(uint32_t v);
void led(uint32_t on);              /* LED de la placa (bit 2 de CNTL) */

#endif
