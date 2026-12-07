# Herramientas

| Script | Uso |
|---|---|
| `mkaudio.py` | Arma `audio.bin` (directorio `KAUD` + WAV completos, como en el diagrama `mapa_audio_flash`) y `clips.h` con los ids |
| `mksonidos.py` | Convierte WAV en `sonidos.c` (RAM) o, con `--flash`, en una imagen KSND para la flash (música a Fs/2), para `hal_sonido.c` |
| `vcd_plot.py` | Figuras de formas de onda desde `perip_i2s_TB.vcd` (`make figuras` en `cores/i2s/rtl`) |

## mkaudio.py

```bash
# Imagen para la flash con 2 músicas y 3 efectos, y clips.h para el firmware
python3 tools/mkaudio.py -o audio.bin --header clips.h \
    --mus "I2S_Sonidos_8bits/musica/MenuTheme_8bit_mono.wav" \
    --sfx I2S_Sonidos_8bits/dispara_8bit_mono.wav I2S_Sonidos_8bits/PONG_8bit_mono.wav

# Cualquier formato (mp3, estéreo, 16 bits...): se convierte con ffmpeg
python3 tools/mkaudio.py -o audio.bin --convertir --mus cancion.mp3 --sfx golpe.wav

# Imagen de prueba de firmware/audio_test (15 clips con defectos a propósito)
python3 tools/mkaudio.py --prueba -o prueba.bin
```

- **Validación:** revisa cada WAV igual que `audio_play` (RIFF/WAVE, "fmt " PCM mono de 8 bits a 44 100 Hz y chunk "data"). Si un WAV no sirve, para con un mensaje que dice qué tiene y cómo convertirlo.
- **Tamaño:** también para si la imagen no cabe en la región (`--base 0x100000`, `--tam 0x300000`: los 3 MiB que deja libres el bitstream en la W25Q32 de 4 MiB).
- **Orden de los clips:** primero los de `--mus` y después los de `--sfx`. `clips.h` define `CLIPS_MUS_PRIMERO`, `CLIPS_MUS_N`, `CLIPS_SFX_PRIMERO`, `CLIPS_SFX_N` y un `CLIP_<NOMBRE>` por archivo.

## mksonidos.py

```bash
# Los efectos de choque del equipo -> sonidos.c para DIV = 49 (15 943.9 Hz)
python3 tools/mksonidos.py -o sonidos.c I2S_Sonidos_8bits/Colision_Derrota

# Directo desde el repo de juegos, y además cada sonido convertido como WAV para oírlo en el PC
python3 tools/mksonidos.py -o sonidos.c --escuchar /tmp/oir ~/software_juegos/snake/assets
```

`firmware/Makefile` lo llama solo con los valores de `config.mk` (`SONIDOS`, `DIV_SONIDO`, `GANANCIA`). Pasos para cada WAV:

1. **Lectura:** PCM de 8, 16, 24 o 32 bits, mono o estéreo (se promedian los canales), a cualquier frecuencia. No necesita librerías, solo Python 3, como `TOOLS/generar_sonidos.py` del repo de juegos.
2. **Remuestreo** a Fs = 25 MHz / (32 · DIV) por interpolación de banda limitada (J. O. Smith, [*Digital Audio Resampling*](https://ccrma.stanford.edu/~jos/resample/), CCRMA):

   y[m] = ρ · Σₙ x[n] · sinc(ρ (c − n)) · w(ρ (c − n) / Z),   con c = m · Fe / Fs y ρ = 2 fc / Fe.

   - El corte es fc = 0.9 · min(Fe, Fs) / 2: 7174.7 Hz para 44.1 kHz → 15 943.9 Hz.
   - w es la ventana de Kaiser con β = 6 sobre Z = 12 cruces por cero a cada lado, tabulada con 256 puntos por cruce.
3. **Cuantización:** u = round(128 · x) + 128, recortado a [0, 255]; 128 es silencio.
4. **Salida:** un arreglo por sonido y la tabla `{nombre, muestras, n}` que recorre `initSound()`. `sonidos.c` trae un `#error` si se compila con otro `DIV_SONIDO`.

Prueba del filtro con senos puros, de 44.1 kHz a 15 943.9 Hz:

| Frecuencia | Ganancia | Error frente al seno ideal |
|---|---|---|
| 100 Hz a 5 kHz | 0.00 ± 0.04 dB | −72 a −80 dBFS |
| 7 kHz | −3.8 dB (banda de transición) | — |
| 8.5 kHz (se doblaría a 7.4 kHz) | −63 dB | — |
| 12 kHz | −79 dB | — |

El piso de cuantización de 8 bits está en 6.02 · 8 + 1.76 = 49.9 dB por debajo de un seno a escala completa, así que el filtro no es lo que limita la calidad.

- **Volumen:** los WAV de Snake tienen picos de 0.28 a 0.45 de la escala completa y salen igual que en el PC. `GANANCIA` (o `--ganancia`) los sube antes de cuantizar, a cambio de que dos sonidos mezclados se recorten antes.
- **Nombres:** dos archivos con el mismo nombre en carpetas distintas son un error, porque `initSound()` busca solo por nombre.

### Música en la flash: `--flash`

```bash
python3 tools/mksonidos.py --flash -o musica.bin ~/Downloads/kino_completo.wav ~/musica/
```

- **Formato de salida:** imagen KSND (formato en `cores/i2s/firmware/hal_sonido.h`): nombres de hasta 35 caracteres y muestras u8 a Fs/2 = 7 971.9 Hz (`--paso 2`, por defecto) o a Fs (`--paso 1`).
- **Tamaño:** a Fs/2 los 3 MiB de la región alcanzan para unos 6.5 min; si no caben, dice cuántos bytes sobran.
- **Desde el Makefile:** `make musica MUSICA="..."` y `make flash_musica` en `integracion/colorlight_5a75e` la arman y la graban.
- **Velocidad:** con numpy instalado (`sudo pacman -S python-numpy`), una canción de 4 min a 48 kHz se convierte en unos 11 s; sin numpy, en Python puro, en algo más de 1 min. Los dos caminos dan exactamente las mismas muestras.
- **Prueba del filtro a Fs/2:** con un tono de 440 Hz de referencia, 1500 Hz conserva su nivel (−6.2 dB, como en la entrada) y un tono de 6 kHz, que se doblaría a 1.97 kHz, queda a −80 dB.
