// =============================================================================
// flash_stub_grupoD: sustituto MINIMO de spi_flash_ctrl (grupo D) para pruebas
// -----------------------------------------------------------------------------
// NO es el modulo del grupo D ni lo reemplaza. Solo implementa la parte de
// lectura de su interfaz (REGISTROS.md del repo KUBIX2026/spi_flash_ctrl,
// cores/spi_flash/diagramas/REGISTROS.md), para que el driver de audio
// (flash_leer, Hoja 3 b) se pueda probar en la Colorlight y en simulacion
// antes de integrar el modulo real. No borra ni programa.
//
// Direcciones: las de REGISTROS.md multiplicadas por 4 (addr de 8 bits). Con
// las originales (0x07, 0x09, ...) la femtoRV32 corre los bytes de un sw segun
// mem_addr[1:0] y DIR_INI llega danado (ver planificacion/issues_propuestos.md).
//
//   addr  REGISTROS.md  registro    acceso  bits
//   0x1C  0x07          LEC         W       arranca la lectura: BUSY <- 1
//   0x20  0x08          DIR_FIN     W       [23:0] direccion final
//   0x24  0x09          DIR_INI     W       [23:0] direccion inicial
//   0x40  0x10          DONE        R       [0] hay un paquete de 32 bits listo
//   0x44  0x11          DATO        R       paquete; baja DONE y la lectura sigue
//   0x48  0x12          LAST        R       [0] el paquete listo es el ultimo
//   0x4C  0x13          BYTES_VAL   R       [1:0] bytes validos del ultimo paquete - 1
//   0x50  0x14          DATO_LAST   R       ultimo paquete; baja LAST y BUSY
//   0x54  0x15          BUSY        R       [0] operacion en curso
//   0x5C  0x17          ERROR       R       [0] siempre 0 (este sustituto no borra)
//
// Orden de bytes: el primer byte leido de la flash queda en DATO[31:24]; en el
// ultimo paquete de m bytes, en DATO_LAST[8m-1:8m-8].
//
// Flash: comando 03h (READ) en modo SPI 0 a SCK = clk / (2*SPI_HALF). Antes de
// la primera lectura despues de rst saca a la flash de cualquier modo en que la
// haya dejado otro bitstream (FF FF, 66h 99h, ABh). El motor SPI es el mismo
// del reproductor i2s_flash_player, probado en la placa.
// =============================================================================
`timescale 1ns/1ps

module flash_stub_grupoD #(
    parameter integer SPI_HALF = 2,         // 6.25 MHz con clk = 25 MHz
    parameter integer T_RST    = 1500       // 60 us despues de 99h y de ABh
)(
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] d_in,
    input  wire        cs,
    input  wire [7:0]  addr,
    input  wire        rd,
    input  wire        wr,
    output reg  [31:0] d_out,
    output reg         spi_cs_n,
    output reg         spi_sck,
    output reg         spi_mosi,
    input  wire        spi_miso
);
    // ------------------------------------------------------------------ registros
    reg [23:0] buf_ini, buf_fin;
    reg        busy, done, last;
    reg [1:0]  bytes_val;
    reg [31:0] pkt;

    localparam [7:0] A_LEC  = 8'h1C, A_DIR_FIN = 8'h20, A_DIR_INI = 8'h24,
                     A_DONE = 8'h40, A_DATO    = 8'h44, A_LAST    = 8'h48,
                     A_BVAL = 8'h4C, A_DLAST   = 8'h50, A_BUSY    = 8'h54,
                     A_ERROR = 8'h5C;

    wire wr_lec  = cs & wr & (addr == A_LEC);
    wire wr_fin  = cs & wr & (addr == A_DIR_FIN);
    wire wr_ini  = cs & wr & (addr == A_DIR_INI);
    wire rd_dato = cs & rd & (addr == A_DATO);
    wire rd_dlst = cs & rd & (addr == A_DLAST);

    always @(posedge clk) begin
        if (rst) begin
            buf_ini <= 24'd0;
            buf_fin <= 24'd0;
        end else begin
            if (wr_ini) buf_ini <= d_in[23:0];
            if (wr_fin) buf_fin <= d_in[23:0];
        end
    end

    always @(posedge clk) begin
        if (rst)
            d_out <= 32'd0;
        else if (cs & rd) begin
            case (addr)
                A_DONE:  d_out <= {31'd0, done};
                A_DATO:  d_out <= pkt;
                A_LAST:  d_out <= {31'd0, last};
                A_BVAL:  d_out <= {30'd0, bytes_val};
                A_DLAST: d_out <= pkt;
                A_BUSY:  d_out <= {31'd0, busy};
                default: d_out <= 32'd0;        // ERROR = 0
            endcase
        end else
            d_out <= 32'd0;
    end

    // ------------------------------------------------------------------ motor SPI (1 byte, modo 0)
    reg        x_go, x_busy, x_done;
    reg  [7:0] x_tx, x_sh, x_rx;
    reg  [2:0] x_bit;
    reg  [3:0] x_cnt;
    reg        miso_r;

    always @(posedge clk) begin
        miso_r <= spi_miso;
        x_done <= 1'b0;
        if (rst) begin
            x_busy   <= 1'b0;
            spi_sck  <= 1'b0;
            spi_mosi <= 1'b1;
            x_cnt    <= 4'd0;
            x_bit    <= 3'd0;
            x_sh     <= 8'd0;
            x_rx     <= 8'd0;
        end else if (x_go && !x_busy) begin
            x_busy   <= 1'b1;
            x_sh     <= x_tx;
            spi_mosi <= x_tx[7];
            x_bit    <= 3'd7;
            x_cnt    <= 4'd0;
            spi_sck  <= 1'b0;
        end else if (x_busy) begin
            if (x_cnt == SPI_HALF - 1) begin
                x_cnt <= 4'd0;
                if (!spi_sck) begin
                    spi_sck <= 1'b1;                    // subida: la flash lee MOSI
                end else begin
                    spi_sck <= 1'b0;                    // bajada: se toma MISO
                    x_rx    <= {x_rx[6:0], miso_r};
                    if (x_bit == 3'd0) begin
                        x_busy <= 1'b0;
                        x_done <= 1'b1;
                    end else begin
                        x_bit    <= x_bit - 3'd1;
                        x_sh     <= {x_sh[6:0], 1'b0};
                        spi_mosi <= x_sh[6];
                    end
                end
            end else
                x_cnt <= x_cnt + 4'd1;
        end
    end

    // ------------------------------------------------------------------ control
    localparam [2:0] S_IDLE = 3'd0, S_WAIT = 3'd1, S_INIT = 3'd2, S_CMD = 3'd3,
                     S_READ = 3'd4, S_HOLD = 3'd5, S_LAST = 3'd6;

    reg [2:0]  st, ret;
    reg [15:0] dly;
    reg [2:0]  step;
    reg [1:0]  ph;
    reg        inflight, woke;
    reg [24:0] remaining;                       // bytes que faltan
    reg [2:0]  bcnt;                            // bytes en el paquete actual
    reg [23:0] dir_rd;

    // Arranque: {FF FF} {66} {99, espera} {AB, espera}
    reg [7:0] init_byte;
    always @(*) begin
        case (step)
            3'd0, 3'd1: init_byte = 8'hFF;
            3'd2:       init_byte = 8'h66;
            3'd3:       init_byte = 8'h99;
            default:    init_byte = 8'hAB;
        endcase
    end

    // Comando de lectura: 03h y direccion de 24 bits
    reg [7:0] cmd_byte;
    always @(*) begin
        case (step)
            3'd0:    cmd_byte = 8'h03;
            3'd1:    cmd_byte = dir_rd[23:16];
            3'd2:    cmd_byte = dir_rd[15:8];
            default: cmd_byte = dir_rd[7:0];
        endcase
    end

    always @(posedge clk) begin
        x_go <= 1'b0;
        if (rst) begin
            st        <= S_IDLE;
            ret       <= S_IDLE;
            dly       <= 16'd0;
            step      <= 3'd0;
            ph        <= 2'd0;
            inflight  <= 1'b0;
            woke      <= 1'b0;
            busy      <= 1'b0;
            done      <= 1'b0;
            last      <= 1'b0;
            bytes_val <= 2'd0;
            pkt       <= 32'd0;
            remaining <= 25'd0;
            bcnt      <= 3'd0;
            dir_rd    <= 24'd0;
            spi_cs_n  <= 1'b1;
            x_tx      <= 8'hFF;
        end else begin
            case (st)
                S_IDLE: if (wr_lec) begin
                    busy      <= 1'b1;
                    remaining <= {1'b0, buf_fin} - {1'b0, buf_ini} + 25'd1;
                    dir_rd    <= buf_ini;
                    bcnt      <= 3'd0;
                    step      <= 3'd0;
                    ph        <= 2'd0;
                    st        <= woke ? S_CMD : S_INIT;
                end

                S_WAIT: if (dly == 16'd0) st <= ret; else dly <= dly - 16'd1;

                S_INIT: case (ph)
                    2'd0: begin spi_cs_n <= 1'b0; ph <= 2'd1; end
                    2'd1: if (!inflight) begin
                              x_tx <= init_byte; x_go <= 1'b1; inflight <= 1'b1;
                          end else if (x_done) begin
                              inflight <= 1'b0;
                              if (step == 3'd0) step <= 3'd1;           // FF FF en la misma transaccion
                              else begin spi_cs_n <= 1'b1; ph <= 2'd2; end
                          end
                    default: begin
                        ph   <= 2'd0;
                        st   <= S_WAIT;
                        dly  <= (step == 3'd3 || step == 3'd4) ? T_RST[15:0] : 16'd4;
                        if (step == 3'd4) begin
                            step <= 3'd0; woke <= 1'b1; ret <= S_CMD;
                        end else begin
                            step <= step + 3'd1; ret <= S_INIT;
                        end
                    end
                endcase

                S_CMD: case (ph)
                    2'd0: begin spi_cs_n <= 1'b0; ph <= 2'd1; step <= 3'd0; end
                    default: if (!inflight) begin
                                 x_tx <= cmd_byte; x_go <= 1'b1; inflight <= 1'b1;
                             end else if (x_done) begin
                                 inflight <= 1'b0;
                                 if (step == 3'd3) begin st <= S_READ; ph <= 2'd0; end
                                 step <= step + 3'd1;
                             end
                endcase

                S_READ: if (!inflight) begin
                    x_tx <= 8'h00; x_go <= 1'b1; inflight <= 1'b1;
                end else if (x_done) begin
                    inflight  <= 1'b0;
                    pkt       <= (bcnt == 3'd0) ? {24'd0, x_rx} : {pkt[23:0], x_rx};
                    remaining <= remaining - 25'd1;
                    if (remaining == 25'd1) begin               // ultimo byte
                        spi_cs_n  <= 1'b1;
                        last      <= 1'b1;
                        bytes_val <= bcnt[1:0];                 // m - 1
                        st        <= S_LAST;
                    end else if (bcnt == 3'd3) begin            // paquete de 4 bytes
                        done <= 1'b1;
                        bcnt <= 3'd0;
                        st   <= S_HOLD;                         // SCK quieto, CS en 0
                    end else
                        bcnt <= bcnt + 3'd1;
                end

                S_HOLD: if (rd_dato) begin
                    done <= 1'b0;
                    st   <= S_READ;
                end

                S_LAST: if (rd_dlst) begin
                    last <= 1'b0;
                    busy <= 1'b0;
                    st   <= S_IDLE;
                end

                default: st <= S_IDLE;
            endcase
        end
    end

endmodule
