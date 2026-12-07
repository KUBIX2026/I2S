// =============================================================================
// ctrl_i2s_TB: testbench automatico de la FSM ctrl_i2s
// -----------------------------------------------------------------------------
// Parte 1 (unitaria): desde cada estado se aplican las 16 combinaciones de
//   (en, t_high, t_low, last) y se compara el estado siguiente y las salidas de
//   Moore con la tabla de ctrl_i2s.v (80 transiciones).
// Parte 2 (con div_i2s y slot_i2s): con DIV = 4, 5 y 18 se mide que una trama
//   dure 32*DIV ciclos con 32 pulsos de BCLK, y que EN = 0 a mitad de trama
//   deje terminar la trama antes de volver a IDLE.
// Criterio : PASS si las 80 transiciones y las medidas coinciden.
// =============================================================================
`timescale 1ns/1ps

module ctrl_i2s_TB;
    localparam [4:0] IDLE = 5'b00001, LOAD = 5'b00010, LOW = 5'b00100,
                     HIGH = 5'b01000, SHIFT = 5'b10000;

    reg  clk = 1'b0, rst = 1'b1;
    reg  en = 1'b0, t_high = 1'b0, t_low = 1'b0, last = 1'b0;
    reg  use_env = 1'b0;                      // 1: entradas desde div_i2s/slot_i2s
    wire div_en, rst_slot, inc_slot, load, shift, pop_req, bclk, run;
    wire th_env, tl_env, last_env, lr_env;
    wire [4:0] slot_env;
    reg  [15:0] div = 16'd4;

    always #20 clk = ~clk;

    ctrl_i2s dut (
        .clk(clk), .rst(rst), .en(en),
        .t_high(use_env ? th_env : t_high),
        .t_low (use_env ? tl_env : t_low),
        .last  (use_env ? last_env : last),
        .div_en(div_en), .rst_slot(rst_slot), .inc_slot(inc_slot),
        .load(load), .shift(shift), .pop_req(pop_req), .bclk(bclk), .run(run)
    );

    div_i2s  u_div  (.clk(clk), .rst(rst), .div_en(div_en), .div(div),
                     .t_high(th_env), .t_low(tl_env));
    slot_i2s u_slot (.clk(clk), .rst(rst), .rst_slot(rst_slot), .inc_slot(inc_slot),
                     .slot(slot_env), .last(last_env), .lr(lr_env));

    integer errors = 0;

    // Modelo de referencia: tabla de transiciones y salidas
    function [4:0] next_of;
        input [4:0] s; input e, th, tl, la;
        case (s)
            IDLE:  next_of = e ? LOAD : IDLE;
            LOAD:  next_of = LOW;
            LOW:   next_of = th ? HIGH : LOW;
            HIGH:  next_of = !tl ? HIGH : !la ? SHIFT : e ? LOAD : IDLE;
            SHIFT: next_of = LOW;
            default: next_of = IDLE;
        endcase
    endfunction

    // {div_en, rst_slot, inc_slot, load, shift, pop_req, bclk, run}
    function [7:0] outs_of;
        input [4:0] s;
        case (s)
            IDLE:  outs_of = 8'b0100_0000;
            LOAD:  outs_of = 8'b1101_0101;
            LOW:   outs_of = 8'b1000_0001;
            HIGH:  outs_of = 8'b1000_0011;
            SHIFT: outs_of = 8'b1010_1001;
            default: outs_of = 8'b0000_0000;
        endcase
    endfunction

    wire [7:0] outs = {div_en, rst_slot, inc_slot, load, shift, pop_req, bclk, run};

    // Lleva la FSM al estado s por un camino de transiciones validas
    task go_to;
        input [4:0] s;
        begin
            @(negedge clk) rst = 1'b1; en = 0; t_high = 0; t_low = 0; last = 0;
            @(negedge clk) rst = 1'b0;
            if (s != IDLE) begin
                en = 1; @(negedge clk);                       // -> LOAD
                if (s != LOAD) begin
                    en = 0; @(negedge clk);                   // -> LOW
                    if (s != LOW) begin
                        t_high = 1; @(negedge clk); t_high = 0;   // -> HIGH
                        if (s == SHIFT) begin t_low = 1; @(negedge clk); t_low = 0; end
                    end
                end
            end
            en = 0; t_high = 0; t_low = 0; last = 0;
        end
    endtask

    integer si, combo, ntrans = 0, c0, c1, nb, d, k;
    integer dv [0:2];
    reg prev;
    integer cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;
    reg [4:0] states [0:4];
    reg [4:0] s_ini, s_esp;

    initial begin
        $dumpfile("ctrl_i2s_TB.vcd");
        $dumpvars(0, ctrl_i2s_TB);
        states[0] = IDLE; states[1] = LOAD; states[2] = LOW; states[3] = HIGH; states[4] = SHIFT;

        // ---------------- Parte 1: 5 estados x 16 combinaciones de entradas
        for (si = 0; si < 5; si = si + 1) begin
            for (combo = 0; combo < 16; combo = combo + 1) begin
                s_ini = states[si];
                go_to(s_ini);
                if (dut.state !== s_ini || outs !== outs_of(s_ini)) begin
                    errors = errors + 1;
                    $display("  estado %b: salidas %b esperadas %b", dut.state, outs, outs_of(s_ini));
                end
                {en, t_high, t_low, last} = combo[3:0];
                s_esp = next_of(s_ini, combo[3], combo[2], combo[1], combo[0]);
                @(negedge clk);
                if (dut.state !== s_esp) begin
                    errors = errors + 1;
                    $display("  %b con en,th,tl,last=%b -> %b (esperado %b)", s_ini, combo[3:0], dut.state, s_esp);
                end
                ntrans = ntrans + 1;
            end
        end
        $display("  parte 1: %0d transiciones revisadas", ntrans);

        // ---------------- Parte 2: con div_i2s y slot_i2s
        @(negedge clk) rst = 1'b1; en = 0; t_high = 0; t_low = 0; last = 0; use_env = 1'b1;
        @(negedge clk) rst = 1'b0;
        dv[0] = 4; dv[1] = 5; dv[2] = 18;
        for (k = 0; k < 3; k = k + 1) begin
            d = dv[k];
            div = d;
            @(negedge clk) en = 1'b1;
            @(posedge load); c0 = cyc;             // LOAD de la primera trama
            @(posedge load); c0 = cyc;             // LOAD de la segunda trama
            nb = 0; prev = 1'b0;
            @(posedge clk); #1;
            while (!load) begin
                if (bclk && !prev) nb = nb + 1;
                prev = bclk;
                @(posedge clk); #1;
            end
            c1 = cyc;
            if (c1 - c0 != 32*d) begin
                errors = errors + 1;
                $display("  DIV=%0d: trama de %0d ciclos (esperado %0d)", d, c1 - c0, 32*d);
            end
            if (nb != 32) begin
                errors = errors + 1;
                $display("  DIV=%0d: %0d pulsos de BCLK por trama (esperado 32)", d, nb);
            end
            // EN = 0 a mitad de trama: la trama termina y la FSM vuelve a IDLE
            wait (slot_env == 5'd10);
            @(negedge clk) en = 1'b0;
            nb = 0; prev = bclk;
            while (dut.state !== IDLE) begin
                @(posedge clk); #1;
                if (bclk && !prev) nb = nb + 1;
                prev = bclk;
            end
            if (nb != 32 - 10 - 1 && nb != 32 - 10) begin
                errors = errors + 1;
                $display("  DIV=%0d: %0d BCLK despues de EN = 0 en el slot 10", d, nb);
            end
            if (load || run || bclk) begin
                errors = errors + 1;
                $display("  DIV=%0d: salidas activas en IDLE", d);
            end
            $display("  DIV=%0d: trama de %0d ciclos, %0d BCLK; con EN = 0 en el slot 10 salen %0d BCLK mas y para",
                     d, c1 - c0, 32, nb);
        end

        if (errors == 0) $display("PASS: ctrl_i2s sigue la tabla de estados y arma tramas de 32*DIV ciclos");
        else             $display("FAIL: %0d errores", errors);
        $finish;
    end
endmodule
