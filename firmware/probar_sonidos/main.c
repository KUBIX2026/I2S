/* ============================================================================
 * probar_sonidos: banco de pruebas de hal_sonido con un "guion" de llamadas
 * ----------------------------------------------------------------------------
 * Para probar la libreria como la usaria un juego, sin pensar en ids ni en
 * audio_servicio(): se escribe el guion en guion() con estas funciones y el
 * programa lo repite para siempre.
 *
 *   cancion("nombre")          empieza una cancion (una vez); corta la anterior
 *   cancion_en_bucle("nombre") igual, pero se repite sola
 *   pausar_musica()            la congela donde va
 *   reanudar_musica()          sigue desde ahi
 *   parar_musica()             la corta
 *   efecto("nombre")           suena encima de la musica (hasta 4 sonidos a la vez)
 *   esperar(ms)                deja pasar el tiempo atendiendo el audio (ms constante)
 *   esperar_fin_musica()       espera a que la cancion termine
 *   tocar_todo()               toca, uno tras otro, todo lo que hay en la flash
 *
 * "nombre" es el del archivo WAV sin carpeta ni extension: "mi_cancion" para
 * I2S_sonidos_reproductor/mi_cancion.wav. Si un nombre no esta en la flash, el
 * LED da 3 destellos rapidos y el guion sigue (para saber que hay un error).
 * Los sonidos se graban con:
 *   make musica MUSICA="$HOME/I2S/I2S_sonidos_reproductor" && make flash_musica
 * ========================================================================== */
#include "hal_sonido.h"

#define LED (*(volatile uint32_t *)0x00400010u)   /* encendido = hay musica */

#ifndef ESCALA
#define ESCALA 1                         /* la simulacion lo sube para acortar el guion */
#endif
#define esperar(ms) sonido_esperar(SONIDO_MS((ms) / ESCALA))

/* ------------------------------------------------------------ funciones del banco */
/* (unused: el guion no tiene que usarlas todas) */
#define BANCO static __attribute__((unused))
static SoundID musica = SONIDO_INVALIDO; /* la cancion que esta sonando */

static void nombre_malo(void)            /* 3 destellos rapidos */
{
    for (int k = 0; k < 3; k++) {
        LED = 4u;
        sonido_esperar(SONIDO_MS(80));
        LED = 0u;
        sonido_esperar(SONIDO_MS(80));
    }
}

BANCO void parar_musica(void)
{
    if (musica != SONIDO_INVALIDO)
        sonido_parar(musica);
    musica = SONIDO_INVALIDO;
    LED = 0u;
}

static void empezar(const char *nombre, int bucle)
{
    parar_musica();
    musica = initSound(nombre);
    if (musica == SONIDO_INVALIDO) {
        nombre_malo();
        return;
    }
    if (bucle)
        sonido_bucle(musica);
    else
        playSound(musica);
    LED = 4u;
}

BANCO void cancion(const char *nombre)          { empezar(nombre, 0); }
BANCO void cancion_en_bucle(const char *nombre) { empezar(nombre, 1); }
BANCO void pausar_musica(void)   { sonido_pausar(musica);   LED = 0u; }
BANCO void reanudar_musica(void) { sonido_reanudar(musica); LED = 4u; }

BANCO void efecto(const char *nombre)
{
    SoundID id = initSound(nombre);
    if (id == SONIDO_INVALIDO)
        nombre_malo();
    else
        playSound(id);
}

BANCO void esperar_fin_musica(void)
{
    while (musica != SONIDO_INVALIDO && sonido_activo(musica))
        audio_servicio();
    LED = 0u;
}

BANCO void tocar_todo(void)
{
    for (SoundID id = 0; id < sonido_cantidad(); id++) {
        LED = 4u;
        playSound(id);
        while (sonido_activo(id))
            audio_servicio();
        LED = 0u;
        esperar(500);
    }
}

/* ------------------------------------------------------------ el guion: editar aqui */
/* Cambiar "cancion1", "cancion2" y "efecto1" por los nombres de tus WAV. */
static void guion(void)
{
    cancion("cancion1");                 /* empieza la musica */
    esperar(10000);
    pausar_musica();                     /* 2 s congelada */
    esperar(2000);
    reanudar_musica();                   /* sigue donde iba */
    esperar(5000);
    efecto("efecto1");                   /* un efecto encima de la musica */
    esperar(3000);
    parar_musica();                      /* corte */
    esperar(1000);

    cancion("cancion2");                 /* otra cancion, completa */
    esperar_fin_musica();
    esperar(2000);

    tocar_todo();                        /* y todo lo que haya en la flash */
    esperar(3000);
}

int main(void)
{
    sonido_iniciar();                    /* arranca el I2S y lee la tabla de la flash */
    if (sonido_en_flash() == 0)
        for (;;) {                       /* no hay sonidos: un destello por segundo */
            LED = 4u;
            sonido_esperar(SONIDO_MS(100));
            LED = 0u;
            sonido_esperar(SONIDO_MS(900));
        }

    for (;;)
        guion();
}
