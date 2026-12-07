// =============================================================================
// perip_i2s_TB: testbench automatico de perip_i2s
// -----------------------------------------------------------------------------
// Usa solo los puertos del modulo (sirve igual para el RTL y para la netlist
// sintetizada: make sim_post_syn). El receptor i2s_rx_model decodifica la
// salida como el MAX98357A y el testbench compara contra lo que escribio.
//
// Cada prueba imprime estimulo, resultado esperado y PASS/FAIL. Las pruebas
// A1-A6 son los criterios de aceptacion del README (seccion 3.6); A7 se mide
// en la FPGA. B1-B6 son pruebas adicionales de casos limite.
//
//   A1 reset                    B1 reglas de CLKDIV (DIV < 4, RUN = 1)
//   A2 muestras 80 FF 00 7F     B2 duty de BCLK y periodo con DIV impar
//   A3 temporizacion de trama   B3 direcciones sin registro y DATA = 0
//   A4 FIFO llena y OVERFLOW    B4 flujo largo con escrituras al azar
//   A5 UNDERFLOW y CLR_ERR      B5 escritura con FIFO vacia en todas las fases
//   A6 EN = 0 a mitad de trama  B6 FLUSH con el transmisor corriendo
// =============================================================================
`timescale 1ns/1ps

module perip_i2s_TB;

    // ------------------------------------------------------------ reloj y DUT
    localparam integer T_CLK     = 40;          // 25 MHz, como la Colorlight
    localparam integer DIV_RESET = 18;          // (25e6 + 16*44100)/(32*44100)

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg  [31:0] d_in = 32'd0;
    reg         cs = 1'b0, rd = 1'b0, wr = 1'b0;
    reg  [3:0]  addr = 4'd0;
    wire [31:0] d_out;
    wire        i2s_bclk, i2s_lrclk, i2s_sd;

    always #(T_CLK/2) clk = ~clk;

    perip_i2s dut (
        .clk(clk), .rst(rst), .d_in(d_in), .cs(cs), .addr(addr),
        .rd(rd), .wr(wr), .d_out(d_out),
        .i2s_bclk(i2s_bclk), .i2s_lrclk(i2s_lrclk), .i2s_sd(i2s_sd)
    );

    i2s_rx_model rx (.bclk(i2s_bclk), .lrclk(i2s_lrclk), .sd(i2s_sd));

    // ------------------------------------------------------------ registros
    localparam [3:0] CONTROL = 4'h0, STATUS = 4'h4, DATA = 4'h8, CLKDIV = 4'hC;
    localparam [31:0] EN = 32'h1, FLUSH = 32'h2, CLR_ERR = 32'h4;

    // ------------------------------------------------------------ resultados
    integer errors = 0;
    integer test_errors = 0;

    task check;
        input        cond;
        input [8*120-1:0] msg;
        begin
            if (!cond) begin
                errors      = errors + 1;
                test_errors = test_errors + 1;
                $display("    ERROR: %0s", msg);
            end
        end
    endtask

    task begin_test;
        input [8*120-1:0] name;
        begin
            test_errors = 0;
            $display("\n[%t] %0s", $time, name);
        end
    endtask

    task end_test;
        input [8*120-1:0] name;
        begin
            if (test_errors == 0) $display("  PASS  %0s", name);
            else                  $display("  FAIL  %0s (%0d errores)", name, test_errors);
        end
    endtask

    // ------------------------------------------------------------ bus CSR
    // Escritura: un ciclo con cs = wr = 1. Lectura: un ciclo con cs = rd = 1;
    // d_out es registrado y se lee en el ciclo siguiente, como hace la CPU.
    task csr_write;
        input [3:0]  a;
        input [31:0] v;
        begin
            @(negedge clk); cs = 1'b1; wr = 1'b1; addr = a; d_in = v;
            @(negedge clk); cs = 1'b0; wr = 1'b0; d_in = 32'd0;
        end
    endtask

    task csr_read;
        input  [3:0]  a;
        output [31:0] v;
        begin
            @(negedge clk); cs = 1'b1; rd = 1'b1; addr = a;
            @(negedge clk); cs = 1'b0; rd = 1'b0; v = d_out;
        end
    endtask

    // Campos de STATUS
    function [10:0] f_level; input [31:0] s; f_level = s[10:0]; endfunction
    function f_empty; input [31:0] s; f_empty = s[16]; endfunction
    function f_full;  input [31:0] s; f_full  = s[17]; endfunction
    function f_unf;   input [31:0] s; f_unf   = s[18]; endfunction
    function f_ovf;   input [31:0] s; f_ovf   = s[19]; endfunction
    function f_run;   input [31:0] s; f_run   = s[20]; endfunction

    // Palabra de 16 bits que debe recibir el MAX98357A para una muestra u8
    function [15:0] word_of;
        input [7:0] u;
        word_of = {~u[7], u[6:0], 8'h00};
    endfunction

    // Muestra con signo (para imprimir)
    function integer s8;
        input [15:0] w;
        s8 = w[15] ? (w[15:8] - 256) : w[15:8];
    endfunction

    // Espera a que el transmisor se detenga (RUN = 0)
    task wait_stop;
        reg [31:0] s;
        integer k;
        begin
            s = 32'hFFFF_FFFF;
            for (k = 0; k < 200000 && f_run(s); k = k + 1) csr_read(STATUS, s);
        end
    endtask

    // ------------------------------------------------------------ monitores
    // SD y LRCLK solo pueden cambiar con BCLK en 0 y nunca en el mismo ciclo
    // en que sube BCLK (el MAX98357A lee en el flanco de subida).
    reg  bclk_d = 1'b0, lrclk_d = 1'b0, sd_d = 1'b0;
    integer edge_violations = 0;
    always @(posedge clk) begin
        if (!rst) begin
            if ((i2s_sd !== sd_d || i2s_lrclk !== lrclk_d) &&
                (i2s_bclk === 1'b1 || bclk_d === 1'b1))
                edge_violations = edge_violations + 1;
        end
        bclk_d  <= i2s_bclk;
        lrclk_d <= i2s_lrclk;
        sd_d    <= i2s_sd;
    end

    // Periodo de LRCLK (en ciclos de clk) y duracion de BCLK en alto y en bajo
    integer cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;

    integer lr_fall_cyc = -1, lr_period = 0;
    always @(negedge i2s_lrclk) begin
        if (lr_fall_cyc >= 0) lr_period = cyc - lr_fall_cyc;
        lr_fall_cyc = cyc;
    end

    integer bclk_rise_cyc = 0, bclk_fall_cyc = 0, t_hi = 0, t_lo = 0;
    always @(posedge i2s_bclk) begin t_lo = cyc - bclk_fall_cyc; bclk_rise_cyc = cyc; end
    always @(negedge i2s_bclk) begin t_hi = cyc - bclk_rise_cyc; bclk_fall_cyc = cyc; end

    // Espera n tramas completas en el receptor
    task wait_frames;
        input integer n;
        integer target;
        begin
            target = rx.nframes + n;
            wait (rx.nframes >= target);
        end
    endtask

    // ------------------------------------------------------------ pruebas
    reg  [31:0] v, st;
    reg  [7:0]  stream [0:8191];
    integer     n_stream, i, k, phase, got, f0, nz, bad, base_frames;
    reg  [15:0] seen;

    initial begin
`ifdef POST_SYN
        $dumpfile("perip_i2s_post_syn.vcd");
`else
        $dumpfile("perip_i2s_TB.vcd");
`endif
        $dumpvars(0, perip_i2s_TB);

        $timeformat(-6, 1, " us", 10);
        $display("perip_i2s_TB: FCIA_FPGA = 25 MHz, DIV_RESET = %0d", DIV_RESET);
        repeat (4) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        // =====================================================================
        begin_test("A1 Reset: CONTROL = 0, STATUS = EMPTY, CLKDIV = DIV_RESET, salidas en 0");
        csr_read(CONTROL, v); check(v == 32'd0,         "CONTROL != 0 despues de rst");
        csr_read(STATUS,  v); check(v == 32'h0001_0000, "STATUS != 0x00010000 (solo EMPTY)");
        csr_read(CLKDIV,  v); check(v == DIV_RESET,     "CLKDIV != DIV_RESET");
        check(i2s_bclk === 1'b0 && i2s_lrclk === 1'b0 && i2s_sd === 1'b0,
              "salidas I2S distintas de 0 despues de rst");
        end_test("A1");

        // =====================================================================
        begin_test("A2 EN = 1 y luego DATA = 80, FF, 00, 7F: se reciben 0, +127, -128, -1 en L y R");
        csr_write(CONTROL, EN);
        csr_write(DATA, 32'h80); csr_write(DATA, 32'hFF);
        csr_write(DATA, 32'h00); csr_write(DATA, 32'h7F);
        // La primera trama arranca con la FIFO vacia (silencio). Las 4 siguientes
        // llevan las muestras en orden.
        wait_frames(1);
        check(rx.left == 16'h0000, "la trama de arranque no es silencio");
        wait_frames(1);
        $display("    recibido %0d  (L=%h R=%h)", s8(rx.left), rx.left, rx.right);
        check(rx.left == 16'h0000 && rx.right == 16'h0000, "0x80 no da 0");
        wait_frames(1);
        $display("    recibido %0d  (L=%h R=%h)", s8(rx.left), rx.left, rx.right);
        check(rx.left == 16'h7F00 && rx.right == 16'h7F00, "0xFF no da +127");
        wait_frames(1);
        $display("    recibido %0d  (L=%h R=%h)", s8(rx.left), rx.left, rx.right);
        check(rx.left == 16'h8000 && rx.right == 16'h8000, "0x00 no da -128");
        wait_frames(1);
        $display("    recibido %0d  (L=%h R=%h)", s8(rx.left), rx.left, rx.right);
        check(rx.left == 16'hFF00 && rx.right == 16'hFF00, "0x7F no da -1");
        wait_frames(1);
        check(rx.left == 16'h0000, "despues de las 4 muestras no hay silencio");
        end_test("A2");

        // =====================================================================
        begin_test("A3 Trama: periodo de LRCLK = 32*DIV ciclos, 16 bits por semitrama, flancos");
        wait_frames(2);
        $display("    periodo LRCLK = %0d ciclos (esperado %0d), BCLK alto %0d / bajo %0d",
                 lr_period, 32*DIV_RESET, t_hi, t_lo);
        check(lr_period == 32*DIV_RESET, "periodo de LRCLK != 32*DIV");
        check(t_lo == DIV_RESET/2 && t_hi == DIV_RESET - DIV_RESET/2,
              "BCLK no dura floor(DIV/2) en bajo y DIV - floor(DIV/2) en alto");
        check(rx.bad_halves == 0, "semitrama con un numero de bits != 16 (MSB mal ubicado)");
        check(edge_violations == 0, "SD o LRCLK cambian con BCLK en alto");
        csr_write(CONTROL, 32'd0);
        wait_stop;
        csr_write(CONTROL, CLR_ERR);
        end_test("A3");
        $dumpoff;

        // =====================================================================
        begin_test("A4 1025 escrituras con EN = 0: LEVEL = 1024, FULL = 1, OVERFLOW = 1");
        for (i = 0; i < 1025; i = i + 1) csr_write(DATA, i[7:0]);
        csr_read(STATUS, st);
        $display("    STATUS = %h  LEVEL=%0d FULL=%b OVF=%b EMPTY=%b",
                 st, f_level(st), f_full(st), f_ovf(st), f_empty(st));
        check(f_level(st) == 11'd1024, "LEVEL != 1024");
        check(f_full(st)  == 1'b1,     "FULL != 1");
        check(f_ovf(st)   == 1'b1,     "OVERFLOW != 1");
        check(f_empty(st) == 1'b0,     "EMPTY != 0");
        check(f_run(st)   == 1'b0,     "RUN != 0 con EN = 0");
        // La muestra 1025 se descarto: la FIFO tiene 0..1023 en orden.
        csr_write(CONTROL, EN);
        base_frames = rx.nframes;
        bad = 0;
        for (i = 0; i < 1024; i = i + 1) begin
            wait_frames(1);
            if (rx.left !== word_of(i[7:0]) || rx.right !== word_of(i[7:0])) bad = bad + 1;
        end
        check(bad == 0, "las 1024 muestras no salen en orden");
        csr_write(CONTROL, 32'd0);
        wait_stop;
        csr_read(STATUS, st);
        check(f_ovf(st) == 1'b1, "OVERFLOW no se mantiene hasta CLR_ERR");
        csr_write(CONTROL, CLR_ERR);
        csr_read(STATUS, st);
        check(f_ovf(st) == 1'b0 && f_unf(st) == 1'b0, "CLR_ERR no borra las banderas");
        end_test("A4");

        // =====================================================================
        begin_test("A5 EN = 1 con la FIFO vacia: SD = 0 y UNDERFLOW = 1; CLR_ERR la borra");
        csr_write(CONTROL, EN);
        base_frames = rx.nframes;
        bad = 0;
        while (rx.nframes < base_frames + 3) begin
            @(posedge clk);
            if (i2s_sd !== 1'b0) bad = bad + 1;
        end
        check(bad == 0, "SD != 0 con la FIFO vacia");
        csr_read(STATUS, st);
        check(f_unf(st) == 1'b1, "UNDERFLOW != 1");
        check(f_empty(st) == 1'b1 && f_run(st) == 1'b1, "EMPTY o RUN incorrectos");
        csr_write(CONTROL, 32'd0);
        wait_stop;
        csr_read(STATUS, st);
        check(f_unf(st) == 1'b1, "UNDERFLOW no se mantiene hasta CLR_ERR");
        csr_write(CONTROL, CLR_ERR);
        csr_read(STATUS, st);
        check(f_unf(st) == 1'b0, "CLR_ERR no borra UNDERFLOW");
        end_test("A5");

        // =====================================================================
        begin_test("A6 EN = 0 a mitad de trama: la trama termina y BCLK = LRCLK = SD = 0, RUN = 0");
        $dumpon;
        for (i = 0; i < 8; i = i + 1) csr_write(DATA, 8'hC0 + i);
        csr_write(CONTROL, EN);
        wait_frames(2);
        @(posedge i2s_lrclk);                       // slot 15: mitad de la trama
        repeat (3) @(posedge i2s_bclk);
        base_frames = rx.nframes;
        csr_write(CONTROL, 32'd0);                  // EN = 0 a mitad de trama
        wait (rx.nframes == base_frames + 1);       // la trama en curso termina
        check(rx.bad_halves == 0, "la trama se corto (semitrama con menos de 16 bits)");
        check(rx.left == word_of(8'hC2), "la trama que termina no es la esperada");
        @(negedge i2s_bclk);                        // ultimo semiperiodo alto de BCLK
        bad = 0;
        repeat (5*32*DIV_RESET) begin
            @(posedge clk);
            if (i2s_bclk !== 1'b0 || i2s_lrclk !== 1'b0 || i2s_sd !== 1'b0) bad = bad + 1;
        end
        check(bad == 0, "BCLK, LRCLK o SD no quedan en 0");
        check(rx.nframes == base_frames + 1, "salieron tramas despues de EN = 0");
        csr_read(STATUS, st);
        check(f_run(st) == 1'b0, "RUN != 0");
        check(f_level(st) == 11'd5, "la FIFO no conserva las 5 muestras que no salieron");
        $dumpoff;
        csr_write(CONTROL, FLUSH | CLR_ERR);
        end_test("A6");

        // =====================================================================
        begin_test("B1 CLKDIV: DIV < 4 se ignora, DIV >= 4 se acepta, con RUN = 1 se ignora");
        csr_write(CLKDIV, 3);       csr_read(CLKDIV, v); check(v == DIV_RESET, "DIV = 3 aceptado");
        csr_write(CLKDIV, 0);       csr_read(CLKDIV, v); check(v == DIV_RESET, "DIV = 0 aceptado");
        csr_write(CLKDIV, 4);       csr_read(CLKDIV, v); check(v == 4,         "DIV = 4 rechazado");
        csr_write(CLKDIV, 16'hFFFF); csr_read(CLKDIV, v); check(v == 16'hFFFF, "DIV = 0xFFFF rechazado");
        csr_write(CLKDIV, 32'hABCD_0007); csr_read(CLKDIV, v); check(v == 7, "d_in[31:16] no se ignora");
        csr_write(CONTROL, EN);
        csr_read(STATUS, st); check(f_run(st) == 1'b1, "RUN != 1 con EN = 1");
        csr_write(CLKDIV, 9);       csr_read(CLKDIV, v); check(v == 7, "CLKDIV cambio con RUN = 1");
        csr_write(CONTROL, 32'd0);
        wait_stop;
        csr_write(CLKDIV, 9);       csr_read(CLKDIV, v); check(v == 9, "CLKDIV no cambia con RUN = 0");
        csr_write(CONTROL, CLR_ERR);
        end_test("B1");

        // =====================================================================
        begin_test("B2 DIV impar (5 y 7): BCLK bajo floor(DIV/2), alto DIV - floor(DIV/2), trama 32*DIV");
        for (k = 5; k <= 7; k = k + 2) begin
            csr_write(CLKDIV, k);
            for (i = 0; i < 6; i = i + 1) csr_write(DATA, 8'h55);
            csr_write(CONTROL, EN);
            wait_frames(4);
            $display("    DIV=%0d: LRCLK %0d ciclos, BCLK alto %0d bajo %0d", k, lr_period, t_hi, t_lo);
            check(lr_period == 32*k, "periodo de LRCLK != 32*DIV");
            check(t_lo == k/2 && t_hi == k - k/2, "duty de BCLK incorrecto");
            csr_write(CONTROL, 32'd0);
            wait_stop;
            csr_write(CONTROL, FLUSH | CLR_ERR);
        end
        end_test("B2");

        // =====================================================================
        begin_test("B3 DATA y direcciones sin registro leen 0; escribirlas no cambia nada");
        csr_read(DATA, v);  check(v == 32'd0, "DATA no lee 0");
        for (i = 0; i < 16; i = i + 1) begin
            if (i != 0 && i != 4 && i != 8 && i != 12) begin
                csr_write(i[3:0], 32'hFFFF_FFFF);
                csr_read(i[3:0], v);
                check(v == 32'd0, "direccion sin registro no lee 0");
            end
        end
        csr_read(CONTROL, v); check(v == 32'd0, "CONTROL cambio");
        csr_read(CLKDIV, v);  check(v == 7, "CLKDIV cambio");
        csr_read(STATUS, st); check(st == 32'h0001_0000, "STATUS cambio");
        // cs = 0: una escritura en DATA no entra a la FIFO
        @(negedge clk); wr = 1'b1; addr = DATA; d_in = 32'h12;
        @(negedge clk); wr = 1'b0;
        csr_read(STATUS, st); check(f_level(st) == 0, "escritura con cs = 0 entro a la FIFO");
        end_test("B3");

        // =====================================================================
        begin_test("B4 Flujo de 6000 muestras al azar, escritas como el firmware (revisa FULL)");
        csr_write(CLKDIV, 4);                       // trama = 128 ciclos
        n_stream = 6000;
        for (i = 0; i < n_stream; i = i + 1) stream[i] = $random;
        for (i = 0; i < 512; i = i + 1) csr_write(DATA, stream[i]);
        csr_write(CONTROL, EN);
        base_frames = rx.nframes;
        fork
            begin : productor
                for (i = 512; i < n_stream; i = i + 1) begin
                    st = 32'h0002_0000;
                    while (f_full(st)) csr_read(STATUS, st);
                    csr_write(DATA, stream[i]);
                    repeat ($unsigned($random) % 60) @(negedge clk);
                end
            end
            begin : consumidor
                bad = 0;
                for (k = 0; k < n_stream; k = k + 1) begin
                    wait_frames(1);
                    if (rx.left !== word_of(stream[k]) || rx.right !== word_of(stream[k])) begin
                        if (bad < 5) $display("    trama %0d: L=%h esperado %h", k, rx.left, word_of(stream[k]));
                        bad = bad + 1;
                    end
                end
            end
        join
        csr_read(STATUS, st);
        check(bad == 0, "alguna muestra del flujo no coincide");
        check(f_ovf(st) == 1'b0, "OVERFLOW durante el flujo");
        check(f_unf(st) == 1'b0, "UNDERFLOW durante el flujo");
        $display("    %0d muestras comparadas, %0d distintas", n_stream, bad);
        csr_write(CONTROL, 32'd0);
        wait_stop;
        csr_write(CONTROL, FLUSH | CLR_ERR);
        end_test("B4");

        // =====================================================================
        begin_test("B5 Escritura con la FIFO vacia en cada fase de la trama: la muestra sale una vez");
        // Prueba la ruta FIFO -> trama justo cuando llega una muestra a la FIFO
        // vacia (la BRAM entrega el dato un ciclo despues de escribirlo).
        csr_write(CONTROL, EN);                     // corre en silencio (UNDERFLOW)
        bad = 0; got = 0;
        for (phase = 0; phase < 32*4 + 4; phase = phase + 1) begin
            @(negedge i2s_lrclk);                    // referencia: inicio de trama
            repeat (phase) @(posedge clk);
            csr_write(DATA, 8'hC3);                  // -> palabra 0x4300
            base_frames = rx.nframes;
            nz = 0;
            while (rx.nframes < base_frames + 4) begin
                f0 = rx.nframes;
                wait (rx.nframes != f0);
                if (rx.left == 16'h4300 && rx.right == 16'h4300) nz = nz + 1;
                else if (rx.left != 16'h0000 || rx.right != 16'h0000) bad = bad + 1;
            end
            if (nz != 1) begin
                bad = bad + 1;
                $display("    fase %0d: la muestra salio %0d veces", phase, nz);
            end
            got = got + nz;
        end
        check(bad == 0, "muestra repetida, perdida o con un valor viejo de la BRAM");
        $display("    %0d fases probadas, %0d muestras recibidas", phase, got);
        csr_write(CONTROL, 32'd0);
        wait_stop;
        csr_write(CONTROL, FLUSH | CLR_ERR);
        end_test("B5");

        // =====================================================================
        begin_test("B6 FLUSH con el transmisor corriendo: la FIFO se vacia y sale silencio");
        for (i = 0; i < 200; i = i + 1) csr_write(DATA, 8'hF0);
        csr_write(CONTROL, EN);
        wait_frames(3);
        csr_write(CONTROL, EN | FLUSH);             // FLUSH sin apagar EN
        csr_read(STATUS, st);
        check(f_level(st) == 0 && f_empty(st) == 1'b1, "FLUSH no vacia la FIFO");
        check(f_run(st) == 1'b1, "FLUSH detuvo el transmisor");
        wait_frames(2);                             // la trama en curso puede ser F0
        wait_frames(3);
        check(rx.left == 16'h0000, "despues de FLUSH no sale silencio");
        csr_write(CONTROL, 32'd0);
        wait_stop;
        end_test("B6");

        // =====================================================================
        $display("\n------------------------------------------------------------");
        $display("Tramas recibidas: %0d   semitramas mal formadas: %0d   cambios con BCLK alto: %0d",
                 rx.nframes, rx.bad_halves, edge_violations);
        check(rx.bad_halves == 0,   "semitramas mal formadas en la simulacion");
        check(edge_violations == 0, "SD o LRCLK cambiaron con BCLK en alto");
        if (errors == 0) $display("PASS: perip_i2s cumple A1-A6 y B1-B6");
        else             $display("FAIL: %0d errores", errors);
        $display("------------------------------------------------------------");
        $finish;
    end

    // Tiempo maximo de simulacion
    initial begin
        #200_000_000;
        $display("FAIL: tiempo maximo de simulacion agotado");
        $finish;
    end

endmodule
