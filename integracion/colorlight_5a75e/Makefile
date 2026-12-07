# =============================================================================
# integracion/colorlight_5a75e: SoC femtoRV32 + perip_i2s en la Colorlight
# -----------------------------------------------------------------------------
# Todo se hace desde la terminal. Programas (PROG): i2s_test, audio_demo,
# audio_test, dds_demo, musica, reproductor y probar_sonidos (ver
# firmware/README.md).
#
#   make bit PROG=i2s_test      firmware + sintesis + P&R -> build/SOC_i2s_test.bit
#   make prog PROG=i2s_test     carga el .bit en la SRAM de la FPGA (se pierde al apagar)
#   make flash PROG=audio_demo  graba el .bit en la flash (0x000000): arranca solo
#   make audio                  arma build/audio.bin con los WAV y genera clips.h
#   make flash_audio            graba build/audio.bin en la flash (AUDIO_BASE)
#   make audio_prueba           imagen de prueba de audio_test (build/prueba.bin)
#   make flash_audio_prueba     la graba en AUDIO_BASE
#   make musica MUSICA="a.wav carpeta/"   arma build/musica.bin (imagen KSND, a 7 971.9 Hz)
#   make flash_musica           graba build/musica.bin en la flash (AUDIO_BASE)
#   make sim PROG=audio_test    simula el SoC completo y revisa el resultado
#   make sim_todo               simula los programas con criterio en check_sim.py
#                               (termina con error si alguno falla)
#   make clean
#
# Variables: CABLE (dirtyJtag), AUDIO_BASE (0x100000), MUS y SFX (archivos WAV),
# YOSYS, NEXTPNR, ECPPACK, OFL (openFPGALoader), VERILATOR, PYTHON.
# RAM_KIB (tamano de la RAM del SoC) sale de firmware/<PROG>/config.mk; si el
# programa no lo tiene, 4 KiB (la BRAM del curso).
# =============================================================================

PROG       ?= audio_demo
CABLE      ?= dirtyJtag
AUDIO_BASE ?= 0x100000
AUDIO_TAM  ?= 0x300000

YOSYS     ?= yosys
NEXTPNR   ?= nextpnr-ecp5
ECPPACK   ?= ecppack
OFL       ?= openFPGALoader
VERILATOR ?= verilator
PYTHON    ?= python3

REPO    := ../..
FW      := $(REPO)/firmware
I2S_RTL := $(REPO)/cores/i2s/rtl
SON     := $(REPO)/I2S_Sonidos_8bits
MKAUDIO := $(PYTHON) $(REPO)/tools/mkaudio.py --base $(AUDIO_BASE) --tam $(AUDIO_TAM)
BUILD   := build

-include $(FW)/$(PROG)/config.mk
RAM_KIB ?= 4
DIV_SONIDO ?= 49
MUSICA ?=
PASO   ?= 2

# Audio por defecto: 2 pistas de musica y 12 efectos, 2.4 MiB (caben en 3 MiB)
MUS ?= "$(SON)/musica/MenuTheme_8bit_mono.wav" "$(SON)/musica/Casual 8-bit_8bit_mono.wav"
SFX ?= $(SON)/dispara_8bit_mono.wav $(SON)/PONG_8bit_mono.wav $(SON)/AlienPurr7_8bit_mono.wav \
       $(wildcard $(SON)/Colision_Derrota/*.wav) $(wildcard $(SON)/Intros/*.wav)

RTL := rtl/SOC.v rtl/ram_soc.v rtl/flash_stub_grupoD.v \
       cores_curso/femtorv32_quark_un_irq.v cores_curso/bram.v \
       cores_curso/perip_uart.v cores_curso/uart.v \
       $(addprefix $(I2S_RTL)/,perip_i2s.v fifo_i2s.v div_i2s.v slot_i2s.v shr_i2s.v ctrl_i2s.v)
SIM_SRC := sim/SOC_TB.v sim/spiflash_model.v sim/usrmclk_sim.v $(I2S_RTL)/i2s_rx_model.v $(RTL)

.PHONY: all bit firmware prog flash audio flash_audio audio_prueba flash_audio_prueba musica flash_musica \
        sim sim_todo clean

all: bit

# ------------------------------------------------------------------ firmware
firmware:
	$(MAKE) -C $(FW) PROG=$(PROG)

# ------------------------------------------------------------------ bitstream
# Las fuentes y firmware.hex se copian a build/<PROG>/: bram.v lee "./firmware.hex"
# del directorio donde corre yosys.
bit: firmware
	@mkdir -p $(BUILD)/$(PROG)
	cp $(RTL) rtl/SOC.lpf $(FW)/build/$(PROG)/firmware.hex $(BUILD)/$(PROG)/
	cd $(BUILD)/$(PROG) && $(YOSYS) -q -l yosys.log \
	  -p "chparam -set RAM_KIB $(RAM_KIB) SOC; synth_ecp5 -top SOC -json SOC.json" $(notdir $(RTL))
	cd $(BUILD)/$(PROG) && $(NEXTPNR) --25k --package CABGA256 --speed 6 \
	  --json SOC.json --lpf SOC.lpf --textcfg SOC.config --log nextpnr.log --quiet
	cd $(BUILD)/$(PROG) && $(ECPPACK) --compress --bootaddr 0 SOC.config SOC.bit
	cp $(BUILD)/$(PROG)/SOC.bit $(BUILD)/SOC_$(PROG).bit
	@grep -E 'Max frequency for clock' $(BUILD)/$(PROG)/nextpnr.log | tail -1
	@grep -E 'DP16KD:' $(BUILD)/$(PROG)/nextpnr.log | tail -1 | tr -s ' \t' ' '
	@echo "listo: $(BUILD)/SOC_$(PROG).bit (RAM de $(RAM_KIB) KiB)"

# ------------------------------------------------------------------ programar
prog:
	$(OFL) -c $(CABLE) $(BUILD)/SOC_$(PROG).bit

flash:
	$(OFL) -c $(CABLE) -f --unprotect-flash $(BUILD)/SOC_$(PROG).bit

# ------------------------------------------------------------------ audio en la flash
audio:
	@mkdir -p $(BUILD)
	$(MKAUDIO) -o $(BUILD)/audio.bin --header $(FW)/audio_demo/clips/clips.h --mus $(MUS) --sfx $(SFX)

flash_audio:
	$(OFL) -c $(CABLE) -f -o $(AUDIO_BASE) --unprotect-flash $(BUILD)/audio.bin

# Canciones para hal_sonido (initSound/playSound): cualquier WAV, a Fs/PASO
musica:
	@test -n "$(MUSICA)" || (echo 'uso: make musica MUSICA="cancion.wav carpeta/ ..." [PASO=1|2]'; exit 1)
	@mkdir -p $(BUILD)
	$(PYTHON) $(REPO)/tools/mksonidos.py --flash --paso $(PASO) --div $(DIV_SONIDO) --tam $(AUDIO_TAM) \
	  -o $(BUILD)/musica.bin $(MUSICA)

flash_musica:
	$(OFL) -c $(CABLE) -f -o $(AUDIO_BASE) --unprotect-flash $(BUILD)/musica.bin

audio_prueba:
	@mkdir -p $(BUILD)
	$(MKAUDIO) --prueba -o $(BUILD)/prueba.bin

flash_audio_prueba:
	$(OFL) -c $(CABLE) -f -o $(AUDIO_BASE) --unprotect-flash $(BUILD)/prueba.bin

# ------------------------------------------------------------------ simulacion
SIMB := $(BUILD)/sim
SIM_MS_i2s_test   := 230
SIM_MS_audio_test := 1500
SIM_MS_audio_demo := 450
SIM_MS_dds_demo   := 2400
SIM_FIN_audio_test := 1
# musica: dos "canciones" cortas de I2S_Sonidos_8bits en la flash (a Fs/2, 0.83 y
# 0.84 s), el efecto de la RAM (dispara, 0.54 s) cada 700 ms y 600 ms de pausa:
# el efecto termina antes del siguiente y antes de la cancion siguiente, asi
# check_sim.py los puede separar. Dura una vuelta y el comienzo de la segunda.
SIM_MS_musica     := 4000
SIM_MUSICA_musica := $(SON)/Colision_Derrota/Choque_3_8bit_mono.wav $(SON)/Colision_Derrota/HeavySoftLanding1_8bit_mono.wav
SIM_CFLAGS_musica := -DEFECTO_MS=700 -DPAUSA_MS=600

# Programas que sim_todo simula (los que tienen criterio en sim/check_sim.py)
SIM_PROGS := i2s_test audio_test audio_demo dds_demo musica

# Un simulador por tamano de RAM (el parametro RAM_KIB de SOC_TB)
VSOC := $(SIMB)/obj_dir_$(RAM_KIB)/Vsoc

$(VSOC): $(SIM_SRC)
	@mkdir -p $(SIMB)
	$(VERILATOR) --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	  --top-module SOC_TB -GRAM_KIB=$(RAM_KIB) -Mdir $(SIMB)/obj_dir_$(RAM_KIB) -o Vsoc $(SIM_SRC) \
	  > $(SIMB)/verilator_$(RAM_KIB).log 2>&1 || (tail -20 $(SIMB)/verilator_$(RAM_KIB).log; exit 1)

sim: $(VSOC)
	@mkdir -p $(SIMB)/$(PROG)
	@if [ "$(PROG)" = "audio_test" ]; then \
	  $(MKAUDIO) --prueba -o $(SIMB)/$(PROG)/flash.bin --hex $(SIMB)/$(PROG)/flash.hex > /dev/null; \
	  $(MAKE) -C $(FW) PROG=$(PROG) BUILD=build/sim_$(PROG) > /dev/null; \
	elif [ "$(PROG)" = "audio_demo" ]; then \
	  $(MKAUDIO) --sintetico -o $(SIMB)/$(PROG)/flash.bin --hex $(SIMB)/$(PROG)/flash.hex \
	    --header $(SIMB)/$(PROG)/clips.h > /dev/null; \
	  $(MAKE) -C $(FW) PROG=$(PROG) BUILD=build/sim_$(PROG) \
	    EXTRA_CFLAGS="-I$(abspath $(SIMB)/$(PROG)) -DDEMO_PERIODO_MS=60" > /dev/null; \
	elif [ -n "$(SIM_MUSICA_$(PROG))" ]; then \
	  $(PYTHON) $(REPO)/tools/mksonidos.py --flash --paso 2 --div $(DIV_SONIDO) -o $(SIMB)/$(PROG)/flash.bin \
	    --hex $(SIMB)/$(PROG)/flash.hex $(SIM_MUSICA_$(PROG)) > /dev/null; \
	  $(MAKE) -C $(FW) PROG=$(PROG) BUILD=build/sim_$(PROG) EXTRA_CFLAGS="$(SIM_CFLAGS_$(PROG))" > /dev/null; \
	else \
	  : > $(SIMB)/$(PROG)/flash.hex; \
	  $(MAKE) -C $(FW) PROG=$(PROG) BUILD=build/sim_$(PROG) \
	    $(if $(SIM_PAUSA_$(PROG)),EXTRA_CFLAGS="-DPAUSA_MS=$(SIM_PAUSA_$(PROG))") > /dev/null; \
	fi
	cp $(FW)/build/sim_$(PROG)/firmware.hex $(SIMB)/$(PROG)/
	@if [ -f $(FW)/build/sim_$(PROG)/sonidos.c ]; then cp $(FW)/build/sim_$(PROG)/sonidos.c $(SIMB)/$(PROG)/; fi
	cd $(SIMB)/$(PROG) && ../obj_dir_$(RAM_KIB)/Vsoc +MS=$(SIM_MS_$(PROG)) +FIN_UART=$(or $(SIM_FIN_$(PROG)),0) \
	  $$( [ -s flash.hex ] && echo +FLASH_HEX=flash.hex +FLASH_OFF=$(patsubst 0x%,%,$(AUDIO_BASE)) ) > consola.txt; \
	  tail -25 consola.txt; grep -o 'UNDERFLOW): [0-9]*' consola.txt | grep -o '[0-9]*$$' > unf.txt
	PAUSA_MS=$(SIM_PAUSA_$(PROG)) SIM_CFLAGS="$(SIM_CFLAGS_$(PROG))" $(PYTHON) sim/check_sim.py $(PROG) $(SIMB)/$(PROG)

sim_todo:
	@mkdir -p $(SIMB)
	@fallas=0; \
	for p in $(SIM_PROGS); do \
	  $(MAKE) --no-print-directory sim PROG=$$p > $(SIMB)/$$p.log 2>&1 || fallas=$$((fallas+1)); \
	  printf "  %-11s %s\n" "$$p" "$$(grep -E '^check_sim: .*: (PASS|FAIL)' $(SIMB)/$$p.log || echo 'FAIL: no termino')"; \
	done; \
	if [ $$fallas -eq 0 ]; then echo "sim_todo: los $(words $(SIM_PROGS)) programas pasan"; \
	else echo "sim_todo: $$fallas programa(s) fallan (ver $(SIMB)/<programa>.log)"; exit 1; fi

clean:
	rm -rf $(BUILD)
