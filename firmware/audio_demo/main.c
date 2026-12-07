/* ============================================================================
 * audio_demo: reproduce los WAV de la flash con el driver de audio
 * ----------------------------------------------------------------------------
 * Hace lo que hara el juego: audio_init() una vez, audio_play() cuando pasa
 * algo y audio_service() en cada vuelta del lazo principal.
 *   - Musica (canal MUS, en bucle): CLIPS_MUS_PRIMERO ...
 *   - Cada DEMO_PERIODO_MS dispara el siguiente efecto (canal SFX). La musica
 *     se pausa mientras suena el efecto y sigue donde iba (Hoja 3).
 *   - Despues de recorrer todos los efectos cambia de pista de musica.
 * Los ids salen de clips.h, que genera tools/mkaudio.py junto con audio.bin.
 *
 * LED: cambia con cada efecto. Si audio_init falla, el LED da tantos
 * destellos como el codigo de error (audio.h) y se repite.
 * UART (57600 8N1): eventos y contadores de error.
 * ========================================================================== */
#include <stdint.h>
#include "audio.h"
#include "i2s.h"
#include "uart.h"
#include "clips.h"

#ifndef DEMO_PERIODO_MS
#define DEMO_PERIODO_MS 2500u
#endif
/* muestras entre efectos (constante de compilacion, sin division en la CPU) */
#define DEMO_PERIODO  ((uint32_t)(((uint64_t)DEMO_PERIODO_MS * FS_REAL) / 1000u))

static const char *const nombres_res[] = {
    "OK", "ERR_DESHAB", "ERR_ID", "ERR_DIR", "ERR_WAV", "ERR_FMT",
    "ERR_VACIO", "ERR_DIV", "ERR_FLASH", "ERR_OCUPADA"
};

static void reportar(const char *que, uint32_t id, audio_res_t res)
{
    uart_puts(que);
    uart_dec(id);
    uart_puts(": ");
    uart_puts(nombres_res[res]);
    uart_puts("\n");
}

static void esperar(uint32_t n)
{
    volatile uint32_t i;
    for (i = 0u; i < n; i++) {
    }
}

/* Destellos del LED con el codigo de error de audio_init, para siempre */
static void error_fatal(audio_res_t res)
{
    uint32_t k;
    for (;;) {
        for (k = 0u; k < (uint32_t)res; k++) {
            led(1u); esperar(400000u);
            led(0u); esperar(400000u);
        }
        esperar(2000000u);
    }
}

int main(void)
{
    audio_res_t res;
    uint32_t sfx = 0u, mus = 0u, proximo, led_on = 0u;
    uint32_t reportado = 0u;

    uart_puts("\nKUBIX audio_demo\n");
    res = audio_init();
    reportar("audio_init, clips = ", audio_nclips(), res);
    if (res != AUDIO_OK)
        error_fatal(res);

    res = audio_play(CLIPS_MUS_PRIMERO, AUDIO_MUS);
    reportar("MUS ", CLIPS_MUS_PRIMERO, res);
    proximo = DEMO_PERIODO;

    for (;;) {
        res = audio_service();
        if (res != AUDIO_OK)
            reportar("audio_service ", 0u, res);

        if ((int32_t)(audio_consumidas() - proximo) >= 0) {
            proximo += DEMO_PERIODO;
            res = audio_play(CLIPS_SFX_PRIMERO + sfx, AUDIO_SFX);
            reportar("SFX ", CLIPS_SFX_PRIMERO + sfx, res);
            led_on ^= 1u;
            led(led_on);
            reportado = 0u;
            if (++sfx >= CLIPS_SFX_N) {                 /* vuelta completa de efectos */
                sfx = 0u;
                if (CLIPS_MUS_N > 1u) {
                    mus = (mus + 1u >= CLIPS_MUS_N) ? 0u : mus + 1u;
                    res = audio_play(CLIPS_MUS_PRIMERO + mus, AUDIO_MUS);
                    reportar("MUS ", CLIPS_MUS_PRIMERO + mus, res);
                }
            }
        }

        if (audio_fin(AUDIO_SFX) && !reportado) {       /* senal de terminacion */
            reportado = 1u;
            uart_puts("  fin del efecto; underflows = ");
            uart_dec(audio_err_unf());
            uart_puts("\n");
        }
    }
    return 0;
}
