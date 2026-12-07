// =============================================================================
// SOC_TB: simulacion del SoC completo con el firmware real
// -----------------------------------------------------------------------------
// femtoRV32 ejecuta firmware.hex (directorio de trabajo) desde la BRAM; la
// flash es spiflash_model con la imagen +FLASH_HEX; la salida de J16 la
// decodifica i2s_rx_model como el MAX98357A.
//
// Archivos que escribe (los revisa sim/check_sim.py):
//   uart.txt    texto que el firmware envia por la UART
//   push.txt    cada muestra que la CPU escribe en DATA (0x0047_0008)
//   salida.txt  cada muestra que sale por I2S (u8, 128 = silencio)
// Plusargs: +MS=<ms> tiempo maximo; +FIN_UART=1 termina al recibir una linea
// que empiece con "RESULTADO" o "AUDIO_TEST".
// =============================================================================
`timescale 1ns/1ps

module SOC_TB #(
    parameter integer RAM_KIB = 4               // igual que en SOC.v (verilator -GRAM_KIB=...)
);
    reg clk = 1'b0;
    always #20 clk = ~clk;                      // 25 MHz

    wire       LEDS, TXD, SPI_CS_N, SPI_MOSI, SPI_MISO;
    wire [1:0] I2S_BCLK, I2S_LRCLK, I2S_DIN;

    SOC #(.RAM_KIB(RAM_KIB)) uut (
        .clk(clk), .resetn(1'b1), .LEDS(LEDS), .RXD(1'b1), .TXD(TXD),
        .I2S_BCLK(I2S_BCLK), .I2S_LRCLK(I2S_LRCLK), .I2S_DIN(I2S_DIN),
        .SPI_CS_N(SPI_CS_N), .SPI_MOSI(SPI_MOSI), .SPI_MISO(SPI_MISO)
    );

    spiflash_model flash (.csn(SPI_CS_N), .sck(uut.spi_sck), .mosi(SPI_MOSI), .miso(SPI_MISO));

    i2s_rx_model rx (.bclk(I2S_BCLK[0]), .lrclk(I2S_LRCLK[0]), .sd(I2S_DIN[0]));

    integer f_uart, f_push, f_out, ms, fin_uart, i;
    integer n_push = 0, n_out = 0, bad_frames = 0, last_frames = 0;
    reg     terminar = 1'b0;

    // ---------------------------------------------------------------- UART
    // Se toma el byte en la escritura al registro DATA de perip_uart (0x0040_0008).
    reg [7:0]  lbuf [0:15];
    integer    lpos = 0;
    wire [79:0] inicio = {lbuf[0], lbuf[1], lbuf[2], lbuf[3], lbuf[4],
                          lbuf[5], lbuf[6], lbuf[7], lbuf[8], lbuf[9]};

    always @(posedge clk) begin
        if (uut.cs[1] && uut.wr && uut.mem_addr[4:0] == 5'h08) begin
            $write("%c", uut.mem_wdata[7:0]);
            $fwrite(f_uart, "%c", uut.mem_wdata[7:0]);
            if (uut.mem_wdata[7:0] == 8'h0A) begin
                if (fin_uart && (inicio[79:8] == "RESULTADO" || inicio == "AUDIO_TEST"))
                    terminar <= 1'b1;
                lpos = 0;
                for (i = 0; i < 16; i = i + 1) lbuf[i] = 8'h00;
            end else if (uut.mem_wdata[7:0] != 8'h0D && lpos < 16) begin
                lbuf[lpos] = uut.mem_wdata[7:0];
                lpos = lpos + 1;
            end
        end
    end

    // ---------------------------------------------------------------- depuracion de la flash
    // +DEBUG_FLASH=1 imprime cada acceso de la CPU al modulo de la flash (cs3)
    integer debug_flash;
    initial if (!$value$plusargs("DEBUG_FLASH=%d", debug_flash)) debug_flash = 0;
    reg rd_d = 1'b0; reg [7:0] addr_d = 8'd0;
    always @(posedge clk) begin
        if (debug_flash) begin
            if (uut.cs[3] && uut.wr)
                $display("[%0t] flash W addr=%02h dato=%08h", $time, uut.mem_addr[7:0], uut.mem_wdata);
            if (rd_d)
                $display("[%0t] flash R addr=%02h dato=%08h", $time, addr_d, uut.flash_dout);
        end
        rd_d   <= uut.cs[3] && uut.rd;
        addr_d <= uut.mem_addr[7:0];
    end

    // ---------------------------------------------------------------- DATA de perip_i2s
    always @(posedge clk) begin
        if (uut.cs[8] && uut.wr && uut.mem_addr[3:0] == 4'h8) begin
            $fwrite(f_push, "%0d\n", uut.mem_wdata[7:0]);
            n_push = n_push + 1;
        end
    end

    // ---------------------------------------------------------------- salida I2S
    always @(posedge I2S_BCLK[0]) begin
        #1;
        if (rx.nframes != last_frames) begin
            last_frames = rx.nframes;
            if (rx.left !== rx.right || rx.left[7:0] !== 8'h00) bad_frames = bad_frames + 1;
            $fwrite(f_out, "%0d\n", {~rx.left[15], rx.left[14:8]});
            n_out = n_out + 1;
        end
    end

    // ---------------------------------------------------------------- FIFO de perip_i2s
    // Tramas que arrancan sin dato (UNDERFLOW) y nivel minimo con EN = 1
    integer unf_tramas = 0, nivel_min = 1024;
    always @(posedge clk) begin
        if (uut.i2s0.pop_req && uut.i2s0.empty) unf_tramas = unf_tramas + 1;
        if (uut.i2s0.en && uut.i2s0.run && uut.i2s0.level < nivel_min) nivel_min = uut.i2s0.level;
    end

    // ---------------------------------------------------------------- control
    initial begin
        f_uart = $fopen("uart.txt", "w");
        f_push = $fopen("push.txt", "w");
        f_out  = $fopen("salida.txt", "w");
        for (i = 0; i < 16; i = i + 1) lbuf[i] = 8'h00;
        if (!$value$plusargs("MS=%d", ms)) ms = 100;
        if (!$value$plusargs("FIN_UART=%d", fin_uart)) fin_uart = 0;
        for (i = 0; i < ms && !terminar; i = i + 1) #1_000_000;
        if (terminar) repeat (2000) @(posedge clk);
        $display("\nSOC_TB: %0d ms simulados, %0d muestras escritas en DATA, %0d tramas I2S",
                 i, n_push, n_out);
        $display("SOC_TB: tramas con L != R o bits bajos != 0: %0d, semitramas mal formadas: %0d, lecturas 03h a la flash: %0d",
                 bad_frames, rx.bad_halves, flash.lecturas);
        $display("SOC_TB: tramas sin dato (UNDERFLOW): %0d, nivel minimo de la FIFO con EN = 1: %0d",
                 unf_tramas, nivel_min);
        $fclose(f_uart); $fclose(f_push); $fclose(f_out);
        $finish;
    end
endmodule
