/* ============================================================================
 * flash.h: lectura de la flash por medio de spi_flash_ctrl (grupo D)
 * ----------------------------------------------------------------------------
 * flash_leer() es el dialogo de la Hoja 3 (b) del diagrama de flujo con el
 * modulo del grupo D. Las direcciones de sus registros salen de su archivo
 * cores/spi_flash/diagramas/REGISTROS.md (repo KUBIX2026/spi_flash_ctrl), que
 * es la unica fuente de esas direcciones: si cambian alla, se cambian aqui.
 * ========================================================================== */
#ifndef FLASH_H
#define FLASH_H

#include <stdint.h>

#define FLASH_BASE        0x00420000u           /* cs3, rango del grupo D */

/* Registros de REGISTROS.md del grupo D. Sus direcciones (0x07, 0x09, 0x11...)
 * no son multiplos de 4, y la femtoRV32 corre los bytes de un sw segun
 * mem_addr[1:0] (femtorv32_quark_un_irq.v, lineas 344-347): un sw de
 * 0x00100008 en 0x...09 llega al modulo como 0x08100808 (se vio en la
 * simulacion del SoC). Hasta que el grupo D actualice su mapa se usa la
 * propuesta de planificacion/issues_propuestos.md: cada direccion de
 * REGISTROS.md multiplicada por 4. Si el grupo D define otro mapa, solo
 * cambia FLASH_OFF. */
#ifndef FLASH_OFF
#define FLASH_OFF(a)      ((a) << 2)
#endif
#define FLASH_REG(a)      (*(volatile uint32_t *)(FLASH_BASE + FLASH_OFF(a)))

#define FLASH_LEC         FLASH_REG(0x07u)      /* W: arranca la lectura, BUSY <- 1 */
#define FLASH_DIR_FIN     FLASH_REG(0x08u)      /* W: direccion final [23:0] */
#define FLASH_DIR_INI     FLASH_REG(0x09u)      /* W: direccion inicial [23:0] */
#define FLASH_DONE        FLASH_REG(0x10u)      /* R: [0] hay un paquete de 32 bits */
#define FLASH_DATO        FLASH_REG(0x11u)      /* R: paquete; baja DONE */
#define FLASH_LAST        FLASH_REG(0x12u)      /* R: [0] el paquete listo es el ultimo */
#define FLASH_BYTES_VAL   FLASH_REG(0x13u)      /* R: [1:0] bytes validos - 1 */
#define FLASH_DATO_LAST   FLASH_REG(0x14u)      /* R: ultimo paquete; baja LAST y BUSY */
#define FLASH_BUSY        FLASH_REG(0x15u)      /* R: [0] operacion en curso */
#define FLASH_ERROR       FLASH_REG(0x17u)      /* R: [0] la ultima operacion fallo */

/* Limite de sondeos sin respuesta (Hoja 2, constantes: T_MAX) */
#define FLASH_T_MAX       100000u

typedef enum {
    FLASH_OK = 0,       /* se leyeron exactamente n bytes */
    FLASH_OCUPADA,      /* BUSY = 1: otra operacion en curso, se reintenta luego */
    FLASH_FALLA         /* la flash no responde o entrego bytes de mas/de menos */
} flash_res_t;

/* Destino especial: cada byte se escribe en DATA de perip_i2s (push en la FIFO) */
#define FLASH_A_FIFO      ((uint8_t *)0)

/* Lee n bytes desde la direccion dir de la flash hacia dest (bufer o FIFO). */
flash_res_t flash_leer(uint32_t dir, uint32_t n, uint8_t *dest);

#endif
