// =============================================================================
// ecp5_cells_post_syn.v: celdas del ECP5 para la simulacion post-sintesis
// -----------------------------------------------------------------------------
// Toma los modelos de LUT4, PFUMX, L6MUX21, TRELLIS_FF y CCU2C de Yosys
// (common_sim.vh y ccu2c_sim.vh de ../lattice_sim, copiados del curso; el
// Makefile compila con -I ./lattice_sim) y agrega un modelo de
// comportamiento de DP16KD, que en Yosys es solo una caja negra.
//
// El modelo cubre lo que usa la FIFO de perip_i2s: los dos puertos con el
// mismo ancho (1, 2, 4, 9 o 18 bits), CSDECODE, CE, WE, OCE, RST, REGMODE
// NOREG/OUTREG y WRITEMODE NORMAL/WRITETHROUGH/READBEFOREWRITE. Una lectura y
// una escritura en el mismo flanco y la misma direccion por puertos distintos
// devuelven el dato viejo (en el silicio no esta definido; la FIFO lo evita).
// Referencia: Lattice TN1264, ECP5 and ECP5-5G Memory Usage Guide.
// =============================================================================
`include "common_sim.vh"
`include "ccu2c_sim.vh"

module DP16KD (
    input DIA17, DIA16, DIA15, DIA14, DIA13, DIA12, DIA11, DIA10, DIA9, DIA8,
          DIA7, DIA6, DIA5, DIA4, DIA3, DIA2, DIA1, DIA0,
    input ADA13, ADA12, ADA11, ADA10, ADA9, ADA8, ADA7, ADA6, ADA5, ADA4,
          ADA3, ADA2, ADA1, ADA0,
    input CEA, OCEA, CLKA, WEA, RSTA,
    input CSA2, CSA1, CSA0,
    output DOA17, DOA16, DOA15, DOA14, DOA13, DOA12, DOA11, DOA10, DOA9, DOA8,
           DOA7, DOA6, DOA5, DOA4, DOA3, DOA2, DOA1, DOA0,
    input DIB17, DIB16, DIB15, DIB14, DIB13, DIB12, DIB11, DIB10, DIB9, DIB8,
          DIB7, DIB6, DIB5, DIB4, DIB3, DIB2, DIB1, DIB0,
    input ADB13, ADB12, ADB11, ADB10, ADB9, ADB8, ADB7, ADB6, ADB5, ADB4,
          ADB3, ADB2, ADB1, ADB0,
    input CEB, OCEB, CLKB, WEB, RSTB,
    input CSB2, CSB1, CSB0,
    output DOB17, DOB16, DOB15, DOB14, DOB13, DOB12, DOB11, DOB10, DOB9, DOB8,
           DOB7, DOB6, DOB5, DOB4, DOB3, DOB2, DOB1, DOB0
);
    parameter DATA_WIDTH_A = 18;
    parameter DATA_WIDTH_B = 18;
    parameter REGMODE_A = "NOREG";
    parameter REGMODE_B = "NOREG";
    parameter RESETMODE = "SYNC";
    parameter ASYNC_RESET_RELEASE = "SYNC";
    parameter CSDECODE_A = "0b000";
    parameter CSDECODE_B = "0b000";
    parameter WRITEMODE_A = "NORMAL";
    parameter WRITEMODE_B = "NORMAL";
    parameter GSR = "ENABLED";
    parameter CLKAMUX = "CLKA";
    parameter CLKBMUX = "CLKB";
    // Contenido inicial: se aceptan y no se usan (la FIFO no tiene valor inicial)
    parameter INITVAL_00 = 320'h0;
    parameter INITVAL_01 = 320'h0;
    parameter INITVAL_02 = 320'h0;
    parameter INITVAL_03 = 320'h0;
    parameter INITVAL_04 = 320'h0;
    parameter INITVAL_05 = 320'h0;
    parameter INITVAL_06 = 320'h0;
    parameter INITVAL_07 = 320'h0;
    parameter INITVAL_08 = 320'h0;
    parameter INITVAL_09 = 320'h0;
    parameter INITVAL_0A = 320'h0;
    parameter INITVAL_0B = 320'h0;
    parameter INITVAL_0C = 320'h0;
    parameter INITVAL_0D = 320'h0;
    parameter INITVAL_0E = 320'h0;
    parameter INITVAL_0F = 320'h0;
    parameter INITVAL_10 = 320'h0;
    parameter INITVAL_11 = 320'h0;
    parameter INITVAL_12 = 320'h0;
    parameter INITVAL_13 = 320'h0;
    parameter INITVAL_14 = 320'h0;
    parameter INITVAL_15 = 320'h0;
    parameter INITVAL_16 = 320'h0;
    parameter INITVAL_17 = 320'h0;
    parameter INITVAL_18 = 320'h0;
    parameter INITVAL_19 = 320'h0;
    parameter INITVAL_1A = 320'h0;
    parameter INITVAL_1B = 320'h0;
    parameter INITVAL_1C = 320'h0;
    parameter INITVAL_1D = 320'h0;
    parameter INITVAL_1E = 320'h0;
    parameter INITVAL_1F = 320'h0;
    parameter INITVAL_20 = 320'h0;
    parameter INITVAL_21 = 320'h0;
    parameter INITVAL_22 = 320'h0;
    parameter INITVAL_23 = 320'h0;
    parameter INITVAL_24 = 320'h0;
    parameter INITVAL_25 = 320'h0;
    parameter INITVAL_26 = 320'h0;
    parameter INITVAL_27 = 320'h0;
    parameter INITVAL_28 = 320'h0;
    parameter INITVAL_29 = 320'h0;
    parameter INITVAL_2A = 320'h0;
    parameter INITVAL_2B = 320'h0;
    parameter INITVAL_2C = 320'h0;
    parameter INITVAL_2D = 320'h0;
    parameter INITVAL_2E = 320'h0;
    parameter INITVAL_2F = 320'h0;
    parameter INITVAL_30 = 320'h0;
    parameter INITVAL_31 = 320'h0;
    parameter INITVAL_32 = 320'h0;
    parameter INITVAL_33 = 320'h0;
    parameter INITVAL_34 = 320'h0;
    parameter INITVAL_35 = 320'h0;
    parameter INITVAL_36 = 320'h0;
    parameter INITVAL_37 = 320'h0;
    parameter INITVAL_38 = 320'h0;
    parameter INITVAL_39 = 320'h0;
    parameter INITVAL_3A = 320'h0;
    parameter INITVAL_3B = 320'h0;
    parameter INITVAL_3C = 320'h0;
    parameter INITVAL_3D = 320'h0;
    parameter INITVAL_3E = 320'h0;
    parameter INITVAL_3F = 320'h0;

    // "0bXYZ" -> {X, Y, Z} = {CS2, CS1, CS0} que selecciona el bloque
    function [2:0] csdec;
        input [8*5-1:0] s;
        csdec = {s[23:16] == "1", s[15:8] == "1", s[7:0] == "1"};
    endfunction

    wire [13:0] ada = {ADA13, ADA12, ADA11, ADA10, ADA9, ADA8, ADA7, ADA6, ADA5, ADA4, ADA3, ADA2, ADA1, ADA0};
    wire [13:0] adb = {ADB13, ADB12, ADB11, ADB10, ADB9, ADB8, ADB7, ADB6, ADB5, ADB4, ADB3, ADB2, ADB1, ADB0};
    wire [17:0] dia = {DIA17, DIA16, DIA15, DIA14, DIA13, DIA12, DIA11, DIA10, DIA9, DIA8, DIA7, DIA6, DIA5, DIA4, DIA3, DIA2, DIA1, DIA0};
    wire [17:0] dib = {DIB17, DIB16, DIB15, DIB14, DIB13, DIB12, DIB11, DIB10, DIB9, DIB8, DIB7, DIB6, DIB5, DIB4, DIB3, DIB2, DIB1, DIB0};

    // Memoria fisica: 2048 x 9 bits (16 kbit de datos + 2 kbit de paridad)
    reg [8:0]  mem [0:2047];
    reg [17:0] lat_a = 18'd0, lat_b = 18'd0, reg_a = 18'd0, reg_b = 18'd0;

    wire sel_a = ({CSA2, CSA1, CSA0} == csdec(CSDECODE_A));
    wire sel_b = ({CSB2, CSB1, CSB0} == csdec(CSDECODE_B));

    initial begin
        if (DATA_WIDTH_A != DATA_WIDTH_B ||
            !(DATA_WIDTH_A == 1 || DATA_WIDTH_A == 2 || DATA_WIDTH_A == 4 ||
              DATA_WIDTH_A == 9 || DATA_WIDTH_A == 18)) begin
            $display("DP16KD (modelo): anchos %0d/%0d no soportados", DATA_WIDTH_A, DATA_WIDTH_B);
            $finish;
        end
    end

    // Lectura de una palabra de W bits en la direccion ad (formato de TN1264)
    function [17:0] rd_word;
        input [13:0] ad;
        input integer w;
        reg [8:0] m;
        begin
            rd_word = 18'd0;
            case (w)
                1:  begin m = mem[ad[13:3]]; rd_word[0]   = m[ad[2:0]]; end
                2:  begin m = mem[ad[13:3]]; rd_word[1:0] = m >> (2*ad[2:1]); end
                4:  begin m = mem[ad[13:3]]; rd_word[3:0] = ad[2] ? m[7:4] : m[3:0]; end
                9:  rd_word[8:0]  = mem[ad[13:3]];
                18: rd_word[17:0] = {mem[{ad[13:4], 1'b1}], mem[{ad[13:4], 1'b0}]};
            endcase
        end
    endfunction

    task wr_word;
        input [13:0] ad;
        input [17:0] d;
        input integer w;
        begin
            case (w)
                1:  mem[ad[13:3]][ad[2:0]] = d[0];
                2:  begin mem[ad[13:3]][2*ad[2:1]] = d[0]; mem[ad[13:3]][2*ad[2:1]+1] = d[1]; end
                4:  if (ad[2]) mem[ad[13:3]][7:4] = d[3:0]; else mem[ad[13:3]][3:0] = d[3:0];
                9:  mem[ad[13:3]] = d[8:0];
                18: begin                                   // AD1:AD0 = escritura por byte
                        if (ad[0]) mem[{ad[13:4], 1'b0}] = d[8:0];
                        if (ad[1]) mem[{ad[13:4], 1'b1}] = d[17:9];
                    end
            endcase
        end
    endtask

    // Las lecturas de los dos puertos se toman antes de cualquier escritura del
    // mismo flanco: en el mismo time step se leen primero (always con #0 abajo).
    reg [17:0] old_a, old_b;
    always @(posedge CLKA) old_a = rd_word(ada, DATA_WIDTH_A);
    always @(posedge CLKB) old_b = rd_word(adb, DATA_WIDTH_B);

    always @(posedge CLKA) begin
        #0;
        if (RSTA) lat_a <= 18'd0;
        else if (CEA && sel_a) begin
            if (WEA) begin
                wr_word(ada, dia, DATA_WIDTH_A);
                if (WRITEMODE_A == "WRITETHROUGH")         lat_a <= dia;
                else if (WRITEMODE_A == "READBEFOREWRITE") lat_a <= old_a;
            end else
                lat_a <= old_a;
        end
        if (RSTA) reg_a <= 18'd0; else if (OCEA) reg_a <= lat_a;
    end

    always @(posedge CLKB) begin
        #0;
        if (RSTB) lat_b <= 18'd0;
        else if (CEB && sel_b) begin
            if (WEB) begin
                wr_word(adb, dib, DATA_WIDTH_B);
                if (WRITEMODE_B == "WRITETHROUGH")         lat_b <= dib;
                else if (WRITEMODE_B == "READBEFOREWRITE") lat_b <= old_b;
            end else
                lat_b <= old_b;
        end
        if (RSTB) reg_b <= 18'd0; else if (OCEB) reg_b <= lat_b;
    end

    wire [17:0] doa = (REGMODE_A == "OUTREG") ? reg_a : lat_a;
    wire [17:0] dob = (REGMODE_B == "OUTREG") ? reg_b : lat_b;
    assign {DOA17, DOA16, DOA15, DOA14, DOA13, DOA12, DOA11, DOA10, DOA9, DOA8,
            DOA7, DOA6, DOA5, DOA4, DOA3, DOA2, DOA1, DOA0} = doa;
    assign {DOB17, DOB16, DOB15, DOB14, DOB13, DOB12, DOB11, DOB10, DOB9, DOB8,
            DOB7, DOB6, DOB5, DOB4, DOB3, DOB2, DOB1, DOB0} = dob;
endmodule
