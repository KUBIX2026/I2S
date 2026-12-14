# Planificación del proyecto — Digital 1

## Herramienta

Utilizar **GitHub Projects** como planificador común del curso. Los *issues* pueden pertenecer al repositorio general o a los repositorios de los equipos, pero todos deben agregarse al mismo proyecto general.

## Configuración del proyecto

Crear estos campos:

| Campo | Tipo recomendado |
|---|---|
| Estado | Selección: pendiente, en desarrollo, bloqueada, terminada |
| Equipo | Selección |
| Responsable | Persona |
| Fecha de inicio | Fecha |
| Fecha de entrega | Fecha |
| Dependencias | Texto o vínculo a otro *issue* |
| Repositorio | Repositorio |
| Evidencia / Pull request | Texto o vínculo |

Crear dos vistas:

1. **Seguimiento:** tabla agrupada por equipo y ordenada por estado.
2. **Cronograma:** *roadmap* basado en las fechas de inicio y entrega.

## Uso

1. Crear la tarea con el formulario `tarea.yml`.
2. Asignar una persona responsable.
3. Agregar el *issue* al GitHub Project general.
4. Completar fechas, dependencias y equipo.
5. Vincular el *pull request* que implementa la tarea.
6. Cerrar la tarea únicamente cuando exista evidencia verificable.

Al copiar esta plantilla al repositorio de un equipo, el directorio `.github/ISSUE_TEMPLATE/` debe quedar en la raíz del nuevo repositorio para que GitHub habilite el formulario.

## Tareas del Equipo I

Cada tarea es un *issue* de este repositorio, creado con `tarea.yml` y agregado al GitHub Project general de KUBIX2026. La tabla resume su estado según la evidencia del repositorio al 13 de diciembre de 2026.

| Issue | Tarea | Responsable | Inicio | Entrega | Dependencias | Estado | Evidencia |
|---|---|---|---|---|---|---|---|
| #4 | Testbenches automáticos por módulo | @P1nt0x | 2026-11-16 | 2026-12-07 | #5 | Terminada | `cores/i2s/rtl/*_TB.v`; `make sim` (6/6 PASS) y `make sim_post_syn`; commits `100e171`, `1a61317` (PR #2, #3) |
| #5 | RTL de `perip_i2s` y submódulos | @P1nt0x | 2026-11-16 | 2026-12-07 | Especificación (README §3) | Terminada | `cores/i2s/rtl/*.v`; commit `bc6fba7` (PR #2) |
| #6 | Driver en C: `i2s.c`, `audio.c` y `flash_leer` | @P1nt0x | 2026-11-16 | 2026-12-07 | Diagramas de flujo del firmware; #10 | Terminada | `cores/i2s/firmware/`; commit `f9d6774` (PR #2) |
| #7 | Diagrama de estados de `ctrl_i2s` | @JoseMiguel2415 | 2026-11-16 | 2026-12-10 | #5 | Terminada | `cores/i2s/diagramas/D_Estrados I2S.*`; commit `70aadff` |
| #8 | Programas de prueba (7) | @P1nt0x | 2026-11-16 | 2026-12-10 | #6, #12 | Terminada | `firmware/`; `make all_progs` y `make sim_todo` (5/5 PASS); PR #3 y #16 |
| #9 | Prueba en la Colorlight 5A-75E (A7) | @P1nt0x | 2026-11-16 | 2026-12-10 | #8 | En desarrollo: suena en la placa; falta la medida de LRCLK con osciloscopio | `integracion/colorlight_5a75e/` |
| #10 | Direcciones de `spi_flash_ctrl` con el grupo D | @P1nt0x | 2026-11-16 | 2026-12-10 | Ninguna | Bloqueada: en KUBIX el audio no usa la flash del grupo D | `cores/i2s/firmware/flash.h` (`FLASH_OFF`) |
| #11 | Audio del juego en la flash y `audio_demo` en la placa | @P1nt0x | 2026-11-16 | 2026-12-10 | #9 | En desarrollo: pasa en simulación (`make sim_todo`) | `tools/mkaudio.py`, `firmware/audio_demo/` |
| #12 | `hal_sonido` e imagen KSND en la flash | @P1nt0x | 2026-11-16 | 2026-12-07 | #6 | Terminada | `cores/i2s/firmware/hal_sonido.*`, `tools/mksonidos.py`; commits `2225fab`, `b953f5c`; `reproductor` probado en la placa |
| #13 | Exportar de nuevo los diagramas de bloques y de flujo del hardware | @JoseMiguel2415 | 2026-11-16 | 2026-12-07 | #5 | Terminada | `cores/i2s/diagramas/`; commit `70aadff` |
| #14 | Repo ordenado según la plantilla | @P1nt0x | 2026-11-16 | 2026-12-13 | #4 a #13 | Terminada con el PR de la Tang Nano 9K | `README.md`, `.gitignore`, `planificacion/`, `integracion/tang_nano_9k/` |
| #15 | Pull request al repositorio general | @P1nt0x | 2026-11-16 | 2026-12-13 | #4, #8, #9 | Terminada | KUBIX2026/KUBIX: PR #44 (`audio-i2s` → `firmwareLocalPlay`) y PR #46 (→ `main`), commits `e76e206` a `3b13740` |
| — | Prueba de `audio_test` en la Tang Nano 9K (K5) | @P1nt0x | 2026-12-13 | 2026-12-14 | #15 | Pendiente | `integracion/tang_nano_9k/` |
