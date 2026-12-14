# I2S_TX — Periférico de audio de KUBIX

Equipo I (Electrónica Digital I, UNAL): José Miguel Ramírez Rubiano, Gabriela Gordillo Camacho y Miguel Ángel Pinto.

`perip_i2s` es el periférico de audio de la consola KUBIX:
1. Recibe muestras de 8 bits desde el procesador femtoRV32 por el bus CSR.
2. Las guarda en una FIFO de 1024 muestras.
3. Las transmite por I2S a un **MAX98357A**, que hace de DAC y amplificador y mueve el parlante.

El mismo RTL corre en dos placas:

| Placa | FPGA | Reloj | Para qué | Dónde |
|---|---|---|---|---|
| Colorlight 5A-75E | Lattice ECP5 LFE5U-25F | 25 MHz | Placa del equipo, con un SoC de prueba propio | [`integracion/colorlight_5a75e`](integracion/colorlight_5a75e/README.md) |
| Tang Nano 9K | Gowin GW1NR-9 | 27 MHz | Consola KUBIX, el sistema compartido del curso | [`integracion/tang_nano_9k`](integracion/tang_nano_9k/README.md) y [KUBIX2026/KUBIX](https://github.com/KUBIX2026/KUBIX) |

### Estado (13 de diciembre de 2026)

| Entregable | Estado | Evidencia |
|---|---|---|
| Especificación: función, interfaz, CSR, errores, restricciones y criterios de aceptación | Lista | §3 |
| Diagramas de flujo, de bloques y de estados | Listos, en draw.io con `.png` y `.pdf` | [`cores/i2s/diagramas`](cores/i2s/diagramas/README.md), [`diagramas`](diagramas/README.md) |
| RTL (6 módulos) | Listo; sintetiza en ECP5 y en Gowin | [`cores/i2s/rtl`](cores/i2s/rtl), §6 |
| Testbenches automáticos | Los 6 pasan (`make sim`); la netlist del ECP5 pasa A1–A6 y B1–B6 (`make sim_post_syn`) | §7 |
| Driver en C y programas de prueba (Colorlight) | Los 7 programas compilan (`make all_progs`); las 5 simulaciones del SoC pasan (`make sim_todo`) | [`cores/i2s/firmware`](cores/i2s/firmware/README.md), [`firmware`](firmware/README.md) |
| Prueba en la Colorlight 5A-75E | Suena en la placa (`reproductor`, audio desde la flash). Falta medir A7 con el osciloscopio | [`integracion/colorlight_5a75e`](integracion/colorlight_5a75e/README.md) |
| Integración en KUBIX (Tang Nano 9K) | En `main` de KUBIX (PR #44 y #46). La simulación del SoC completo pasa (`make sim_audio`) y el SoC rutea a 27 MHz | [`integracion/tang_nano_9k`](integracion/tang_nano_9k/README.md) |
| Prueba en la Tang Nano 9K | Pendiente: `audio_test` con el MAX98357A y medida de LRCLK | [`integracion/tang_nano_9k`](integracion/tang_nano_9k/README.md) |

---

## 1. Protocolo I2S

I2S (*Inter-IC Sound*) es un bus serie síncrono diseñado para transmitir audio digital [1]. Usa tres líneas y, de forma opcional, una cuarta:

| Señal | Función |
|---|---|
| **BCLK** (reloj de bit) | Marca cada bit. El transmisor cambia el dato en el flanco de bajada y el receptor lo lee en el de subida. |
| **LRCLK** (reloj de palabra, WS) | Indica el canal: 0 = izquierdo, 1 = derecho. Su frecuencia es la de muestreo, $F_s$. |
| **SD** (datos) | Las muestras PCM, MSB primero, en complemento a 2. El MSB sale **un ciclo de BCLK después** del cambio de LRCLK. |
| **MCLK** (reloj maestro) | Opcional. Muchos conversores lo usan a $256\,F_s$ para su sobremuestreo interno. **El MAX98357A no lo necesita** [2]. |

$$
f_{BCLK} = F_s \cdot W \cdot N_c
$$

- $W$: número de ciclos de BCLK por canal (el *slot*).
- $N_c = 2$: número de canales.

Como el reloj de bit depende de $F_s$, el audio se reproduce a la velocidad exacta con la que se muestreó.

<p align="center"><img src="docs/i2s.gif" alt="Animación I2S"></p>

---

## 2. Formato del audio

Al periférico solo le llegan muestras, sin encabezado:

| Parámetro | Valor |
|---|---|
| Resolución | 8 bits |
| Canales | 1 (mono) |
| Codificación | la de un WAV de 8 bits: sin signo, silencio = 128 (`0x80`) |
| Frecuencia de muestreo | $FS_{REAL}$ de la placa (§5.1): 43 402.8 Hz en la Colorlight y 15 919.8 Hz en KUBIX |

En un WAV de 8 bits las muestras no tienen signo, y el silencio vale 128. I2S necesita complemento a 2, así que la conversión es $s = u - 128$, que equivale a **invertir el bit 7**. Esa inversión la hace el periférico. El detalle del formato WAV está en [`docs/formato_wav.md`](docs/formato_wav.md).

| | Colorlight 5A-75E (SoC propio) | KUBIX (Tang Nano 9K) |
|---|---|---|
| Dónde está el audio | En la flash W25Q32 desde `0x100000`: imagen `KAUD` (WAV completos con un directorio) o `KSND` (para `hal_sonido`) | Dentro del firmware: arreglos `SONIDO_x[]` en `sonidos.c`, que corren desde la flash de programa |
| Quién lo prepara | [`tools/mkaudio.py`](tools/README.md) y [`tools/mksonidos.py`](tools/README.md) | `firmware/TOOLS/wav2sonidos.py` en KUBIX (`make sonidos`) |
| Frecuencia | 43 402.8 Hz (KAUD) y 15 943.9 Hz (`hal_sonido`, `DIV = 49`) | 15 919.8 Hz (`DIV = 53`) |

**Conversión con ffmpeg** (los archivos de `I2S_sonidos` están en 16 bits y algunos en estéreo):

```bash
ffmpeg -i entrada.wav -ac 1 -ar 43403 -f u8 salida.raw
```

**Tamaño.** A 43 402.8 Hz el audio ocupa $FS_{REAL} \times 1\ \text{B} \approx 43.4$ kB por segundo:

| Contenido de `I2S_sonidos` | Duración | Tamaño a 16 bits | Tamaño a 8 bits mono |
|---|---|---|---|
| Efectos (colisiones, disparos, PONG…) | 8.5 s | ≈ 0.75 MB | **≈ 0.37 MB** |
| Música e intros | 233 s | ≈ 24.3 MB | **≈ 10.1 MB** |
| Total | 242 s | 25.0 MB | **≈ 10.5 MB** |

Los audios ya en 8 bits y mono están en la carpeta `I2S_Sonidos_8bits`; se convirtieron al formato deseado con ayuda de inteligencia artificial. Para convertir audio nuevo de forma reproducible están `tools/mkaudio.py --convertir` (con ffmpeg) y `tools/mksonidos.py`.

---

## 3. Especificación del periférico

### 3.1 Parámetros

| Parámetro | Símbolo | Valor |
|---|---|---|
| Frecuencia de muestreo | $FS_{REAL}$ | $FCIA\_FPGA / (32 \cdot DIV)$: 43 402.8 Hz (25 MHz, DIV = 18) y 15 919.8 Hz (27 MHz, DIV = 53) |
| Resolución | $N$ | 8 bits |
| Canales | — | mono, la misma muestra en L y R |
| Ancho de slot | $W$ | 16: la muestra va en los 8 bits altos y el resto se rellena con ceros |
| Reloj de bit | $f_{BCLK}$ | $2 \cdot 16 \cdot FS_{REAL} = 32 \cdot FS_{REAL} = FCIA\_FPGA / DIV$ |
| Profundidad de la FIFO | `PROF_FIFO` | $2^{AW} = 1024$ muestras (`AW = 10`) |
| Divisor después de `rst` | `DIV_RESET` | $(FCIA\_FPGA + 16 \cdot FS\_AUDIO) / (32 \cdot FS\_AUDIO)$: 18 a 25 MHz y 19 a 27 MHz |
| Divisor mínimo | `DIV_MIN` | 4 |

**Por qué el slot es de 16 bits:** el MAX98357A solo acepta BCLK = 32, 48 o 64 × LRCLK [2]. En I2S el MSB tiene posición fija y los bits que sobran se rellenan con ceros [1], así que la muestra de 8 bits se envía como $s \cdot 2^8$, con la misma amplitud.

En `DIV_RESET`, el 16 es la mitad de 32 y sirve para redondear la división entera. No se refiere al número de bits.

### 3.2 Interfaz

Sigue el contrato de puertos del curso [3]. El archivo es [`cores/i2s/rtl/perip_i2s.v`](cores/i2s/rtl/perip_i2s.v).

| Puerto | Dir. | Ancho | Descripción |
|---|---|---|---|
| `clk`, `rst` | entrada | 1 | reloj del SoC (`FCIA_FPGA`) y reset síncrono, activo en alto |
| `d_in` | entrada | 32 | dato de escritura (se usan `[15:0]`) |
| `cs`, `rd`, `wr` | entrada | 1 | selección (la genera el decodificador del SoC), lectura y escritura |
| `addr` | entrada | 4 | offset del registro |
| `d_out` | salida | 32 | dato de lectura, registrado: 1 ciclo de latencia, como la BRAM |
| `i2s_bclk`, `i2s_lrclk`, `i2s_sd` | salida | 1 | hacia los pines BCLK, LRC y DIN del MAX98357A |

Conexión del MAX98357A:
- **Vin:** 5 V, con GND común a la FPGA.
- **GAIN:** sin conectar, da 9 dB [2].
- **SD:** sin conectar, el módulo da (L+R)/2 gracias a su resistencia hacia Vin. Con el chip solo, SD sin conectar lo apaga: tiene un *pull-down* interno de 100 kΩ [2].

### 3.3 Registros (CSR)

**Base.** El periférico solo ve `addr[3:0]`, así que la base la asigna el decodificador del SoC:

| SoC | Base | Selección |
|---|---|---|
| Mapa del curso [3] y Colorlight | `0x0047_0000` | `cs8` |
| KUBIX | `0x0046_0000` | `cs[6]`. El decodificador de KUBIX dejó `0x0047` para el HUB75 |

Solo se admiten accesos de 32 bits.

| Offset | Registro | Acceso | Bits |
|---|---|---|---|
| `0x0` | `CONTROL` | R/W | `[0]` **EN**: transmitir. `[1]` **FLUSH**: vaciar la FIFO (pulso). `[2]` **CLR_ERR**: borrar las banderas de error (pulso). Se lee `{31'b0, EN}` |
| `0x4` | `STATUS` | R | `[10:0]` **LEVEL**: muestras en la FIFO (0–1024). `[16]` **EMPTY**. `[17]` **FULL**. `[18]` **UNDERFLOW**. `[19]` **OVERFLOW**. `[20]` **RUN** |
| `0x8` | `DATA` | W | `[7:0]` **SAMPLE** en formato WAV de 8 bits; `[31:8]` se ignoran. Se lee 0 |
| `0xC` | `CLKDIV` | R/W | `[15:0]` **DIV**: ciclos de `clk` por periodo de BCLK |

Después de `rst`: EN = 0, FIFO vacía, banderas en 0, DIV = `DIV_RESET` y las salidas I2S en 0. Los mismos valores se cargan al configurar la FPGA, por si el SoC no genera `rst`.

### 3.4 Errores

| Condición | Comportamiento |
|---|---|
| FIFO vacía al cargar una trama | se transmite silencio y UNDERFLOW = 1 |
| Escritura en `DATA` con la FIFO llena | la muestra se descarta y OVERFLOW = 1 |
| Escritura en `CLKDIV` con RUN = 1, o con DIV < 4 | se ignora |
| EN = 0 a mitad de una trama | la trama termina y luego se detienen BCLK y LRCLK |

Las banderas quedan en 1 hasta que se escribe `CLR_ERR`. Si un error llega en el mismo ciclo que `CLR_ERR`, gana el error.

### 3.5 Restricciones

1. **Un solo dominio de reloj:** BCLK es una señal registrada y ningún flip-flop la usa como reloj.
2. **DIV mínimo:** $DIV \ge 4$, para que cada semiperiodo de BCLK dure al menos 2 ciclos de `clk`.
3. **Rangos del MAX98357A:** $FS_{REAL}$ debe caer en uno de los rangos de LRCLK que detecta [2]: 7.6–8.4, 15.2–16.8, 30.4–50.4 o 83.8–100.8 kHz. 43 402.8 Hz cae en el tercero y 15 919.8 Hz en el segundo.
4. **Recarga de la FIFO:** el firmware debe recargarla antes de que se vacíe, $1024 / FS_{REAL}$:
   - 23.6 ms en la Colorlight (43 402.8 Hz).
   - 64.3 ms en KUBIX (15 919.8 Hz).
5. **Parada:** el transmisor se detiene al final de una trama, con BCLK y LRCLK juntos. El MAX98357A pasa a reposo cuando BCLK se detiene, pero quitar LRCLK con BCLK activo puede dar una salida DC grande [2].

### 3.6 Criterios de aceptación

| ID | Prueba | Criterio de aprobación |
|---|---|---|
| A1 | Reset | `CONTROL` = 0; `STATUS`: EMPTY = 1; `CLKDIV` = `DIV_RESET` |
| A2 | Escribir 0x80, 0xFF, 0x00 y 0x7F con EN = 1 (simulación) | El receptor del testbench obtiene 0, +127, −128 y −1, en L y en R, en ese orden |
| A3 | Temporización de la trama | Periodo de LRCLK = 32·DIV ciclos de `clk`; 32 flancos de subida de BCLK por trama; MSB 1 BCLK después del cambio de LRCLK |
| A4 | 1025 escrituras con EN = 0 | LEVEL = 1024, FULL = 1, OVERFLOW = 1 |
| A5 | EN = 1 con la FIFO vacía | SD = 0 y UNDERFLOW = 1; `CLR_ERR` la borra |
| A6 | EN = 0 a mitad de una trama | La trama termina; luego BCLK = LRCLK = SD = 0 y RUN = 0 |
| A7 | En la FPGA | $f_{LRCLK} = FS_{REAL}$ ± 100 ppm (osciloscopio); tono audible sin chasquidos |

Casos límite adicionales del testbench del periférico:

| ID | Caso |
|---|---|
| B1 | Reglas de `CLKDIV`: DIV < 4 y RUN = 1 |
| B2 | DIV impar (5 y 7): BCLK bajo $\lfloor DIV/2 \rfloor$ ciclos y alto el resto |
| B3 | Direcciones sin registro y lectura de DATA = 0 |
| B4 | Flujo largo con escrituras al azar |
| B5 | Escritura con la FIFO vacía en cada fase de la trama |
| B6 | FLUSH con el transmisor corriendo |

Criterios de la integración en KUBIX (`audio_test.c` y `check_audio.py` del repo general):

| ID | Prueba | Criterio de aprobación |
|---|---|---|
| K1 | Lecturas desde el firmware | `CLKDIV` = 53; `STATUS` con RUN y EMPTY después de `sonido_iniciar()` |
| K2 | Tramas en el SoC simulado | 0 semitramas mal formadas; $F_s$ medida a ±0.5 Hz de 15 919.8 Hz |
| K3 | Contenido | `SONIDO_beep` sale completo y en orden por I2S |
| K4 | Huecos | Atendido cada 1 ms: 0 huecos. Sin atender 100 ms: el firmware detecta el hueco (UNDERFLOW) |
| K5 | En la Tang Nano 9K | `audio_test` imprime PASA por la UART, el bip y los efectos se oyen sin cortes, LRCLK = 15 919.8 Hz en el osciloscopio |

---

## 4. Arquitectura

### 4.1 Partición hardware–software

| Hardware (`perip_i2s`) | Software (driver en C) |
|---|---|
| Generar BCLK y LRCLK a partir de `clk` | Escoger `DIV` según la placa |
| Guardar hasta 1024 muestras en la FIFO | Leer el audio: de la flash SPI en la Colorlight; de los arreglos del firmware en KUBIX |
| Invertir el bit 7 y serializar MSB primero, en L y R | Decidir qué suena: mezcla de voces en `hal_sonido` (Colorlight); un sonido a la vez y `efectos.c` (KUBIX) |
| Transmitir silencio con la FIFO vacía; detectar underflow y overflow | Revisar `STATUS` y recargar la FIFO una vez por cuadro |

### 4.2 Trama I2S

| `slot` | 0 – 7 | 8 – 14 | 15 | 16 – 23 | 24 – 30 | 31 |
|---|---|---|---|---|---|---|
| SD | s[7] … s[0] (L) | 0 | 0 | s[7] … s[0] (R) | 0 | 0 |
| LRCLK | 0 | 0 | **1** | 1 | 1 | **0** |

LRCLK cambia un slot antes del MSB de cada canal (`lr = 15 ≤ slot ≤ 30` en `slot_i2s.v`). El transmisor se detiene solo al final de una trama (§3.5).

### 4.3 Bloques y control

- **Bloques:** el periférico tiene seis módulos, cada uno un bloque del diagrama [`B2_Periferico_I2S`](cores/i2s/diagramas/B2_Periferico_I2S.drawio.png):
  - `fifo_i2s`: FIFO síncrona de 1024 × 8 en BRAM, *first-word fall-through*.
  - `div_i2s`: contador 0 … DIV−1 que da `t_high` y `t_low`.
  - `slot_i2s`: contador de slots 0 … 31, con `last` y `lr`.
  - `shr_i2s`: registro de desplazamiento de 32 bits, cargado con `{muestra, 8'h00, muestra, 8'h00}`.
  - `ctrl_i2s`: la FSM.
  - `perip_i2s`: decodificador CSR, registros, banderas, inversión del bit 7, salidas registradas y `mux_dout`.
- **Control:** `ctrl_i2s` es una FSM de Moore *one-hot* con cinco estados, IDLE, LOAD, LOW, HIGH y SHIFT (diagrama [`D_Estrados I2S`](cores/i2s/diagramas/D_Estrados%20I2S.drawio.png)):
  - **LOAD:** saca una muestra de la FIFO y carga el registro de desplazamiento.
  - **LOW y HIGH:** forman cada periodo de BCLK.
  - **SHIFT:** avanza un bit.
  - **Fin de trama:** después del slot 31 la FSM vuelve a LOAD si EN = 1 o a IDLE si EN = 0.

### 4.4 Decisiones

| Decisión | Elegida | Descartada |
|---|---|---|
| Fuente de las muestras | La CPU llena una FIFO por CSR | Que el I2S lea la flash directamente: habría dos maestros en el bus, y en KUBIX la flash es la memoria de programa |
| Búfer | FIFO de 1024 muestras en un bloque de BRAM | Un solo registro: la CPU tendría que escribir cada 23 µs. FIFO en LUT: con Yosys 0.33 en Gowin gasta 128 RAM16SDP4 |
| Reloj | Divisor entero, con el audio convertido a $FS_{REAL}$ | Divisor fraccional (NCO): añade jitter. PLL: depende de la placa |
| Canales | Mono, duplicado en L y R | Estéreo: duplica la carga de CPU y de memoria |
| Control | FSM de Moore *one-hot* con salidas registradas | Salidas combinacionales: BCLK y SD podrían tener glitches |
| Silencio | Lo transmite el hardware cuando la FIFO está vacía | Que el firmware escriba 0x80: en KUBIX costaba el 12 % de la CPU sin sonar nada |
| $F_s$ en KUBIX | 15 919.8 Hz (DIV = 53), rango de 16 kHz del MAX98357A | 44 407.9 Hz (DIV = 19): 2.8 veces más memoria y CPU. 17 219.4 Hz (DIV = 49): fuera de todo rango |
| Servicio en KUBIX | `audio_servicio()` en la RAM, 4 muestras por lectura de la flash | Desde la flash y byte a byte: 614 ciclos por muestra |
| Lectura de registros | Registrada, 1 ciclo de latencia | Combinacional: alarga el camino hasta `mem_rdata` |

### 4.5 Diagramas

Las tablas de cada carpeta dicen qué muestra cada uno y dónde está implementado: [`cores/i2s/diagramas/README.md`](cores/i2s/diagramas/README.md) y [`diagramas/README.md`](diagramas/README.md).

**Bloques del sistema** (SoC del curso, Colorlight):

<p align="center"><img src="diagramas/bloques_1_sistema.drawio.png" alt="Bloques del sistema"></p>

**Bloques del periférico:**

<p align="center"><img src="cores/i2s/diagramas/B2_Periferico_I2S.drawio.png" alt="Bloques de perip_i2s"></p>

**Estados de `ctrl_i2s`:**

<p align="center"><img src="cores/i2s/diagramas/D_Estrados%20I2S.drawio.png" alt="FSM de ctrl_i2s"></p>

**Flujo del hardware** (escritura de registros, transmisor y lectura):

<p align="center"><img src="cores/i2s/diagramas/D_F_Hardaware.drawio.png" alt="Flujo del hardware"></p>

**Flujo general:**

<p align="center"><img src="diagramas/flujo_1_general.drawio.png" alt="Flujo general"></p>

---

## 5. Análisis

### 5.1 Frecuencia de muestreo real

$$
DIV = \mathrm{round}\left(\frac{FCIA\_FPGA}{32 \cdot FS}\right),
\qquad
FS_{REAL} = \frac{FCIA\_FPGA}{32 \cdot DIV}
$$

| Placa [4] | `FCIA_FPGA` | DIV | $FS_{REAL}$ | $f_{BCLK}$ |
|---|---|---|---|---|
| Colorlight 5A-75E | 25 MHz | 18 | 43 402.8 Hz | 1.3889 MHz |
| Colorlight 5A-75E (`hal_sonido`) | 25 MHz | 49 | 15 943.9 Hz | 510.20 kHz |
| Tang Nano 9K (`DIV_RESET`) | 27 MHz | 19 | 44 407.9 Hz | 1.4211 MHz |
| **Tang Nano 9K (KUBIX)** | 27 MHz | **53** | **15 919.8 Hz** | **509.43 kHz** |
| Tang Primer 25K | 50 MHz | 35 | 44 642.9 Hz | 1.4286 MHz |

Si el audio se preparara a 44.1 kHz y se reprodujera a 43 402.8 Hz, sonaría $1200 \log_2(43\,402.8/44\,100) = -27.6$ cents más grave. Por eso se convierte directamente a $FS_{REAL}$ (§2): el divisor entero no añade jitter y el tono queda exacto.

**DIV impar.** Con DIV impar, BCLK está en 0 durante $\lfloor DIV/2 \rfloor$ ciclos y en 1 durante $DIV - \lfloor DIV/2 \rfloor$:
- Con DIV = 53 son 26 y 27 ciclos: un ciclo útil de $27/53 = 50.9\ \%$.
- El periodo, y por tanto $F_s$, no cambia (prueba B2).

### 5.2 FIFO y carga de la CPU

| | Colorlight (43 402.8 Hz) | KUBIX (15 919.8 Hz) |
|---|---|---|
| Autonomía de la FIFO, $1024 / FS_{REAL}$ | 23.6 ms | 64.3 ms |
| Recarga mínima | 42.4 Hz | 15.5 Hz |
| Muestras por cuadro a 60 cuadros/s | 723 (quedan 301 de margen) | 265 |
| Memoria | 1024 × 8 bits = 8 kbit: 1 DP16KD | 1 DPX9B |

**Carga de la CPU en KUBIX** (medida en la simulación del SoC):
- **Código desde la flash:** el firmware corre desde la flash SPI, y cada palabra de 32 bits cuesta unos 66 ciclos.
- **Costo actual:** `audio_servicio()` corre desde la RAM y lee 4 muestras por palabra. Gasta 39 ciclos por muestra, $39 \times 15\,919.8 / 27 \times 10^6 = 2.3\ \%$ de la CPU, y 0 en silencio.
- **Versión anterior:** gastaba 614 ciclos por muestra sonando (36 %) y 208 en silencio (12 %), porque escribía 0x80 para rellenar.

### 5.3 Resolución y salida

- **Resolución:** con 8 bits, $SQNR = 6.02N + 1.76 = 49.9$ dB [5]. Alcanza para el estilo retro de la consola, aunque en pasajes suaves se nota algo de ruido. Subir a 16 bits solo exige cambiar el formato del audio y el registro `DATA`, y duplica el tamaño.
- **Ancho de banda:** el audio llega hasta $FS_{REAL}/2$: 21.7 kHz en la Colorlight y 7.96 kHz en KUBIX, suficiente para efectos de 8 bits.
- **Por qué se duplica la muestra:** el módulo reproduce (L+R)/2. Si se envía $s$ en ambos canales, sale $s$. Si R fuera 0, saldría $s/2$, es decir, 6 dB menos.

---

## 6. Plataformas y recursos

| | Colorlight 5A-75E | Tang Nano 9K (KUBIX) |
|---|---|---|
| SoC | Propio: femtoRV32 + BRAM + UART + sustituto de la flash + `perip_i2s` | El de la consola KUBIX, con todos los periféricos del curso |
| Base del I2S | `0x0047_0000` (`cs8`) | `0x0046_0000` (`cs[6]`) |
| Pines BCLK / LRC / DIN | J16: G14 / F12 / F13 (V8) | 68 / 69 / 70 |
| Firmware | Desde la BRAM (4 o 16 KiB) | Desde la flash SPI (XIP), con `audio_servicio()` en la RAM |
| `perip_i2s` solo | 1 DP16KD, 153 FF, 227 LUT4, 59 CCU2C; Fmax 117 MHz (`make synth`, `make pnr`) | 1 DPX9B, 153 FF, 275 LUT, 113 ALU (`make synth FAMILIA=gowin YOSYS=yowasp-yosys`) |
| SoC completo | 2565 LUT (10 %), 775 FF, 3/56 DP16KD; Fmax 69.4 MHz a 25 MHz | 4654/8640 LUT4 (53 %), 2023/6480 FF, 17/26 BSRAM; Fmax 57.9 MHz a 27 MHz |

Notas sobre las herramientas:
- **Place and route en Gowin:** nextpnr-himbaechel exige asignar cada pin, y el núcleo solo tiene 76 pines de bus. Por eso en la Tang Nano el pnr se hace con el SoC de KUBIX.
- **Versión de Yosys:** con Yosys 0.33 la FIFO no va a un bloque DPX9B. Para Gowin hay que usar yowasp-yosys 0.71 o el de OSS CAD Suite.

---

## 7. Verificación

Cada prueba revisa su propio resultado y termina con error si falla.

| Nivel | Comando | Qué prueba | Criterio | Resultado |
|---|---|---|---|---|
| Módulos | `make sim` (`cores/i2s/rtl`) | Los 6 testbenches: `perip_i2s` (A1–A6, B1–B6) y cada submódulo contra su modelo | Cada uno imprime PASS | 6 / 6 PASS |
| Netlist | `make sim_post_syn` | El testbench de `perip_i2s` sobre la netlist del ECP5 | A1–A6 y B1–B6 sin FAIL | PASA |
| SoC Colorlight | `make sim_todo` (`integracion/colorlight_5a75e`) | `i2s_test`, `audio_test`, `audio_demo`, `dds_demo` y `musica` con la CPU, la flash simulada y un receptor I2S; `sim/check_sim.py` revisa la salida | Lo que sale por I2S es lo que la CPU escribió; tono de 440 ± 1 Hz; 0 tramas sin dato | 5 / 5 PASS |
| SoC KUBIX | `make -C rtl sim_audio` (en KUBIX) | `audio_test` desde la flash en el SoC completo; `check_audio.py` revisa la salida | K1–K4 | PASA: 5397 tramas sin errores, $F_s$ = 15 919.4 Hz |
| Placa Colorlight | `reproductor`, `i2s_test` | Sonido en el parlante | Se oye sin cortes; A7 con osciloscopio | Suena; A7 sin medir |
| Placa Tang Nano 9K | `audio_test` | K5 | K5 | Pendiente |

**Formas de onda** (`make figuras` en `cores/i2s/rtl`, desde el VCD del testbench):

<p align="center"><img src="cores/i2s/rtl/figuras/trama_i2s.png" alt="Trama I2S"></p>

Una trama con la muestra 0xFF (A2):
- **Inversión:** el bit 7 se invierte y sale `0111 1111` = +127, seguido de 8 ceros, en L y en R.
- **LRCLK:** baja en el slot 31 y sube en el 15, un BCLK antes de cada MSB.
- **Duración:** la trama dura 32 BCLK = 576 ciclos de `clk` con DIV = 18.
- **FIFO:** el pulso `load` (pop) baja `level` de 3 a 2.

<p align="center"><img src="cores/i2s/rtl/figuras/bit_i2s.png" alt="Dos bits"></p>

Dos bits con DIV = 18:
- **BCLK:** queda 9 ciclos en LOW y 9 en HIGH. SHIFT dura un ciclo y cae dentro del semiperiodo bajo.
- **Salidas registradas:** las tres salidas pasan por un flip-flop, así que `i2s_bclk` y `i2s_sd` cambian un ciclo después de la señal de la FSM.
- **Dato:** SD cambia después de la bajada de BCLK y el MAX98357A lo lee en la subida.

<p align="center"><img src="cores/i2s/rtl/figuras/parada_en0.png" alt="Parada con EN = 0"></p>

A6: se escribe EN = 0 en el slot 17.
- **Fin de la trama:** la FSM no corta; termina la trama hasta el slot 31.
- **Parada:** después pasa a IDLE (RUN = 0) y BCLK, LRCLK y SD quedan en 0. Así se evita quitar LRCLK con BCLK activo.

---

## 8. Depuración: lo que falló y cómo se corrigió

| Síntoma | Causa | Corrección |
|---|---|---|
| `make sim_post_syn` fallaba con Yosys 0.33 (`common_sim.vh` no encontrado y 523 celdas sin modelo) | Dependía de los archivos instalados de Yosys; en el modelo del curso el DP16KD es una caja negra | Modelos de `lattice_sim` copiados del curso y un DP16KD de comportamiento en `sim_post_syn/` |
| netlistsvg se caía con «Maximum call stack size exceeded» | Con `memory_map`, la FIFO de 1024 × 8 queda en 34 118 celdas | `memory -nomap`, como en `plantilla_entregas` |
| `make sim_todo` salía con código 0 aunque fallara un programa | El bucle del Makefile no propagaba el error | Cada simulación se revisa y `make` termina con error |
| En la Tang Nano, `DIV = 49` daba 17 219.4 Hz | El reloj es de 27 MHz y no de 25 MHz; esa $F_s$ queda entre los rangos de 16 y 32 kHz del MAX98357A | `DIV = 53`: 15 919.8 Hz, dentro de 15.2–16.8 kHz |
| En KUBIX el audio usaba el 36 % de la CPU sonando y el 12 % en silencio | El firmware corre desde la flash SPI (unos 66 ciclos por palabra), leía byte a byte y escribía 0x80 para rellenar | `audio_servicio()` en la RAM (`.fastcode`), lectura de a 4 muestras por palabra y sin relleno: con la FIFO vacía el periférico ya transmite silencio. Quedó en 2.3 % |
| Al cambiar de sonido quedaba el resto del anterior en la FIFO | La FIFO guardaba hasta 64 ms del sonido anterior | `FLUSH` en `sonido_reproducir()`. El UNDERFLOW que aparece entre el FLUSH y la primera escritura se borra con `CLR_ERR` |
| En la simulación de KUBIX, $F_s$ medía 15 935.7 Hz | `timescale` de 100 ps: `#18.52` se redondeaba y el reloj quedaba en 27.027 MHz | `timescale 1ns/1ps` y `#18.519`: 15 919.4 Hz |
| `audio_test` se quedaba sin muestras después de 1015 tramas | `esperar()` revisaba el tiempo antes de atender la FIFO | Primero `audio_servicio()` y después el tiempo |
| Icarus Verilog 12 no compilaba el SoC de KUBIX | Comas finales en listas de parámetros (`SOC.v`, `bram.v`); Yosys las acepta | Se quitaron en la copia de simulación; falta corregirlo en KUBIX |
| En Gowin con Yosys 0.33 la FIFO ocupaba 128 RAM16SDP4 | Esa versión no lleva esta memoria a un DPX9B | yowasp-yosys 0.71: 1 DPX9B |

---

## 9. Cómo reproducir

```bash
# Periférico (cores/i2s/rtl)
make sim                                  # 6 testbenches
make sim_post_syn                         # netlist del ECP5 (unos 2 min)
make synth                                # recursos en el ECP5
make synth FAMILIA=gowin YOSYS=yowasp-yosys   # recursos en el GW1NR-9
make svg                                  # esquemáticos de los 6 módulos
make figuras                              # las figuras de §7

# Firmware de la Colorlight (firmware)
make all_progs

# SoC de la Colorlight (integracion/colorlight_5a75e)
make sim_todo                             # 5 programas en el SoC simulado
make bit prog PROG=i2s_test               # a la placa

# KUBIX en la Tang Nano 9K (en el repo KUBIX2026/KUBIX)
make -C rtl sim_audio
make -C rtl NANO9K.synth NANO9K.prog
make -C rtl NANO9K.fw NANO9K_FW_PROG=audio_test
```

**Herramientas:**
- **Simulación:** Icarus Verilog 12 y Verilator 5.
- **Síntesis:** Yosys 0.33 o yowasp-yosys 0.71. El place and route se hace con nextpnr-ecp5, o con nextpnr-himbaechel y apycula para Gowin.
- **Firmware:** `riscv64-elf-gcc`.
- **Esquemáticos y audio:** netlistsvg y Python 3 (con ffmpeg solo para convertir audio).

---

## 10. Estructura del repositorio

Sigue la plantilla del curso (`2026_1/template`) [3].

```text
I2S/
├── README.md                    # este documento
├── diagrama_soc_digital1_v3.svg # diagrama del SoC del curso (copia sin cambios)
├── .github/ISSUE_TEMPLATE/      # formulario de tareas (tarea.yml)
├── planificacion/               # GitHub Projects y tabla de tareas del equipo
├── diagramas/                   # diagramas del sistema
├── docs/                        # protocolo y formato WAV
├── I2S_sonidos/, I2S_Sonidos_8bits/   # audio original y en 8 bits (WAV)
├── tools/                       # mkaudio.py, mksonidos.py, vcd_plot.py
├── cores/i2s/
│   ├── diagramas/               # flujo, bloques y estados (.drawio, .png y .pdf)
│   ├── rtl/                     # *.v, *_TB.v, *_sim.gtkw, Makefile, *.svg, figuras/
│   └── firmware/                # driver: i2s, audio, flash, hal_sonido
├── firmware/                    # programas de prueba e integración (Colorlight)
└── integracion/
    ├── colorlight_5a75e/        # SoC de prueba propio
    └── tang_nano_9k/            # cómo está en KUBIX
```

---

## 11. Uso de herramientas de IA

- **Asistente:** el equipo usó un asistente de IA (Claude, de Anthropic) para escribir y revisar RTL, testbenches, Makefiles, scripts y documentación.
- **Diagramas:** el asistente dibujó diagramas de referencia y el equipo los rehizo a mano en draw.io, como se autorizó en clase.
- **Audio:** los audios de `I2S_Sonidos_8bits` se convirtieron con ayuda de IA.
- **Verificación:** todo lo que está en el repositorio se comprobó con las pruebas de §7.

---

## 12. Dependencias

| Tema | Estado |
|---|---|
| Flash del grupo D | **Colorlight:** se usa un sustituto que solo lee (`flash_stub_grupoD.v`) con sus registros ×4 (issue #10). **KUBIX:** no aplica, porque los sonidos van dentro del firmware |
| Placa y `FCIA_FPGA` | Definidos: Colorlight a 25 MHz y Tang Nano 9K a 27 MHz |
| Pines | Definidos (§6) |

## Referencias

1. NXP Semiconductors, *UM11732: I2S bus specification*, Rev. 3.0, 2022. https://www.nxp.com/docs/en/user-manual/UM11732.pdf
2. Analog Devices (Maxim), *MAX98357A/MAX98357B*, hoja de datos: rangos de LRCLK, relación BCLK/LRCLK, MCLK, GAIN y SD_MODE. https://www.analog.com/media/en/technical-documentation/data-sheets/MAX98357A-MAX98357B.pdf
3. C. Camargo, *Proyecto PBL — Videojuego en FPGA (Digital 1)*, 2026-1. https://github.com/cicamargoba/digital_UN/tree/main/2026_1
4. C. Camargo, `test_peripherals/rtl/SOC.v`: frecuencias de reloj por placa. https://github.com/cicamargoba/digital_UN/tree/main/basic_circuits/test_peripherals
5. W. Kester, *MT-001: Taking the Mystery out of the Infamous Formula "SNR = 6.02N + 1.76 dB"*, Analog Devices. https://www.analog.com/media/en/training-seminars/tutorials/MT-001.pdf
6. P. Kabal, *Audio File Format Specifications: WAVE*, McGill University. https://www.mmsp.ece.mcgill.ca/Documents/AudioFormats/WAVE/WAVE.html
7. KUBIX2026, repositorio general de la consola. https://github.com/KUBIX2026/KUBIX
8. C. Camargo, *Rúbrica de evaluación de proyecto*. https://github.com/cicamargoba/digital_UN/blob/main/rubrica_evaluacion_proyecto.md
