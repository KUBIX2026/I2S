/* ============================================================================
 * hal_sonido.c: initSound / playSound de hal.h sobre perip_i2s (ver hal_sonido.h)
 * ----------------------------------------------------------------------------
 * Cada voz lee sus muestras de [p, fin): la tabla de sonidos.c (RAM) o su
 * bufer de SONIDO_BUF bytes, que se rellena desde la flash cuando se acaba.
 * audio_servicio() lee cuantas muestras hay en la FIFO y escribe las que
 * faltan para llegar a SONIDO_NIVEL. Asi:
 *   - la FIFO nunca se llena (SONIDO_NIVEL = 512 < 1024), y no hay que
 *     esperar FULL muestra por muestra;
 *   - el retardo entre playSound() y el parlante es <= SONIDO_NIVEL / Fs = 32 ms;
 *   - mientras no suena nada se escribe silencio (128) y el I2S nunca se
 *     queda sin dato (UNDERFLOW) si el juego llama a tiempo.
 * Un sonido de la flash a Fs/2 (paso 2) da dos muestras por cada una guardada:
 * (x[k-1] + x[k]) / 2 y x[k] (interpolacion lineal x2).
 * Costo de leer la flash: unos 64 bytes cada 8 ms por cancion a Fs/2, a
 * SCK = 6.25 MHz (unos 100 us por lectura). Sin multiplicaciones ni divisiones.
 * ========================================================================== */
#include "hal_sonido.h"
#if SONIDO_FLASH
#include "flash.h"
#endif

typedef struct {
    const uint8_t *p;                    /* siguiente muestra */
    const uint8_t *fin;                  /* una despues de la ultima disponible */
    const uint8_t *ini;                  /* RAM: comienzo del sonido (bucle) */
    uint32_t       dir, quedan;          /* flash: proxima direccion y bytes que faltan */
    uint32_t       dir0, n0;             /* flash: comienzo y largo (bucle) */
    SoundID        id;
    uint8_t        activa, en_flash, bucle, paso;
    uint8_t        pausada;              /* 1 = no avanza ni suena, pero guarda la posicion */
    uint8_t        media;                /* paso 2: 1 = toca la segunda muestra (x) */
    uint8_t        ant, x;               /* paso 2: muestra guardada anterior y actual */
    uint8_t        buf[SONIDO_BUF];
} Voz;

typedef struct {                         /* entrada de la tabla KSND (48 bytes) */
    char     nombre[KSND_NOMBRE];
    uint32_t off, n;
    uint8_t  paso, reservado[3];
} Entrada;

static Voz      voces[SONIDO_VOCES];
static uint32_t enviadas;                /* muestras escritas en la FIFO */
static int      listo;
static int      n_flash;                 /* clips en la flash */

/* ------------------------------------------------------------------ flash */
#if SONIDO_FLASH
static int leer_flash(uint32_t dir, uint32_t n, void *dest)
{
    for (uint32_t i = 0; i < 2000u; i++) {       /* OCUPADA: se reintenta */
        flash_res_t r = flash_leer(dir, n, (uint8_t *)dest);
        if (r == FLASH_OK)
            return 1;
        if (r == FLASH_FALLA)
            return 0;
    }
    return 0;
}

static int leer_entrada(int i, Entrada *e)
{
    if (!leer_flash(SONIDO_FLASH_BASE + KSND_CAB + (uint32_t)i * KSND_ENTRADA, KSND_ENTRADA, e))
        return 0;
    e->nombre[KSND_NOMBRE - 1] = '\0';
    return 1;
}

static void leer_cabecera(void)
{
    uint32_t c[4];
    n_flash = 0;
    if (!leer_flash(SONIDO_FLASH_BASE, KSND_CAB, c))
        return;                                  /* la flash no responde */
    if (c[0] != 0x444E534Bu || c[1] != 1u)       /* "KSND", version 1 */
        return;                                  /* no hay imagen de sonidos */
    if (c[2] > KSND_MAX || c[3] != DIV_SONIDO)
        return;                                  /* hecha para otra Fs */
    n_flash = (int)c[2];
}
#endif

void sonido_iniciar(void)
{
    if (listo)
        return;
    i2s_config(DIV_SONIDO);              /* EN = 0, FLUSH, CLR_ERR, CLKDIV */
    for (uint32_t i = 0; i < SONIDO_NIVEL; i++)
        i2s_put(0x80);                   /* colchon de silencio antes de EN = 1 */
    enviadas = SONIDO_NIVEL;
#if SONIDO_FLASH
    leer_cabecera();                     /* antes de EN: si tarda, no hay UNDERFLOW */
#endif
    i2s_start();
    listo = 1;
}

/* ------------------------------------------------------------------ nombres */
/* "../assets/snake_comer.wav" -> inicio en 's' y largo 11. Acepta '/' y '\'. */
static const char *nombre_base(const char *ruta, int *largo)
{
    const char *b = ruta, *punto = 0, *c;
    for (c = ruta; *c; c++)
        if (*c == '/' || *c == '\\')
            b = c + 1;
    for (c = b; *c; c++)
        if (*c == '.')
            punto = c;
    *largo = (int)((punto ? punto : c) - b);
    return b;
}

static int igual(const char *a, const char *b, int n)
{
    int k = 0;
    while (k < n && a[k] == b[k])
        k++;
    return k == n && a[k] == '\0';
}

SoundID initSound(const char *filepath)
{
    sonido_iniciar();
    if (!filepath)
        return SONIDO_INVALIDO;
    int n;
    const char *b = nombre_base(filepath, &n);
    for (int i = 0; i < sonidos_cantidad; i++)   /* primero la RAM */
        if (igual(sonidos_tabla[i].nombre, b, n))
            return i;
#if SONIDO_FLASH
    for (int i = 0; i < n_flash; i++) {          /* luego la flash */
        Entrada e;
        if (!leer_entrada(i, &e))
            break;
        if (igual(e.nombre, b, n))
            return sonidos_cantidad + i;
    }
#endif
    return SONIDO_INVALIDO;
}

int sonido_cantidad(void) { return sonidos_cantidad + n_flash; }
int sonido_en_flash(void) { return n_flash; }

/* ------------------------------------------------------------------ voces */
static void arrancar(SoundID id, int bucle)
{
    if (!listo || id < 0 || id >= sonido_cantidad())
        return;
    Voz *v;
    int k = 0;
    while (k < SONIDO_VOCES && voces[k].activa)  /* primera voz libre */
        k++;
    if (k == SONIDO_VOCES) {                     /* todas ocupadas */
        k = 0;
        while (k < SONIDO_VOCES && voces[k].bucle)
            k++;                                 /* la primera que no sea musica en bucle */
        if (k == SONIDO_VOCES)
            k = 0;
    }
    v = &voces[k];
    v->activa = 0;
    v->pausada = 0;
    v->id     = id;
    v->bucle  = (uint8_t)bucle;
    v->media  = 0;
    v->ant    = 0x80;
    if (id < sonidos_cantidad) {
        const SonidoDato *s = &sonidos_tabla[id];
        if (s->n == 0)
            return;
        v->ini = v->p = s->muestras;
        v->fin = s->muestras + s->n;
        v->quedan   = 0;
        v->en_flash = 0;
        v->paso     = 1;
    } else {
#if SONIDO_FLASH
        Entrada e;
        if (!leer_entrada(id - sonidos_cantidad, &e) || e.n == 0)
            return;
        v->dir0 = v->dir = SONIDO_FLASH_BASE + e.off;
        v->n0   = v->quedan = e.n;
        v->p    = v->fin = v->buf;               /* vacio: se llena en la primera muestra */
        v->en_flash = 1;
        v->paso     = (e.paso == 2u) ? 2u : 1u;
#else
        return;
#endif
    }
    v->activa = 1;
}

void playSound(SoundID audio_id)  { arrancar(audio_id, 0); }
void sonido_bucle(SoundID id)     { arrancar(id, 1); }

void sonido_parar(SoundID id)
{
    for (int k = 0; k < SONIDO_VOCES; k++)
        if (voces[k].activa && voces[k].id == id)
            voces[k].activa = 0;
}

static void marcar_pausa(SoundID id, uint8_t p)
{
    for (int k = 0; k < SONIDO_VOCES; k++)
        if (voces[k].activa && voces[k].id == id)
            voces[k].pausada = p;
}

void sonido_pausar(SoundID id)   { marcar_pausa(id, 1); }
void sonido_reanudar(SoundID id) { marcar_pausa(id, 0); }

int sonido_activo(SoundID id)
{
    for (int k = 0; k < SONIDO_VOCES; k++)
        if (voces[k].activa && voces[k].id == id)
            return 1;
    return 0;
}

int sonido_sonando(void)
{
    int n = 0;
    for (int k = 0; k < SONIDO_VOCES; k++)
        if (voces[k].activa)
            n++;
    return n;
}

/* Se acabaron las muestras disponibles: volver a empezar (bucle) o traer el
 * siguiente pedazo de la flash. Devuelve la muestra, o -1 si el sonido termino. */
static int recargar(Voz *v)
{
    if (v->quedan == 0) {
        if (!v->bucle)
            return -1;
        if (!v->en_flash) {
            v->p = v->ini;
            return *v->p++;
        }
        v->dir    = v->dir0;
        v->quedan = v->n0;
    }
#if SONIDO_FLASH
    uint32_t q = (v->quedan < SONIDO_BUF) ? v->quedan : SONIDO_BUF;
    if (!leer_flash(v->dir, q, v->buf))
        return -1;
    v->dir    += q;
    v->quedan -= q;
    v->p   = v->buf;
    v->fin = v->buf + q;
    return *v->p++;
#else
    return -1;
#endif
}

void audio_servicio(void)
{
    if (!listo)
        return;
    uint32_t nivel = i2s_nivel();
    if (nivel >= SONIDO_NIVEL)
        return;
    uint32_t n = SONIDO_NIVEL - nivel;
    enviadas += n;
    do {
        int32_t s = 0;
        for (Voz *v = voces; v < voces + SONIDO_VOCES; v++) {
            if (!v->activa || v->pausada)
                continue;
            int m;
            if (v->paso == 2u && v->media) {     /* segunda muestra: x[k] */
                m = v->x;
                v->ant = v->x;
                v->media = 0;
            } else {
                m = (v->p != v->fin) ? *v->p++ : recargar(v);
                if (m < 0) {
                    v->activa = 0;
                    continue;
                }
                if (v->paso == 2u) {             /* primera muestra: (x[k-1] + x[k]) / 2 */
                    v->x = (uint8_t)m;
                    m = (v->ant + m) >> 1;
                    v->media = 1;
                }
            }
            s += m - 128;
        }
        if (s > 127)
            s = 127;
        else if (s < -128)
            s = -128;
        i2s_put((uint8_t)(s + 128));
    } while (--n);
}

uint32_t sonido_muestras(void)
{
    return enviadas;
}

void sonido_esperar(uint32_t n)
{
    uint32_t t0 = enviadas;
    while (enviadas - t0 < n)
        audio_servicio();
}
