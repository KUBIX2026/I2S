# =============================================================================
# cores/i2s/rtl: simulacion, sintesis y esquematicos de perip_i2s
# -----------------------------------------------------------------------------
# Es el Makefile del curso (digital_UN/basic_circuits/Verilog/Makefile y su
# version de plantilla_entregas/codigo_verilog_testbench_waveform/Makefile,
# commit 7e32ab50): las mismas variables (TARGET, OBJS, ICE40_SIM_CELLS) y los
# mismos objetivos obligatorios (sim, sim_post_syn, svg), con lo que este
# diseno de 6 modulos necesita de mas. Cada cambio frente al del curso esta
# explicado junto a su regla.
#
#   make sim             corre los 6 testbenches (PASS/FAIL) y abre GTKWave con
#                        el de TARGET (perip_i2s si no se dice otro)
#   make sim_post_syn    sintetiza TARGET con Yosys y corre su testbench sobre
#                        la netlist (comprueba que el diseno es sintetizable)
#   make svg             esquematicos .svg de los 6 modulos (Yosys + netlistsvg)
#
#   make sim TARGET=fifo_i2s   igual, pero abre en GTKWave el de fifo_i2s
#   make sim_fifo_i2s          un solo testbench, sin GTKWave (sim_<modulo>)
#   make wave                  GTKWave con <TARGET>_sim.gtkw
#   make lint | synth | pnr | figuras | clean
#
#   make synth FAMILIA=gowin   recursos en la Tang Nano 9K (GW1NR-9, KUBIX);
#                              por defecto FAMILIA=ecp5 (Colorlight 5A-75E)
#
# GTKWave se abre solo si hay pantalla. Para no abrirlo: make sim GTKWAVE=true
# Herramientas: iverilog, yosys (o yowasp-yosys: make ... YOSYS=yowasp-yosys),
# netlistsvg (npm install -g netlistsvg), gtkwave; verilator y nextpnr-ecp5
# solo para lint y pnr.
# =============================================================================

# --------------------------------------------------------------- como el curso
TARGET = perip_i2s
# En el curso es ./lattice_sim/cells_sim_ecp5.v. Alli DP16KD es una caja negra
# sin comportamiento, y la FIFO usa un DP16KD; este archivo incluye los mismos
# common_sim.vh y ccu2c_sim.vh de lattice_sim/ y agrega un DP16KD de
# comportamiento (Lattice TN1264).
ICE40_SIM_CELLS = ./sim_post_syn/ecp5_cells_post_syn.v

# OBJS: los archivos del diseno de TARGET (como en plantilla_entregas, con un
# ifeq por modulo). TB_OBJS: lo que su testbench necesita ademas del diseno.
ifeq ($(TARGET), perip_i2s)
    OBJS    = fifo_i2s.v div_i2s.v slot_i2s.v shr_i2s.v ctrl_i2s.v perip_i2s.v
    TB_OBJS = i2s_rx_model.v
else ifeq ($(TARGET), ctrl_i2s)
    OBJS    = ctrl_i2s.v
    TB_OBJS = div_i2s.v slot_i2s.v
else
    OBJS    = ${TARGET}.v
    TB_OBJS =
endif

MODULOS = perip_i2s fifo_i2s div_i2s slot_i2s shr_i2s ctrl_i2s

IVERILOG   ?= iverilog
VVP        ?= vvp
GTKWAVE    ?= gtkwave
YOSYS      ?= yosys
NETLISTSVG ?= netlistsvg
VERILATOR  ?= verilator
NEXTPNR    ?= nextpnr-ecp5
PYTHON     ?= python3

# --------------------------------------------------------------- familia de FPGA
# El RTL es el mismo para las dos placas; solo cambian la sintesis y el pnr.
#   ecp5  : Colorlight 5A-75E (LFE5U-25F-6BG256C), integracion/colorlight_5a75e
#   gowin : Tang Nano 9K (GW1NR-LV9QN88PC6/I5), consola KUBIX (repo general)
# Con Gowin hace falta Yosys reciente (yowasp-yosys 0.71 o el de OSS CAD Suite):
# Yosys 0.33 (Ubuntu 24.04) no lleva la FIFO a un bloque DPX9B sino a 128
# RAM16SDP4 de LUT.
FAMILIA ?= ecp5
ifeq ($(FAMILIA),gowin)
    SYNTH_CMD = synth_gowin
    CELDAS    = (LUT[1-4]|MUX2_LUT|ALU|DFF|DPX9B|SDPB|RAM16|IBUF|OBUF)
else ifeq ($(FAMILIA),ecp5)
    SYNTH_CMD = synth_ecp5
    CELDAS    = (LUT4|TRELLIS_FF|CCU2C|DP16KD|PFUMX|L6MUX21)
else
    $(error FAMILIA debe ser ecp5 o gowin)
endif

# GTKWave con $(1) si hay pantalla; si no, solo avisa (servidor o CI)
abrir_gtkwave = @if [ -n "$$DISPLAY$$WAYLAND_DISPLAY" ]; then $(GTKWAVE) $(1); \
                 else echo "(sin pantalla: no se abre GTKWave; ver $(1))"; fi

.PHONY: all sim sim_tb sim_post_syn svg svg_tb wave lint synth pnr figuras clean
# (las reglas sim_<modulo> son de patron: no se declaran .PHONY)

all: sim

# --------------------------------------------------------------- make sim
# En el curso: iverilog -DBENCH $(TARGET)_TB.v $(OBJS), vvp a.out y gtkwave.
# Aqui se hace eso mismo para cada uno de los 6 modulos (sim_tb); cada
# testbench se revisa solo e imprime PASS o FAIL, y make sim termina con error
# si alguno falla. Al final abre GTKWave con el testbench de TARGET.
sim:
	@fallas=0; \
	for m in $(MODULOS); do \
	  $(MAKE) --no-print-directory sim_tb TARGET=$$m > /dev/null 2>&1 || fallas=$$((fallas+1)); \
	  r=$$(grep -E '^(PASS|FAIL)' $${m}_TB.log 2>/dev/null | tail -1); \
	  printf "  %-10s %s\n" "$$m" "$${r:-FAIL: no se pudo simular}"; \
	done; \
	echo "--------------------------------------------------------------"; \
	if [ $$fallas -eq 0 ]; then echo "sim: los 6 testbenches pasan"; \
	else echo "sim: $$fallas testbench(es) fallan"; exit 1; fi
	$(call abrir_gtkwave,$(TARGET)_sim.gtkw)

# Un testbench, el de TARGET (cada uno con su .out para no pisarse)
sim_tb:
	rm -f $(TARGET)_TB.out $(TARGET)_TB.vcd $(TARGET)_TB.log
	$(IVERILOG) -g2012 -Wall -DBENCH -o $(TARGET)_TB.out $(TARGET)_TB.v $(TB_OBJS) $(OBJS)
	$(VVP) -n $(TARGET)_TB.out | tee $(TARGET)_TB.log
	@! grep -q "FAIL" $(TARGET)_TB.log

sim_%:
	@$(MAKE) --no-print-directory sim_tb TARGET=$*

wave:
	$(GTKWAVE) $(TARGET)_sim.gtkw

# --------------------------------------------------------------- make sim_post_syn
# Siempre con ECP5, aunque se pida FAMILIA=gowin: en la libreria de Yosys para
# Gowin (cells_xtra_gw1n.v) el DPX9B de la FIFO es una caja negra, sin
# comportamiento que simular. Como el RTL es el mismo, la prueba sobre la
# netlist del ECP5 vale para los dos.
# La misma receta del curso: synth_ecp5 escribe $(TARGET)_synth.v (registro en
# synth.log) y se simula con los modelos de celdas de ./lattice_sim, copiados
# de digital_UN/basic_circuits/Verilog/lattice_sim. Por eso no depende de
# donde instalo Yosys sus archivos (yowasp no trae yosys-config).
# Cambios: -DPOST_SYN (el testbench escribe perip_i2s_post_syn.vcd) y el
# chequeo de FAIL.
sim_post_syn:
	$(YOSYS) -v3 -l synth.log -p 'synth_ecp5 -top $(TARGET) -json $(TARGET).json; write_verilog -attr2comment $(TARGET)_synth.v' $(OBJS) > /dev/null
	$(IVERILOG) -g2012 -DPOST_SYN -I ./lattice_sim -o $(TARGET)_post_syn.out \
	  $(TARGET)_TB.v $(TB_OBJS) $(TARGET)_synth.v $(ICE40_SIM_CELLS)
	$(VVP) -n $(TARGET)_post_syn.out | tee $(TARGET)_post_syn.log
	@! grep -q "FAIL" $(TARGET)_post_syn.log
	$(call abrir_gtkwave,$(if $(filter perip_i2s,$(TARGET)),perip_i2s_post_syn.vcd,$(TARGET)_TB.vcd))

# --------------------------------------------------------------- make svg
# La receta del curso (prep; memory -nomap; opt; techmap; abc -g AND,OR,XOR) para
# cada uno de los 6 modulos. Va memory -nomap, como en plantilla_entregas: con
# memory_map (basic_circuits/Verilog) la FIFO de 1024 x 8 queda en 34 118 celdas
# y netlistsvg se cae ("Maximum call stack size exceeded"). No se abre
# google-chrome ni se genera el .dot de "show": la entrega solo pide los .svg.
svg:
	@for m in $(MODULOS); do $(MAKE) --no-print-directory svg_tb TARGET=$$m || exit 1; done

svg_tb: $(OBJS)
	$(YOSYS) -q -p "prep -top ${TARGET}; memory -nomap; opt; opt_expr; techmap; abc -g AND,OR,XOR; write_json ${TARGET}.json" ${OBJS}
	$(NETLISTSVG) ${TARGET}.json -o ${TARGET}.svg
	@rm -f ${TARGET}.json
	@echo "  ${TARGET}.svg"

# --------------------------------------------------------------- extras del equipo
lint:
	$(VERILATOR) --lint-only -Wall -Wno-DECLFILENAME --top-module $(TARGET) $(OBJS)

synth:
	$(YOSYS) -q -l synth.log -p "$(SYNTH_CMD) -top $(TARGET) -json $(TARGET).json; tee -o $(TARGET)_stat.txt stat" $(OBJS)
	@grep -E '$(CELDAS)' $(TARGET)_stat.txt

# pnr del nucleo solo: con ECP5 los 76 pines del bus quedan sin asignar
# (--lpf-allow-unconstrained). nextpnr-himbaechel (Gowin) no tiene esa opcion y
# exige asignar cada pin, asi que en la Tang Nano el pnr se hace con el SoC
# completo de KUBIX (make -C rtl NANO9K.synth en el repo general).
ifeq ($(FAMILIA),gowin)
pnr:
	@echo "pnr: en Gowin cada pin debe ir en el .cst; el nucleo solo tiene 76 pines de bus."
	@echo "     El place and route se hace con el SoC de KUBIX: ver integracion/tang_nano_9k/README.md"
else
pnr: synth
	$(NEXTPNR) --25k --package CABGA256 --speed 6 --json $(TARGET).json \
	  --lpf-allow-unconstrained --freq 25 --timing-allow-fail --log $(TARGET)_pnr.log > /dev/null 2>&1
	@grep -E 'Max frequency|DP16KD|TRELLIS_COMB|TRELLIS_FF|TRELLIS_IO' $(TARGET)_pnr.log | tail -6
endif

figuras: sim_perip_i2s
	$(PYTHON) ../../../tools/vcd_plot.py perip_i2s_TB.vcd figuras

# En el curso, clean tambien borra los .svg; aqui no, porque se entregan.
clean:
	rm -f *.out a.out *.vcd *.json *_synth.v *.log *_stat.txt *.dot
