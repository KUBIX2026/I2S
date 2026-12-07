# SoC de prueba en la Colorlight 5A-75E

SoC femtoRV32 con `perip_i2s` para probar el periférico y su driver en la placa del equipo, todo desde la terminal. Sigue el diagrama del SoC del curso (`2026_1/diagrama_soc_digital1_v3.svg`): CPU como caja negra, decodificador `cs0`–`cs9` con `mem_addr[31:16]` y mux de `d_out`.

| `cs` | Rango | Bloque | Archivo |
|---|---|---|---|
| cs0 | `0x000000–0x3FFFFF` | BRAM de 4 KiB con `firmware.hex` | `cores_curso/bram.v` |
| cs1 | `0x400000–0x40FFFF` | UART 57600 8N1 y LED | `cores_curso/perip_uart.v`, `uart.v` |
| cs3 | `0x420000–0x42FFFF` | Flash SPI (interfaz del grupo D) | `rtl/flash_stub_grupoD.v` (sustituto) |
| cs8 | `0x470000–0x47FFFF` | **I2S (Equipo I)** | `../../cores/i2s/rtl/perip_i2s.v` |

- **`cores_curso/`:** copias **sin cambios** de `basic_circuits/test_peripherals/rtl/cores` del repo del curso (commit `bcde54a`): `femtorv32_quark_un_irq.v`, `bram.v`, `perip_uart.v` y `uart.v`.
- **`flash_stub_grupoD.v`:** **no es el módulo del grupo D**. Es un sustituto mínimo que solo lee, y existe para probar `flash_leer` y `audio_*` en la placa antes de integrar el módulo real. Implementa la interfaz de su `REGISTROS.md` con las direcciones ×4, por el problema de alineación descrito en [`cores/i2s/firmware/README.md`](../../cores/i2s/firmware/README.md#interfaz-con-el-grupo-d-flashh).

## Conexiones

| MAX98357A | Colorlight 5A-75E V8 | FPGA |
|---|---|---|
| BCLK | J16 pin 1 | G14 (V7.1: G13) |
| LRC | J16 pin 3 | F12 (V7.1: E15) |
| DIN | J16 pin 5 | F13 (V7.1: F14) |
| GND | J16 pin 4 (o 16) | — |
| Vin | 5 V externos, con GND común | — |
| GAIN, SD | sin conectar (9 dB, (L+R)/2) | — |

- **Revisiones:** cada señal sale por los pines de V6.0/V8.x y por los de V7.1, así que el mismo bitstream sirve en cualquier revisión.
- **Niveles:** las salidas de J16 pasan por los buffers de 5 V de la placa. El MAX98357A acepta hasta 6 V en sus entradas (máximo absoluto) y su umbral VIH es de 1.3 V.

El programador es la Raspberry Pi Pico con DirtyJTAG (`openFPGALoader -c dirtyJtag`), conectada a J27 (TCK), J31 (TMS), J32 (TDI), J30 (TDO) y J34 (GND).

**UART (opcional):**
- **Pines:** TXD sale por la bola C4 de J1, como en `test_peripherals` del curso.
- **Solo transmite:** pasa por un buffer 74HC245 que solo transmite hacia afuera y entrega 5 V. Para leerla con el FT232RL, pongan el adaptador en 5 V.
- **RXD no recibe:** con los buffers originales de la placa, RXD (D4) no recibe nada.
- **Sin UART:** los programas también indican el resultado con el LED.

## Flujo por terminal

```bash
cd integracion/colorlight_5a75e

# 1. Autoprueba del periférico y tono de 440 Hz (sin flash)
make bit PROG=i2s_test        # firmware + yosys + nextpnr + ecppack
make prog PROG=i2s_test       # a la SRAM de la FPGA (se pierde al apagar)

# 2. Audio desde la flash, como en el juego
make audio                    # build/audio.bin (2 músicas + 12 efectos, 2.4 MiB) y clips.h
make flash_audio              # graba audio.bin en 0x100000
make bit PROG=audio_demo
make prog PROG=audio_demo     # o "make flash PROG=audio_demo" para que arranque solo

# 3. Casos de error del driver en la placa (opcional, resultado por la UART)
make audio_prueba flash_audio_prueba
make bit prog PROG=audio_test
make flash_audio              # para volver a poner el audio del juego

# 4. Canciones en la flash con initSound/playSound (cualquier WAV, se pasa a 7 971.9 Hz)
make musica MUSICA=../../I2S_sonidos_reproductor   # o "a.wav carpeta/ ..."
make flash_musica                  # solo cuando cambian las canciones
make bit prog PROG=reproductor     # toca en bucle todo lo de la flash (BRAM de 4 KiB)
make bit prog PROG=musica          # las canciones con el efecto "dispara" de la RAM encima
make bit prog PROG=probar_sonidos  # el guion de probar_sonidos/main.c
```

- **Herramientas:**
  - OSS CAD Suite: `yosys`, `nextpnr-ecp5`, `ecppack`, `openFPGALoader` y `verilator`.
  - El compilador `riscv64-elf-gcc`.
  - Python 3 y, solo para `mkaudio.py --convertir`, ffmpeg.
- **Otro cable o programador:** se cambia con `CABLE=...`.
- **Tamaño de la RAM:** sale de `firmware/<PROG>/config.mk` (`RAM_KIB`); sin ese archivo es 4 KiB y se usa el `bram.v` del curso sin cambios. Con otro tamaño `SOC.v` instancia `rtl/ram_soc.v`, y el Makefile se lo pasa a yosys con `chparam -set RAM_KIB`.
- **Flash protegida:** si openFPGALoader dice *"block protection is set"*, la escritura ya lleva `--unprotect-flash`.
- **Cambiar la música o los efectos:** `make audio MUS="a.wav" SFX="b.wav c.wav"`, luego `make flash_audio` y `make bit prog PROG=audio_demo`, porque `clips.h` entra en el firmware.

### Qué debe pasar en la placa

| Programa | Sonido | LED | UART (57600) |
|---|---|---|---|
| `i2s_test` | Tono continuo de 440 Hz | 1 Hz si las 13 pruebas pasan, 5 Hz si alguna falla | T1–T8 y `RESULTADO: PASA` |
| `audio_demo` | MenuTheme en bucle y un efecto cada 2.5 s (la música se pausa mientras suena) | Cambia con cada efecto; si `audio_init` falla, destellos = código de error | Eventos y underflows |
| `audio_test` | Clips de prueba cortos | Encendido si pasa | `AUDIO_TEST: PASA 0` |
| `dds_demo` | Do-Mi-Sol-Do y cada 2 s el efecto Si-Mi mezclado | Cambia cada 2 s | `UNDERFLOW n` si la CPU no alcanza |
| `musica` | Las canciones de `make musica`, una tras otra con 1 s entre ellas, con el efecto "dispara" cada 2 s encima | Encendido mientras suena una canción; un destello por segundo si no hay canciones en la flash | — |
| `reproductor` | Todo lo de la flash (KSND), uno tras otro con 1 s de silencio, en bucle. Probado en la placa | Encendido mientras suena; un destello por segundo si la flash está vacía | — |
| `probar_sonidos` | Lo que diga el guion de `probar_sonidos/main.c` (canción, pausa, efecto encima, parada) | Encendido mientras hay música; 3 destellos rápidos si un nombre no está en la flash | — |

Mediciones para el criterio A7, con el osciloscopio en J16 y `i2s_test` cargado:

| Señal | Esperado (25 MHz, DIV = 18) |
|---|---|
| BCLK (pin 1) | 1.388 9 MHz, ciclo útil 50 % |
| LRC (pin 3) | 43.402 8 kHz ± 100 ppm (± 4.3 Hz) |
| DIN (pin 5) | Cambia en la bajada de BCLK; MSB un BCLK después de cada cambio de LRC |

## Simulación del sistema

```bash
make sim PROG=audio_test      # o i2s_test, audio_demo, dds_demo, musica
make sim_todo                 # los 5 (unos 2 min con Verilator); termina con error si uno falla
```

La simulación usa estos elementos:
- **CPU y firmware:** la femtoRV32 ejecuta el mismo `firmware.hex` que va en el bitstream.
- **Flash:** `sim/spiflash_model.v` responde como la W25Q32, cargada con la imagen de audio.
- **Salida:** `i2s_rx_model.v` decodifica J16 como el MAX98357A.

`sim/check_sim.py` revisa el resultado y escribe `salida.wav` para escucharlo:

| Programa | Criterios | Resultado |
|---|---|---|
| todos | Lo que sale por I2S es, en orden, lo que la CPU escribió en DATA. Silencio solo antes, después o entre clips | PASS |
| `i2s_test` | La CPU imprime `RESULTADO: PASA` y el tono mide 440 ± 1 Hz | PASS: T8 midió 589 296 ciclos para 1024 muestras (esperado 589 824 − 1 trama); tono de 440.08 Hz |
| `audio_test` | La CPU imprime `AUDIO_TEST: PASA`. Los clips 0, 9 y 12 salen completos y en orden (el 12 con N = 180 aunque declara D = 5000). La música sale en bucle sin saltos y el efecto 14 una vez, completo | PASS: 6.5 vueltas de música |
| `audio_demo` | La música reanuda donde iba después de cada efecto. Los efectos salen completos y alternados | PASS: 7 efectos completos, 11.75 vueltas de música; 0 tramas sin dato y nivel mínimo de la FIFO de 760/1024 mientras se lee la flash |
| `dds_demo` | Ninguna trama sin dato en 2.4 s, con la mezcla de `usar(3)` | PASS: nivel mínimo de la FIFO 1023 |
| `musica` | Dos WAV cortos de `I2S_Sonidos_8bits` como canciones en la flash (KSND a Fs/2): salen interpoladas ×2 exactas, con el efecto de RAM (`dispara_8bit_mono`) sumado cada 700 ms, la pausa de 600 ms entre ellas y la segunda vuelta | PASS: pausas de 610 ms; nivel mínimo de la FIFO 504; 0 tramas sin dato |

Hay un simulador por tamaño de RAM (`build/sim/obj_dir_4`, `obj_dir_16`). Para depurar, `+DEBUG_FLASH=1` en `obj_dir_<RAM>/Vsoc` imprime cada acceso de la CPU al módulo de la flash.

## Resultados de síntesis

`make bit` con Yosys, nextpnr-ecp5 y ecppack para el LFE5U-25F-6BG256C:

| Recurso | Uso |
|---|---|
| TRELLIS_COMB (LUT) | 2565 / 24 288 (10 %) |
| TRELLIS_FF | 775 / 24 288 (3 %) |
| DP16KD | 3 / 56 (2 de la BRAM, 1 de la FIFO) |
| USRMCLK | 1 (SCK de la flash) |
| Fmax | 69.4 MHz (el reloj es de 25 MHz) |

Con `PROG=musica` (RAM de 16 KiB, yowasp-yosys 0.71 y yowasp-nextpnr-ecp5): 2684 TRELLIS_COMB (11 %), 775 FF, **9 / 56 DP16KD** (8 de la RAM y 1 de la FIFO) y Fmax de 72.0 MHz. El programa y el efecto quedan dentro del bitstream, en los INITVAL de la RAM.
