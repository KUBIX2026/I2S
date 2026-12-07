// =============================================================================
// slot_i2s_TB: testbench automatico de slot_i2s
// -----------------------------------------------------------------------------
// Estimulo : rst_slot, luego 32 pulsos de inc_slot separados por ciclos sin
//            pulso; rst_slot e inc_slot a la vez.
// Esperado : slot avanza 0..31; last = (slot = 31); lr = 1 solo en 15..30;
//            sin inc_slot el contador no cambia; rst_slot tiene prioridad.
// Criterio : PASS si las 32 posiciones y los casos de prioridad coinciden.
// =============================================================================
`timescale 1ns/1ps

module slot_i2s_TB;
    reg        clk = 1'b0, rst = 1'b1, rst_slot = 1'b0, inc_slot = 1'b0;
    wire [4:0] slot;
    wire       last, lr;

    always #20 clk = ~clk;

    slot_i2s dut (.clk(clk), .rst(rst), .rst_slot(rst_slot), .inc_slot(inc_slot),
                  .slot(slot), .last(last), .lr(lr));

    integer errors = 0, s;

    initial begin
        $dumpfile("slot_i2s_TB.vcd");
        $dumpvars(0, slot_i2s_TB);
        repeat (2) @(posedge clk);
        @(negedge clk) rst = 1'b0;
        @(negedge clk) rst_slot = 1'b1;
        @(negedge clk) rst_slot = 1'b0;

        for (s = 0; s < 32; s = s + 1) begin
            if (slot !== s || last !== (s == 31) || lr !== (s >= 15 && s <= 30)) begin
                errors = errors + 1;
                $display("  slot=%0d (esperado %0d) last=%b lr=%b", slot, s, last, lr);
            end
            @(negedge clk);                           // ciclo sin pulso: no cambia
            if (slot !== s) begin errors = errors + 1; $display("  slot cambio sin inc_slot"); end
            inc_slot = 1'b1; @(negedge clk); inc_slot = 1'b0;
        end
        if (slot !== 5'd0) begin errors = errors + 1; $display("  no vuelve a 0 despues de 31"); end

        repeat (5) begin inc_slot = 1'b1; @(negedge clk); end
        rst_slot = 1'b1;                              // rst_slot e inc_slot a la vez
        @(negedge clk); rst_slot = 1'b0; inc_slot = 1'b0;
        if (slot !== 5'd0) begin errors = errors + 1; $display("  rst_slot no tiene prioridad"); end

        if (errors == 0) $display("PASS: slot_i2s cuenta 0..31 con last y lr correctos");
        else             $display("FAIL: %0d errores", errors);
        $finish;
    end
endmodule
