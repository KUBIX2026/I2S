/* ============================================================================
 * hal_sonido.h: sonido de la consola KUBIX en la FPGA (Equipo I, perip_i2s)
 * ----------------------------------------------------------------------------
 * Implementa en la FPGA las dos funciones de sonido de include/hal.h de
 * software_juegos, con la misma firma y el mismo comportamiento que la
 * version SDL del simulador:
 *
 *   SoundID initSound(const char *filepath);   busca el sonido por su nombre
 *   void    playSound(SoundID audio_id);       lo dispara y vuelve enseguida
 *
 * En el PC, initSound() lee el WAV del disco. En la FPGA no hay archivos; los
 * sonidos estan en uno de dos lugares, y initSound() busca en los dos:
 *
 *   RAM    efectos cortos. tools/mksonidos.py convierte la carpeta de WAV en
 *          sonidos.c (u8 a Fs = 25 MHz / (32 * DIV_SONIDO)) y queda dentro del
 *          firmware. Ocupa 15 944 bytes por segundo de RAM.
 *   flash  musica larga. tools/mksonidos.py --flash arma una imagen "KSND"
 *          (tabla con nombres + muestras u8, a Fs o a Fs/2 = 7 971.9 Hz) que se
 *          graba en la flash desde SONIDO_FLASH_BASE. No usa RAM: se lee de a
 *          SONIDO_BUF bytes mientras suena. Cambiar las canciones no obliga a
 *          recompilar, porque los nombres tambien estan en la flash.
 *
 * initSound("../assets/snake_comer.wav") busca "snake_comer" (nombre sin
 * carpeta ni extension) primero en la RAM y luego en la flash. Un nombre que
 * no esta devuelve SONIDO_INVALIDO (-1) y playSound(-1) no suena, igual que
 * SOUND_INVALID_ID en hal.h. Los ids 0 .. sonidos_cantidad-1 son de la RAM y
 * los siguientes, hasta sonido_cantidad()-1, de la flash.
 *
 * Lo unico nuevo para el juego es audio_servicio(): llena la FIFO del I2S
 * con la mezcla de las voces activas. playSound() no escribe muestras; si
 * nadie llama a audio_servicio() no suena nada. Hay que llamarlo al menos
 * cada SONIDO_NIVEL / Fs = 512 / 15 943.9 Hz = 32 ms: una vez por cuadro
 * del juego alcanza (Snake usa cuadros de 16 ms).
 *
 * Mezcla: hasta SONIDO_VOCES sonidos a la vez; cada muestra de salida es
 *   y = 128 + sat( sum_v (x_v - 128) ),   sat() recorta a [-128, 127]
 * (como mixSound() de hal.h, que suma en 16 bits y recorta). Un sonido
 * guardado a Fs/2 se interpola x2: entre x[k-1] y x[k] sale (x[k-1]+x[k])/2.
 * Si no hay voz libre, el sonido nuevo reemplaza a la primera voz que no
 * este en bucle (la voz 0 si todas lo estan).
 * ========================================================================== */
#ifndef HAL_SONIDO_H
#define HAL_SONIDO_H

#include <stdint.h>
#include "i2s.h"

/* ---------------------------------------------------------------- API de hal.h */
typedef int SoundID;                     /* igual que en include/hal.h */
#define SONIDO_INVALIDO (-1)             /* = SOUND_INVALID_ID de hal.h */

SoundID initSound(const char *filepath);
void    playSound(SoundID audio_id);

/* ---------------------------------------------------------------- extras de la FPGA */
#ifndef DIV_SONIDO
#define DIV_SONIDO   49u      /* Fs = 25e6/(32*49) = 15 943.9 Hz (rango de 16 kHz del MAX98357A) */
#endif
#ifndef SONIDO_VOCES
#define SONIDO_VOCES 4        /* sonidos simultaneos */
#endif
#ifndef SONIDO_NIVEL
#define SONIDO_NIVEL 512u     /* muestras que audio_servicio() deja en la FIFO (32 ms) */
#endif
#ifndef SONIDO_FLASH
#define SONIDO_FLASH 1        /* 0 = solo sonidos en RAM (no lee la flash) */
#endif
#ifndef SONIDO_FLASH_BASE
#define SONIDO_FLASH_BASE 0x00100000u    /* misma region que AUDIO_BASE de audio.h */
#endif
#ifndef SONIDO_BUF
#define SONIDO_BUF   64u      /* bytes que se leen de la flash de una vez, por voz */
#endif

/* Frecuencia de muestreo [Hz] y conversion de milisegundos a muestras.
 * SONIDO_MS solo con constantes: se calcula al compilar (la CPU no tiene
 * multiplicacion ni punto flotante). */
#define SONIDO_FS     ((double)FCIA_FPGA / (32.0 * (DIV_SONIDO)))
#define SONIDO_MS(ms) ((uint32_t)((ms) * SONIDO_FS / 1000.0 + 0.5))

void     sonido_iniciar(void);           /* programa DIV_SONIDO, lee la tabla de la flash
                                            y arranca el I2S; initSound() lo llama solo */
void     audio_servicio(void);           /* llena la FIFO hasta SONIDO_NIVEL muestras */
int      sonido_sonando(void);           /* cuantas voces estan sonando (0 = silencio) */
int      sonido_activo(SoundID id);      /* 1 si ese sonido esta sonando (o en pausa) */
void     sonido_bucle(SoundID id);       /* como playSound, pero se repite (musica) */
void     sonido_parar(SoundID id);       /* calla todas las voces de ese sonido */
void     sonido_pausar(SoundID id);      /* lo congela donde va (la voz sigue ocupada) */
void     sonido_reanudar(SoundID id);    /* sigue desde donde se pauso */
int      sonido_cantidad(void);          /* ids validos: 0 .. sonido_cantidad()-1 */
int      sonido_en_flash(void);          /* sonidos en la flash (0 si no hay imagen KSND) */
uint32_t sonido_muestras(void);          /* muestras enviadas desde el arranque
                                            (reloj del audio: SONIDO_FS por segundo) */
void     sonido_esperar(uint32_t n);     /* espera n muestras atendiendo el audio */

/* ---------------------------------------------------------------- tabla de la RAM (sonidos.c) */
typedef struct {
    const char    *nombre;               /* archivo sin carpeta ni extension */
    const uint8_t *muestras;             /* u8, 128 = silencio */
    uint32_t       n;                    /* cantidad de muestras */
} SonidoDato;

extern const SonidoDato sonidos_tabla[];
extern const int        sonidos_cantidad;

/* ---------------------------------------------------------------- imagen de la flash (KSND) */
/* Todo en little endian, desde SONIDO_FLASH_BASE (lo escribe mksonidos.py --flash):
 *   0x00  "KSND"
 *   0x04  u32 version = 1
 *   0x08  u32 n       clips
 *   0x0C  u32 div     DIV_SONIDO para el que se hizo (si no coincide, se ignora)
 *   0x10  n entradas de 48 bytes:
 *           char nombre[36]  terminado en 0
 *           u32  off         primera muestra, en bytes desde SONIDO_FLASH_BASE
 *           u32  n           cantidad de muestras
 *           u8   paso        1 = a Fs, 2 = a Fs/2 (se interpola x2)
 *           u8   reservado[3]
 *   luego las muestras u8 de cada clip */
#define KSND_CAB      16u
#define KSND_ENTRADA  48u
#define KSND_NOMBRE   36u
#define KSND_MAX      64u

#endif
