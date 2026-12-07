// =============================================================================
// div_i2s: divisor de BCLK
// -----------------------------------------------------------------------------
//   Con div_en = 1, cnt_div cuenta 0 ... DIV-1 y vuelve a 0 (1 periodo de BCLK).
//   Con div_en = 0 (IDLE), cnt_div se queda en 0.
//   t_high = (cnt_div = floor(DIV/2) - 1): en el ciclo siguiente BCLK sube
//   t_low  = (cnt_div = DIV - 1)         : en el ciclo siguiente BCLK baja
//   BCLK = 0 durante floor(DIV/2) ciclos de clk y 1 durante DIV - floor(DIV/2).
//   Requiere DIV >= 4 (lo garantiza reg_clkdiv).
// =============================================================================
`timescale 1ns/1ps

module div_i2s (
    input  wire        clk,
    input  wire        rst,
    input  wire        div_en,
    input  wire [15:0] div,
    output wire        t_high,
    output wire        t_low
);
    reg  [15:0] cnt_div = 16'd0;
    wire [15:0] half = {1'b0, div[15:1]};        // floor(DIV/2)

    assign t_high = (cnt_div == half - 16'd1);
    assign t_low  = (cnt_div == div  - 16'd1);

    always @(posedge clk) begin
        if (rst | ~div_en) cnt_div <= 16'd0;
        else if (t_low)    cnt_div <= 16'd0;
        else               cnt_div <= cnt_div + 16'd1;
    end

endmodule
