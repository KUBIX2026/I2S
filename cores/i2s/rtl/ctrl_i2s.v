// =============================================================================
// ctrl_i2s: FSM de Moore del transmisor I2S
// -----------------------------------------------------------------------------
//  Estado | Salidas en 1                                  | Transicion
//  -------+-----------------------------------------------+----------------------
//  IDLE   | rst_slot                       (bclk=run=0)   | en      -> LOAD
//  LOAD   | div_en, rst_slot, load, pop_req, run          |         -> LOW
//  LOW    | div_en, run                    (bclk = 0)     | t_high  -> HIGH
//  HIGH   | div_en, bclk, run                             | t_low & !last      -> SHIFT
//         |                                               | t_low & last & en  -> LOAD
//         |                                               | t_low & last & !en -> IDLE
//  SHIFT  | div_en, shift, inc_slot, run                  |         -> LOW
//
//  LOAD y SHIFT duran 1 ciclo y caen en cnt_div = 0, dentro del semiperiodo
//  bajo de BCLK: una trama dura exactamente 32*DIV ciclos de clk.
//  EN solo se revisa en el ultimo slot: una trama nunca se corta a la mitad.
//  Codificacion one-hot: cada salida es un OR de bits de estado.
// =============================================================================
`timescale 1ns/1ps

module ctrl_i2s (
    input  wire clk,
    input  wire rst,
    input  wire en,
    input  wire t_high,
    input  wire t_low,
    input  wire last,
    output wire div_en,
    output wire rst_slot,
    output wire inc_slot,
    output wire load,
    output wire shift,
    output wire pop_req,
    output wire bclk,
    output wire run
);
    localparam [4:0] IDLE  = 5'b00001,
                     LOAD  = 5'b00010,
                     LOW   = 5'b00100,
                     HIGH  = 5'b01000,
                     SHIFT = 5'b10000;

    reg  [4:0] state = IDLE;

    // Logica de proximo estado (funcion + assign: se evalua tambien en t = 0)
    function [4:0] proximo;
        input [4:0] s;
        input       en_i, th, tl, la;
        case (s)
            IDLE:    proximo = en_i ? LOAD : IDLE;
            LOAD:    proximo = LOW;
            LOW:     proximo = th ? HIGH : LOW;
            HIGH:    proximo = !tl  ? HIGH :
                               !la  ? SHIFT :
                               en_i ? LOAD : IDLE;
            SHIFT:   proximo = LOW;
            default: proximo = IDLE;                // estado ilegal -> IDLE
        endcase
    endfunction

    wire [4:0] next = proximo(state, en, t_high, t_low, last);

    // Registro de estado
    always @(posedge clk) begin
        if (rst) state <= IDLE;
        else     state <= next;
    end

    // Salidas de Moore (solo dependen del estado)
    assign run      = state[1] | state[2] | state[3] | state[4];
    assign div_en   = run;
    assign rst_slot = state[0] | state[1];
    assign load     = state[1];
    assign pop_req  = state[1];
    assign bclk     = state[3];
    assign shift    = state[4];
    assign inc_slot = state[4];

endmodule
