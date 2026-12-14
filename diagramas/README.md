# Diagramas del sistema

Diagramas del periférico I2S dentro de la consola KUBIX. Los diagramas internos del periférico están en [`cores/i2s/diagramas/`](../cores/i2s/diagramas/).

| Archivo | Contenido |
|---|---|
| `flujo_1_general` | Hoja 1: flujo general, del juego a la flash, la FIFO, el transmisor y el parlante |
| `bloques_1_sistema` | Bloques del sistema: CPU, bus, decodificador (`cs8`, `0x470000`), `perip_i2s`, flash del grupo D y MAX98357A |
| `mapa_audio_flash` | Formato de `audio.bin` en la flash: directorio `KAUD` y archivos WAV |

Estos tres describen el SoC del curso y la Colorlight (`cs8`, `0x470000`, flash del grupo D). Cómo quedó el periférico en la consola KUBIX (Tang Nano 9K, `cs[6]`, `0x460000`, sonidos dentro del firmware) está en [`integracion/tang_nano_9k`](../integracion/tang_nano_9k/README.md).

> **Pendiente:**
> - Diagrama de bloques de la integración en KUBIX: `perip_i2s` en `cs[6]`, pines 68–70 y firmware desde la flash.
> - Corregir la flash a 4 MiB (W25Q32: bitstream en 0x000000–0x0FFFFF y audio en 0x100000–0x3FFFFF, 3 MiB), agregar el camino de `hal_sonido` (`DIV_SONIDO = 49`, imagen `KSND`) y exportar `.png` y `.pdf`.
