/* ============================================================================
 * audio.c: audio_init, audio_play, audio_stop y audio_service
 * ----------------------------------------------------------------------------
 * Cada bloque esta marcado con la caja del diagrama de flujo que implementa
 * (cores/i2s/diagramas/flujo_2_firmware_init_play y flujo_3_firmware_servicio).
 * La CPU es RV32I sin multiplicacion ni division: solo se usan sumas,
 * corrimientos y comparaciones.
 * ========================================================================== */
#include "audio.h"
#include "flash.h"
#include "i2s.h"

/* ---------------------------------------------------------------- variables
 * Por canal c en {MUS, SFX} (recuadro VARIABLES de la Hoja 2) */
static uint32_t ini[2];     /* direccion de la 1.a muestra */
static uint32_t dir[2];     /* proxima direccion a leer */
static uint32_t r[2];       /* muestras que faltan por leer */
static uint32_t N[2];       /* muestras del WAV */
static uint32_t loop[2];    /* 1 = repetir (MUS) */
static uint32_t activa[2];  /* 1 = falta leer muestras */
static uint32_t pend[2];    /* 1 = falta que suene la cola */
static uint32_t marca[2];   /* valor de escritas al terminar */
static uint32_t fin[2];     /* 1 = el WAV termino de sonar */

/* Globales */
static uint32_t audio_ok, en_sw, nclips, escritas, err_unf, err_ovf;

/* ---------------------------------------------------------------- utilidades
 * Los bufer son de palabras: la femtoRV32 es little-endian, asi que b[i] es el
 * entero x[4i:4i+3] del diagrama sin armarlo byte por byte. */
#define LO16(x) ((x) & 0xFFFFu)
#define HI16(x) ((x) >> 16)

/* Identificadores de 4 caracteres, comparados como enteros little-endian */
#define ID4(a, b, c, d) ((uint32_t)(a) | ((uint32_t)(b) << 8) | \
                         ((uint32_t)(c) << 16) | ((uint32_t)(d) << 24))
#define ID_KAUD ID4('K', 'A', 'U', 'D')
#define ID_RIFF ID4('R', 'I', 'F', 'F')
#define ID_WAVE ID4('W', 'A', 'V', 'E')
#define ID_FMT  ID4('f', 'm', 't', ' ')
#define ID_DATA ID4('d', 'a', 't', 'a')

/* Resultado de flash_leer en audio_play: OCUPADA -> ERR_OCUPADA (el juego
 * puede reintentar); FALLA -> ERR_FLASH y audio_ok <- 0 (nota de la Hoja 2) */
static audio_res_t leer(uint32_t a, uint32_t n, uint8_t *dest)
{
    flash_res_t res = flash_leer(a, n, dest);
    if (res == FLASH_OK)
        return AUDIO_OK;
    if (res == FLASH_OCUPADA)
        return ERR_OCUPADA;
    audio_ok = 0u;
    return ERR_FLASH;
}

/* ============================================================== Hoja 2 (a) */
audio_res_t audio_init(void)
{
    uint32_t d[2];
    uint32_t k, ncl;

    audio_ok = 0u;
    en_sw    = 0u;
    I2S_CONTROL = I2S_CTRL_FLUSH | I2S_CTRL_CLR_ERR;   /* EN = 0, FIFO vacia */

    while (I2S_STATUS & I2S_ST_RUN) {                   /* espera <= 1 trama */
    }

    I2S_CLKDIV = DIV_AUDIO;
    if (I2S_CLKDIV != DIV_AUDIO)
        return ERR_DIV;                                 /* DIV < 4: FCIA_FPGA baja */

    if (flash_leer(AUDIO_BASE, 8u, (uint8_t *)d) != FLASH_OK)
        return ERR_FLASH;                               /* el juego sigue sin sonido */

    if (d[0] != ID_KAUD)
        return ERR_DIR;                                 /* flash sin audio (0xFF...) */
    ncl = d[1];
    if (ncl < 1u || ncl > NCLIPS_MAX)
        return ERR_DIR;

    nclips = ncl;
    for (k = 0u; k < 2u; k++) {
        activa[k] = 0u;
        pend[k]   = 0u;
        fin[k]    = 0u;
    }
    escritas = 0u;
    err_unf  = 0u;
    err_ovf  = 0u;
    audio_ok = 1u;
    return AUDIO_OK;
}

/* ============================================================== Hoja 2 (b) */
audio_res_t audio_play(uint32_t id, uint32_t c)
{
    uint32_t    b[4];
    uint32_t    off, tam, p, fin_arch, cid, sz, fmt_ok, p_datos, n;
    audio_res_t res;

    if (!audio_ok)
        return ERR_DESHAB;
    if (id >= nclips || c > AUDIO_SFX)
        return ERR_ID;

    /* Entrada del directorio: OFF | TAM */
    res = leer(AUDIO_BASE + 8u + (id << 3), 8u, (uint8_t *)b);
    if (res != AUDIO_OK) return res;
    off = b[0];
    tam = b[1];
    if (off > AUDIO_TAM || tam > AUDIO_TAM - off || tam < 44u)
        return ERR_DIR;                                 /* OFF + TAM <= AUDIO_TAM y TAM >= 44 */

    p        = AUDIO_BASE + off;
    fin_arch = p + tam;

    /* Encabezado RIFF/WAVE */
    res = leer(p, 12u, (uint8_t *)b);
    if (res != AUDIO_OK) return res;
    if (b[0] != ID_RIFF || b[2] != ID_WAVE)
        return ERR_WAV;

    p      = p + 12u;
    fmt_ok = 0u;

    /* Recorre los chunks hasta encontrar "data" */
    for (;;) {
        if (p + 8u > fin_arch)
            return ERR_WAV;                             /* no hay chunk "data" */
        res = leer(p, 8u, (uint8_t *)b);
        if (res != AUDIO_OK) return res;
        cid = b[0];
        sz  = b[1];

        if (cid == ID_DATA)
            break;                                      /* -> (A) */

        if (sz > fin_arch - (p + 8u))
            return ERR_WAV;                             /* chunk truncado */

        if (cid == ID_FMT) {
            res = leer(p + 8u, 16u, (uint8_t *)b);
            if (res != AUDIO_OK) return res;
            if (sz < 16u ||
                LO16(b[0]) != 1u ||                     /* formato = 1 (PCM) */
                HI16(b[0]) != 1u ||                     /* canales = 1 */
                b[1]       != FS_AUDIO ||               /* Fs = FS_AUDIO */
                HI16(b[3]) != 8u)                       /* bits = 8 */
                return ERR_FMT;
            fmt_ok = 1u;
        }
        p = p + 8u + sz + (sz & 1u);                    /* salta el chunk y su relleno */
    }

    /* (A) "data" encontrado */
    if (!fmt_ok)
        return ERR_WAV;                                 /* "data" antes de "fmt " */
    p_datos = p + 8u;
    n = fin_arch - p_datos;                             /* N = min(D, fin_arch - p_datos) */
    if (sz < n)
        n = sz;
    if (n == 0u)
        return ERR_VACIO;

    ini[c]    = p_datos;
    dir[c]    = p_datos;
    r[c]      = n;
    N[c]      = n;
    loop[c]   = (c == AUDIO_MUS);
    fin[c]    = 0u;
    pend[c]   = 0u;
    activa[c] = 1u;

    audio_service();                                    /* precarga la FIFO y arranca */
    return AUDIO_OK;
}

/* ============================================================== Hoja 2 (c) */
void audio_stop(uint32_t c)
{
    if (c > AUDIO_SFX)
        return;
    activa[c] = 0u;
    pend[c]   = 0u;
    fin[c]    = 1u;
    if (!activa[AUDIO_MUS] && !activa[AUDIO_SFX])
        I2S_CONTROL = en_sw | I2S_CTRL_FLUSH;           /* descarta lo que quedaba */
}

/* ============================================================== Hoja 3 (a) */
audio_res_t audio_service(void)
{
    uint32_t st, nivel, consumidas, libres, c, q, k;
    flash_res_t res;

    if (!audio_ok)
        return AUDIO_OK;

    st    = I2S_STATUS;
    nivel = i2s_level(st);

    if (st & I2S_ST_OVERFLOW)
        err_ovf++;                                      /* no deberia ocurrir: q <= libres */
    if ((st & I2S_ST_UNDERFLOW) && (activa[AUDIO_MUS] || activa[AUDIO_SFX]))
        err_unf++;                                      /* la CPU llego tarde: sono silencio */
    if (st & (I2S_ST_UNDERFLOW | I2S_ST_OVERFLOW))
        I2S_CONTROL = en_sw | I2S_CTRL_CLR_ERR;         /* borra las banderas; EN no cambia */

    consumidas = escritas - nivel;                      /* resta modulo 2^32 */

    for (k = 0u; k < 2u; k++) {                         /* para c en {SFX, MUS} */
        c = AUDIO_SFX - k;
        if (pend[c] && (int32_t)(consumidas - marca[c]) >= 0) {
            fin[c]  = 1u;                               /* senal de terminacion */
            pend[c] = 0u;
        }
    }

    libres = PROF_FIFO - nivel;

    while (libres > 0u) {
        if (activa[AUDIO_SFX])      c = AUDIO_SFX;      /* SFX tiene prioridad */
        else if (activa[AUDIO_MUS]) c = AUDIO_MUS;
        else break;

        q = (r[c] < libres) ? r[c] : libres;
        res = flash_leer(dir[c], q, FLASH_A_FIFO);      /* flash -> DATA -> FIFO */
        if (res == FLASH_FALLA) {
            I2S_CONTROL = 0u;
            en_sw    = 0u;
            audio_ok = 0u;
            return ERR_FLASH;                           /* audio deshabilitado */
        }
        if (res == FLASH_OCUPADA)
            break;                                      /* se reintenta en el proximo cuadro */

        dir[c]   += q;
        r[c]     -= q;
        escritas += q;
        libres   -= q;

        if (r[c] == 0u) {                               /* fin de lectura del WAV */
            if (loop[c]) {
                dir[c] = ini[c];                        /* la musica vuelve a empezar */
                r[c]   = N[c];
            } else {
                activa[c] = 0u;
                marca[c]  = escritas;
                pend[c]   = 1u;                         /* falta que suene la cola */
            }
        }
    }

    /* Control del transmisor */
    st = I2S_STATUS;
    if (!en_sw && i2s_level(st) > 0u) {
        I2S_CONTROL = I2S_CTRL_EN;                      /* arranque: ya hay muestras */
        en_sw = 1u;
    } else if (en_sw && !activa[AUDIO_MUS] && !activa[AUDIO_SFX] && i2s_level(st) == 0u) {
        I2S_CONTROL = 0u;                               /* parada: la trama termina */
        en_sw = 0u;
    }
    return AUDIO_OK;
}

/* ---------------------------------------------------------------- consultas */
uint32_t audio_nclips(void)        { return audio_ok ? nclips : 0u; }
uint32_t audio_fin(uint32_t c)     { return (c <= AUDIO_SFX) ? fin[c] : 0u; }
uint32_t audio_activo(uint32_t c)  { return (c <= AUDIO_SFX) ? activa[c] : 0u; }
uint32_t audio_consumidas(void)    { return escritas - i2s_level(I2S_STATUS); }
uint32_t audio_err_unf(void)       { return err_unf; }
uint32_t audio_err_ovf(void)       { return err_ovf; }
