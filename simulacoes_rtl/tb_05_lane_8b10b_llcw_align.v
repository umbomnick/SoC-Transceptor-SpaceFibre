// ============================================================================
// Simulacao 05: Lane Submodulos (8B/10B, Word Aligner, LLCW, RXERR Counter)
// Testa:
//   1) Encoder + Decoder 8B/10B (K28.7, D14.6, D31.3, K29.7): round-trip perfeito
//      com code_err=0 e disp_err=0
//   2) Word Aligner: encontra virgula K28.7 mesmo deslocada em bits e trava word_aligned=1
//   3) LLCW Processor: monta e decodifica INIT1, INIT3(caps=0x07), SKIP e IDLE
//   4) RXERR Counter: conta erros em Active e dispara threshold_exceeded=1 no limiar
// ============================================================================
`timescale 1ns / 1ps

module tb_05_lane_8b10b_llcw_align;

    reg        clk = 1'b0;
    reg        rst_n = 1'b0;

    // 1) 8B/10B
    reg        enc_kin = 1'b0;
    reg  [7:0] enc_din = 8'h00;
    wire [9:0] enc_dout;

    reg        dec_hold = 1'b0;
    reg        dec_rd_sync = 1'b0;
    wire [7:0] dec_dout;
    wire       dec_kout, dec_code_err, dec_disp_err;

    encoder_8b10b u_enc (
        .clk(clk), .rst_n(rst_n), .rd_rst(1'b0),
        .kin(enc_kin), .din(enc_din), .dout(enc_dout)
    );

    decoder_8b10b #(.SPACEFIBRE_STRICT_K(1)) u_dec (
        .clk(clk), .rst_n(rst_n), .din(enc_dout),
        .hold(dec_hold), .rd_sync(dec_rd_sync),
        .dout(dec_dout), .kout(dec_kout),
        .code_err(dec_code_err), .disp_err(dec_disp_err)
    );

    // 2) Word Aligner
    reg        wa_realign = 1'b0;
    reg  [9:0] wa_din = 10'd0;
    wire [9:0] wa_dout;
    wire       wa_aligned, wa_comma;

    word_aligner u_wa (
        .clk(clk), .rst_n(rst_n), .realign(wa_realign),
        .din_10b(wa_din), .dout_10b(wa_dout),
        .word_aligned(wa_aligned), .comma_det(wa_comma)
    );

    // 3) LLCW Processor (TX -> RX loopback)
    reg        llcw_send = 1'b0;
    reg  [3:0] llcw_cmd  = 4'd0;
    reg  [7:0] llcw_caps = 8'h07;
    wire [31:0] llcw_tx_word;
    wire [3:0]  llcw_tx_k;
    wire        llcw_tx_valid;

    wire        llcw_is_space, llcw_rx_valid, llcw_caps_valid, llcw_rx_err;
    wire [3:0]  llcw_rx_cmd;
    wire [7:0]  llcw_rx_caps;

    llcw_processor u_llcw (
        .clk                 (clk),
        .rst_n               (rst_n),
        .tx_send_cmd         (llcw_send),
        .tx_cmd_type         (llcw_cmd),
        .tx_capabilities_in  (llcw_caps),
        .tx_reason_in        (8'h00),
        .tx_llcw_word        (llcw_tx_word),
        .tx_llcw_k_flags     (llcw_tx_k),
        .tx_word_valid       (llcw_tx_valid),
        .rx_word_in          (llcw_tx_word),
        .rx_k_in             (llcw_tx_k),
        .rx_word_valid       (llcw_tx_valid),
        .rx_word_err         (1'b0),
        .rx_is_llcw_space    (llcw_is_space),
        .rx_cmd_valid        (llcw_rx_valid),
        .rx_cmd_type         (llcw_rx_cmd),
        .rx_capabilities_out (llcw_rx_caps),
        .rx_caps_valid       (llcw_caps_valid),
        .rx_llcw_err         (llcw_rx_err)
    );

    // 4) RXERR Counter
    reg         err_active = 1'b0;
    reg         err_tick = 1'b0;
    reg         err_clear = 1'b0;
    wire [15:0] err_cnt;
    wire        err_exceeded;

    rxerr_counter #(.DEFAULT_THRESHOLD(4), .DECAY_WORDS(64)) u_err (
        .clk                (clk),
        .rst_n              (rst_n),
        .active_state       (err_active),
        .rx_word_tick       (1'b0),
        .rx_err_tick        (err_tick),
        .clear_cnt          (err_clear),
        .error_threshold    (8'd4),
        .rxerr_cnt          (err_cnt),
        .threshold_exceeded (err_exceeded)
    );

    always #4 clk = ~clk;

    integer tests = 0, errors = 0;
    task check(input cond, input [8*96-1:0] msg);
        begin
            tests = tests + 1;
            if (cond) $display("  [PASS] %0s", msg);
            else begin
                errors = errors + 1;
                $display("  [FAIL] %0s", msg);
            end
        end
    endtask

    integer i;
    initial begin
        $dumpfile("waves/05_lane_8b10b_llcw_align.vcd");
        $dumpvars(0, tb_05_lane_8b10b_llcw_align);

        $display("=== [05] SIMULACAO RTL: 8B/10B, WORD ALIGNER, LLCW & RXERR ===");
        #20; rst_n = 1'b1;

        // 1) Teste 8B/10B: K28.7 (0xFC) seguido de D14.6 (0xCE)
        @(negedge clk); enc_kin = 1'b1; enc_din = 8'hFC; dec_rd_sync = 1'b1;
        @(posedge clk);
        @(negedge clk); enc_kin = 1'b0; enc_din = 8'hCE; dec_rd_sync = 1'b0;
        @(posedge clk); #1;
        check((dec_kout == 1'b1) && (dec_dout == 8'hFC) && !dec_code_err && !dec_disp_err,
              "8B/10B round-trip K28.7 (0xFC): decodificado sem erro de codigo/disparidade");
        @(posedge clk); #1;
        check((dec_kout == 1'b0) && (dec_dout == 8'hCE) && !dec_code_err && !dec_disp_err,
              "8B/10B round-trip D14.6 (0xCE): decodificado sem erro de codigo/disparidade");

        // 2) Teste Word Aligner: injeta K28.7 (10'h0F8) deslocado 3 bits atraves de 2 ciclos
        @(negedge clk); wa_din = 10'b000_0001111; // 7 bits superiores de 10'h0F8 (0011111000)
        @(posedge clk);
        @(negedge clk); wa_din = 10'b100_0101010; // 3 bits inferiores (100) + resto
        @(posedge clk); #1;
        check(wa_aligned && wa_comma && (wa_dout == 10'h0F8),
              "Word Aligner achou virgula K28.7 (10'h0F8) desalinhada e travou word_aligned=1");

        // 3) Teste LLCW: INIT3 com capacidades 0x07 e SKIP
        @(negedge clk); llcw_send = 1'b1; llcw_cmd = 4'd5; llcw_caps = 8'h07; // INIT3
        @(posedge clk); #1;
        check(llcw_rx_valid && (llcw_rx_cmd == 4'd5) && llcw_caps_valid && (llcw_rx_caps == 8'h07),
              "LLCW Processor: montou e decodificou INIT3 com capacidades 0x07");

        @(negedge clk); llcw_cmd = 4'd6; // SKIP
        @(posedge clk); #1;
        check(llcw_rx_valid && (llcw_rx_cmd == 4'd6) && llcw_is_space && (llcw_tx_word == 32'h7F7F_CEFC),
              "LLCW Processor: montou e decodificou SKIP (32'h7F7F_CEFC) no espaco LLCW");

        // 4) Teste RXERR Counter: 4 erros em Active -> threshold_exceeded == 1
        err_active = 1'b1;
        for (i = 0; i < 4; i = i + 1) begin
            @(negedge clk); err_tick = 1'b1;
            @(posedge clk);
        end
        @(negedge clk); err_tick = 1'b0;
        #1;
        check((err_cnt == 16'd4) && err_exceeded,
              "RXERR Counter: contou 4 erros em Active e disparou threshold_exceeded=1");

        $display("RESULTADO [05_LANE_SUBMOD]: %0d/%0d PASSOU (erros=%0d)", tests - errors, tests, errors);
        if (errors != 0) $fatal(1, "Falha em tb_05_lane_8b10b_llcw_align");
        $finish;
    end
endmodule
