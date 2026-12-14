# `perip_i2s` en la Tang Nano 9K (consola KUBIX)

La consola del curso corre en una **Tang Nano 9K** (Gowin GW1NR-LV9QN88PC6/I5, reloj de 27 MHz) y su SoC vive en el repositorio general, [KUBIX2026/KUBIX](https://github.com/KUBIX2026/KUBIX). Por eso aquí no hay otro SoC. Esta carpeta explica cómo está integrado el periférico allá, con qué números y cómo reproducir las pruebas. La placa del equipo, con su propio SoC de prueba, está en [`../colorlight_5a75e`](../colorlight_5a75e/README.md).

## El mismo RTL

Los seis archivos de [`cores/i2s/rtl`](../../cores/i2s/rtl) (`perip_i2s.v`, `fifo_i2s.v`, `div_i2s.v`, `slot_i2s.v`, `shr_i2s.v` y `ctrl_i2s.v`) están en `rtl/cores/i2s/` de KUBIX **sin cambios de lógica**; solo difieren los comentarios. Para pasar de una placa a la otra se cambian dos cosas fuera del periférico: el parámetro `FCIA_FPGA` y el `DIV` que escribe el firmware.

Instancia en `rtl/SOC.v` de KUBIX:

```verilog
perip_i2s #(
    .FCIA_FPGA(UART_CLK_FREQ),   // 27 000 000
    .FS_AUDIO(44100)             // DIV_RESET = 19; el firmware escribe 53
  ) i2s_0 (
    .clk(clk), .rst(!cpu_resetn),
    .d_in(mem_wdata), .cs(cs[6]), .addr(mem_addr[3:0]),
    .rd(rd), .wr(wr), .d_out(i2s_dout),
    .i2s_bclk(i2s_bclk), .i2s_lrclk(i2s_lrclk), .i2s_sd(i2s_sd));
```

## Dirección

| SoC | Base | `cs` | Por qué |
|---|---|---|---|
| Mapa del curso y Colorlight | `0x0047_0000` | `cs8` | Tabla del README del curso (2026_1) |
| KUBIX (Tang Nano 9K) | `0x0046_0000` | `cs[6]` | El decodificador de KUBIX dejó `0x0047` para el HUB75 e `0x0045` para el I2C |

El periférico solo ve `addr[3:0]`, así que la base la decide el decodificador del SoC y el RTL no cambia. El firmware usa `I2S_BASE` y los offsets de `HardwareConfig_bits.h`.

## Pines

| Señal | Pin de la Tang Nano 9K | MAX98357A |
|---|---|---|
| `i2s_bclk` | 68 | BCLK |
| `i2s_lrclk` | 69 | LRC |
| `i2s_sd` | 70 | DIN |
| — | 5 V y GND de la placa | Vin y GND |
| — | sin conectar | GAIN (9 dB) |
| — | sin conectar | SD (en el módulo, (L+R)/2) |

- **Niveles:** los tres pines son LVCMOS33 (`rtl/boards/gowin/kubix_tang_nano_9k.cst`). El umbral VIH del MAX98357A es 1.3 V.
- **SD:** sin conectar da (L+R)/2 porque el módulo trae su resistencia hacia Vin. El chip solo tiene un *pull-down* interno de 100 kΩ, que lo apagaría [2].
- **Por qué no se usa MCLK:** el MAX98357A no lo necesita [2].

## Frecuencia de muestreo

$$
f_{BCLK} = \frac{27\ \text{MHz}}{DIV} = \frac{27\ \text{MHz}}{53} = 509.43\ \text{kHz},
\qquad
F_s = \frac{f_{BCLK}}{32} = 15\,919.8\ \text{Hz}
$$

| DIV | $F_s$ | Rango del MAX98357A [2] | |
|---|---|---|---|
| 19 (`DIV_RESET`) | 44 407.9 Hz | 30.4 – 50.4 kHz | válido, pero 2.8 veces más flash y CPU |
| 49 | 17 219.4 Hz | ninguno (15.2 – 16.8 y 30.4 – 50.4 kHz) | no sirve |
| **53** | **15 919.8 Hz** | **15.2 – 16.8 kHz** | **el que usa KUBIX** |

- **Por qué 53:** el `DIV = 49` de la Colorlight (25 MHz) da 17.2 kHz con 27 MHz y queda fuera de los dos rangos. 53 es el divisor entero que deja $F_s$ más cerca de 16 kHz.
- **Ancho de banda:** con $F_s = 15\,919.8$ Hz llega hasta $F_s/2 = 7.96$ kHz. Para efectos de 8 bits alcanza.
- **Comparación con 44.4 kHz:** a 15.9 kHz los 17 sonidos ocupan 70 296 B; a 44.4 kHz ocuparían cerca de 196 KB y el servicio gastaría 2.8 veces más CPU.
- **BCLK:** con DIV impar el semiperiodo bajo dura $\lfloor 53/2 \rfloor = 26$ ciclos y el alto 27 (prueba B2 de `perip_i2s_TB.v`). La relación BCLK/LRCLK sigue siendo 32, la que pide el MAX98357A.

## Firmware en KUBIX

El firmware corre desde la flash SPI (XIP, unos 66 ciclos por palabra de 32 bits) y la RAM es de 8 KB. El driver que quedó es de una voz, como lo decidió el grupo:

| Archivo de KUBIX | Qué hace |
|---|---|
| `firmware/PROGRAMS/include/i2s/i2s.h` | Registros desde `I2S_BASE` y `HardwareConfig_bits.h` |
| `include/i2s/hal_sonido.c` y `.h` | `sonido_iniciar`, `sonido_reproducir(muestras, n)`, `audio_servicio()` (una vez por vuelta del bucle), `sonido_huecos()` |
| `include/i2s/sonidos.c` y `.h` | 17 sonidos u8 a 15 919.8 Hz, generados con `make sonidos` |
| `include/i2s/efectos.c` | Qué suena en el menú y en cada juego |
| `audio_test.c` | Prueba: lecturas, costo, huecos y todos los efectos |

`audio_servicio()` se copia a la RAM al arrancar (sección `.fastcode`), lee las muestras de a 4 por palabra y no escribe nada cuando no hay sonido. Con la FIFO vacía el periférico ya transmite silencio. En la simulación del SoC mide **39 ciclos por muestra**, es decir $39 \times 15\,919.8 / 27 \times 10^6 = 2.3\ \%$ de la CPU mientras suena y 0 en silencio. El driver anterior gastaba 614 ciclos por muestra (36 %) sonando y 208 (12 %) en silencio.

La FIFO de 1024 muestras dura $1024 / 15\,919.8 = 64.3$ ms. `hal_sonido` la llena hasta 1020 muestras (64.1 ms), así que el bucle del juego tiene que llamar a `audio_servicio()` al menos cada 64 ms. Si no lo hace, `UNDERFLOW` lo registra y `sonido_huecos()` lo cuenta.

## Recursos y tiempos

| Qué | Herramienta | Resultado |
|---|---|---|
| `perip_i2s` solo, Gowin (`make synth FAMILIA=gowin YOSYS=yowasp-yosys` en `cores/i2s/rtl`) | yowasp-yosys 0.71 | 1 DPX9B (la FIFO), 153 FF, 275 LUT, 113 ALU |
| `perip_i2s` solo, ECP5 (`make synth`, `make pnr`) | Yosys 0.33, nextpnr-ecp5 0.71 | 1 DP16KD, 153 FF, 227 LUT4, 59 CCU2C; Fmax 117 MHz |
| SoC completo de KUBIX en el GW1NR-9 (`make -C rtl NANO9K.synth`) | yowasp-yosys 0.71, nextpnr-himbaechel, gowin_pack | 4654/8640 LUT4 (53 %), 2023/6480 FF, 17/26 BSRAM; Fmax 57.9 MHz (PASS a 27 MHz) |

Con Yosys 0.33 la FIFO no va a un DPX9B sino a 128 RAM16SDP4 de LUT. Para la Tang Nano hace falta un Yosys reciente (yowasp-yosys 0.71 o el de OSS CAD Suite).

Sin simulación post-síntesis en Gowin: en la librería de Yosys el DPX9B es una caja negra (`cells_xtra_gw1n.v`, sin comportamiento). La post-síntesis se corre con ECP5 sobre el mismo RTL (`make sim_post_syn`).

## Cómo reproducirlo (en el repo KUBIX)

```bash
git clone https://github.com/KUBIX2026/KUBIX.git && cd KUBIX

# Simulación del SoC completo con audio_test desde la flash (unos 6 min)
make -C rtl sim_audio
#   espera: "audio_test: PASA", tramas I2S sin errores, Fs ~ 15 919.8 Hz y el
#   sonido SONIDO_beep completo a la salida (lo revisa rtl/check_audio.py)

# En la placa
make -C rtl NANO9K.synth                          # bitstream (SOC.fs)
make -C rtl NANO9K.prog                           # a la SRAM de la FPGA
make -C rtl NANO9K.fw NANO9K_FW_PROG=audio_test   # audio_test.spiflash.bin
# grabar ese .bin en la flash con el grabador externo, igual que el main
```

En la placa, `audio_test` imprime por la UART (57 600 baudios) cada prueba con PASA/FALLA, toca un bip de 440 Hz y luego todos los efectos en bucle.

**Detalles del repo KUBIX que hay que saber:**
- **Icarus Verilog 12:** no acepta las comas finales de las listas de parámetros de `rtl/SOC.v` (instancia de `bram`) y de `rtl/cores/bram/bram.v`. Si `sim_audio` falla por eso, se borra esa coma en las dos; Yosys las acepta.
- **`rtl/cores/hub75/waitin.hex`:** no está en git. Se genera con `firmware/TOOLS/img2hex.py` desde `ASSETS/waitingScreen.png`.

## Evidencia

| Qué | Dónde |
|---|---|
| Commits del audio (`e76e206` a `3b13740`) | [PR #44](https://github.com/KUBIX2026/KUBIX/pull/44) (`audio-i2s` → `firmwareLocalPlay`) y [PR #46](https://github.com/KUBIX2026/KUBIX/pull/46) (`firmwareLocalPlay` → `main`) |
| Diseño de la integración | `docs/superpowers/specs/2026-12-13-i2s-audio-integration-design.md` en KUBIX |
| Contrato de registros y uso | Sección «Audio I²S en Tang Nano 9K (Equipo I)» del README de KUBIX |
| Simulación del SoC | `rtl/bench_audio.v`, `rtl/check_audio.py` y `make -C rtl sim_audio` en KUBIX |

| Prueba | Resultado |
|---|---|
| `make sim_audio` (SoC de KUBIX, `audio_test` desde la flash) | Las 7 pruebas de `audio_test` PASA. Lecturas: `CLKDIV = 53`, `STATUS = 0x0015_0000` (RUN, UNDERFLOW y EMPTY: el UNDERFLOW de A5 por arrancar con la FIFO vacía). 5397 tramas sin errores, $F_s$ medida = 15 919.4 Hz, `SONIDO_beep` completo y en orden |
| Bip de 440 Hz | Atendido cada 1 ms: 0 huecos. Sin atender 100 ms: 1 hueco detectado |
| Placa | Pendiente: `audio_test` en la Tang Nano 9K con el MAX98357A y medida de LRCLK |

## Referencias

1. NXP Semiconductors, *UM11732: I2S bus specification*, Rev. 3.0, 2022. https://www.nxp.com/docs/en/user-manual/UM11732.pdf
2. Analog Devices (Maxim), *MAX98357A/MAX98357B*, hoja de datos: rangos de LRCLK, BCLK = 32/48/64 × LRCLK, sin MCLK, GAIN y SD_MODE. https://www.analog.com/media/en/technical-documentation/data-sheets/MAX98357A-MAX98357B.pdf
3. Sipeed, *Tang Nano 9K*. https://wiki.sipeed.com/hardware/en/tang/Tang-Nano-9K/Nano-9K.html
4. KUBIX2026, repositorio general de la consola. https://github.com/KUBIX2026/KUBIX
