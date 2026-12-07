// =============================================================================
// spiflash_model: modelo de comportamiento de la flash SPI (W25Q32) para el TB
// -----------------------------------------------------------------------------
// 4 MiB borrados (0xFF). La imagen +FLASH_HEX (un byte por linea) se carga a
// partir de +FLASH_OFF (por defecto 0x100000 = AUDIO_BASE).
// Comandos: 03h READ (direccion de 24 bits, lectura continua). FFh, 66h, 99h
// y ABh se aceptan y no cambian nada. Modo SPI 0: lee MOSI en la subida de SCK
// y cambia MISO en la bajada.
// =============================================================================
`timescale 1ns/1ps

module spiflash_model (
    input  wire csn,
    input  wire sck,
    input  wire mosi,
    output reg  miso
);
    localparam integer SIZE = 4 * 1024 * 1024;
    reg [7:0]  mem [0:SIZE-1];
    reg [31:0] sr;
    integer    nbits, i, off;
    reg [7:0]  cmd;
    reg [23:0] dir;
    reg [8*256-1:0] archivo;
    integer    lecturas = 0;            // transacciones 03h (para el reporte)

    initial begin
        for (i = 0; i < SIZE; i = i + 1) mem[i] = 8'hFF;
        if (!$value$plusargs("FLASH_OFF=%h", off)) off = 32'h100000;
        if ($value$plusargs("FLASH_HEX=%s", archivo)) begin
            $readmemh(archivo, mem, off);
            $display("spiflash_model: imagen %0s en 0x%06h", archivo, off);
        end
        miso = 1'bz;
    end

    always @(negedge csn) begin
        nbits = 0;
        sr    = 32'd0;
        cmd   = 8'h00;
    end

    always @(posedge csn) miso = 1'bz;

    always @(posedge sck) if (!csn) begin
        sr    = {sr[30:0], mosi};
        nbits = nbits + 1;
        if (nbits == 8) begin
            cmd = sr[7:0];
            if (cmd == 8'h03) lecturas = lecturas + 1;
        end
        if (nbits == 32 && cmd == 8'h03) dir = sr[23:0];
    end

    always @(negedge sck) if (!csn && cmd == 8'h03 && nbits >= 32) begin
        miso = mem[(dir + ((nbits - 32) >> 3)) % SIZE][7 - ((nbits - 32) & 7)];
    end
endmodule
