// =============================================================================
// SOC: SoC de prueba del Equipo I para la Colorlight 5A-75E (LFE5U-25F, 25 MHz)
// -----------------------------------------------------------------------------
// Sigue el diagrama del curso (2026_1/diagrama_soc_digital1_v3.svg): CPU como
// caja negra, decodificador cs0..cs9 con mem_addr[31:16] y mux de d_out hacia
// mem_rdata. Solo estan los bloques que necesita el audio:
//
//   cs0  0x000000-0x3FFFFF  RAM de RAM_KIB KiB  cores_curso/bram.v (4 KiB, por defecto)
//                                               o rtl/ram_soc.v (otro tamano)
//   cs1  0x400000-0x40FFFF  UART 57600 + LED    cores_curso/perip_uart.v
//   cs3  0x420000-0x42FFFF  flash (grupo D)     rtl/flash_stub_grupoD.v (sustituto)
//   cs8  0x470000-0x47FFFF  I2S (Equipo I)      cores/i2s/rtl/perip_i2s.v
//
// Los archivos de cores_curso/ son copias sin cambios del repo del curso.
// Al integrar la consola, perip_i2s se instancia igual que aqui en el SOC.v
// compartido (ver integracion/README.md).
// =============================================================================
`timescale 1ns/1ps

module SOC #(
    // RAM en KiB (multiplo de 4). 4 = la BRAM del curso; los programas que
    // necesitan mas lo fijan en firmware/<PROG>/config.mk y el Makefile lo
    // pasa a yosys con chparam (musica usa 16).
    parameter integer RAM_KIB = 4
) (
    input  wire       clk,          // 25 MHz (P6)
    input  wire       resetn,       // R7, con pull-up
    output wire       LEDS,         // T6
    input  wire       RXD,          // UART (J1)
    output wire       TXD,
    // I2S hacia el MAX98357A por J16; cada senal sale por dos pines:
    // [0] = V6.0/V8.x y [1] = V7.1 (ver SOC.lpf)
    output wire [1:0] I2S_BCLK,
    output wire [1:0] I2S_LRCLK,
    output wire [1:0] I2S_DIN,
    // Flash SPI de la placa (SCK sale por USRMCLK)
    output wire       SPI_CS_N,
    output wire       SPI_MOSI,
    input  wire       SPI_MISO
);
    // ------------------------------------------------------------------ reset
    // Si R7 queda al aire, su pull-up deja resetn = 1. El contador mantiene el
    // reset los primeros 2^16 ciclos (2.6 ms) despues de configurar la FPGA.
    reg  [15:0] por_cnt = 16'd0;
    wire        por_done = &por_cnt;
    always @(posedge clk) if (!por_done) por_cnt <= por_cnt + 16'd1;
    wire        rstn = resetn & por_done;       // activo en bajo (CPU)
    wire        rst  = ~rstn;                   // activo en alto (perifericos)

    // ------------------------------------------------------------------ CPU
    wire [31:0] mem_addr, mem_wdata;
    reg  [31:0] mem_rdata;
    wire        mem_rstrb;
    wire [3:0]  mem_wmask;

    FemtoRV32 CPU (
        .clk               (clk),
        .reset             (rstn),
        .mem_addr          (mem_addr),
        .mem_rdata         (mem_rdata),
        .mem_rstrb         (mem_rstrb),
        .mem_wdata         (mem_wdata),
        .mem_wmask         (mem_wmask),
        .mem_rbusy         (1'b0),
        .mem_wbusy         (1'b0),
        .interrupt_request (1'b0)
    );

    wire rd = mem_rstrb;
    wire wr = |mem_wmask;

    // ------------------------------------------------------------------ decodificador
    reg [9:0] cs;
    always @(*) begin
        cs = 10'd0;
        if (mem_addr[31:22] == 10'd0) cs[0] = 1'b1;                 // BRAM
        else case (mem_addr[31:16])
            16'h0040: cs[1] = 1'b1;                                 // UART
            16'h0042: cs[3] = 1'b1;                                 // SPI-Flash
            16'h0047: cs[8] = 1'b1;                                 // I2S
            default:  ;
        endcase
    end

    // ------------------------------------------------------------------ cs0: RAM
    wire [31:0] ram_dout;
    generate
        if (RAM_KIB == 4) begin : g_bram_curso
            bram RAM (
                .clk       (clk),
                .mem_addr  (mem_addr),
                .mem_rdata (ram_dout),
                .mem_rstrb (cs[0] & rd),
                .mem_wdata (mem_wdata),
                .mem_wmask ({4{cs[0]}} & mem_wmask)
            );
        end else begin : g_ram_grande
            ram_soc #(.PALABRAS(RAM_KIB * 256)) RAM (
                .clk       (clk),
                .mem_addr  (mem_addr),
                .mem_rdata (ram_dout),
                .mem_rstrb (cs[0] & rd),
                .mem_wdata (mem_wdata),
                .mem_wmask ({4{cs[0]}} & mem_wmask)
            );
        end
    endgenerate

    // ------------------------------------------------------------------ cs1: UART
    wire [31:0] uart_dout;
    peripheral_uart #(
        .clk_freq (25000000),
        .baud     (57600)
    ) per_uart (
        .clk     (clk),
        .rst     (rst),
        .d_in    (mem_wdata),
        .cs      (cs[1]),
        .addr    (mem_addr[4:0]),
        .rd      (rd),
        .wr      (wr),
        .d_out   (uart_dout),
        .uart_tx (TXD),
        .uart_rx (RXD),
        .ledout  (LEDS)
    );

    // ------------------------------------------------------------------ cs3: flash
    wire [31:0] flash_dout;
    wire        spi_sck;
    flash_stub_grupoD flash0 (
        .clk      (clk),
        .rst      (rst),
        .d_in     (mem_wdata),
        .cs       (cs[3]),
        .addr     (mem_addr[7:0]),
        .rd       (rd),
        .wr       (wr),
        .d_out    (flash_dout),
        .spi_cs_n (SPI_CS_N),
        .spi_sck  (spi_sck),
        .spi_mosi (SPI_MOSI),
        .spi_miso (SPI_MISO)
    );

    // En el ECP5 el pin de SCK de la flash de configuracion solo se maneja con
    // la primitiva USRMCLK (Lattice TN1260).
    (* keep *) USRMCLK u_usrmclk (.USRMCLKI(spi_sck), .USRMCLKTS(1'b0));

    // ------------------------------------------------------------------ cs8: I2S
    wire [31:0] i2s_dout;
    wire        i2s_bclk, i2s_lrclk, i2s_sd;
    perip_i2s #(
        .FCIA_FPGA (25000000),
        .FS_AUDIO  (44100)                      // DIV_RESET = 18 -> 43 402.8 Hz
    ) i2s0 (
        .clk       (clk),
        .rst       (rst),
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

    assign I2S_BCLK  = {2{i2s_bclk}};
    assign I2S_LRCLK = {2{i2s_lrclk}};
    assign I2S_DIN   = {2{i2s_sd}};

    // ------------------------------------------------------------------ mux de lectura
    always @(*) begin
        case (1'b1)
            cs[0]:   mem_rdata = ram_dout;
            cs[1]:   mem_rdata = uart_dout;
            cs[3]:   mem_rdata = flash_dout;
            cs[8]:   mem_rdata = i2s_dout;
            default: mem_rdata = 32'd0;
        endcase
    end

endmodule
