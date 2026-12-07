/* ============================================================================
 * audio.h: driver de audio de la consola KUBIX (Equipo I)
 * ----------------------------------------------------------------------------
 * Implementa los diagramas de flujo de cores/i2s/diagramas:
 *   Hoja 2 (a) audio_init()      prepara perip_i2s y lee el directorio "KAUD"
 *   Hoja 2 (b) audio_play(id, c) valida el WAV id y lo asigna al canal c
 *   Hoja 2 (c) audio_stop(c)     detiene el canal c
 *   Hoja 3 (a) audio_service()   rellena la FIFO desde la flash; el juego lo
 *                                llama al menos una vez por cuadro (>= 43 Hz)
 *
 * Formato de la flash (diagramas/mapa_audio_flash): desde AUDIO_BASE,
 *   "KAUD" | NCLIPS | NCLIPS x (OFF, TAM) | archivos WAV completos
 * Todos los enteros son de 32 bits little-endian; OFF es relativo a AUDIO_BASE.
 * Se generan con tools/mkaudio.py.
 * ========================================================================== */
#ifndef AUDIO_H
#define AUDIO_H

#include <stdint.h>

/* Region de audio en la flash (por definir con el grupo D). En la Colorlight
 * 5A-75E (W25Q32, 4 MiB) el bitstream ocupa el primer MiB. */
#ifndef AUDIO_BASE
#define AUDIO_BASE      0x00100000u
#endif
#ifndef AUDIO_TAM
#define AUDIO_TAM       0x00300000u             /* 3 MiB */
#endif
#define NCLIPS_MAX      64u

/* Canales */
#define AUDIO_MUS       0u                      /* musica: se repite */
#define AUDIO_SFX       1u                      /* efecto: una vez, con prioridad */

typedef enum {
    AUDIO_OK = 0,
    ERR_DESHAB,     /* audio_ok = 0: audio_init no termino bien */
    ERR_ID,         /* id >= nclips */
    ERR_DIR,        /* directorio invalido (MAGIC, NCLIPS, OFF o TAM) */
    ERR_WAV,        /* no es RIFF/WAVE, falta "data", chunk truncado o "data" antes de "fmt " */
    ERR_FMT,        /* formato no soportado: no es PCM, mono, 8 bits, FS_AUDIO */
    ERR_VACIO,      /* WAV sin muestras */
    ERR_DIV,        /* CLKDIV no acepto DIV_AUDIO (FCIA_FPGA muy baja) */
    ERR_FLASH,      /* la flash no responde: audio deshabilitado */
    ERR_OCUPADA     /* la flash esta ocupada con otra operacion: reintentar */
} audio_res_t;

audio_res_t audio_init(void);
audio_res_t audio_play(uint32_t id, uint32_t c);
void        audio_stop(uint32_t c);
audio_res_t audio_service(void);

/* Consultas para el juego */
uint32_t audio_nclips(void);
uint32_t audio_fin(uint32_t c);                 /* 1: el WAV del canal c termino de sonar */
uint32_t audio_activo(uint32_t c);              /* 1: faltan muestras por leer en c */
uint32_t audio_consumidas(void);                /* muestras que ya salieron al parlante */
uint32_t audio_err_unf(void);                   /* veces que la CPU llego tarde */
uint32_t audio_err_ovf(void);

#endif
