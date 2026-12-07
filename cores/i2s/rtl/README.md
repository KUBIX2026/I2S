# RTL del periférico `perip_i2s`

| Archivo | Contenido |
|---|---|
| `perip_i2s.v` | Módulo superior: `csr_dec`, `reg_control`, `reg_clkdiv`, banderas, `inv_b7`, `mux_s`, salidas registradas y `mux_dout` |
| `fifo_i2s.v` | FIFO síncrona de 1024 × 8 (DP16KD) con `empty` registrado |
| `div_i2s.v` | Divisor de BCLK: `cnt_div`, `t_high`, `t_low` |
| `slot_i2s.v` | Contador de slots: `slot`, `last`, `lr` |
| `shr_i2s.v` | Registro de desplazamiento de la trama |
| `ctrl_i2s.v` | FSM de Moore IDLE · LOAD · LOW · HIGH · SHIFT |
| `<modulo>_TB.v` | Un testbench automático por módulo |
| `<modulo>_sim.gtkw` | Señales para GTKWave de cada testbench (nombre de la plantilla de entregas) |
| `i2s_rx_model.v` | Receptor I2S de referencia, que decodifica como el MAX98357A (solo simulación) |
| `Makefile` | El del curso, con `TARGET` y `OBJS` (ver Uso) |
| `lattice_sim/` | Modelos de simulación de las celdas del ECP5 (`common_sim.vh`, `ccu2c_sim.vh`, `cells_ff.vh`, `cells_io.vh`), copiados de `basic_circuits/Verilog/lattice_sim` del curso |
| `sim_post_syn/ecp5_cells_post_syn.v` | Incluye esos modelos y agrega un DP16KD de comportamiento (en Yosys es una caja negra): es `ICE40_SIM_CELLS` en `make sim_post_syn` |
| `*.svg` | Esquemáticos generados con `make svg` (Yosys + netlistsvg, con la receta del curso) |
| `figuras/` | Formas de onda de la simulación generadas con `make figuras` |

## Uso

El `Makefile` es el del curso ([`basic_circuits/Verilog/Makefile`](https://github.com/cicamargoba/digital_UN/blob/main/basic_circuits/Verilog/Makefile) y su versión de [`plantilla_entregas`](https://github.com/cicamargoba/digital_UN/tree/main/plantilla_entregas)): las mismas variables `TARGET` (módulo superior, `perip_i2s`) y `OBJS` (sus archivos Verilog) y los tres objetivos obligatorios de la plantilla de entregas, en este orden:

```bash
make sim            # los 6 testbenches con resumen PASS/FAIL (~15 s) y GTKWave con perip_i2s_sim.gtkw
make sim_post_syn   # synth_ecp5 (registro en synth.log) y perip_i2s_TB sobre la netlist (~2.5 min)
make svg            # los 6 esquemáticos .svg
```

Otros objetivos:

```bash
make sim TARGET=fifo_i2s   # igual que make sim, pero abre en GTKWave el de fifo_i2s
make sim_fifo_i2s   # un solo testbench, sin GTKWave (sim_<modulo>)
make wave           # GTKWave con <TARGET>_sim.gtkw
make lint           # Verilator -Wall
make synth          # síntesis para el LFE5U-25F y conteo de celdas
make pnr            # place & route: Fmax con clk de 25 MHz
make figuras        # figuras/*.png desde perip_i2s_TB.vcd
```

- **Herramientas:** `iverilog`, `yosys` (o `yowasp-yosys`: `make sim_post_syn YOSYS=yowasp-yosys`), `netlistsvg` (`npm install -g netlistsvg`) y `gtkwave`; `verilator` y `nextpnr-ecp5` solo para `lint` y `pnr`.
- **Sin pantalla** (servidor o CI), `make sim` y `make sim_post_syn` no abren GTKWave y solo lo avisan. Con pantalla, `make sim GTKWAVE=true` tampoco lo abre.
- **Simulación post-síntesis:** usa los modelos de celdas de [`lattice_sim/`](lattice_sim/), así que no depende de dónde instaló Yosys sus archivos (yowasp no trae `yosys-config`). Pasa con Yosys 0.33 y con yowasp-yosys 0.71.
- **Diferencias con el Makefile del curso:**
  - `make sim` corre los 6 testbenches y no solo el de `TARGET`, y termina con error si alguno imprime `FAIL`.
  - `ICE40_SIM_CELLS` apunta a `sim_post_syn/ecp5_cells_post_syn.v`, porque en `cells_sim_ecp5.v` el DP16KD de la FIFO es una caja negra.
  - `make svg` usa `memory -nomap`, como `plantilla_entregas`: con `memory_map` la FIFO de 1024 × 8 queda en 34 118 celdas y netlistsvg se cae. Genera los 6 `.svg` y no abre google-chrome.
  - `make clean` no borra los `.svg`, que se entregan.

## Testbenches y criterios

Todos los testbenches son automáticos: comparan contra un modelo o una tabla e imprimen `PASS` o `FAIL`. `make sim` termina con error si alguno falla.

| Testbench | Estímulo | Resultado esperado y criterio |
|---|---|---|
| `perip_i2s_TB` | Bus CSR igual al de la CPU (escritura de 1 ciclo; lectura con `d_out` un ciclo después) y salida decodificada por `i2s_rx_model` | Criterios A1–A6 del [README del periférico](../README.md#6-criterios-de-aceptación) y B1–B6 (abajo). PASS si no hay ninguna diferencia |
| `fifo_i2s_TB` | 40 000 ciclos de `push_req`, `pop_req` y `flush` al azar, en fases que llenan y vacían la FIFO; luego casos dirigidos | En cada ciclo, `level`, `full`, `empty` y `dout` coinciden con un modelo de cola. Debe llegar a 1024 |
| `div_i2s_TB` | DIV = 4, 5, 6, 7, 18 y 49; `div_en` en 0, en 1 y en 0 a mitad de periodo | `t_high` en `⌊DIV/2⌋ − 1` y `t_low` en `DIV − 1`, de 1 ciclo; `cnt_div` = 0 sin `div_en` |
| `slot_i2s_TB` | 32 pulsos de `inc_slot`; `rst_slot` e `inc_slot` a la vez | `last` solo en 31, `lr` solo en 15–30 y `rst_slot` con prioridad |
| `shr_i2s_TB` | `load` con 0x00, 0x7F, 0x80, 0xFF, 0xA5 y 20 valores al azar, seguido de 32 `shift` | `q31` entrega `{muestra, 00, muestra, 00}` MSB primero; `load` gana a `shift` |
| `ctrl_i2s_TB` | Los 5 estados × las 16 combinaciones de `(en, t_high, t_low, last)`; luego con `div_i2s` y `slot_i2s` reales | Las 80 transiciones y las salidas de Moore coinciden con la tabla; trama de 32·DIV ciclos con 32 BCLK; EN = 0 en el slot 10 deja salir los 22 BCLK que faltan |

Pruebas adicionales de `perip_i2s_TB`:

| ID | Prueba | Criterio |
|---|---|---|
| B1 | CLKDIV con 3, 0, 4, 0xFFFF y `0xABCD_0007`; con RUN = 1 | Se ignoran DIV < 4 y la escritura con RUN = 1; `d_in[31:16]` no cuenta |
| B2 | DIV = 5 y 7 (impares) | BCLK en 0 durante `⌊DIV/2⌋` y en 1 durante `DIV − ⌊DIV/2⌋`; trama de 32·DIV |
| B3 | DATA y las 12 direcciones sin registro; escritura con `cs = 0` | Leen 0 y no cambian nada |
| B4 | 6000 muestras al azar escritas como el firmware (revisa FULL; pausas al azar) | Salen las 6000 en orden, sin OVERFLOW ni UNDERFLOW |
| B5 | Con la FIFO vacía y EN = 1, una escritura en cada una de las 132 fases de una trama (DIV = 4) | La muestra sale exactamente una vez y nunca sale un valor viejo de la BRAM |
| B6 | FLUSH con el transmisor corriendo | LEVEL = 0, RUN sigue en 1 y después sale silencio |

Además, en toda la simulación se revisa que SD y LRCLK nunca cambien con BCLK en 1 y que cada semitrama tenga 16 bits.

## Resultados

```text
$ make sim
  perip_i2s  PASS: perip_i2s cumple A1-A6 y B1-B6
  fifo_i2s   PASS: fifo_i2s coincide con el modelo de cola
  div_i2s    PASS: div_i2s genera t_high y t_low en los ciclos esperados
  slot_i2s   PASS: slot_i2s cuenta 0..31 con last y lr correctos
  shr_i2s    PASS: shr_i2s serializa {muestra, 00, muestra, 00} MSB primero
  ctrl_i2s   PASS: ctrl_i2s sigue la tabla de estados y arma tramas de 32*DIV ciclos
--------------------------------------------------------------
sim: los 6 testbenches pasan
gtkwave perip_i2s_sim.gtkw
```

- **`perip_i2s_TB`:**
  - 7722 tramas recibidas, con 0 semitramas mal formadas y 0 cambios con BCLK en 1.
  - Periodo de LRCLK de 576 ciclos (32 × 18), con BCLK 9 ciclos en alto y 9 en bajo.
  - Con DIV = 5 y 7, el periodo es 160 y 224 ciclos.
- **`fifo_i2s_TB`:** 42 098 ciclos, con 16 426 *push*, 12 792 *pop*, 12 *flush* y nivel máximo de 1024.
- **`sim_post_syn`:** el mismo `perip_i2s_TB` pasa A1–A6 y B1–B6 sobre la netlist de Yosys (LUT4, flip-flops, CCU2C y DP16KD).
- **Síntesis** (Yosys `synth_ecp5`; nextpnr-ecp5 para LFE5U-25F, CABGA256, *speed* 6):

| Recurso | Uso |
|---|---|
| LUT4 | 241 |
| TRELLIS_FF | 153 |
| CCU2C (sumadores) | 58 |
| PFUMX / L6MUX21 | 65 / 32 |
| DP16KD | 1 (la FIFO) |
| Fmax del periférico solo | 113.4 MHz (el reloj es de 25 MHz) |

### Validación de los testbenches

Para comprobar que las pruebas detectan errores reales, se introdujeron fallas en copias del RTL. Cada falla la detectó al menos un testbench:

| Falla introducida | Detectada por |
|---|---|
| `empty` combinacional en `fifo_i2s` (sin el ciclo de la BRAM) | B5 |
| Dirección de lectura de la BRAM sin adelantar en el *pop* | `fifo_i2s_TB` (11 984 diferencias) |
| `lr` = slots 16–31 (MSB sin el retardo de 1 BCLK) | A2, A3, A4 |
| La FSM vuelve a IDLE con EN = 0 a mitad de trama | A6 (la simulación no termina la trama) |
| `t_high` un ciclo tarde | A3, B2 |
| Sin invertir el bit 7 | A2, A4, A6, B4, B5 |
| CLKDIV se puede escribir con RUN = 1 | B1 |
| `push` sin revisar `full` | A4, A5 |

## Formas de onda

Las figuras se generan con `make figuras` (`tools/vcd_plot.py` lee `perip_i2s_TB.vcd`). Las mismas señales se ven en GTKWave con `make wave`.

![Trama I2S](figuras/trama_i2s.png)

**Trama I2S con la muestra 0xFF (criterio A2).**
- **Datos:** el bit 7 invertido da `0111 1111` y le siguen 8 ceros, en L y en R. El receptor obtiene +127.
- **LRCLK:** baja en el slot 31 de la trama anterior y sube en el slot 15, un BCLK antes del MSB de cada canal.
- **FIFO:** el pulso de `load` al final del slot 31 saca la siguiente muestra (`level` baja de 3 a 2), y la trama dura 32 BCLK (576 ciclos).

![Dos bits](figuras/bit_i2s.png)

**Detalle de dos bits con DIV = 18.**
- **Divisor:** `cnt_div` cuenta de 0 a 17. LOW dura hasta `t_high` (cuenta 8) y HIGH hasta `t_low` (cuenta 17).
- **LOAD y SHIFT:** duran un ciclo con `cnt_div = 0`.
- **Salidas:** `i2s_bclk` es `bclk` retrasado un ciclo por el flip-flop de salida.
- **Datos:** SD cambia un ciclo después de la bajada de `i2s_bclk` y queda estable 8 ciclos (320 ns) antes de la subida, que es cuando lee el MAX98357A.

![EN = 0 a mitad de trama](figuras/parada_en0.png)

**EN = 0 a mitad de trama (criterio A6).**
- **La trama termina:** la escritura de `CONTROL = 0` llega en el slot 17. La FSM revisa EN solo en el slot 31, así que la trama sale completa.
- **Parada:** después la FSM pasa a IDLE (`run = 0`) y BCLK, LRCLK y SD quedan en 0.
- **FIFO:** las muestras que no salieron siguen en la FIFO (LEVEL = 5).
