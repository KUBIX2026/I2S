// =============================================================================
// fifo_i2s: FIFO sincrona de PROF_FIFO x 8 bits (1 bloque DP16KD en el ECP5)
// -----------------------------------------------------------------------------
//   push = push_req & ~full    pop = pop_req & ~empty
//   flush (o rst): wr_ptr, rd_ptr y level vuelven a 0 (prioridad sobre push/pop)
//   push y pop en el mismo ciclo: level no cambia
//   full  = (level = PROF_FIFO)
//   empty = (level = 0), registrado para que dout siempre sea valido:
//
// La BRAM se lee en el flanco de reloj, asi que la palabra que se escribe en un
// flanco solo aparece en dout en el flanco siguiente. Por eso empty se calcula
// con el level del proximo ciclo y sigue en 1 un ciclo mas cuando la cabeza de
// la FIFO es la palabra que se esta escribiendo:
//
//   empty <= (level' = 0) | (push & level' = 1)
//
// Con esto, empty = 0 garantiza que dout es la muestra mas antigua (FIFO de tipo
// first-word fall-through). La direccion de lectura se adelanta cuando hay pop
// para que dout ya muestre la siguiente palabra despues de sacar una.
// =============================================================================
`timescale 1ns/1ps

module fifo_i2s #(
    parameter integer AW = 10                   // PROF_FIFO = 2**AW
)(
    input  wire          clk,
    input  wire          rst,
    input  wire          flush,
    input  wire          push_req,
    input  wire [7:0]    din,
    input  wire          pop_req,
    output reg  [7:0]    dout,
    output reg           empty,
    output wire          full,
    output reg  [AW:0]   level
);
    localparam [AW:0] PROF_FIFO = 1 << AW;

    reg [7:0]    mem [0:PROF_FIFO-1];
    reg [AW-1:0] wr_ptr, rd_ptr;

    // Valores al configurar la FPGA (iguales a los del reset)
    initial begin
        dout   = 8'h00;
        empty  = 1'b1;
        level  = {(AW+1){1'b0}};
        wr_ptr = {AW{1'b0}};
        rd_ptr = {AW{1'b0}};
    end

    assign full = (level == PROF_FIFO);

    wire push = push_req & ~full;
    wire pop  = pop_req  & ~empty;

    // level del proximo ciclo
    reg [AW:0] level_n;
    always @(*) begin
        case ({push, pop})
            2'b10:   level_n = level + 1'b1;
            2'b01:   level_n = level - 1'b1;
            default: level_n = level;
        endcase
    end

    // Memoria: escritura y lectura sincronas (se infiere como BRAM)
    wire [AW-1:0] rd_addr = pop ? rd_ptr + 1'b1 : rd_ptr;

    always @(posedge clk) begin
        if (push) mem[wr_ptr] <= din;
        dout <= mem[rd_addr];
    end

    // Punteros, nivel y empty
    always @(posedge clk) begin
        if (rst | flush) begin
            wr_ptr <= {AW{1'b0}};
            rd_ptr <= {AW{1'b0}};
            level  <= {(AW+1){1'b0}};
            empty  <= 1'b1;
        end else begin
            if (push) wr_ptr <= wr_ptr + 1'b1;
            if (pop)  rd_ptr <= rd_ptr + 1'b1;
            level <= level_n;
            empty <= (level_n == 0) | (push & (level_n == 1));
        end
    end

endmodule
