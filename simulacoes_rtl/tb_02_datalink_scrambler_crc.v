// ============================================================================
// Simulacao 02: Data Link Submodulos (sf_scrambler.v, sf_crc16.v, sf_crc8.v)
// Testa:
//   1) Scrambler Galois com 32'h0000_0000 -> gera PRBS != 0 (melhor sinal eletrico)
//   2) Regra de Ouro (ECSS 5.7.6.2): Dado 0x13 (K=0) embaralhado, K29.7 EOP (0xFD)
//      e K27.7 Fill (0xFB) com K=1 pegam BYPASS e saem 100% intactos!
//   3) Descrambler RX restaura 0x13 exato usando o mesmo LFSR!
//   4) CRC-16 (sf_crc16_word + sf_crc16_edf): detecta inversao de 1 unico bit!
//   5) CRC-8 (sf_crc8): calcula e detecta erro de 1 bit em palavra FCT!
// ============================================================================
`timescale 1ns / 1ps

module tb_02_datalink_scrambler_crc;

    // Scrambler TX e Descrambler RX
    reg  [15:0] lfsr_in = 16'h0000;
    reg  [31:0] data_in = 32'hFFFF_FFFF;
    reg  [3:0]  k_in    = 4'b1111;
    reg         scr_en  = 1'b0;

    wire [31:0] tx_prbs;
    wire [31:0] tx_scr_out;
    wire [15:0] tx_lfsr_out;

    wire [31:0] rx_prbs;
    wire [31:0] rx_unscr_out;
    wire [15:0] rx_lfsr_out;

    sf_scrambler u_tx_scr (
        .lfsr_in     (lfsr_in),
        .data_in     (data_in),
        .k_in        (k_in),
        .scramble_en (scr_en),
        .prbs_word   (tx_prbs),
        .data_out    (tx_scr_out),
        .lfsr_out    (tx_lfsr_out)
    );

    sf_scrambler u_rx_unscr (
        .lfsr_in     (lfsr_in),
        .data_in     (tx_scr_out),
        .k_in        (k_in),
        .scramble_en (scr_en),
        .prbs_word   (rx_prbs),
        .data_out    (rx_unscr_out),
        .lfsr_out    (rx_lfsr_out)
    );

    // CRC-16 (SDF + Data Word + EDF)
    reg  [31:0] crc_w1 = 32'h0000_50FC; // SDF
    reg  [31:0] crc_w2 = 32'h4433_2211; // Data Word
    reg  [15:0] edf_hdr = 16'h011C;     // {SEQ=0x01, K28.0=0x1C}
    wire [15:0] c1_out, c2_out, crc16_ok;
    wire [15:0] c2_bad_out, crc16_bad;

    sf_crc16_word u_c1     (.lfsr_in(16'hFFFF), .word_in(crc_w1), .lfsr_out(c1_out));
    sf_crc16_word u_c2     (.lfsr_in(c1_out),   .word_in(crc_w2), .lfsr_out(c2_out));
    sf_crc16_edf  u_cedf   (.lfsr_in(c2_out),   .edf_hdr_in(edf_hdr), .crc_val_out(crc16_ok));

    sf_crc16_word u_c2_bad (.lfsr_in(c1_out),   .word_in(crc_w2 ^ 32'h0001_0000), .lfsr_out(c2_bad_out));
    sf_crc16_edf  u_cedfb  (.lfsr_in(c2_bad_out), .edf_hdr_in(edf_hdr), .crc_val_out(crc16_bad));

    // CRC-8 (FCT)
    reg  [23:0] fct_24b = 24'h0100_7C;
    wire [7:0]  crc8_lfsr_ok, crc8_ok;
    wire [7:0]  crc8_lfsr_bad, crc8_bad;

    sf_crc8 u_c8_ok  (.lfsr_in(8'h00), .data_24b(fct_24b), .lfsr_out(crc8_lfsr_ok), .crc_out(crc8_ok));
    sf_crc8 u_c8_bad (.lfsr_in(8'h00), .data_24b(fct_24b ^ 24'h0000_04), .lfsr_out(crc8_lfsr_bad), .crc_out(crc8_bad));

    integer tests = 0, errors = 0;
    task check(input cond, input [8*76-1:0] msg);
        begin
            tests = tests + 1;
            if (cond) $display("  [PASS] %0s", msg);
            else begin
                errors = errors + 1;
                $display("  [FAIL] %0s", msg);
            end
        end
    endtask

    initial begin
        $dumpfile("waves/02_datalink_scrambler_crc.vcd");
        $dumpvars(0, tb_02_datalink_scrambler_crc);

        $display("=== [02] SIMULACAO RTL: SCRAMBLER GALOIS & CRC-16/CRC-8 ===");

        // 1) Palavra toda 0x0000_0000 -> deve virar PRBS nao-nulo
        #1;
        lfsr_in = 16'hFFFF;
        data_in = 32'h0000_0000;
        k_in    = 4'b0000;
        scr_en  = 1'b1;
        #10;
        check((tx_scr_out == tx_prbs) && (tx_scr_out != 32'h0000_0000) && (rx_unscr_out == 32'h0000_0000),
              "Scrambler misturou 0x0000_0000 e Descrambler restaurou 0x0000_0000");

        // 2) Bypass de K-chars: Byte0=0x13 (K=0), Byte1=EOP(0xFD,K=1), Byte2/3=Fill(0xFB,K=1)
        data_in = 32'hFBFB_FD13;
        k_in    = 4'b1110;
        #10;
        check((tx_scr_out[7:0] != 8'h13) &&
              (tx_scr_out[15:8]  == 8'hFD) &&
              (tx_scr_out[23:16] == 8'hFB) &&
              (tx_scr_out[31:24] == 8'hFB),
              "Bypass K (ECSS 5.7.6.2): Dado 0x13 embaralhado; EOP(FD) e Fill(FB) intactos");

        // 3) Descrambler restaura exatamente 32'hFBFB_FD13
        check(rx_unscr_out == 32'hFBFB_FD13,
              "Descrambler RX restaurou palavra original 32'hFBFB_FD13 intacta");

        // 4) CRC-16: 1 bit flip gera CRC diferente
        #10;
        check((crc16_ok != 16'h0000) && (crc16_ok != crc16_bad),
              "CRC-16 ITU detectou inversao de 1 bit no payload");

        // 5) CRC-8: 1 bit flip em FCT gera CRC diferente
        check(crc8_ok != crc8_bad,
              "CRC-8 detectou inversao de 1 bit em palavra de controle FCT");

        $display("RESULTADO [02_SCRAMBLER_CRC]: %0d/%0d PASSOU (erros=%0d)", tests - errors, tests, errors);
        if (errors != 0) $fatal(1, "Falha em tb_02_datalink_scrambler_crc");
        $finish;
    end
endmodule
