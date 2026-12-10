/* ============================================================================
 * i2s_test: autoprueba de perip_i2s en la FPGA y tono de 440 Hz
 * ----------------------------------------------------------------------------
 * No necesita la flash. Revisa por el bus CSR lo que el testbench revisa en
 * simulacion y luego reproduce un tono continuo desde una tabla en memoria.
 *
 *   T1 valores de reset            T5 UNDERFLOW con la FIFO vacia y RUN
 *   T2 reglas de CLKDIV            T6 CLKDIV bloqueado con RUN = 1
 *   T3 FIFO llena y OVERFLOW       T7 EN = 0: RUN baja al final de la trama
 *   T4 CLR_ERR y FLUSH             T8 la FIFO se vacia a FS_REAL (rdcycle)
 *
 * Resultado: por la UART (57600 8N1) y con el LED: parpadeo lento (1 Hz) si
 * todo pasa, rapido (5 Hz) si algo falla. En los dos casos suena el tono.
 * ========================================================================== */
#include <stdint.h>
#include "i2s.h"
#include "uart.h"

/* 440 Hz con DDS de 32 bits: inc = f * 2^32 / FS_REAL = f * 2^32 * 32 * DIV / FCIA_FPGA */
#define TONO_HZ   440u
#define INC_TONO  ((uint32_t)((((uint64_t)TONO_HZ << 32) * (32u * DIV_AUDIO)) / FCIA_FPGA))

/* Un periodo de seno, u8 centrado en 0x80, amplitud 64 (-6 dB) */
static const uint8_t seno[256] = {
    128, 130, 131, 133, 134, 136, 137, 139, 140, 142, 144, 145, 147, 148, 150, 151,
    152, 154, 155, 157, 158, 160, 161, 162, 164, 165, 166, 167, 169, 170, 171, 172,
    173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 184, 185, 186, 187,
    187, 188, 188, 189, 189, 190, 190, 190, 191, 191, 191, 192, 192, 192, 192, 192,
    192, 192, 192, 192, 192, 192, 191, 191, 191, 190, 190, 190, 189, 189, 188, 188,
    187, 187, 186, 185, 184, 184, 183, 182, 181, 180, 179, 178, 177, 176, 175, 174,
    173, 172, 171, 170, 169, 167, 166, 165, 164, 162, 161, 160, 158, 157, 155, 154,
    152, 151, 150, 148, 147, 145, 144, 142, 140, 139, 137, 136, 134, 133, 131, 130,
    128, 126, 125, 123, 122, 120, 119, 117, 116, 114, 112, 111, 109, 108, 106, 105,
    104, 102, 101,  99,  98,  96,  95,  94,  92,  91,  90,  89,  87,  86,  85,  84,
     83,  82,  81,  80,  79,  78,  77,  76,  75,  74,  73,  72,  72,  71,  70,  69,
     69,  68,  68,  67,  67,  66,  66,  66,  65,  65,  65,  64,  64,  64,  64,  64,
     64,  64,  64,  64,  64,  64,  65,  65,  65,  66,  66,  66,  67,  67,  68,  68,
     69,  69,  70,  71,  72,  72,  73,  74,  75,  76,  77,  78,  79,  80,  81,  82,
     83,  84,  85,  86,  87,  89,  90,  91,  92,  94,  95,  96,  98,  99, 101, 102,
    104, 105, 106, 108, 109, 111, 112, 114, 116, 117, 119, 120, 122, 123, 125, 126,
};

static uint32_t fallas;

static void prueba(const char *nombre, int ok)
{
    uart_puts(ok ? "  OK     " : "  FALLA  ");
    uart_puts(nombre);
    uart_puts("\n");
    if (!ok) fallas++;
}

static inline uint32_t ciclos(void)
{
    uint32_t c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

static void esperar_ciclos(uint32_t n)
{
    uint32_t t0 = ciclos();
    while (ciclos() - t0 < n) {
    }
}

int main(void)
{
    uint32_t st, i, t0, dt, fase = 0u, n = 0u, medio, encendido = 0u;
    const uint32_t trama = 32u * DIV_AUDIO;             /* ciclos de clk por muestra */

    uart_puts("\nKUBIX perip_i2s: autoprueba (DIV_AUDIO = ");
    uart_dec(DIV_AUDIO);
    uart_puts(", FS_REAL = ");
    uart_dec(FS_REAL);
    uart_puts(" Hz)\n");

    /* T1: valores de reset */
    prueba("T1 CONTROL = 0 despues del reset", I2S_CONTROL == 0u);
    prueba("T1 STATUS = EMPTY despues del reset", I2S_STATUS == I2S_ST_EMPTY);
    prueba("T1 CLKDIV = DIV_RESET", I2S_CLKDIV == DIV_AUDIO);

    /* T2: CLKDIV */
    I2S_CLKDIV = 3u;
    prueba("T2 CLKDIV ignora DIV = 3", I2S_CLKDIV == DIV_AUDIO);
    I2S_CLKDIV = 4u;
    prueba("T2 CLKDIV acepta DIV = 4", I2S_CLKDIV == 4u);
    I2S_CLKDIV = DIV_AUDIO;

    /* T3: 1025 escrituras con EN = 0 */
    for (i = 0u; i < PROF_FIFO + 1u; i++)
        I2S_DATA = 0x80u;
    st = I2S_STATUS;
    prueba("T3 1025 escrituras: LEVEL = 1024, FULL = 1, OVERFLOW = 1",
           i2s_level(st) == PROF_FIFO && (st & I2S_ST_FULL) &&
           (st & I2S_ST_OVERFLOW) && !(st & I2S_ST_EMPTY));

    /* T4: CLR_ERR y FLUSH */
    I2S_CONTROL = I2S_CTRL_CLR_ERR;
    prueba("T4 CLR_ERR borra OVERFLOW", !(I2S_STATUS & I2S_ST_OVERFLOW));
    I2S_CONTROL = I2S_CTRL_FLUSH;
    st = I2S_STATUS;
    prueba("T4 FLUSH vacia la FIFO", i2s_level(st) == 0u && (st & I2S_ST_EMPTY));

    /* T5: EN = 1 con la FIFO vacia */
    I2S_CONTROL = I2S_CTRL_EN;
    esperar_ciclos(3u * trama);
    st = I2S_STATUS;
    prueba("T5 FIFO vacia con EN = 1: RUN = 1 y UNDERFLOW = 1",
           (st & I2S_ST_RUN) && (st & I2S_ST_UNDERFLOW));

    /* T6: CLKDIV no cambia con RUN = 1 */
    I2S_CLKDIV = DIV_AUDIO + 2u;
    prueba("T6 CLKDIV no cambia con RUN = 1", I2S_CLKDIV == DIV_AUDIO);

    /* T7: EN = 0 -> RUN = 0 a lo sumo una trama despues */
    I2S_CONTROL = 0u;
    t0 = ciclos();
    while ((I2S_STATUS & I2S_ST_RUN) && ciclos() - t0 < 4u * trama) {
    }
    dt = ciclos() - t0;
    prueba("T7 EN = 0: RUN = 0 en menos de una trama", dt <= trama + 64u);
    I2S_CONTROL = I2S_CTRL_CLR_ERR;
    prueba("T7 CLR_ERR borra UNDERFLOW", !(I2S_STATUS & I2S_ST_UNDERFLOW));

    /* T8: 1024 muestras tardan 1024 tramas en salir */
    for (i = 0u; i < PROF_FIFO; i++)
        I2S_DATA = 0x80u;
    I2S_CONTROL = I2S_CTRL_EN;
    t0 = ciclos();
    while (!(I2S_STATUS & I2S_ST_EMPTY)) {
    }
    dt = ciclos() - t0;
    uart_puts("     1024 muestras en ");
    uart_dec(dt);
    uart_puts(" ciclos (esperado ");
    uart_dec(PROF_FIFO * trama);
    uart_puts(")\n");
    prueba("T8 la FIFO se vacia a FS_REAL (+-1 trama)",
           dt + trama >= PROF_FIFO * trama && dt <= PROF_FIFO * trama + trama);
    I2S_CONTROL = 0u;
    while (I2S_STATUS & I2S_ST_RUN) {
    }
    I2S_CONTROL = I2S_CTRL_CLR_ERR;

    uart_puts(fallas ? "RESULTADO: FALLA (" : "RESULTADO: PASA (");
    uart_dec(fallas);
    uart_puts(" fallas)\nTono de 440 Hz en J16...\n");

    /* Tono continuo: se llena la FIFO y luego se mantiene llena */
    medio = fallas ? FS_REAL / 10u : FS_REAL / 2u;      /* semiperiodo del LED */
    for (i = 0u; i < PROF_FIFO; i++) {
        I2S_DATA = seno[fase >> 24];
        fase += INC_TONO;
    }
    I2S_CONTROL = I2S_CTRL_EN;
    for (;;) {
        i2s_write(seno[fase >> 24]);
        fase += INC_TONO;
        if (++n >= medio) {
            n = 0u;
            encendido ^= 1u;
            led(encendido);
            if (I2S_STATUS & I2S_ST_UNDERFLOW) {        /* no deberia pasar */
                uart_puts("UNDERFLOW durante el tono\n");
                I2S_CONTROL = I2S_CTRL_EN | I2S_CTRL_CLR_ERR;
            }
        }
    }
    return 0;
}
