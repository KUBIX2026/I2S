/* ============================================================================
 * audio_test: prueba de audio_init, audio_play, audio_stop y audio_service
 * ----------------------------------------------------------------------------
 * Usa la imagen de prueba de tools/mkaudio.py --prueba (15 clips, la mayoria
 * con un defecto a proposito). Cada caso declara el resultado esperado; al
 * final imprime "AUDIO_TEST: PASA" o "AUDIO_TEST: FALLA n" por la UART.
 *
 *  id  contenido del clip                         esperado
 *   0  PCM mono 8 bits 44.1 kHz, 300 muestras     OK
 *   1  estereo                                    ERR_FMT
 *   2  16 bits                                    ERR_FMT
 *   3  Fs = 22 050 Hz                             ERR_FMT
 *   4  "data" antes de "fmt "                     ERR_WAV
 *   5  sin chunk "data"                           ERR_WAV
 *   6  "RIFX" en lugar de "RIFF"                  ERR_WAV
 *   7  chunk "LIST" mas largo que el archivo      ERR_WAV
 *   8  "data" con 0 muestras                      ERR_VACIO
 *   9  "LIST" de tamano impar con relleno         OK
 *  10  entrada del directorio con TAM < 44        ERR_DIR
 *  11  entrada con OFF + TAM > AUDIO_TAM          ERR_DIR
 *  12  D mayor que el archivo (WAV truncado)      OK, con N = lo que hay
 *  13  musica: 700 muestras                       OK, en bucle
 *  14  efecto: 200 muestras                       OK
 *
 * Casos (numero que se imprime):
 *   1 audio_play antes de audio_init -> ERR_DESHAB   2 audio_init -> OK
 *   3 nclips = 15          4 id = nclips -> ERR_ID   5 canal invalido -> ERR_ID
 *  10..22 clips 0..12 (tabla de arriba); despues de cada clip valido, 40 + id:
 *         el canal SFX queda libre al terminar
 *  30 audio_play(13, MUS) -> OK        31 la musica sigue activa (bucle)
 *  32 audio_play(14, SFX) -> OK        33 la musica sigue despues del efecto
 *  34 fin[MUS] = 1 despues de audio_stop
 *  35 RUN = 0 (transmisor detenido)    36 underflows = 0    37 overflows = 0
 * ========================================================================== */
#include <stdint.h>
#include "audio.h"
#include "i2s.h"
#include "uart.h"

static uint32_t fallas;

static void caso(uint32_t num, uint32_t obtenido, uint32_t esperado)
{
    uart_puts(obtenido == esperado ? "  OK    " : "  FALLA ");
    uart_dec(num);
    uart_puts(" -> ");
    uart_dec(obtenido);
    if (obtenido != esperado) {
        uart_puts(" (esperado ");
        uart_dec(esperado);
        uart_puts(")");
        fallas++;
    }
    uart_puts("\n");
}

/* Llama audio_service hasta que el canal c termine de sonar */
static void esperar_fin(uint32_t c)
{
    while (!audio_fin(c))
        audio_service();
}

/* Llama audio_service hasta que salgan n muestras mas */
static void esperar_muestras(uint32_t n)
{
    uint32_t t0 = audio_consumidas();
    while (audio_consumidas() - t0 < n)
        audio_service();
}

int main(void)
{
    static const uint8_t esperado[13] = {
        AUDIO_OK, ERR_FMT, ERR_FMT, ERR_FMT, ERR_WAV, ERR_WAV, ERR_WAV,
        ERR_WAV, ERR_VACIO, AUDIO_OK, ERR_DIR, ERR_DIR, AUDIO_OK
    };
    uint32_t id, res;

    uart_puts("\nKUBIX audio_test\n");

    caso(1u, audio_play(0u, AUDIO_SFX), ERR_DESHAB);
    caso(2u, audio_init(), AUDIO_OK);
    caso(3u, audio_nclips(), 15u);
    caso(4u, audio_play(15u, AUDIO_MUS), ERR_ID);
    caso(5u, audio_play(0u, 2u), ERR_ID);

    /* Clips 0..12 en el canal SFX; los validos suenan completos */
    for (id = 0u; id < 13u; id++) {
        res = audio_play(id, AUDIO_SFX);
        caso(10u + id, res, esperado[id]);
        if (res == AUDIO_OK) {
            esperar_fin(AUDIO_SFX);
            caso(40u + id, audio_activo(AUDIO_SFX), 0u);
        }
    }

    /* Musica en bucle, efecto encima y regreso a la musica */
    caso(30u, audio_play(13u, AUDIO_MUS), AUDIO_OK);
    esperar_muestras(1750u);                            /* 2.5 vueltas de 700 */
    caso(31u, audio_activo(AUDIO_MUS), 1u);
    caso(32u, audio_play(14u, AUDIO_SFX), AUDIO_OK);
    esperar_fin(AUDIO_SFX);
    caso(33u, audio_activo(AUDIO_MUS), 1u);
    esperar_muestras(500u);

    /* audio_stop: sin canales activos se vacia la FIFO y se detiene el transmisor */
    audio_stop(AUDIO_MUS);
    caso(34u, audio_fin(AUDIO_MUS), 1u);
    while (I2S_STATUS & I2S_ST_RUN)
        audio_service();
    caso(35u, (I2S_STATUS & I2S_ST_RUN) ? 1u : 0u, 0u);
    caso(36u, audio_err_unf(), 0u);
    caso(37u, audio_err_ovf(), 0u);

    uart_puts(fallas ? "AUDIO_TEST: FALLA " : "AUDIO_TEST: PASA ");
    uart_dec(fallas);
    uart_puts("\n");
    led(fallas == 0u);
    for (;;) {
    }
    return 0;
}
