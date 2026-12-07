# =============================================================================
# firmware: programas en C para el SoC femtoRV32 con perip_i2s
# -----------------------------------------------------------------------------
#   make PROG=i2s_test       autoprueba de perip_i2s y tono de 440 Hz (sin flash)
#   make PROG=audio_demo     reproduce los WAV de la flash (formato KAUD)
#   make PROG=audio_test     casos de error de audio_init/audio_play (imagen de prueba)
#   make PROG=dds_demo       sintesis DDS del equipo (dos canales, mezcla)
#   make PROG=musica         canciones desde la flash (imagen KSND) con un efecto de RAM
#   make PROG=reproductor    toca en bucle todo lo que haya en la flash (KSND)
#   make PROG=probar_sonidos guion de llamadas a hal_sonido con sonidos de la flash
#   make all_progs           compila todos
#
# Cada programa puede tener un config.mk en su carpeta (ver musica/):
#   RAM_KIB     RAM del SoC en KiB (4 por defecto: la BRAM del curso)
#   SONIDOS     carpeta o archivos .wav: se convierten con tools/mksonidos.py en
#               build/<PROG>/sonidos.c y se enlaza hal_sonido.c
#   HAL_SONIDO  = 1 para enlazar hal_sonido.c sin sonidos en RAM (solo flash)
#   DIV_SONIDO  DIV del I2S para esos sonidos (49 -> 15 943.9 Hz)
#   GANANCIA    volumen antes de pasar a 8 bits
#
# Salida: build/<PROG>/<PROG>.elf, .lst, .map y firmware.hex (RAM_KIB*256
# palabras de 32 bits). Toolchain: riscv64-elf-gcc (Arch) o
# riscv64-unknown-elf-gcc (Ubuntu); se detecta solo o se fija con CROSS=...
# =============================================================================

PROG  ?= i2s_test
-include $(PROG)/config.mk
RAM_KIB ?= 4

CROSS ?= $(shell command -v riscv64-elf-gcc >/dev/null 2>&1 && echo riscv64-elf || echo riscv64-unknown-elf)
CC      = $(CROSS)-gcc
OBJCOPY = $(CROSS)-objcopy
OBJDUMP = $(CROSS)-objdump
SIZE    = $(CROSS)-size
PYTHON ?= python3

DRV   := ../cores/i2s/firmware
BUILD ?= build/$(PROG)

RAM_BYTES := $(shell echo $$(( $(RAM_KIB) * 1024 )))
PALABRAS  := $(shell echo $$(( $(RAM_KIB) * 256 )))

CFLAGS  = -march=rv32i -mabi=ilp32 -Os -std=c11 -ffreestanding -fno-builtin \
          -fno-pic -fno-pie -fno-stack-protector -msmall-data-limit=0 \
          -ffunction-sections -fdata-sections -Wall -Wextra \
          $(EXTRA_CFLAGS) -I$(DRV) -Icommon -I$(PROG) -I$(PROG)/clips
LDFLAGS = -nostdlib -nostartfiles -Wl,--gc-sections \
          -Wl,-T,common/linker.ld -Wl,--defsym=__ram_size=$(RAM_BYTES) \
          -Wl,-Map,$(BUILD)/$(PROG).map

SRCS = common/start.S common/uart.c $(DRV)/i2s.c $(DRV)/audio.c $(DRV)/flash_spi_ctrl.c \
       $(PROG)/main.c

# ------------------------------------------------------------------ sonidos (WAV -> C)
ifdef SONIDOS
DIV_SONIDO ?= 49
GANANCIA   ?= 1.0
SON_C    := $(BUILD)/sonidos.c
SON_WAVS := $(wildcard $(addsuffix /*.wav,$(SONIDOS))) $(filter %.wav,$(SONIDOS))
SON_ARGS := --div $(DIV_SONIDO) --ganancia $(GANANCIA) $(SONIDOS)
SRCS     += $(DRV)/hal_sonido.c $(SON_C)
CFLAGS   += -DDIV_SONIDO=$(DIV_SONIDO)
else ifdef HAL_SONIDO
DIV_SONIDO ?= 49
SRCS     += $(DRV)/hal_sonido.c $(DRV)/sonidos_vacio.c
CFLAGS   += -DDIV_SONIDO=$(DIV_SONIDO)
endif

.PHONY: all all_progs clean FORCE

all: $(BUILD)/firmware.hex

$(BUILD)/$(PROG).elf: $(SRCS) $(wildcard $(DRV)/*.h common/*.h $(PROG)/*.h $(PROG)/config.mk) common/linker.ld
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $(SRCS)

$(BUILD)/firmware.hex: $(BUILD)/$(PROG).elf
	$(OBJDUMP) -d $< > $(BUILD)/$(PROG).lst
	$(OBJCOPY) -O binary $< $(BUILD)/$(PROG).bin
	$(PYTHON) common/bin2hex.py $(BUILD)/$(PROG).bin $@ $(PALABRAS)
	@$(SIZE) $< | tail -1 | awk '{printf "  %s: %d bytes de codigo y datos, %d de .bss (RAM de $(RAM_BYTES))\n", "$(PROG)", $$1+$$2, $$3}'

ifdef SONIDOS
# sonidos.c se regenera si cambia un WAV, el script o los argumentos (sonidos.args)
$(BUILD)/sonidos.args: FORCE
	@mkdir -p $(BUILD)
	@echo '$(SON_ARGS)' | cmp -s - $@ || echo '$(SON_ARGS)' > $@

$(SON_C): $(SON_WAVS) ../tools/mksonidos.py $(BUILD)/sonidos.args
	$(PYTHON) ../tools/mksonidos.py -o $@ $(SON_ARGS)
endif

PROGS = i2s_test audio_demo audio_test dds_demo musica reproductor probar_sonidos

all_progs:
	@for p in $(PROGS); do $(MAKE) --no-print-directory PROG=$$p || exit 1; done

clean:
	rm -rf build
