/* ============================================================================
 * dds_demo: sintesis DDS del Equipo I sobre perip_i2s
 * ----------------------------------------------------------------------------
 * Es el programa que escribio el equipo (tabla de seno de 256 puntos, dos
 * canales, usar(cmd) y mezcla >> 1), adaptado al periferico real:
 *   - registros del README (DATA en 0x8, FULL en el bit 17 de STATUS) por
 *     medio de cores/i2s/firmware/i2s.h;
 *   - DATA recibe un byte u8 (0x80 = silencio): int16 -> u8 = (m >> 8) ^ 0x80;
 *   - FS es FS_REAL = 25 MHz / (32 * 18) = 43 402.8 Hz;
 *   - las duraciones se guardan en muestras y las calcula el compilador
 *     (la femtoRV32 es RV32I, sin multiplicacion ni division).
 * Cada 2 s dispara usar(3): el efecto suena mezclado con la melodia.
 * ========================================================================== */
#include <stdint.h>
#include "i2s.h"
#include "uart.h"

/* inc = f * 2^32 / FS_REAL;  n = ms * FS_REAL / 1000  (constantes de compilacion) */
#define FREQ_TO_INC(f)    ((uint32_t)((((uint64_t)(f) << 32) * (32u * DIV_AUDIO)) / FCIA_FPGA))
#define MS_TO_SAMPLES(ms) ((uint32_t)(((uint64_t)(ms) * FCIA_FPGA + 16000u * DIV_AUDIO) / (32000u * DIV_AUDIO)))

static const int16_t sin_lut[256] = {
       0,   804,  1608,  2410,  3212,  4011,  4808,  5602,  6393,  7179,  7962,  8739,  9512, 10278, 11039, 11793,
   12539, 13279, 14010, 14732, 15446, 16151, 16846, 17530, 18204, 18868, 19519, 20159, 20787, 21403, 22005, 22594,
   23170, 23731, 24279, 24811, 25329, 25832, 26319, 26790, 27245, 27683, 28105, 28510, 28898, 29268, 29621, 29956,
   30273, 30571, 30852, 31113, 31356, 31580, 31785, 31971, 32137, 32285, 32412, 32521, 32609, 32678, 32728, 32757,
   32767, 32757, 32728, 32678, 32609, 32521, 32412, 32285, 32137, 31971, 31785, 31580, 31356, 31113, 30852, 30571,
   30273, 29956, 29621, 29268, 28898, 28510, 28105, 27683, 27245, 26790, 26319, 25832, 25329, 24811, 24279, 23731,
   23170, 22594, 22005, 21403, 20787, 20159, 19519, 18868, 18204, 17530, 16846, 16151, 15446, 14732, 14010, 13279,
   12539, 11793, 11039, 10278,  9512,  8739,  7962,  7179,  6393,  5602,  4808,  4011,  3212,  2410,  1608,   804,
       0,  -804, -1608, -2410, -3212, -4011, -4808, -5602, -6393, -7179, -7962, -8739, -9512,-10278,-11039,-11793,
  -12539,-13279,-14010,-14732,-15446,-16151,-16846,-17530,-18204,-18868,-19519,-20159,-20787,-21403,-22005,-22594,
  -23170,-23731,-24279,-24811,-25329,-25832,-26319,-26790,-27245,-27683,-28105,-28510,-28898,-29268,-29621,-29956,
  -30273,-30571,-30852,-31113,-31356,-31580,-31785,-31971,-32137,-32285,-32412,-32521,-32609,-32678,-32728,-32757,
  -32767,-32757,-32728,-32678,-32609,-32521,-32412,-32285,-32137,-31971,-31785,-31580,-31356,-31113,-30852,-30571,
  -30273,-29956,-29621,-29268,-28898,-28510,-28105,-27683,-27245,-26790,-26319,-25832,-25329,-24811,-24279,-23731,
  -23170,-22594,-22005,-21403,-20787,-20159,-19519,-18868,-18204,-17530,-16846,-16151,-15446,-14732,-14010,-13279,
  -12539,-11793,-11039,-10278, -9512, -8739, -7962, -7179, -6393, -5602, -4808, -4011, -3212, -2410, -1608,  -804
};

typedef struct {
    uint32_t phase_inc;
    uint32_t samples;
} Note;

#define NOTE(f, ms) { FREQ_TO_INC(f), MS_TO_SAMPLES(ms) }

static const Note Melodia_1[] = {
    NOTE(262, 250),   /* Do4 */
    NOTE(330, 250),   /* Mi4 */
    NOTE(392, 250),   /* Sol4 */
    NOTE(523, 500)    /* Do5 */
};

static const Note Evento_1[] = {
    NOTE(988,   80),  /* Si5 */
    NOTE(1319, 200)   /* Mi6 */
};

typedef struct {
    const Note *notes;
    uint32_t num_notes;
    uint32_t note_idx;
    uint32_t samples_left;
    uint32_t phase_acc;
    uint32_t phase_inc;
    uint8_t  loop;
    uint8_t  active;
} AudioChannel;

static AudioChannel canal_bucle;
static AudioChannel canal_evento;
static uint8_t Modo_Bucle    = 0;
static uint8_t Evento_Activo = 0;

static void cargar_canal(AudioChannel *ch, const Note *melody, uint32_t len, uint8_t loop)
{
    ch->notes        = melody;
    ch->num_notes    = len;
    ch->note_idx     = 0;
    ch->phase_acc    = 0;
    ch->phase_inc    = melody[0].phase_inc;
    ch->samples_left = melody[0].samples;
    ch->loop         = loop;
    ch->active       = 1;
}

/* usar(x): 1 = bucle, 2 = evento solo, 3 = evento encima del bucle, otro = parar */
static void usar(uint8_t comando)
{
    if (comando == 1) {
        Modo_Bucle = 1;
        cargar_canal(&canal_bucle, Melodia_1, sizeof(Melodia_1) / sizeof(Note), 1);
    } else if (comando == 2) {
        Modo_Bucle = 0;
        cargar_canal(&canal_evento, Evento_1, sizeof(Evento_1) / sizeof(Note), 0);
    } else if (comando == 3) {
        Evento_Activo = 1;
        cargar_canal(&canal_evento, Evento_1, sizeof(Evento_1) / sizeof(Note), 0);
    } else {
        Modo_Bucle = 0;
        Evento_Activo = 0;
        canal_bucle.active = 0;
        canal_evento.active = 0;
    }
}

static int16_t calcular_siguiente_muestra(AudioChannel *ch)
{
    if (!ch->active) return 0;
    if (ch->samples_left == 0) {
        ch->note_idx++;
        if (ch->note_idx >= ch->num_notes) {
            if (ch->loop) {
                ch->note_idx = 0;
            } else {
                ch->active = 0;
                return 0;
            }
        }
        ch->phase_inc    = ch->notes[ch->note_idx].phase_inc;
        ch->samples_left = ch->notes[ch->note_idx].samples;
    }
    ch->samples_left--;
    if (ch->phase_inc == 0) return 0;
    ch->phase_acc += ch->phase_inc;
    return sin_lut[ch->phase_acc >> 24];
}

/* Rombo FIFO_LLena del diagrama del equipo: i2s_write espera mientras FULL = 1 */
static void enviar_a_fifo(int16_t muestra)
{
    i2s_write((uint8_t)(((uint16_t)muestra >> 8) ^ 0x80u));
}

static void paso_de_audio(void)
{
    int16_t Muestra_Bucle, Muestra_evento, Muestra_Mix;

    if (Modo_Bucle) {
        Muestra_Bucle = calcular_siguiente_muestra(&canal_bucle);
        if (Evento_Activo) {
            Muestra_evento = calcular_siguiente_muestra(&canal_evento);
            if (!canal_evento.active) Evento_Activo = 0;
            Muestra_Mix = (Muestra_evento >> 1) + (Muestra_Bucle >> 1);
        } else {
            Muestra_Mix = Muestra_Bucle;
        }
        enviar_a_fifo(Muestra_Mix);
    } else if (canal_evento.active) {
        Muestra_evento = calcular_siguiente_muestra(&canal_evento);
        enviar_a_fifo(Muestra_evento);
    }
}

int main(void)
{
    uint32_t contador = 0, encendido = 0, unf = 0;

    uart_puts("\nKUBIX dds_demo\n");
    i2s_config(DIV_AUDIO);
    usar(1);
    while (!(I2S_STATUS & I2S_ST_FULL))                 /* prellenar la FIFO */
        paso_de_audio();
    i2s_start();

    for (;;) {
        paso_de_audio();
        if (++contador >= MS_TO_SAMPLES(2000)) {        /* cada 2 s: evento */
            contador = 0;
            usar(3);
            encendido ^= 1u;
            led(encendido);
            if (I2S_STATUS & I2S_ST_UNDERFLOW) {        /* la CPU no alcanzo */
                unf++;
                uart_puts("UNDERFLOW ");
                uart_dec(unf);
                uart_puts("\n");
                i2s_clear_errors();
            }
        }
    }
    return 0;
}
