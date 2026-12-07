/* ============================================================================
 * musica: toca todas las canciones de la flash, una tras otra, con efectos
 * de la RAM encima (como la musica de fondo de un juego)
 * ----------------------------------------------------------------------------
 * Las canciones se graban aparte, sin recompilar este programa:
 *   cd integracion/colorlight_5a75e
 *   make musica MUSICA="$HOME/Downloads/kino_completo.wav $HOME/musica/"
 *   make flash_musica
 * mksonidos.py las pasa a 7 971.9 Hz (Fs/2) y escribe la tabla con sus
 * nombres; hal_sonido las encuentra por nombre con initSound() o por id.
 *
 * Mientras suena una cancion el programa corre un lazo de cuadros de 16 ms,
 * como un juego, y cada EFECTO_MS toca el efecto "dispara" desde la RAM
 * (I2S_Sonidos_8bits/dispara_8bit_mono.wav, ver config.mk): la mezcla es la
 * misma que en el juego. Si no hay canciones en la flash, el LED da un
 * destello por segundo.
 * ========================================================================== */
#include "hal_sonido.h"

#ifndef EFECTO_MS
#define EFECTO_MS 2000u                  /* un efecto cada 2 s durante la cancion */
#endif
#ifndef PAUSA_MS
#define PAUSA_MS  1000u                  /* silencio entre canciones */
#endif
#define CUADRO_MS 16u
#define LED (*(volatile uint32_t *)0x00400010u)   /* encendido = suena una cancion */

static SoundID snd_eat;

static void sin_canciones(void)
{
    for (;;) {                           /* destello de 100 ms cada segundo */
        LED = 4u;
        sonido_esperar(SONIDO_MS(100));
        LED = 0u;
        sonido_esperar(SONIDO_MS(900));
    }
}

int main(void)
{
    snd_eat = initSound("../I2S_Sonidos_8bits/dispara_8bit_mono.wav");  /* RAM; tambien arranca el I2S */

    if (sonido_en_flash() == 0)
        sin_canciones();                 /* falta make musica + make flash_musica */

    for (;;) {
        /* Las canciones de la flash tienen los ids sonidos_cantidad .. sonido_cantidad()-1.
         * Un juego usaria el nombre: initSound("../musica/kino_completo.wav"). */
        for (SoundID id = sonidos_cantidad; id < sonido_cantidad(); id++) {
            playSound(id);
            LED = 4u;
            uint32_t proximo = sonido_muestras() + SONIDO_MS(EFECTO_MS);
            while (sonido_activo(id)) {                 /* lazo del "juego" */
                if ((int32_t)(sonido_muestras() - proximo) >= 0) {
                    playSound(snd_eat);
                    proximo += SONIDO_MS(EFECTO_MS);
                }
                audio_servicio();
                sonido_esperar(SONIDO_MS(CUADRO_MS));
            }
            LED = 0u;
            sonido_esperar(SONIDO_MS(PAUSA_MS));
        }
    }
}
