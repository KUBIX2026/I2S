# Integración

| Directorio | Contenido |
|---|---|
| [`colorlight_5a75e/`](colorlight_5a75e/README.md) | SoC de prueba del Equipo I en la Colorlight 5A-75E: femtoRV32 + BRAM + UART + `perip_i2s` + sustituto de la flash. Compila, programa y simula todo con `make` |
| [`tang_nano_9k/`](tang_nano_9k/README.md) | Cómo quedó `perip_i2s` en la consola KUBIX (Tang Nano 9K, repo general): instancia, dirección `0x0046_0000`, pines, `DIV = 53`, recursos y pruebas |

## Cómo se conecta `perip_i2s` en el SoC compartido de la consola

El periférico usa el contrato de puertos del curso y la ventana `0x470000–0x47FFFF` (`cs8`) del mapa de memoria de `2026_1/README.md`. En el `SOC.v` compartido hacen falta cuatro cambios. En KUBIX quedó en `0x460000` (`cs[6]`), con `FCIA_FPGA` = 27 MHz: ver [`tang_nano_9k/`](tang_nano_9k/README.md).

**1. Instancia** (los nombres de señales son los de `test_peripherals/rtl/SOC.v`):

```verilog
wire [31:0] i2s_dout;
wire        i2s_bclk, i2s_lrclk, i2s_sd;

perip_i2s #(
    .FCIA_FPGA (25000000),      // frecuencia de clk del SoC
    .FS_AUDIO  (44100)          // DIV_RESET = round(FCIA_FPGA / (32*FS_AUDIO))
) i2s0 (
    .clk       (clk),
    .rst       (!resetn),       // activo en alto
    .d_in      (mem_wdata),
    .cs        (cs[8]),
    .addr      (mem_addr[3:0]),
    .rd        (rd),
    .wr        (wr),
    .d_out     (i2s_dout),
    .i2s_bclk  (i2s_bclk),
    .i2s_lrclk (i2s_lrclk),
    .i2s_sd    (i2s_sd)
);
```

**2. Decodificador y mux:** `16'h0047: cs = ...` debe activar `cs[8]`, y el mux de lectura debe devolver `i2s_dout` cuando `cs[8] = 1`.

**3. Pines:** son las tres salidas hacia el MAX98357A. En la Colorlight 5A-75E V8 son G14, F12 y F13 (J16 pines 1, 3 y 5); ver `colorlight_5a75e/rtl/SOC.lpf`.

**4. Archivos:** hay que agregar a la lista de fuentes `cores/i2s/rtl/{perip_i2s,fifo_i2s,div_i2s,slot_i2s,shr_i2s,ctrl_i2s}.v` y, al firmware, `cores/i2s/firmware/{i2s,audio,flash_spi_ctrl}.c`.

`d_out` es registrado (latencia de 1 ciclo, igual que la BRAM y `perip_uart`), así que funciona con la femtoRV32 del curso sin `mem_rbusy`.

## Dependencia con el grupo D (flash)

`audio_service()` lee la flash con `flash_leer()` (Hoja 3 b), que usa los registros de `spi_flash_ctrl` del grupo D. Antes de integrar hay que acordar con ellos:

1. **Direcciones alineadas a 4 bytes.** Con las direcciones actuales de su `REGISTROS.md` (0x07, 0x09, 0x11, ...), la femtoRV32 daña las escrituras (issue #10 de este repositorio). Mientras tanto se usan esas direcciones ×4 (macro `FLASH_OFF` en `flash.h`).
2. **Ancho de `addr`.** Con ×4 el registro más alto (`BORRAR_CHIP`, 0x30 → 0xC0) necesita `addr[7:0]`.
3. **Región de audio.** `AUDIO_BASE = 0x100000` y `AUDIO_TAM = 0x300000` en la flash de 4 MiB de la Colorlight. En otra placa solo cambian esas dos constantes (`audio.h` y `mkaudio.py --base --tam`).
