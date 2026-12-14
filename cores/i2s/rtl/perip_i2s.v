// =============================================================================
// perip_i2s: periferico de audio I2S de la consola KUBIX (Equipo I, Digital 1)
// -----------------------------------------------------------------------------
// Recibe muestras u8 por el bus CSR, las guarda en una FIFO y las transmite por
// I2S hacia un MAX98357A. Cada bloque de este archivo corresponde a un bloque
// del diagrama cores/i2s/diagramas/bloques_2_perip_i2s:
//
//   csr_dec      decodificador de registros   (proceso, aqui)
//   reg_control  EN, FLUSH, CLR_ERR           (proceso, aqui)
//   reg_clkdiv   DIV                          (proceso, aqui)
//   banderas     UNDERFLOW, OVERFLOW          (proceso, aqui)
//   fifo_i2s     FIFO PROF_FIFO x 8 en BRAM   (fifo_i2s.v)
//   inv_b7+mux_s u8 -> complemento a 2 / 0    (asignacion, aqui)
//   shr_i2s      registro de desplazamiento   (shr_i2s.v)
//   div_i2s      divisor de BCLK              (div_i2s.v)
//   slot_i2s     contador de slots 0..31      (slot_i2s.v)
//   ctrl_i2s     FSM de Moore                 (ctrl_i2s.v)
//   salidas registradas y mux_dout            (procesos, aqui)
//
// Mapa de registros. La base la fija el decodificador del SoC y aqui solo
// llega addr[3:0]: 0x0047_0000 (cs8) en integracion/colorlight_5a75e y
// 0x0046_0000 (cs[6]) en la consola KUBIX.
//   0x0 CONTROL R/W  [0] EN   [1] FLUSH (pulso)   [2] CLR_ERR (pulso)
//   0x4 STATUS  R    [10:0] LEVEL  [16] EMPTY  [17] FULL  [18] UNDERFLOW
//                    [19] OVERFLOW [20] RUN
//   0x8 DATA    W    [7:0] muestra u8 (WAV de 8 bits, silencio = 0x80)
//   0xC CLKDIV  R/W  [15:0] DIV  (se ignora con RUN = 1 o con DIV < DIV_MIN)
//
//   f_BCLK = FCIA_FPGA / DIV,  FS_REAL = FCIA_FPGA / (32 * DIV)
//   25 MHz y DIV = 18  ->  f_BCLK = 1.3889 MHz, FS_REAL = 43 402.8 Hz (Colorlight)
//   27 MHz y DIV = 53  ->  f_BCLK = 509.43 kHz, FS_REAL = 15 919.8 Hz (KUBIX)
//
// Valores iniciales: los mismos del reset, para que el periferico arranque
// bien aunque el SoC no genere rst al configurar la FPGA.
//
// Lectura: d_out es registrado. Se carga en el flanco en que cs = rd = 1 y vale
// 0 en los demas ciclos. La CPU lo toma un ciclo despues, igual que con la BRAM
// (latencia de 1 ciclo, como perip_uart y los demas perifericos del curso).
// =============================================================================
`timescale 1ns/1ps

module perip_i2s #(
    parameter integer FCIA_FPGA = 25000000,     // frecuencia de clk [Hz]
    parameter integer FS_AUDIO  = 44100,        // frecuencia de muestreo nominal [Hz]
    parameter integer AW        = 10,           // PROF_FIFO = 2**AW = 1024
    parameter integer DIV_MIN   = 4,
    /* verilator lint_off WIDTHTRUNC */
    parameter [15:0]  DIV_RESET = (FCIA_FPGA + 16*FS_AUDIO) / (32*FS_AUDIO)
    /* verilator lint_on WIDTHTRUNC */
)(
    input  wire        clk,
    input  wire        rst,                     // sincrono, activo en alto
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [31:0] d_in,                    // se usan [15:0]
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire        cs,
    input  wire [3:0]  addr,
    input  wire        rd,
    input  wire        wr,
    output reg  [31:0] d_out,
    output reg         i2s_bclk,                // -> BCLK del MAX98357A
    output reg         i2s_lrclk,               // -> LRC
    output reg         i2s_sd                   // -> DIN
);
    initial begin                       // valores al configurar la FPGA
        d_out     = 32'd0;
        i2s_bclk  = 1'b0;
        i2s_lrclk = 1'b0;
        i2s_sd    = 1'b0;
    end

    // -------------------------------------------------------------------------
    // csr_dec: s_x = cs & (addr = x)
    // -------------------------------------------------------------------------
    wire s_0x0 = cs & (addr == 4'h0);
    /* verilator lint_off UNUSEDSIGNAL */
    wire s_0x4 = cs & (addr == 4'h4);   // STATUS: solo lectura (lo usa mux_dout)
    /* verilator lint_on UNUSEDSIGNAL */
    wire s_0x8 = cs & (addr == 4'h8);
    wire s_0xC = cs & (addr == 4'hC);

    wire we_ctrl  = wr & s_0x0;
    wire push_req = wr & s_0x8;
    wire we_div   = wr & s_0xC;

    // -------------------------------------------------------------------------
    // reg_control: en <- d_in[0] (si we_ctrl); flush y clr_err son pulsos
    // -------------------------------------------------------------------------
    reg  en = 1'b0;
    wire flush   = we_ctrl & d_in[1];
    wire clr_err = we_ctrl & d_in[2];

    always @(posedge clk) begin
        if (rst)          en <= 1'b0;
        else if (we_ctrl) en <= d_in[0];
    end

    // -------------------------------------------------------------------------
    // reg_clkdiv: div <- d_in[15:0] si we_div y no run y d_in[15:0] >= DIV_MIN
    // -------------------------------------------------------------------------
    wire        run;
    reg  [15:0] div = DIV_RESET;
    wire        div_ok = ({16'd0, d_in[15:0]} >= DIV_MIN);

    always @(posedge clk) begin
        if (rst)
            div <= DIV_RESET;
        else if (we_div && !run && div_ok)
            div <= d_in[15:0];
    end

    // -------------------------------------------------------------------------
    // fifo_i2s
    // -------------------------------------------------------------------------
    wire          pop_req;
    wire [7:0]    dout;
    wire          empty, full;
    wire [AW:0]   level;

    fifo_i2s #(.AW(AW)) u_fifo (
        .clk      (clk),
        .rst      (rst),
        .flush    (flush),
        .push_req (push_req),
        .din      (d_in[7:0]),
        .pop_req  (pop_req),
        .dout     (dout),
        .empty    (empty),
        .full     (full),
        .level    (level)
    );

    // -------------------------------------------------------------------------
    // banderas (sticky): se borran con CLR_ERR. Si un error llega en el mismo
    // ciclo que CLR_ERR, gana el error (no se pierde).
    // -------------------------------------------------------------------------
    reg unf = 1'b0, ovf = 1'b0;

    always @(posedge clk) begin
        if (rst) begin
            unf <= 1'b0;
            ovf <= 1'b0;
        end else begin
            if (clr_err) begin
                unf <= 1'b0;
                ovf <= 1'b0;
            end
            if (pop_req  & empty) unf <= 1'b1;
            if (push_req & full)  ovf <= 1'b1;
        end
    end

    // -------------------------------------------------------------------------
    // inv_b7 + mux_s: u8 -> complemento a 2 (s = u - 128). Sin dato: silencio.
    // -------------------------------------------------------------------------
    wire [7:0] muestra = empty ? 8'h00 : {~dout[7], dout[6:0]};

    // -------------------------------------------------------------------------
    // Transmisor: div_i2s, slot_i2s, shr_i2s y ctrl_i2s
    // -------------------------------------------------------------------------
    wire div_en, t_high, t_low;
    wire rst_slot, inc_slot, last, lr;
    wire load, shift, bclk, q31;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [4:0] slot;                    // visible en las simulaciones
    /* verilator lint_on UNUSEDSIGNAL */

    div_i2s u_div (
        .clk    (clk),
        .rst    (rst),
        .div_en (div_en),
        .div    (div),
        .t_high (t_high),
        .t_low  (t_low)
    );

    slot_i2s u_slot (
        .clk      (clk),
        .rst      (rst),
        .rst_slot (rst_slot),
        .inc_slot (inc_slot),
        .slot     (slot),
        .last     (last),
        .lr       (lr)
    );

    shr_i2s u_shr (
        .clk     (clk),
        .rst     (rst),
        .load    (load),
        .shift   (shift),
        .muestra (muestra),
        .q31     (q31)
    );

    ctrl_i2s u_ctrl (
        .clk      (clk),
        .rst      (rst),
        .en       (en),
        .t_high   (t_high),
        .t_low    (t_low),
        .last     (last),
        .div_en   (div_en),
        .rst_slot (rst_slot),
        .inc_slot (inc_slot),
        .load     (load),
        .shift    (shift),
        .pop_req  (pop_req),
        .bclk     (bclk),
        .run      (run)
    );

    // -------------------------------------------------------------------------
    // Salidas registradas: las tres salen de flip-flops con el mismo retardo de
    // 1 ciclo, sin glitches. Con run = 0 (IDLE) las tres quedan en 0.
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            i2s_bclk  <= 1'b0;
            i2s_lrclk <= 1'b0;
            i2s_sd    <= 1'b0;
        end else begin
            i2s_bclk  <= bclk;
            i2s_lrclk <= lr  & run;
            i2s_sd    <= q31 & run;
        end
    end

    // -------------------------------------------------------------------------
    // mux_dout: lectura registrada (sel = addr). Sin cs & rd: d_out = 0.
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst)
            d_out <= 32'd0;
        else if (cs & rd) begin
            case (addr)
                4'h0:    d_out <= {31'd0, en};
                4'h4:    d_out <= {11'd0, run, ovf, unf, full, empty,
                                   {(15-AW){1'b0}}, level};
                4'hC:    d_out <= {16'd0, div};
                default: d_out <= 32'd0;        // DATA (0x8) es solo escritura
            endcase
        end else
            d_out <= 32'd0;
    end

endmodule
