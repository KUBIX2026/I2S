// =============================================================================
// shr_i2s_TB: testbench automatico de shr_i2s
// -----------------------------------------------------------------------------
// Estimulo : load con 0x00, 0x7F, 0x80, 0xFF, 0xA5 y 20 valores al azar;
//            32 shift despues de cada load; load y shift a la vez.
// Esperado : q31 entrega {muestra, 8'h00, muestra, 8'h00} MSB primero;
//            load tiene prioridad sobre shift; despues de 32 shift q31 = 0.
// Criterio : PASS si los 32 bits de cada trama coinciden.
// =============================================================================
`timescale 1ns/1ps

module shr_i2s_TB;
    reg        clk = 1'b0, rst = 1'b1, load = 1'b0, shift = 1'b0;
    reg  [7:0] muestra = 8'd0;
    wire       q31;

    always #20 clk = ~clk;

    shr_i2s dut (.clk(clk), .rst(rst), .load(load), .shift(shift),
                 .muestra(muestra), .q31(q31));

    integer errors = 0, k, b;
    reg [31:0] esperado, leido;
    reg [7:0]  valores [0:24];

    initial begin
        $dumpfile("shr_i2s_TB.vcd");
        $dumpvars(0, shr_i2s_TB);
        valores[0] = 8'h00; valores[1] = 8'h7F; valores[2] = 8'h80;
        valores[3] = 8'hFF; valores[4] = 8'hA5;
        for (k = 5; k < 25; k = k + 1) valores[k] = $random;
        repeat (2) @(posedge clk);
        @(negedge clk) rst = 1'b0;
        if (q31 !== 1'b0) begin errors = errors + 1; $display("  q31 != 0 despues de rst"); end

        for (k = 0; k < 25; k = k + 1) begin
            muestra = valores[k];
            esperado = {valores[k], 8'h00, valores[k], 8'h00};
            load = 1'b1; shift = (k == 3);            // en k = 3, load y shift a la vez
            @(negedge clk); load = 1'b0; shift = 1'b0;
            leido = 32'd0;
            for (b = 0; b < 32; b = b + 1) begin
                leido = {leido[30:0], q31};
                shift = 1'b1; @(negedge clk); shift = 1'b0;
            end
            if (leido !== esperado) begin
                errors = errors + 1;
                $display("  muestra %h: leido %h esperado %h", valores[k], leido, esperado);
            end
            if (q31 !== 1'b0) begin errors = errors + 1; $display("  q31 != 0 despues de 32 shift"); end
        end

        if (errors == 0) $display("PASS: shr_i2s serializa {muestra, 00, muestra, 00} MSB primero");
        else             $display("FAIL: %0d errores", errors);
        $finish;
    end
endmodule
