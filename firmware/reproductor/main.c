/* ============================================================================
 * reproductor: toca en bucle todos los sonidos que haya en la flash, uno tras
 * otro, con PAUSA_MS de silencio entre ellos.
 * ----------------------------------------------------------------------------
 * Los WAV se graban aparte, sin recompilar este programa:
 *   cd integracion/colorlight_5a75e
 *   make musica MUSICA="$HOME/Downloads/wav_flash"     (carpeta con los .wav)
 *   make flash_musica
 * Suenan en orden alfabetico del nombre del archivo (01_..., 02_... para
 * elegir el orden). Si no hay sonidos en la flash, el LED da un destello por
 * segundo.
 * ========================================================================== */
#include "hal_sonido.h"

#ifndef PAUSA_MS
#define PAUSA_MS 1000                    /* silencio entre sonidos */
#endif

/* LED de la placa: bit 2 del registro de control de perip_uart (0x0040_0010).
 * Se enciende mientras suena un sonido (en algunas placas esta invertido). */
#define LED (*(volatile uint32_t *)0x00400010u)

/* Toca un sonido completo y luego PAUSA_MS de silencio */
static void tocar(SoundID id)
{
    LED = 4u;
    playSound(id);
    while (sonido_sonando())
        audio_servicio();
    LED = 0u;
    sonido_esperar(SONIDO_MS(PAUSA_MS));
}

int main(void)
{
    sonido_iniciar();                    /* arranca el I2S y lee la tabla de la flash */

    if (sonido_en_flash() == 0) {        /* falta make musica + make flash_musica */
        for (;;) {
            LED = 4u;
            sonido_esperar(SONIDO_MS(100));
            LED = 0u;
            sonido_esperar(SONIDO_MS(900));
        }
    }

    for (;;)                             /* ids 0 .. sonido_cantidad()-1: todos de la flash */
        for (SoundID id = 0; id < sonido_cantidad(); id++)
            tocar(id);
}
