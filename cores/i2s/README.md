# Periférico `perip_i2s`

Transmisor I2S con FIFO de 1024 muestras, conectado al bus CSR del SoC. La base la asigna el decodificador del SoC: `0x0047_0000` (`cs8`) en el mapa del curso y en la Colorlight, `0x0046_0000` (`cs[6]`) en KUBIX. La especificación completa (registros, errores, parámetros, restricciones y criterios de aceptación) está en el [README principal](../../README.md#3-especificación-del-periférico).

| Directorio | Contenido |
|---|---|
| [`diagramas/`](diagramas/README.md) | Diagramas de flujo, bloques y estados del periférico (`.drawio`, `.png` y `.pdf`) |
| [`rtl/`](rtl/) | Módulos Verilog, testbenches (`*_TB.v`), archivos `*_sim.gtkw`, `Makefile`, esquemáticos `.svg` y `figuras/` |
| [`firmware/`](firmware/README.md) | Driver en C de la Colorlight: `i2s`, `audio`, `flash` y `hal_sonido` |

```bash
cd rtl
make sim                                      # 6 testbenches, PASS/FAIL
make sim_post_syn                             # testbench sobre la netlist del ECP5
make synth                                    # recursos en el ECP5 (Colorlight)
make synth FAMILIA=gowin YOSYS=yowasp-yosys   # recursos en el GW1NR-9 (Tang Nano 9K)
```

El driver que corre en la consola KUBIX es otro, de una voz, y está en el repo general: ver [`integracion/tang_nano_9k`](../../integracion/tang_nano_9k/README.md#firmware-en-kubix).
