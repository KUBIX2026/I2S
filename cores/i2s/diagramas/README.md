# Diagramas del periférico `perip_i2s`

Cada diagrama tiene su fuente editable (`.drawio`) y su exportación (`.drawio.png`; el de estados también en `.drawio.pdf`). La plantilla de entregas pide cada diagrama en `.png` y en `.pdf`, con los nombres de bloques, señales, estados y parámetros iguales a los del Verilog (`cores/i2s/rtl`) y del C (`cores/i2s/firmware`).

| Archivo | Contenido | Implementado en |
|---|---|---|
| `flujo_2_firmware_init_play` | Hoja 2: `audio_init()`, `audio_play(id, c)` y `audio_stop(c)` | `firmware/audio.c` |
| `flujo_3_firmware_servicio` | Hoja 3: `audio_service()` y `flash_leer()` (interfaz con el grupo D) | `firmware/audio.c`, `firmware/flash_spi_ctrl.c` |
| `flujo_4_hardware` | Hoja 4: interfaz CSR (productor de la FIFO), transmisor (consumidor) y lectura de registros | `rtl/perip_i2s.v` y submódulos |
| `bloques_2_perip_i2s` | Submódulos, señales y anchos de bus | `rtl/*.v` |
| `estados_ctrl_i2s` | FSM de Moore de `ctrl_i2s`: IDLE, LOAD, LOW, HIGH y SHIFT, con la tabla de salidas | `rtl/ctrl_i2s.v` |

El primer borrador del flujo del transmisor (`i2s_flujo.png`, reemplazado por `flujo_4_hardware`) se movió a [`planificacion/borradores/`](../../../planificacion/borradores/).

Los diagramas del sistema (flujo general, bloques del sistema y mapa de la flash) están en [`diagramas/`](../../../diagramas/).

> **Pendiente:**
> - **Exportar de nuevo** `bloques_2_perip_i2s` (`mux_dout` y `empty` son registrados) y `flujo_4_hardware` (la lectura de registros es registrada), con `FCIA_FPGA` = 25 MHz.
> - **Exportar los `.pdf`** de todos (draw.io: *Archivo → Exportar como → PDF*).
> - **Agregar la hoja de flujo de `hal_sonido`** (`sonido_iniciar`, `initSound`, `playSound`/`sonido_bucle`, `audio_servicio`), que hoy no tiene diagrama.
