# Driver del periférico `perip_i2s`

| Archivo | Contenido |
|---|---|
| `i2s.h`, `i2s.c` | Registros de `perip_i2s` (`0x0047_0000`), parámetros (`DIV_AUDIO`, `FS_REAL`, `PROF_FIFO`) y funciones de bajo nivel |
| `audio.h`, `audio.c` | `audio_init`, `audio_play`, `audio_stop` y `audio_service`: los diagramas de flujo de las Hojas 2 y 3 |
| `flash.h`, `flash_spi_ctrl.c` | `flash_leer`: el diálogo con `spi_flash_ctrl` del grupo D (Hoja 3 b) |
| `hal_sonido.h`, `hal_sonido.c` | `initSound` y `playSound` de `include/hal.h` de [software_juegos](https://github.com/KUBIX2026/software_juegos), con sonidos en la RAM o en la flash (KSND), mezcla de 4 voces y `audio_servicio()` |
| `sonidos_vacio.c` | Tabla de RAM vacía, para los programas que solo usan sonidos de la flash (`HAL_SONIDO = 1` en su `config.mk`) |

Los programas que usan el driver están en [`firmware/`](../../../firmware/). La CPU es RV32I sin multiplicación ni división, así que el driver usa solo sumas, corrimientos y comparaciones, y no necesita `libgcc`.

## Bajo nivel: `i2s.h`

| Función | Qué hace |
|---|---|
| `i2s_config(div)` | EN = 0, espera RUN = 0, FLUSH + CLR_ERR y programa CLKDIV. Devuelve 0 si CLKDIV quedó con `div` |
| `i2s_start()`, `i2s_stop()` | EN = 1 / EN = 0 (con EN = 0 la trama en curso termina) |
| `i2s_write(u8)` | Espera mientras FULL = 1 y escribe DATA |
| `i2s_nivel()`, `i2s_put(u8)` | Nivel de la FIFO (LEVEL) y escritura de DATA sin mirar FULL, para quien ya sabe cuánto espacio hay |
| `i2s_clear_errors()` | CLR_ERR sin cambiar EN |

## Audio desde la flash: `audio.h`

```c
audio_init();                         /* una vez, al encender */
audio_play(CLIP_MENUTHEME, AUDIO_MUS);  /* música en bucle */
for (;;) {                            /* lazo del juego, >= 43 veces por segundo */
    audio_service();
    if (disparo) audio_play(CLIP_DISPARA, AUDIO_SFX);
    if (audio_fin(AUDIO_SFX)) { /* el efecto terminó de sonar */ }
}
```

| Función | Diagrama | Resultado |
|---|---|---|
| `audio_init()` | Hoja 2 (a) | `AUDIO_OK`, `ERR_DIV`, `ERR_DIR` o `ERR_FLASH` |
| `audio_play(id, c)` | Hoja 2 (b) | `AUDIO_OK`, `ERR_DESHAB`, `ERR_ID`, `ERR_DIR`, `ERR_WAV`, `ERR_FMT`, `ERR_VACIO`, `ERR_FLASH` o `ERR_OCUPADA` |
| `audio_stop(c)` | Hoja 2 (c) | — |
| `audio_service()` | Hoja 3 (a) | `AUDIO_OK` o `ERR_FLASH` |
| `audio_fin(c)`, `audio_activo(c)`, `audio_consumidas()`, `audio_err_unf()`, `audio_err_ovf()` | variables de la Hoja 2 | consultas para el juego |

- **Nombres:** las variables del recuadro VARIABLES de la Hoja 2 conservan su nombre en `audio.c`: `ini[c]`, `dir[c]`, `r[c]`, `N[c]`, `loop[c]`, `activa[c]`, `pend[c]`, `marca[c]`, `fin[c]`, `audio_ok`, `en_sw`, `nclips`, `escritas`, `err_unf` y `err_ovf`.
- **Formato de la flash:** el que muestra el diagrama [`mapa_audio_flash`](../../../diagramas/mapa_audio_flash.drawio.png). La imagen se arma con [`tools/mkaudio.py`](../../../tools/README.md), que también genera `clips.h` con los ids.

## Interfaz con el grupo D: `flash.h`

- **Direcciones:**
  - Los nombres y la función de los registros (`DIR_INI`, `DIR_FIN`, `LEC`, `DONE`, `DATO`, `LAST`, `BYTES_VAL`, `DATO_LAST`, `BUSY`) son los de `REGISTROS.md` del repo [`KUBIX2026/spi_flash_ctrl`](https://github.com/KUBIX2026/spi_flash_ctrl).
  - Las direcciones de ese archivo **no son múltiplos de 4**. La femtoRV32 corre los bytes de un `sw` según `mem_addr[1:0]` (`femtorv32_quark_un_irq.v`, líneas 344–347), así que una escritura en `DIR_INI` (0x09) llega dañada.
  - En la simulación del SoC, `0x00100008` llegó al módulo como `0x08100808`.
  - Además, GCC parte en accesos de un byte un acceso de 32 bits a una dirección desalineada.
- **Mientras el grupo D decide:** se usan sus direcciones multiplicadas por 4, con la macro `FLASH_OFF(a)`. Si el grupo D define otro mapa, solo cambia esa macro. La propuesta está en [`planificacion/issues_propuestos.md`](../../../planificacion/issues_propuestos.md).
- **Orden de bytes:** el primer byte leído llega en `DATO[31:24]`, y en el último paquete de *m* bytes en `DATO_LAST[8m−1:8m−8]`, como dice la nota de la Hoja 3.
- **Protección extra:** si el módulo entrega más bytes de los pedidos, `flash_leer` termina con `FLASH_FALLA` antes de escribir el byte sobrante.

## Sonido con la API de los juegos: `hal_sonido.h`

`software_juegos` ya define el sonido en `include/hal.h`: `SoundID initSound(const char *filepath)` y `void playSound(SoundID audio_id)`. En el PC las implementa SDL (lee el WAV y lo mezcla en 16 voces); en la rama `#ifdef FPGA` están comentadas. `hal_sonido.c` las implementa sobre `perip_i2s` con la misma firma y el mismo comportamiento, así que el código del juego no cambia:

```c
snd_eat = initSound("../assets/snake_comer.wav");  /* al cargar el juego, igual que en el PC */
while (running) {                                  /* lazo del juego */
    ...
    if (comio) playSound(snd_eat);                 /* vuelve enseguida */
    audio_servicio();                              /* lo único nuevo: una vez por cuadro */
}
```

| Función | Qué hace |
|---|---|
| `initSound(ruta)` | La primera vez arranca el I2S (`i2s_config(DIV_SONIDO)`, 512 muestras de silencio en la FIFO, lee la tabla de la flash y pone EN = 1). Busca el nombre del archivo sin carpeta ni extensión (`"../assets/snake_comer.wav"` → `snake_comer`) primero en la tabla de `sonidos.c` (RAM) y luego en la imagen KSND de la flash. Devuelve su id, o −1 si no está |
| `playSound(id)` | Pone el sonido en la primera de las 4 voces libres. Si están todas ocupadas, reemplaza la primera que no esté en bucle (la voz 0 si no hay música en bucle, como `hal.h`). Con un id inválido no hace nada |
| `sonido_bucle(id)`, `sonido_parar(id)`, `sonido_activo(id)` | Música que se repite sin salto, callar un sonido, saber si sigue sonando |
| `sonido_cantidad()`, `sonido_en_flash()` | Ids válidos (los de la RAM primero, luego los de la flash) y cuántos hay en la flash |
| `audio_servicio()` | Escribe en la FIFO las muestras que faltan para tener `SONIDO_NIVEL` = 512: y = 128 + sat(Σ (x_v − 128)), con sat() recortando a [−128, 127], como `mixSound()` de `hal.h` en 16 bits |
| `sonido_sonando()`, `sonido_muestras()`, `sonido_esperar(n)`, `SONIDO_MS(ms)` | Voces activas, muestras enviadas (el reloj del audio), espera atendiendo el audio y conversión de ms a muestras al compilar |

- **De dónde salen los sonidos:** [`tools/mksonidos.py`](../../../tools/README.md#mksonidospy) convierte WAV en muestras u8: los pasa a mono, los remuestrea con un filtro sinc con ventana de Kaiser y los cuantiza. Hay dos destinos:
  - **RAM** (efectos cortos): `sonidos.c`, que `firmware/Makefile` genera solo cuando el programa tiene `SONIDOS` en su `config.mk`. Ocupa 15 944 B por segundo.
  - **Flash** (música): `mksonidos.py --flash` arma una imagen "KSND" con los nombres y las muestras, por defecto a Fs/2 = 7 971.9 Hz (7 972 B por segundo: unos 6.5 min en los 3 MiB). Se graba con `make musica` + `make flash_musica` en `integracion/colorlight_5a75e`. No usa RAM: cada voz lee de a 64 bytes mientras suena, y al tocarla cada muestra guardada da dos, (x[k−1] + x[k]) / 2 y x[k]. Cambiar las canciones no obliga a recompilar el programa, porque los nombres también van en la flash.
- **Formato KSND:** cabecera de 16 bytes ("KSND", versión 1, cantidad, DIV), una entrada de 48 bytes por clip (nombre de hasta 35 caracteres, desplazamiento, cantidad de muestras y paso 1 o 2) y las muestras. Si la imagen se hizo para otro DIV, o no hay imagen, `hal_sonido` usa solo la RAM. El detalle está en `hal_sonido.h`.
- **La interpolación ×2** es un filtro [½ 1 ½] a 15 943.9 Hz, con respuesta |H(f)| = cos²(π f / Fs): −0.3 dB a 1 kHz, −1.4 dB a 2 kHz y −4.5 dB a 3.5 kHz. Atenúa las réplicas entre 4 y 8 kHz, más cuanto más grave la nota (−28 dB para la réplica de 1 kHz).
- **Frecuencia de muestreo:** con DIV_SONIDO = 49, Fs = 25 MHz / (32 · 49) = 15 943.9 Hz. El MAX98357A solo acepta LRCLK de 8, 16, 32, 44.1, 48, 88.2 y 96 kHz, y dice explícitamente que 11.025, 12, 22.05 y 24 kHz no ([hoja de datos](https://www.analog.com/en/products/max98357a.html)). 15 943.9 Hz cae en el rango de 16 kHz (15.2 a 16.8 kHz).
- **Por qué 16 kHz y no 43.4 kHz:** los efectos de los juegos tienen fundamentales de hasta 1.5 kHz, y el Nyquist de 8 kHz deja pasar hasta el 5.º armónico de la más aguda. La memoria baja a la tercera parte: los WAV de Snake ocupan 1.85 s × 15 943.9 = 29.5 KB, frente a 80 KB a 43.4 kHz.
- **Retardo:** entre `playSound()` y el parlante hay a lo sumo SONIDO_NIVEL / Fs = 512 / 15 943.9 = 32 ms. La UIT (Rec. BT.1359) pone el umbral de detección del sonido atrasado respecto a la imagen en unos 125 ms.
- **Cada cuánto llamar a `audio_servicio()`:** al menos cada 32 ms, o el I2S se queda sin dato (UNDERFLOW, sale silencio). Snake usa cuadros de 16 ms. Si un juego no quiere tocar su `main.c`, la rama FPGA de `readControls()`, que todos los juegos llaman una vez por cuadro, puede llamar a `audio_servicio()`.
- **CPU:** medido en el SoC simulado (ciclos con el PC dentro del lazo de mezcla, por muestra escrita): 83 ciclos sin voces activas y 107 con una, de los 1568 ciclos que hay por muestra (5.3 % y 6.8 %). Cada voz activa suma unos 24 ciclos, así que con las 4 voces se estiman unos 180 ciclos (11 %). Sin multiplicaciones ni divisiones.

### Cómo lo usa software_juegos

1. En `include/hal.h`, en la rama `#ifdef FPGA`, se quitan las dos funciones comentadas y se agrega `#include "hal_sonido.h"`. Las firmas son las mismas, y repetir `typedef int SoundID;` es válido en C11.
2. Se compila `hal_sonido.c` junto con el juego, más el `sonidos.c` de su carpeta de WAV (desde `software_juegos`, con el script de este repo): `python3 <repo I2S>/tools/mksonidos.py -o sonidos.c snake/assets`.
3. Se llama a `audio_servicio()` una vez por cuadro, o dentro de `readControls()` de la rama FPGA.

Memoria que necesitan los sonidos de cada juego a 15 943.9 Hz (salida de `mksonidos.py` con los WAV del repo de juegos):

| Juego | Duración total | Bytes |
|---|---|---|
| Snake | 1.85 s | 29 499 |
| Tetris | 1.56 s | 24 795 |
| Pong | 0.47 s | 7 458 |
| Breakout | 2.95 s | 47 041 |
| Road Fighter | 3.17 s | 50 545 |
| Space Invaders | 3.98 s | 63 463 |

Son solo los sonidos: el código y los sprites del juego también ocupan RAM, así que el tamaño final lo decide integración. Space Invaders ya no cabe en 64 KiB solo con sonidos, y 128 KiB necesitarían 64 bloques DP16KD (el LFE5U-25F tiene 56). Por eso la recomendación para la consola es dejar en RAM solo los efectos más usados y poner el resto en la flash: los juegos llaman `initSound()` igual y `hal_sonido` los encuentra en cualquiera de los dos lugares.

## Memoria

El programa más grande (`audio_test`) usa 3.5 KiB de los 4 KiB de la BRAM. La cadena de llamadas más profunda (`main → audio_play → audio_service → flash_leer`) usa unos 200 bytes de pila (medido con `-fstack-usage`). `common/linker.ld` exige que queden al menos 256.

## Pruebas

| Prueba | Qué verifica | Resultado |
|---|---|---|
| `firmware/i2s_test` en el SoC simulado | Las funciones de bajo nivel y el periférico desde la CPU: T1–T8 | PASA; tono de 440.08 Hz |
| `firmware/audio_test` en el SoC simulado | Los casos de error y de borde de `audio_init` y `audio_play` con 15 WAV defectuosos o válidos; bucle de música, efecto con prioridad y `audio_stop` | PASA en todos los casos |
| `firmware/audio_demo` en el SoC simulado | La música reanuda donde iba y los efectos salen completos y en orden | PASA |
| `firmware/dds_demo` en el SoC simulado | La CPU alcanza a 43.4 kHz con dos canales DDS y mezcla | 0 tramas sin dato en 2.4 s |
| `firmware/musica` en el SoC simulado (16 KiB, flash con 2 WAV cortos de `I2S_Sonidos_8bits` a Fs/2) | Las canciones salen de la flash interpoladas ×2 exactas, con el efecto de la RAM (`dispara_8bit_mono`) sumado y saturado cada 700 ms, en orden, con la pausa de 600 ms entre ellas, y la vuelta vuelve a empezar | PASA; 0 tramas sin dato; nivel mínimo de la FIFO 504 |

Los detalles están en [`integracion/colorlight_5a75e/README.md`](../../../integracion/colorlight_5a75e/README.md).
