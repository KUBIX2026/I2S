// =============================================================================
// slot_i2s: contador de los 32 slots (bits) de una trama I2S
// -----------------------------------------------------------------------------
//   rst_slot -> slot <- 0        inc_slot -> slot <- slot + 1
//   last = (slot = 31)
//   lr   = (15 <= slot <= 30)
//
//   slot  0..15 -> canal L, MSB en el slot 0
//   slot 16..31 -> canal R, MSB en el slot 16
//   LRCLK cambia un slot antes del MSB de cada canal (formato I2S [UM11732]).
//   lr es combinacional; la salida i2s_lrclk pasa por un flip-flop en perip_i2s.
// =============================================================================
`timescale 1ns/1ps

module slot_i2s (
    input  wire       clk,
    input  wire       rst,
    input  wire       rst_slot,
    input  wire       inc_slot,
    output reg  [4:0] slot,
    output wire       last,
    output wire       lr
);
    initial slot = 5'd0;                // valor al configurar la FPGA

    assign last = (slot == 5'd31);
    assign lr   = (slot >= 5'd15) && (slot <= 5'd30);

    always @(posedge clk) begin
        if (rst | rst_slot) slot <= 5'd0;
        else if (inc_slot)  slot <= slot + 5'd1;
    end

endmodule
