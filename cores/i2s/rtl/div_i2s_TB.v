// =============================================================================
// div_i2s_TB: testbench automatico de div_i2s
// -----------------------------------------------------------------------------
// Estimulo : DIV = 4, 5, 6, 7, 18 y 49; div_en = 0 y luego 1 durante 4 periodos;
//            div_en vuelve a 0 a mitad de un periodo.
// Esperado : con div_en = 1, t_high en el ciclo floor(DIV/2) - 1 y t_low en el
//            ciclo DIV - 1 de cada periodo, cada uno de 1 ciclo; con div_en = 0
//            cnt_div = 0 y no hay pulsos.
// Criterio : PASS si todos los pulsos caen en los ciclos esperados.
// =============================================================================
`timescale 1ns/1ps

module div_i2s_TB;
    reg         clk = 1'b0, rst = 1'b1, div_en = 1'b0;
    reg  [15:0] div = 16'd18;
    wire        t_high, t_low;

    always #20 clk = ~clk;

    div_i2s dut (.clk(clk), .rst(rst), .div_en(div_en), .div(div),
                 .t_high(t_high), .t_low(t_low));

    integer errors = 0, n, c, d, k;
    integer divs [0:5];

    initial begin
        $dumpfile("div_i2s_TB.vcd");
        $dumpvars(0, div_i2s_TB);
        divs[0] = 4; divs[1] = 5; divs[2] = 6; divs[3] = 7; divs[4] = 18; divs[5] = 49;
        repeat (2) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        for (k = 0; k < 6; k = k + 1) begin
            d = divs[k];
            @(negedge clk); div = d; div_en = 1'b0;
            repeat (5) begin
                @(negedge clk);
                if (t_high || t_low) begin
                    errors = errors + 1;
                    $display("  DIV=%0d: pulso con div_en = 0", d);
                end
            end
            div_en = 1'b1;              // el ciclo 0 del periodo empieza aqui
            for (c = 0; c < 4*d; c = c + 1) begin
                n = c % d;
                if (t_high !== (n == d/2 - 1) || t_low !== (n == d - 1)) begin
                    errors = errors + 1;
                    $display("  DIV=%0d ciclo %0d (fase %0d): t_high=%b t_low=%b", d, c, n, t_high, t_low);
                end
                @(negedge clk);
            end
            // div_en = 0 a mitad del periodo: el contador vuelve a 0
            repeat (d/2) @(negedge clk);
            div_en = 1'b0;
            @(negedge clk);
            if (dut.cnt_div !== 16'd0) begin
                errors = errors + 1;
                $display("  DIV=%0d: cnt_div no vuelve a 0 con div_en = 0", d);
            end
            $display("  DIV=%0d revisado", d);
        end

        if (errors == 0) $display("PASS: div_i2s genera t_high y t_low en los ciclos esperados");
        else             $display("FAIL: %0d errores", errors);
        $finish;
    end
endmodule
