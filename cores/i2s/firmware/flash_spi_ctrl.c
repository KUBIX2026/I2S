/* ============================================================================
 * flash_spi_ctrl.c: flash_leer() sobre spi_flash_ctrl (grupo D)
 * ----------------------------------------------------------------------------
 * Sigue la Hoja 3 (b) "flash_leer(dir, n, dest)":
 *   1. n = 0 -> OK. BUSY = 1 -> OCUPADA.
 *   2. DIR_INI <- dir, DIR_FIN <- dir + n - 1, LEC <- 0 (BUSY <- 1).
 *   3. Mientras no llegue LAST: si DONE, w <- DATO y se emiten 4 bytes
 *      w[31:24], w[23:16], w[15:8], w[7:0]; si no, t <- t + 1 y con t > T_MAX
 *      la flash no responde (FALLA).
 *   4. Con LAST: m <- BYTES_VAL + 1, w <- DATO_LAST (BUSY <- 0) y se emiten m
 *      bytes w[8m-1:8m-8] ... w[7:0]. Si se recibieron n bytes: OK; si no, FALLA.
 * "Emitir" escribe el byte en dest[k], o en DATA de perip_i2s si
 * dest = FLASH_A_FIFO. Si el modulo entrega mas de n bytes, la lectura termina
 * con FALLA antes de escribir el byte sobrante.
 * ========================================================================== */
#include "flash.h"
#include "i2s.h"

flash_res_t flash_leer(uint32_t dir, uint32_t n, uint8_t *dest)
{
    uint32_t k = 0u, t = 0u, w, m, last;

    if (n == 0u)
        return FLASH_OK;                        /* nada que leer */
    if (FLASH_BUSY & 1u)
        return FLASH_OCUPADA;                   /* otra operacion en curso */

    FLASH_DIR_INI = dir;
    FLASH_DIR_FIN = dir + n - 1u;
    FLASH_LEC     = 0u;                         /* BUSY <- 1: arranca la lectura */

    for (;;) {
        last = FLASH_LAST & 1u;
        if (last) {
            m = (FLASH_BYTES_VAL & 3u) + 1u;    /* bytes validos del ultimo paquete */
            w = FLASH_DATO_LAST;                /* BUSY <- 0: el modulo se reinicia */
            w <<= (4u - m) << 3;                /* w[8m-1:8m-8] pasa a w[31:24] */
        } else if (FLASH_DONE & 1u) {
            m = 4u;
            w = FLASH_DATO;                     /* DONE <- 0: la flash sigue */
            t = 0u;
        } else {
            if (++t > FLASH_T_MAX)
                return FLASH_FALLA;             /* la flash no responde */
            continue;
        }

        if (k + m > n)
            return FLASH_FALLA;                 /* bytes de mas */
        k += m;

        /* Emitir m bytes, el primero en w[31:24] */
        if (dest == FLASH_A_FIFO && m == 4u) {
            I2S_DATA = w >> 24;                 /* camino rapido: DATA usa solo [7:0] */
            I2S_DATA = w >> 16;
            I2S_DATA = w >> 8;
            I2S_DATA = w;
        } else {
            do {
                if (dest == FLASH_A_FIFO) I2S_DATA = w >> 24;
                else                      *dest++ = (uint8_t)(w >> 24);
                w <<= 8;
            } while (--m);
        }

        if (last)
            return (k == n) ? FLASH_OK : FLASH_FALLA;   /* bytes de menos */
    }
}
