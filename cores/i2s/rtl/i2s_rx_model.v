// =============================================================================
// i2s_rx_model: receptor I2S de referencia para los testbenches (no sintetizable)
// -----------------------------------------------------------------------------
// Hace lo que hace el MAX98357A con el formato I2S [UM11732, MAX98357A]:
//   - lee SD en cada flanco de subida de BCLK;
//   - LRCLK cambia un BCLK antes del MSB, asi que el bit que se lee en el
//     flanco en que LRCLK aparece cambiado es el LSB de la palabra anterior;
//   - cuando LRCLK pasa de 1 a 0 se completa una trama: los ultimos 32 bits
//     leidos son {L[15:0], R[15:0]}.
//
// Variables que lee el testbench (por jerarquia):
//   left, right  ultima trama recibida
//   nframes      numero de tramas completas
//   bad_halves   semitramas con un numero de bits distinto de 16: detecta un
//                MSB que no llega 1 BCLK despues del cambio de LRCLK, o una
//                trama cortada
// =============================================================================
`timescale 1ns/1ps

module i2s_rx_model (
    input  wire bclk,
    input  wire lrclk,
    input  wire sd
);
    reg [31:0] sh      = 32'd0;
    reg        lr_prev = 1'b0;
    reg [15:0] left    = 16'd0;
    reg [15:0] right   = 16'd0;
    integer    nbits      = 0;      // bits desde el ultimo cambio de LRCLK
    integer    nframes    = 0;
    integer    bad_halves = 0;

    always @(posedge bclk) begin
        if (lrclk !== 1'bx && sd !== 1'bx) begin
            sh    = {sh[30:0], sd};
            nbits = nbits + 1;
            if (lrclk !== lr_prev) begin
                if (nbits != 16) bad_halves = bad_halves + 1;
                if (lr_prev === 1'b1 && lrclk === 1'b0) begin
                    left    = sh[31:16];
                    right   = sh[15:0];
                    nframes = nframes + 1;
                end
                nbits = 0;
            end
            lr_prev = lrclk;
        end
    end

endmodule
