/* ============================================================================
 * i2s.c: funciones de bajo nivel de perip_i2s
 * ========================================================================== */
#include "i2s.h"

static uint32_t en_shadow;          /* valor de EN que escribio el software */

int i2s_config(uint32_t div)
{
    I2S_CONTROL = 0u;                               /* EN = 0 */
    en_shadow = 0u;
    while (I2S_STATUS & I2S_ST_RUN) {               /* espera <= 1 trama */
    }
    I2S_CONTROL = I2S_CTRL_FLUSH | I2S_CTRL_CLR_ERR;
    I2S_CLKDIV = div;                               /* solo con RUN = 0 */
    return (I2S_CLKDIV == div) ? 0 : -1;            /* DIV < 4 no se acepta */
}

void i2s_start(void)
{
    en_shadow = I2S_CTRL_EN;
    I2S_CONTROL = I2S_CTRL_EN;
}

void i2s_stop(void)
{
    en_shadow = 0u;
    I2S_CONTROL = 0u;
}

void i2s_write(uint8_t muestra)
{
    while (I2S_STATUS & I2S_ST_FULL) {
    }
    I2S_DATA = muestra;
}

void i2s_clear_errors(void)
{
    I2S_CONTROL = en_shadow | I2S_CTRL_CLR_ERR;
}
