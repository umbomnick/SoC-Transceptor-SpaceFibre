// ============================================================================
// Simulacao 03: Data Link Completo (sf_datalink.v + sf_fifo/scrambler/crc)
// Testa 2 nos sf_datalink (No A <-> No B):
//   1) Subida de link_up + emissao inicial dos 4 creditos FCT (tx_credit == 4)
//   2) Framing + Scrambler + Commit no VCB: pacote de 5 bytes (D0..D4 + EOP)
//      entregue integro no Host B, cnt_rx_frames == 1, credito FCT devolvido!
//   3) Injecao de 1 bit de erro no fio -> CRC-16 falha (cnt_crc_err == 1),
//      VCB faz ROLLBACK (nenhum dado corrompido passa), emite EEP e devolve FCT!
// ============================================================================
`timescale 1ns / 1ps

module tb_03_datalink_framing_vcb_fct;

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg lane_active = 1'b0;

    // Interface palavras 32b A <-> B (com injecao opcional de erro de bit)
    wire [31:0] a_tx_word, b_tx_word;
    wire [3:0]  a_tx_k, b_tx_k;
    wire        a_tx_valid, b_tx_valid;
    reg         inject_bit_err = 1'b0;
    reg         err_injected_once = 1'b0;

    reg [1:0]   word_div = 2'd0;
    wire        word_tick = (word_div == 2'd3);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) word_div <= 2'd0;
        else        word_div <= word_div + 2'd1;
    end

    // Detecta primeira Data Word DENTRO de um Data Frame (apos SDF = 16'h50FC) para corromper 1 bit
    reg in_data_frame_a = 1'b0;
    wire is_sdf_a = a_tx_valid && word_tick && (a_tx_k == 4'b0001) && (a_tx_word[15:0] == 16'h50FC);
    wire is_edf_a = a_tx_valid && word_tick && (a_tx_k == 4'b0001) && (a_tx_word[7:0]  == 8'h1C);
    wire is_data_word_a = a_tx_valid && word_tick && in_data_frame_a && !is_edf_a;
    wire corrupt_now    = inject_bit_err && !err_injected_once && is_data_word_a;
    wire [31:0] a_to_b_word = corrupt_now ? (a_tx_word ^ 32'h0000_0080) : a_tx_word;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            err_injected_once <= 1'b0;
            in_data_frame_a   <= 1'b0;
        end else begin
            if (is_sdf_a)      in_data_frame_a <= 1'b1;
            else if (is_edf_a) in_data_frame_a <= 1'b0;
            if (corrupt_now)   err_injected_once <= 1'b1;
        end
    end

    // Host A TX / B RX
    reg  [7:0] a_h_tx_data = 8'h00;
    reg        a_h_tx_flag = 1'b0;
    reg        a_h_tx_valid = 1'b0;
    wire       a_h_tx_ready;

    wire [7:0] a_h_rx_data, b_h_rx_data;
    wire       a_h_rx_flag, b_h_rx_flag;
    wire       a_h_rx_valid, b_h_rx_valid;

    wire [7:0] caps_a, caps_b;
    wire       link_up_a, link_up_b;
    wire [3:0] cred_a, cred_b;
    wire [7:0] tx_fr_a, rx_fr_a, crc_err_a, seq_err_a, frm_err_a;
    wire [7:0] tx_fr_b, rx_fr_b, crc_err_b, seq_err_b, frm_err_b;

    sf_datalink #(.MAX_FRAME_BYTES(16), .RX_FRAMES(4)) dut_a (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .data_scrambled_en     (1'b1),
        .lane_active           (lane_active),
        .far_end_capabilities  (caps_b),
        .far_end_caps_valid    (lane_active),
        .near_end_capabilities (caps_a),
        .dl_tx_word            (a_tx_word),
        .dl_tx_k_flags         (a_tx_k),
        .dl_tx_valid           (a_tx_valid),
        .dl_tx_ready           (word_tick && lane_active),
        .dl_rx_word            (b_tx_word),
        .dl_rx_k_flags         (b_tx_k),
        .dl_rx_valid           (b_tx_valid && word_tick && lane_active),
        .dl_rx_err             (1'b0),
        .tx_data               (a_h_tx_data),
        .tx_flag               (a_h_tx_flag),
        .tx_valid              (a_h_tx_valid),
        .tx_ready              (a_h_tx_ready),
        .rx_data               (a_h_rx_data),
        .rx_flag               (a_h_rx_flag),
        .rx_valid              (a_h_rx_valid),
        .rx_ready              (1'b1),
        .link_up               (link_up_a),
        .tx_credit             (cred_a),
        .cnt_tx_frames         (tx_fr_a),
        .cnt_rx_frames         (rx_fr_a),
        .cnt_crc_err           (crc_err_a),
        .cnt_seq_err           (seq_err_a),
        .cnt_frame_err         (frm_err_a)
    );

    sf_datalink #(.MAX_FRAME_BYTES(16), .RX_FRAMES(4)) dut_b (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .data_scrambled_en     (1'b1),
        .lane_active           (lane_active),
        .far_end_capabilities  (caps_a),
        .far_end_caps_valid    (lane_active),
        .near_end_capabilities (caps_b),
        .dl_tx_word            (b_tx_word),
        .dl_tx_k_flags         (b_tx_k),
        .dl_tx_valid           (b_tx_valid),
        .dl_tx_ready           (word_tick && lane_active),
        .dl_rx_word            (a_to_b_word),
        .dl_rx_k_flags         (a_tx_k),
        .dl_rx_valid           (a_tx_valid && word_tick && lane_active),
        .dl_rx_err             (1'b0),
        .tx_data               (8'h00),
        .tx_flag               (1'b0),
        .tx_valid              (1'b0),
        .tx_ready              (),
        .rx_data               (b_h_rx_data),
        .rx_flag               (b_h_rx_flag),
        .rx_valid              (b_h_rx_valid),
        .rx_ready              (1'b1),
        .link_up               (link_up_b),
        .tx_credit             (cred_b),
        .cnt_tx_frames         (tx_fr_b),
        .cnt_rx_frames         (rx_fr_b),
        .cnt_crc_err           (crc_err_b),
        .cnt_seq_err           (seq_err_b),
        .cnt_frame_err         (frm_err_b)
    );

    always #4 clk = ~clk;

    reg [7:0] rx_buf [0:31];
    reg       rx_flg [0:31];
    integer   rx_cnt = 0;

    always @(posedge clk) begin
        if (rst_n && b_h_rx_valid) begin
            rx_buf[rx_cnt] <= b_h_rx_data;
            rx_flg[rx_cnt] <= b_h_rx_flag;
            rx_cnt <= rx_cnt + 1;
        end
    end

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

    task send_byte_a(input [7:0] d, input f);
        begin
            @(negedge clk);
            a_h_tx_data  = d;
            a_h_tx_flag  = f;
            a_h_tx_valid = 1'b1;
            @(posedge clk);
            while (!a_h_tx_ready) @(posedge clk);
            @(negedge clk);
            a_h_tx_valid = 1'b0;
        end
    endtask

    integer w;
    initial begin
        $dumpfile("waves/03_datalink_framing_vcb_fct.vcd");
        $dumpvars(0, tb_03_datalink_framing_vcb_fct);

        $display("=== [03] SIMULACAO RTL: DATA LINK (FRAMING, VCB, CRC-16 & FCT) ===");
        #20; rst_n = 1'b1;
        repeat (4) @(posedge clk);
        lane_active = 1'b1;

        // 1) Aguarda troca inicial de 4 creditos FCT
        w = 0;
        while ((w < 200) && (cred_a < 4'd4)) begin @(posedge clk); w = w + 1; end
        check(link_up_a && link_up_b && (cred_a == 4'd4),
              "Link Up + 4 creditos FCT iniciais recebidos em tx_credit");

        // 2) Envia pacote integro de 5 bytes + EOP (testa Framing + Fill + Scrambler + Commit VCB)
        rx_cnt = 0;
        send_byte_a(8'h11, 1'b0);
        send_byte_a(8'h22, 1'b0);
        send_byte_a(8'h33, 1'b0);
        send_byte_a(8'h44, 1'b0);
        send_byte_a(8'h55, 1'b0);
        send_byte_a(8'h00, 1'b1); // EOP

        repeat (140) @(posedge clk);
        check((rx_cnt == 6) && (rx_buf[0] == 8'h11) && (rx_buf[4] == 8'h55) &&
              (rx_flg[5] == 1'b1) && (rx_buf[5] == 8'h00) && (rx_fr_b >= 8'd1),
              "Quadro integro: Framing + CRC-16 OK + VCB COMMIT entregou 5 bytes + EOP");
        check(cred_a == 4'd4,
              "Credito FCT devolvido apos leitura do VCB (tx_credit == 4)");

        // 3) Injeta 1 bit flip no cabo durante Quadro #2 -> CRC-16 falha + ROLLBACK + FCT volta!
        rx_cnt = 0;
        inject_bit_err = 1'b1;
        err_injected_once = 1'b0;
        send_byte_a(8'hA1, 1'b0);
        send_byte_a(8'hA2, 1'b0);
        send_byte_a(8'hA3, 1'b0);
        send_byte_a(8'hA4, 1'b0);
        send_byte_a(8'h00, 1'b1); // EOP

        repeat (160) @(posedge clk);
        inject_bit_err = 1'b0;
        check((crc_err_b == 8'd1) && err_injected_once,
              "Bit corrompido detectado pelo CRC-16 (cnt_crc_err=1) e quadro rejeitado");
        check((rx_cnt == 0) || ((rx_cnt == 1) && rx_flg[0] && (rx_buf[0] == 8'h01)),
              "VCB Rollback garantiu zero dados corrompidos no Host B");
        check(cred_a == 4'd4,
              "Zero Credit Leak: credito FCT devolvido mesmo apos erro de CRC-16");

        $display("RESULTADO [03_DATALINK_VCB_FCT]: %0d/%0d PASSOU (erros=%0d)", tests - errors, tests, errors);
        if (errors != 0) $fatal(1, "Falha em tb_03_datalink_framing_vcb_fct");
        $finish;
    end
endmodule
