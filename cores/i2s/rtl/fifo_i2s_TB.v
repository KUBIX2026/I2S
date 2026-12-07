// =============================================================================
// fifo_i2s_TB: testbench automatico de fifo_i2s contra un modelo de cola
// -----------------------------------------------------------------------------
// Estimulo : push_req, pop_req y flush al azar durante 40 000 ciclos, con fases
//            que llenan y vacian la FIFO; despues, casos limite dirigidos.
// Esperado : en cada ciclo level = tamano del modelo, full = (level = 1024),
//            empty = (level = 0) o (level = 1 y esa palabra se escribio en el
//            flanco anterior), y dout = cabeza del modelo cuando empty = 0.
// Criterio : PASS si no hay ninguna diferencia con el modelo.
// =============================================================================
`timescale 1ns/1ps

module fifo_i2s_TB;
    localparam integer AW = 10, PROF = 1 << AW;

    reg        clk = 1'b0, rst = 1'b1, flush = 1'b0, push_req = 1'b0, pop_req = 1'b0;
    reg  [7:0] din = 8'd0;
    wire [7:0] dout;
    wire       empty, full;
    wire [AW:0] level;

    always #20 clk = ~clk;

    fifo_i2s #(.AW(AW)) dut (
        .clk(clk), .rst(rst), .flush(flush), .push_req(push_req), .din(din),
        .pop_req(pop_req), .dout(dout), .empty(empty), .full(full), .level(level)
    );

    // Modelo: cola circular
    reg  [7:0] q [0:PROF-1];
    integer    head = 0, size = 0, errors = 0, cycles = 0;
    integer    pushes = 0, pops = 0, flushes = 0, max_size = 0;
    reg        head_new = 1'b0;     // la cabeza se escribio en el ultimo flanco
    integer    mode = 0;

    // Revision en el flanco de bajada (salidas estables)
    always @(negedge clk) if (!rst) begin
        if (level !== size) begin
            errors = errors + 1;
            if (errors < 10) $display("  ciclo %0d: level=%0d modelo=%0d", cycles, level, size);
        end
        if (full !== (size == PROF)) begin
            errors = errors + 1;
            if (errors < 10) $display("  ciclo %0d: full=%b size=%0d", cycles, full, size);
        end
        if (empty !== ((size == 0) || (size == 1 && head_new))) begin
            errors = errors + 1;
            if (errors < 10) $display("  ciclo %0d: empty=%b size=%0d head_new=%b", cycles, empty, size, head_new);
        end
        if (!empty && dout !== q[head]) begin
            errors = errors + 1;
            if (errors < 10) $display("  ciclo %0d: dout=%h esperado %h", cycles, dout, q[head]);
        end
    end

    // Estimulo al azar (cambia en el flanco de bajada) y modelo (flanco de subida)
    always @(posedge clk) if (!rst) begin : modelo
        reg do_push, do_pop;
        cycles  = cycles + 1;
        do_push = push_req && size < PROF;
        do_pop  = pop_req && !empty;            // la FIFO solo saca si empty = 0
        if (flush) begin
            size = 0; head = 0; head_new = 1'b0; flushes = flushes + 1;
        end else begin
            if (do_pop)  begin head = (head + 1) % PROF; size = size - 1; pops = pops + 1; end
            if (do_push) begin q[(head + size) % PROF] = din; size = size + 1; pushes = pushes + 1; end
            head_new = do_push && (size == 1);
            if (size > max_size) max_size = size;
        end
    end

    integer i;
    initial begin
        $dumpfile("fifo_i2s_TB.vcd");
        $dumpvars(0, fifo_i2s_TB);
        $display("fifo_i2s_TB: PROF_FIFO = %0d", PROF);
        repeat (3) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        // Fase al azar: modos 0 = equilibrado, 1 = llenar, 2 = vaciar
        for (i = 0; i < 40000; i = i + 1) begin
            @(negedge clk);
            if (i % 5000 == 0) mode = (i / 5000) % 3;
            din      = $random;
            push_req = ($unsigned($random) % 100) < (mode == 1 ? 90 : mode == 2 ? 10 : 50);
            pop_req  = ($unsigned($random) % 100) < (mode == 2 ? 90 : mode == 1 ? 10 : 50);
            flush    = ($unsigned($random) % 4000) == 0;
            if (i == 20) $dumpoff;
        end
        @(negedge clk); push_req = 0; pop_req = 0; flush = 0;

        // Dirigido 1: llenar hasta 1024 y seguir escribiendo (se descarta)
        $dumpon;
        @(negedge clk) flush = 1; @(negedge clk) flush = 0;
        for (i = 0; i < PROF + 5; i = i + 1) begin @(negedge clk); push_req = 1; din = i; end
        @(negedge clk) push_req = 0;
        // Dirigido 2: sacar todo de corrido (pop en ciclos seguidos)
        for (i = 0; i < PROF + 5; i = i + 1) begin @(negedge clk); pop_req = 1; end
        @(negedge clk) pop_req = 0;
        // Dirigido 3: push en la FIFO vacia y pop en el ciclo siguiente
        for (i = 0; i < 8; i = i + 1) begin
            @(negedge clk); push_req = 1; din = 8'hA0 + i; pop_req = 1;
            @(negedge clk); push_req = 0;
            @(negedge clk); pop_req = 0;
        end
        // Dirigido 4: push y pop a la vez con 1 palabra
        @(negedge clk); push_req = 1; din = 8'h11;
        @(negedge clk); push_req = 1; din = 8'h22; pop_req = 1;
        @(negedge clk); push_req = 1; din = 8'h33; pop_req = 1;
        @(negedge clk); push_req = 0; pop_req = 1;
        @(negedge clk); pop_req = 0;
        // Dirigido 5: flush con push en el mismo ciclo (gana flush)
        @(negedge clk); push_req = 1; din = 8'h44;
        @(negedge clk); push_req = 1; din = 8'h55; flush = 1;
        @(negedge clk); push_req = 0; flush = 0;
        repeat (3) @(negedge clk);

        $display("  ciclos=%0d  push=%0d  pop=%0d  flush=%0d  nivel maximo=%0d",
                 cycles, pushes, pops, flushes, max_size);
        if (max_size != PROF) begin
            errors = errors + 1;
            $display("  ERROR: la prueba no llego a llenar la FIFO");
        end
        if (errors == 0) $display("PASS: fifo_i2s coincide con el modelo de cola");
        else             $display("FAIL: %0d errores", errors);
        $finish;
    end
endmodule
