# Diagramas del periférico `perip_i2s`

Cada diagrama tiene su fuente editable (`.drawio`) y sus exportaciones (`.drawio.png` y `.drawio.pdf`). Los nombres de bloques, señales, estados y variables son los del Verilog (`cores/i2s/rtl`) y del C (`cores/i2s/firmware`).

| Archivo | Contenido | Implementado en |
|---|---|---|
| `B2_Periferico_I2S` | Bloques del periférico: `csr_dec`, `reg_control`, `reg_clkdiv`, banderas, `fifo_i2s`, `inv_b7` + `mux_s`, `shr_i2s`, `div_i2s`, `slot_i2s`, `ctrl_i2s`, salidas registradas y `mux_dout`, con señales y anchos de bus | `rtl/perip_i2s.v` y submódulos |
| `D_Estrados I2S` | FSM de Moore de `ctrl_i2s`: IDLE, LOAD, LOW, HIGH y SHIFT, con su codificación *one-hot*, transiciones y salidas | `rtl/ctrl_i2s.v` |
| `D_F_Hardaware` | Flujo del hardware: (a) escritura de registros, el productor de la FIFO; (b) transmisor, el consumidor; (c) lectura registrada de registros | `rtl/perip_i2s.v` y submódulos |
| `D_Flujo_Firwarfe_I2S` | Flujo del firmware: (a) `audio_init()`, (b) `audio_play(id, c)` con la validación del WAV, (c) `audio_stop(c)` | `firmware/audio.c` |
| `D_F_Firware_servicio` | Flujo del firmware: (a) `audio_service()`, una vez por cuadro; (b) `flash_leer()`, la interfaz con `spi_flash_ctrl` del grupo D | `firmware/audio.c`, `firmware/flash_spi_ctrl.c` |

Los diagramas del sistema (flujo general, bloques del sistema y mapa de la flash) están en [`diagramas/`](../../../diagramas/README.md).

> **Pendiente:**
> - **Flujo de `hal_sonido` de KUBIX:** `sonido_iniciar`, `sonido_reproducir` y `audio_servicio` en la RAM. El código está en el repo general (ver [`integracion/tang_nano_9k`](../../../integracion/tang_nano_9k/README.md#firmware-en-kubix)).
