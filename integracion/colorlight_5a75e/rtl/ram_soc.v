// =============================================================================
// ram_soc: RAM del SoC con tamano parametrizable (Equipo I)
// -----------------------------------------------------------------------------
// Igual a cores_curso/bram.v (bram del curso: lectura sincrona con mem_rstrb,
// escritura por bytes con mem_wmask, contenido inicial de ./firmware.hex),
// pero con PALABRAS palabras de 32 bits en vez de 1024 fijas. SOC.v la usa
// solo cuando RAM_KIB != 4; con 4 KiB instancia el bram del curso sin cambios.
//
// En el LFE5U-25F yosys la mapea a bloques DP16KD (16 Kbit de datos cada uno):
// 64 KiB = 512 Kbit -> 32 de los 56 bloques del chip.
// =============================================================================
`timescale 1ns/1ps

module ram_soc #(
    parameter integer PALABRAS = 16384          // 16384 x 32 bits = 64 KiB
) (
    input  wire        clk,
    input  wire [31:0] mem_addr,                // direccion en bytes
    output reg  [31:0] mem_rdata,
    input  wire        mem_rstrb,               // 1 = leer
    input  wire [31:0] mem_wdata,
    input  wire [3:0]  mem_wmask                // 1 = escribir ese byte
);
    localparam integer AW = $clog2(PALABRAS);

    reg [31:0] MEM [0:PALABRAS-1];

    initial begin
        $readmemh("./firmware.hex", MEM);
    end

    wire [AW-1:0] word_addr = mem_addr[AW+1:2];

    always @(posedge clk) begin
        if (mem_rstrb)
            mem_rdata <= MEM[word_addr];
        if (mem_wmask[0]) MEM[word_addr][ 7:0 ] <= mem_wdata[ 7:0 ];
        if (mem_wmask[1]) MEM[word_addr][15:8 ] <= mem_wdata[15:8 ];
        if (mem_wmask[2]) MEM[word_addr][23:16] <= mem_wdata[23:16];
        if (mem_wmask[3]) MEM[word_addr][31:24] <= mem_wdata[31:24];
    end
endmodule
