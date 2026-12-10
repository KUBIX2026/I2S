  # I2S_TX — Periférico de Audio para KUBIX (`cores/i2s/`)

**Equipo I — Electrónica Digital I (UNAL):** José Miguel Ramírez Rubiano, Gabriela Gordillo Camacho, Miguel Ángel Pinto.  
**Repositorio:** `https://github.com/KUBIX2026/I2S`

`perip_i2s` es el periférico transmisor de audio I2S de la consola KUBIX. Recibe muestras PCM de 8 bits sin signo desde el procesador **femtoRV32** a través del bus CSR (dirección base `0x470000`), invierte el bit 7 para convertirlas a complemento a 2, las almacena en una FIFO interna y las serializa por protocolo I2S (slot de 16 bits, mono duplicado en L y R) hacia un amplificador/DAC externo **MAX98357A**.

---

## 1. Estado de las pruebas

- [ ] Solo simulación.
- [x] Probado en placa: **Colorlight 5A-75E** (25 MHz).
- [ ] Probado en la **Tang Primer 25K** (50 MHz).

---

## 2. Herramientas y versiones necesarias

| Herramienta | Uso en el proyecto | Versión recomendada / probada |
| :--- | :--- | :--- |
| **OSS CAD Suite** (`iverilog`, `vvp`, `gtkwave`, `yosys`, `nextpnr-ecp5`, `ecppack`) | Simulación RTL/post-síntesis y síntesis para Colorlight 5A-75E | `[COMPLETAR: ej. 2025-XX-XX / yosys 0.4x]` |
| **Gowin EDA (`gw_sh`)** o **`nextpnr-himbaechel` + `gowin_pack`** | Síntesis y generación de bitstream `.fs` para Tang Primer 25K (`GW5A-LV25MG121NES`) | `[COMPLETAR: ej. Gowin EDA V1.9.10+]` |
| **`riscv32-unknown-elf-gcc`** (con `newlib`) | Compilación cruzada del driver y programas de prueba en C | `[COMPLETAR: ej. 13.2.0]` |
| **`openFPGALoader`** | Carga del bitstream en SRAM o Flash (Colorlight y Tang Primer 25K) | `>= 0.10.0` |
| **Python 3** + **`ffmpeg`** | Conversión de audios `.wav` a `.raw` y generación de imágenes de audio (`tools/`) | Python `>= 3.10`, ffmpeg `>= 6.0` |
| **GNU Make** | Automatización de simulación, firmware e integración | `>= 4.3` |

---

## 3. Estructura de archivos entregados (`cores/i2s/`)

### 3.1 Verilog final (`cores/i2s/rtl/`)
Sin dependencias externas al directorio `cores/i2s/rtl/` (todos los submódulos son Verilog estándar sintetizable):

| Archivo | Rol |
| :--- | :--- |
| `perip_i2s.v` | **Módulo principal (top del periférico)** — interfaz CSR + interconexión de submódulos |
| `fifo_i2s.v` | Memoria FIFO para desacoplar la escritura de la CPU y la transmisión I2S |
| `ctrl_i2s.v` | Máquina de estados (FSM) de control de transmisión |
| `div_i2s.v` | Divisor de frecuencia para generar `BCLK` a partir de `FCIA_FPGA` |
| `slot_i2s.v` | Contador de slots (0–31) y generación de `LRCLK` |
| `shr_i2s.v` | Registro de desplazamiento para serializar la muestra por `SD` |
| `*_TB.v`, `i2s_rx_model.v`, `*_sim.gtkw` | Testbenches unitarios/de integración, modelo receptor I2S y vistas de GTKWave |
| `sim_post_syn/ecp5_cells_post_syn.v` | Celdas para simulación post-síntesis |

### 3.2 Driver en C (`cores/i2s/firmware/`)
- `i2s.h` / `i2s.c`: Driver de bajo nivel (acceso a registros CSR del periférico).
- `audio.h` / `audio.c`: Motor de reproducción de audio PCM.
- `hal_sonido.h` / `hal_sonido.c`: Capa de abstracción (HAL) con las funciones listas para llamar desde el juego.
- `flash.h` / `flash_spi_ctrl.c`: Interfaz de lectura de pistas de audio desde la Flash SPI.
- `sonidos_vacio.c`: Tabla vacía de respaldo para pruebas sin Flash.

---

## 4. Interfaz de hardware del periférico (`perip_i2s.v`)

### 4.1 Lista de puertos

| Puerto | Dirección | Ancho (bits) | Pin externo FPGA | Descripción |
| :--- | :---: | :---: | :---: | :--- |
| `clk` | `input` | 1 | No (reloj del SoC) | Reloj del sistema (`FCIA_FPGA`) |
| `rst` / `reset` | `input` | 1 | No (reset del SoC) | `[COMPLETAR: confirmar nombre exacto en perip_i2s.v]` |
| `d_in` | `input` | 32 | No (bus CPU) | Bus de datos de entrada desde femtoRV32 |
| `cs` | `input` | 1 | No (bus CPU) | Chip Select del periférico (base `0x470000`) |
| `addr` | `input` | `[COMPLETAR: ej. 5]` | No (bus CPU) | Dirección interna de registro |
| `rd` | `input` | 1 | No (bus CPU) | Habilitación de lectura |
| `wr` | `input` | 1 | No (bus CPU) | Habilitación de escritura |
| `d_out` | `output` | 32 | No (bus CPU) | Bus de datos de salida hacia femtoRV32 |
| `bclk` / `i2s_bclk` | `output` | 1 | **Sí (MAX98357A BCLK)** | Reloj de bit I2S ($f_{BCLK} = 32 \cdot F_{S,\text{REAL}}$) |
| `lrclk` / `i2s_lrclk` | `output` | 1 | **Sí (MAX98357A LRC)** | Reloj de palabra/canal (`0` = L, `1` = R) |
| `sd` / `i2s_sd` | `output` | 1 | **Sí (MAX98357A DIN)** | Datos serie PCM, MSB primero, complemento a 2 |

> `[COMPLETAR: Verificar nombres exactos y anchos de puertos contra cores/i2s/rtl/perip_i2s.v]`

### 4.2 Mapa de registros CSR (Base: `0x470000`)

| Registro | Offset | Bits | Permisos | Valor tras Reset | Descripción |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `I2S_DATA` | `0x00` | `[7:0]` | W | `0x00` | Muestra PCM de 8 bits sin signo (silencio = `0x80`). El hardware invierte el bit 7. |
| `I2S_STATUS` | `0x04` | `[COMPLETAR]` | R | `[COMPLETAR]` | Banderas de estado de la FIFO (`full`, `empty`, etc.). |
| `I2S_CTRL` *(si aplica)* | `[COMPLETAR]` | `[COMPLETAR]` | R/W | `[COMPLETAR]` | `[COMPLETAR: habilitar/resetear FIFO o eliminar fila si no existe]` |

> `[COMPLETAR: Confirmar offsets exactos, bits de estado y valores de reset según perip_i2s.v y i2s.h]`

### 4.3 Reloj, divisor (`DIV`) y reset

- **Fórmula del divisor entero:**
  $$\text{DIV} = \text{round}\left(\frac{F_{\text{FPGA}}}{32 \cdot F_S}\right), \qquad F_{S,\text{REAL}} = \frac{F_{\text{FPGA}}}{32 \cdot \text{DIV}}$$
- **Frecuencia utilizada en las pruebas actuales (Colorlight 5A-75E):** `25 MHz` → `DIV = 18` ($F_{S,\text{REAL}} = 43\,402.8\text{ Hz}$).
- **Configuración requerida para integración en Tang Primer 25K:** `50 MHz` → **`DIV = 35`** ($F_{S,\text{REAL}} = 44\,642.9\text{ Hz}$).
- **Polaridad del reset:** `[COMPLETAR: Activo en alto (1) o activo en bajo (0), según perip_i2s.v]`.

### 4.4 Archivo de pines (`.lpf` y plantilla `.cst`)

- **Colorlight 5A-75E (probado):** `integracion/colorlight_5a75e/rtl/SOC.lpf`
  - Voltaje: `LVCMOS33` (3.3 V), Pull-up: `NONE` (salidas push-pull hacia MAX98357A).
  - Pines actuales: `[COMPLETAR: copiar líneas LOCATE de BCLK, LRCLK y SD desde integracion/colorlight_5a75e/rtl/SOC.lpf]`.
- **Tang Primer 25K (por asignar con integración):** crear `SOC.cst` con estándar `LVCMOS33` y `PULL_MODE=NONE` en 3 pines libres de cualquier PMOD (ej. J4/J5/J6):

```tcl
IO_LOC  "i2s_bclk"  <PIN_BCLK>;
IO_PORT "i2s_bclk"  IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;

IO_LOC  "i2s_lrclk" <PIN_LRCLK>;
IO_PORT "i2s_lrclk" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;

IO_LOC  "i2s_sd"    <PIN_SD>;
IO_PORT "i2s_sd"    IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
```

---

## 5. Orden de compilación y comandos exactos

> **Clonación inicial (desde cualquier directorio):**
> ```bash
> git clone [https://github.com/KUBIX2026/I2S.git](https://github.com/KUBIX2026/I2S.git)
> cd I2S
> ```

### Paso 1 — Simulaciones del periférico (RTL y post-síntesis)
**Carpeta de ejecución:** `cores/i2s/rtl/`

```bash
cd cores/i2s/rtl

# Simulación comportamental (compila con iverilog, corre vvp y abre GTKWave)
make sim

# Simulación post-síntesis (sintetiza con Yosys y verifica compuertas)
make sim_post_syn
```
*Archivos que intervienen:* `perip_i2s.v`, `ctrl_i2s.v`, `div_i2s.v`, `fifo_i2s.v`, `shr_i2s.v`, `slot_i2s.v`, `perip_i2s_TB.v`, `i2s_rx_model.v` y `sim_post_syn/ecp5_cells_post_syn.v`.

### Paso 2 — Preparación de audios (opcional si ya existen en `I2S_Sonidos_8bits/`)
**Carpeta de ejecución:** `tools/` (o desde `integracion/colorlight_5a75e/` vía Makefile)

```bash
cd tools
python3 mkaudio.py   # Convierte audios a 8 bits sin signo mono a FS_REAL
python3 mksonidos.py # Genera tabla/imagen de sonidos para Flash/C
```
*(Ver `tools/README.md` para argumentos exactos de cada script).*

### Paso 3 — Compilación del Firmware (Driver + Programa de prueba)
**Carpeta de ejecución:** `firmware/`

```bash
cd firmware

# Compilar programa de prueba (ej. i2s_test, audio_test, dds_demo, probar_sonidos, musica)
make PROG=i2s_test
```
*Archivos que intervienen:* `firmware/common/start.S`, `firmware/common/linker.ld`, `firmware/common/uart.c`, `cores/i2s/firmware/*.c`, `firmware/<PROG>/main.c`, `firmware/common/bin2hex.py`.  
*Salida:* genera `firmware.elf`, `firmware.bin` y `firmware.hex` (imagen de BRAM para el SoC).

### Paso 4 — Síntesis y generación de bitstream

#### A) En Colorlight 5A-75E (`.bit` — flujo probado actualmente)
**Carpeta de ejecución:** `integracion/colorlight_5a75e/`

```bash
cd integracion/colorlight_5a75e

# 1. Sintetizar el SoC completo y generar el bitstream (.bit)
make bit

# 2. Cargar en SRAM volátil
make prog

# 3. (Opcional) Grabar bitstream y audios en la Flash SPI
make flash
make audio
```
*Herramientas internas:* `yosys` (`synth_ecp5`) → `nextpnr-ecp5` → `ecppack` → `openFPGALoader`.

#### B) En Tang Primer 25K (`.fs` — flujo para integración)
**Carpeta de ejecución:** carpeta del SoC de integración de la Tang Primer 25K (con `DIV = 35` en `perip_i2s.v` y los pines definidos en `SOC.cst`).

- **Opción 1 — Con Gowin EDA (`gw_sh`):**
  ```bash
  # Sintetiza, hace place & route y genera impl/pnr/SOC.fs
  gw_sh build_tang25k.tcl
  ```
- **Opción 2 — Con herramientas abiertas (Yosys + `nextpnr-himbaechel` + `gowin_pack`):**
  ```bash
  # 1. Síntesis
  yosys -p "read_verilog SOC.v cores/i2s/rtl/*.v <otros_cores>; synth_gowin -top SOC -json build/SOC.json"

  # 2. Place & Route
  nextpnr-himbaechel --json build/SOC.json --write build/SOC_pnr.json \
    --device GW5A-LV25MG121NES --vopt family=GW5A-25A --vopt cst=SOC.cst

  # 3. Generación del bitstream (.fs)
  gowin_pack -d GW5A-25A -o build/SOC.fs build/SOC_pnr.json
  ```

### Paso 5 — Carga en la Tang Primer 25K
**Carpeta de ejecución:** carpeta donde se generó `SOC.fs`

```bash
# Carga en SRAM (volátil, rápida para pruebas)
openFPGALoader -b tangprimer25k build/SOC.fs

# Carga en Flash interna (persistente tras reinicio)
openFPGALoader -b tangprimer25k -f build/SOC.fs
```

---

## 6. Procedimiento de verificación y salida esperada

### 6.1 Verificación en simulación
1. Ejecutar `make sim` y `make sim_post_syn` en `cores/i2s/rtl/`.
2. **Salida esperada:**
   - En terminal: todos los casos de prueba del `perip_i2s_TB.v` terminan en `PASS` / sin errores de comparación contra `i2s_rx_model.v`.
   - En GTKWave: `bclk` oscila a $32 \cdot F_{S,\text{REAL}}$, `lrclk` cambia un ciclo antes del MSB de cada canal (slots 15 y 31), y `sd` transmite los 8 bits de la muestra invertida (bit 7) en la parte alta de cada slot de 16 bits, seguidos de 8 ceros, duplicada en ambos canales.

### 6.2 Verificación en hardware (Placa + MAX98357A + Parlante)
1. Conectar el módulo **MAX98357A**: `BCLK`, `LRC`, `DIN` a los pines asignados, `VIN` a `3.3V` o `5V`, `GND` a tierra común con la FPGA, y el parlante a las salidas `+/-`.
2. Compilar y cargar el programa de prueba `firmware/i2s_test/` (o `firmware/dds_demo/` / `firmware/probar_sonidos/`).
3. Abrir monitor serial UART (`115200 8N1`):
   ```bash
   picocom -b 115200 /dev/ttyUSB0
   ```
4. **Salida esperada:**
   - **Audio:** se escucha claramente el tono de prueba / secuencia de sonidos sin cortes ni saturación.
   - **Consola UART:** `[COMPLETAR: pegar 3-5 líneas de la salida esperada de i2s_test/main.c]`.

---

## 7. Reporte de síntesis y evidencia en hardware

### 7.1 Reporte de síntesis (`perip_i2s.v`)

| FPGA / Herramienta | LUTs | Flip-Flops | BRAM | Frecuencia máxima ($F_{\max}$) |
| :--- | :---: | :---: | :---: | :---: |
| **Colorlight 5A-75E** (Yosys + nextpnr-ecp5) | `[COMPLETAR]` | `[COMPLETAR]` | `[COMPLETAR]` | `[COMPLETAR] MHz` |
| **Tang Primer 25K** (Gowin / Himbaechel) | *Pendiente integración* | *Pendiente* | *Pendiente* | *Pendiente* |

### 7.2 Evidencia en hardware
- Registro y captura de pruebas en placa física (Colorlight 5A-75E): ver [`planificacion/verificacion_hardware.md`](planificacion/verificacion_hardware.md) y [`planificacion/verificacion_hardware.png`](planificacion/verificacion_hardware.png).

---

## 8. Funciones para el juego (`cores/i2s/firmware/hal_sonido.h`)

El grupo de desarrollo del juego interactúa únicamente con la capa HAL (`hal_sonido.h` / `audio.h`) sin manipular registros CSR directamente:

- **Inicialización:** inicialización del periférico y limpieza de la FIFO al arrancar la consola.
- **Reproducción de música de fondo (bucle):** iniciar, cambiar o detener la pista de fondo sin bloquear el bucle principal del juego.
- **Disparo de efectos de sonido (eventos):** reproducir efectos cortos (colisiones, disparos, PONG, intros) desde la Flash.
- **Servicio periódico en el bucle del juego:** función de actualización no bloqueante que alimenta la FIFO cuando hay espacio disponible (`!FIFO_FULL`).

> `[COMPLETAR: Insertar aquí las firmas exactas de las funciones públicas definidas en cores/i2s/firmware/hal_sonido.h]`

---

## 9. Dependencias, configuraciones especiales y errores conocidos

- **Cambio de reloj al migrar a Tang Primer 25K (50 MHz):** Es obligatorio actualizar el parámetro `DIV` de `18` (25 MHz) a **`35`** (50 MHz) al instanciar `perip_i2s` en `SOC.v`. Si se deja `DIV = 18` a 50 MHz, el audio sonará al doble de velocidad y una octava más agudo.
- **Dependencia con el módulo de Flash (Grupo D):** La reproducción de música y efectos pregrabados (`I2S_Sonidos_8bits/`) requiere una lectura sostenida mínima de **~44.6 kB/s** (a 50 MHz) y ~10.5 MB de espacio si se incluye el catálogo completo (los efectos solos ocupan ~0.37 MB). Para pruebas independientes sin Flash del Grupo D, usar `integracion/colorlight_5a75e/rtl/flash_stub_grupoD.v` o el programa `firmware/dds_demo/`.
- **Parada segura del MAX98357A:** El transmisor solo detiene `BCLK` al completar una trama entera de 32 slots; nunca se debe detener `LRCLK` mientras `BCLK` siga activo o el amplificador entrará en estado indefinido.
- **Error común — Permisos USB en Linux:** Si `openFPGALoader` falla por permisos, ejecutar con `sudo` o configurar las reglas `udev` del programador.
- **Error común — `MCLK` no requerido:** El MAX98357A no usa señal `MCLK`; no es necesario asignar ni rutear un cuarto pin de reloj.
