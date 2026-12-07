// =============================================================================
// shr_i2s: registro de desplazamiento de la trama
// -----------------------------------------------------------------------------
//   load : q <- {muestra, 8'h00, muestra, 8'h00}   (L = R, slot de 16 bits)
//   shift: q <- q << 1
//   q31 = q[31]: el MSB sale primero
// =============================================================================
`timescale 1ns/1ps

module shr_i2s (
    input  wire       clk,
    input  wire       rst,
    input  wire       load,
    input  wire       shift,
    input  wire [7:0] muestra,
    output wire       q31
);
    reg [31:0] q = 32'd0;
    assign q31 = q[31];

    always @(posedge clk) begin
        if (rst)        q <= 32'd0;
        else if (load)  q <= {muestra, 8'h00, muestra, 8'h00};
        else if (shift) q <= {q[30:0], 1'b0};
    end

endmodule
