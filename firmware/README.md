# Firmware de prueba e integración

Programas en C para el SoC femtoRV32 con `perip_i2s`. Usan el driver de [`cores/i2s/firmware/`](../cores/i2s/firmware/) y corren desde la BRAM de 4 KiB del curso, salvo `musica`, que pide 16 KiB en su `config.mk` para el efecto que lleva en la RAM.

| Programa | Qué hace | Necesita la flash |
|---|---|---|
| `i2s_test/` | Autoprueba del periférico desde la CPU (T1–T8: reset, CLKDIV, FIFO llena, CLR_ERR, FLUSH, UNDERFLOW, RUN y velocidad de vaciado medida con `rdcycle`). Después toca un tono de 440 Hz desde una tabla en memoria. LED: 1 Hz si pasa, 5 Hz si falla | No |
| `audio_demo/` | Lo que hará el juego: `audio_init`, música en bucle y un efecto cada 2.5 s con `audio_play` y `audio_service`. Usa `clips.h`, que genera `make audio` | Sí: `audio.bin` en 0x100000 |
| `audio_test/` | Casos de error y de borde de `audio_init`, `audio_play`, `audio_stop` y `audio_service` con la imagen `prueba.bin` (15 WAV, casi todos con un defecto a propósito). Imprime `AUDIO_TEST: PASA` | Sí: `prueba.bin` en 0x100000 |
| `dds_demo/` | El programa DDS del equipo (tabla de seno, dos canales, `usar()` y mezcla `>> 1`) adaptado al periférico real a 43.4 kHz | No |
| `musica/` | Todas las canciones de la flash (imagen KSND, `make musica` + `make flash_musica`), una tras otra, con el efecto "dispara" de la RAM (`I2S_Sonidos_8bits/dispara_8bit_mono.wav`) cada 2 s encima, en un lazo de cuadros de 16 ms como el de un juego | Sí: las canciones; el efecto va en una RAM de 16 KiB |
| `reproductor/` | Todo lo que haya en la flash (KSND), uno tras otro con 1 s de silencio, en bucle. Probado en la placa | Sí: los sonidos (cabe en la BRAM de 4 KiB) |
| `probar_sonidos/` | Un guion de llamadas a `hal_sonido` (`cancion("x")`, `pausar_musica()`, `efecto("y")`, `tocar_todo()`...) para probar la librería como la usaría un juego. 3 destellos rápidos si un nombre no está en la flash | Sí: los sonidos (cabe en la BRAM de 4 KiB) |
| `common/` | Arranque (`start.S`), `linker.ld`, salida por la UART (`uart.c`) y `bin2hex.py` | — |

## Compilar

```bash
sudo pacman -S --needed riscv64-elf-gcc riscv64-elf-binutils   # Arch
# sudo apt install gcc-riscv64-unknown-elf                     # Ubuntu
make PROG=i2s_test           # -> build/i2s_test/firmware.hex
make all_progs               # los 7: i2s_test audio_demo audio_test dds_demo musica reproductor probar_sonidos
make PROG=musica             # convierte el WAV de config.mk en build/musica/sonidos.c y compila
```

- **Salida:** `build/<PROG>/` contiene el `.elf`, el desensamblado (`.lst`), el mapa de memoria (`.map`) y `firmware.hex`: `RAM_KIB × 256` palabras para `$readmemh` (1024 con la BRAM de 4 KiB del curso).
- **`config.mk` por programa:** si la carpeta del programa tiene uno, el Makefile lo lee. `RAM_KIB` cambia el tamaño de la RAM (el linker y el SoC usan el mismo valor). `SONIDOS` es una carpeta o lista de WAV que [`tools/mksonidos.py`](../tools/README.md) convierte en `sonidos.c` antes de compilar, y `DIV_SONIDO` fija la frecuencia de muestreo de esos sonidos.
- **Toolchain:** se detecta sola (`riscv64-elf-` o `riscv64-unknown-elf-`); también se puede fijar con `CROSS=`.
- **Bitstream:** el firmware va dentro del bitstream, porque la BRAM se inicializa al sintetizar. El flujo completo (firmware → bitstream → FPGA) está en [`integracion/colorlight_5a75e/`](../integracion/colorlight_5a75e/README.md).

Tamaños:

| Programa | RAM | Código y datos | `.bss` |
|---|---|---|---|
| `i2s_test` | 4 KiB | 2496 B | 8 B |
| `audio_demo` | 4 KiB | 3208 B | 100 B |
| `audio_test` | 4 KiB | 3449 B | 107 B |
| `dds_demo` | 4 KiB | 1816 B | 68 B |
| `musica` | 16 KiB | 11 318 B (8 610 de muestras) | 438 B |
| `reproductor` | 4 KiB | 2 100 B | 432 B |
| `probar_sonidos` | 4 KiB | 3 060 B | 432 B |

El `.bss` de los programas con `hal_sonido` son las 4 voces, cada una con su búfer de 64 bytes para la flash.

## `musica`, `reproductor` y `probar_sonidos`: la API de los juegos

Los tres usan `hal_sonido`, que implementa en la FPGA `initSound()` y `playSound()` de `include/hal.h` de [software_juegos](https://github.com/KUBIX2026/software_juegos) con la misma firma:

```c
snd_eat = initSound("../I2S_Sonidos_8bits/dispara_8bit_mono.wav");  /* busca "dispara_8bit_mono" */
...
playSound(snd_eat);                       /* lo dispara y vuelve enseguida */
audio_servicio();                         /* una vez por cuadro: llena la FIFO */
```

- **Nombres:** `initSound` busca el nombre del archivo sin carpeta ni extensión, primero en la RAM (`sonidos.c`, de `SONIDOS` en `config.mk`) y luego en la imagen KSND de la flash.
- **Canciones:** se graban sin recompilar, desde `integracion/colorlight_5a75e`: `make musica MUSICA=../../I2S_sonidos_reproductor` y `make flash_musica`.
- **Otro efecto en `musica`:** se cambia `SONIDOS` en `musica/config.mk` y el nombre en su `initSound()`. Con 16 KiB caben unos 13 KB de muestras (16 384 B − 2 708 de código − 438 de `.bss` − 256 de pila); si el efecto es más largo, hay que subir `RAM_KIB`.
- **Pausas y periodo del efecto:** `PAUSA_MS` y `EFECTO_MS`; en la simulación se cambian con `EXTRA_CFLAGS=-D...` (ver `SIM_CFLAGS_musica` en `integracion/colorlight_5a75e/Makefile`).
- **Cómo funciona por dentro:** [`cores/i2s/firmware/README.md`](../cores/i2s/firmware/README.md#sonido-con-la-api-de-los-juegos-hal_sonidoh).
