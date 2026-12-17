// ============================================================================
// Projeto: SoC Transceptor SpaceFibre
// Arquivo: rtl/lane/spacefibre_lane_top.v
// Padrao : ECSS-E-ST-50-11C (Clausula 5.5)
// Funcao : Top-Level da Lane Layer estritamente conforme fronteira ECSS:
//          - LISM de 10 estados (fsm_layer) com pll_lock externo sincronizado
//          - Front-end RX no dominio rx_clk (CDR/SerDes): Word Aligner +
//            Decoder 8B/10B (Tabela 5-11 + K0.0) + Sincronizador de 32 bits
//          - Elastic Buffer Dual-Clock Assincrono (CDC Gray rx_clk -> clk)
//            com insercao/remocao atomica de SKIP (a cada SKIP_PERIOD palavras)
//          - Processador LLCW (Tabela 5-3) e filtro de IDLE/SKIP
//          - Inversao automatica de polaridade RX (iINIT1 / iINIT2)
//          Nota: Scrambling e Framing pertencem exclusivamente a Data Link Layer.
// ============================================================================
`timescale 1ns / 1ps

module spacefibre_lane_top #(
    parameter DEFAULT_ERR_THRESHOLD = 8,
    parameter TIMER_CLEAR_LIMIT     = 250,   // >= 2.0 us @ 125 MHz (2.5 us @ 100 MHz, ECSS 5.5.2.3b.1)
    parameter HANDSHAKE_WORDS       = 1023,
    parameter INIT_TIMEOUT_WORDS    = 5000,
    parameter ABORT_WORDS           = 32,
    parameter SKIP_PERIOD           = 5000,
    parameter INTERNAL_POLARITY_INV = 1
)(
    input  wire        clk,                  // Clock local / TX (100 ou 125 MHz)
    input  wire        rx_clk,               // Clock recuperado RX (CDR/HSSL; ligar a clk em modo sincrono)
    input  wire        rst_n,

    // 1. Interface Inferior (PHY SerDes - 1 simbolo de 10b por ciclo)
    output wire        line_driver_en,
    output wire        line_rx_en,
    output wire        cdr_en,
    output wire        invert_rx_polarity,
    input  wire        pll_lock,             // Travamento do PLL/CDR da PHY (sincronizado 2-FF)
    input  wire        loss_of_signal,
    output wire [9:0]  tx_10b_symbol,
    input  wire [9:0]  rx_10b_symbol,

    // 2. Interface Superior (Data Link Layer - palavras de 32 bits, dominio clk)
    input  wire [31:0] dl_tx_word,
    input  wire [3:0]  dl_tx_k_flags,
    input  wire        dl_tx_valid,
    output wire        dl_tx_ready,
    output reg  [31:0] dl_rx_word,
    output reg  [3:0]  dl_rx_k_flags,
    output reg         dl_rx_valid,
    output reg         dl_rx_err,
    output wire        lane_active,
    input  wire [7:0]  near_end_capabilities,
    output wire [7:0]  far_end_capabilities,
    output wire        far_end_caps_valid,

    // 3. Interface de Gestao (MIB - dominio clk)
    input  wire        lane_start,
    input  wire        auto_start,
    input  wire        lane_reset,
    input  wire        parallel_loopback_en,
    input  wire [7:0]  error_threshold,
    output wire [2:0]  lane_state,
    output wire [15:0] rxerr_count,
    output wire        rx_polarity_status
);

    // ------------------------------------------------------------------------
    // Sincronizadores de Reset (dominio clk e dominio rx_clk)
    // ------------------------------------------------------------------------
    reg [1:0] rst_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) rst_sync <= 2'b00;
        else        rst_sync <= {rst_sync[0], 1'b1};
    end
    wire rst_int_n = rst_sync[1];

    reg [1:0] rst_rx_sync;
    always @(posedge rx_clk or negedge rst_n) begin
        if (!rst_n) rst_rx_sync <= 2'b00;
        else        rst_rx_sync <= {rst_rx_sync[0], 1'b1};
    end
    wire rst_rx_n = rst_rx_sync[1];

    // Sincronizadores 2-FF de entradas da PHY para o dominio clk
    reg [1:0] pll_lock_sync;
    reg [1:0] los_sync;
    always @(posedge clk or negedge rst_int_n) begin
        if (!rst_int_n) begin
            pll_lock_sync <= 2'b00;
            los_sync      <= 2'b11;
        end else begin
            pll_lock_sync <= {pll_lock_sync[0], pll_lock};
            los_sync      <= {los_sync[0], loss_of_signal};
        end
    end
    wire pll_lock_int = pll_lock_sync[1];
    wire los_int      = los_sync[1];

    // Registrador de retencao para o comando LaneStart (compativel com pulso ou nivel)
    reg lane_enabled_reg;
    always @(posedge clk or negedge rst_int_n) begin
        if (!rst_int_n)       lane_enabled_reg <= 1'b0;
        else if (lane_reset)  lane_enabled_reg <= 1'b0;
        else if (lane_start)  lane_enabled_reg <= 1'b1;
    end

    // ------------------------------------------------------------------------
    // Cruzamento de Controles CDC: clk -> rx_clk (cdr_en, invert_rx_pol, pol_flip)
    // ------------------------------------------------------------------------
    wire [9:0] tx_10b_int;
    assign tx_10b_symbol = tx_10b_int;

    wire       inv_pol_int;
    wire       pol_flip_pulse;
    wire [3:0] lism_state_ecss;

    assign invert_rx_polarity = inv_pol_int;
    assign rx_polarity_status = inv_pol_int;

    reg pol_flip_tog;
    always @(posedge clk or negedge rst_int_n) begin
        if (!rst_int_n)          pol_flip_tog <= 1'b0;
        else if (pol_flip_pulse) pol_flip_tog <= ~pol_flip_tog;
    end

    reg [1:0] cdr_en_rx_sync;
    reg [1:0] inv_pol_rx_sync;
    reg [2:0] pol_flip_rx_sync;
    always @(posedge rx_clk or negedge rst_rx_n) begin
        if (!rst_rx_n) begin
            cdr_en_rx_sync   <= 2'b00;
            inv_pol_rx_sync  <= 2'b00;
            pol_flip_rx_sync <= 3'b000;
        end else begin
            cdr_en_rx_sync   <= {cdr_en_rx_sync[0], cdr_en};
            inv_pol_rx_sync  <= {inv_pol_rx_sync[0], inv_pol_int};
            pol_flip_rx_sync <= {pol_flip_rx_sync[1:0], pol_flip_tog};
        end
    end

    wire cdr_en_rx         = cdr_en_rx_sync[1];
    wire inv_pol_rx        = inv_pol_rx_sync[1];
    wire pol_flip_rx_pulse = pol_flip_rx_sync[2] ^ pol_flip_rx_sync[1];

    // Loopback paralelo interno (ECSS 5.5.5c) e inversao digital de polaridade RX
    wire [9:0] phy_rx_raw    = parallel_loopback_en ? tx_10b_int : rx_10b_symbol;
    wire [9:0] phy_rx_symbol = (INTERNAL_POLARITY_INV && inv_pol_rx) ? ~phy_rx_raw : phy_rx_raw;

    // ------------------------------------------------------------------------
    // Front-End RX (Dominio rx_clk): Word Aligner -> Decoder 8B/10B -> Word Sync
    // ------------------------------------------------------------------------
    wire [9:0] aligned_rx_10b;
    wire       word_aligned;
    wire       comma_det;
    wire       realign_req_sync;

    wire rx_path_inactive_rx = !cdr_en_rx || pol_flip_rx_pulse;
    wire realign_trigger     = rx_path_inactive_rx || realign_req_sync;

    word_aligner word_aligner_inst (
        .clk          (rx_clk),
        .rst_n        (rst_rx_n),
        .realign      (realign_trigger),
        .din_10b      (phy_rx_symbol),
        .dout_10b     (aligned_rx_10b),
        .word_aligned (word_aligned),
        .comma_det    (comma_det)
    );

    reg dec_in_valid;
    reg rx_rd_synced;
    always @(posedge rx_clk or negedge rst_rx_n) begin
        if (!rst_rx_n) begin
            dec_in_valid <= 1'b0;
            rx_rd_synced <= 1'b0;
        end else if (!word_aligned || rx_path_inactive_rx) begin
            dec_in_valid <= 1'b0;
            rx_rd_synced <= 1'b0;
        end else begin
            dec_in_valid <= 1'b1;
            if (dec_in_valid) rx_rd_synced <= 1'b1;
        end
    end

    wire [7:0] dec_rx_byte;
    wire       dec_rx_k;
    wire       dec_code_err;
    wire       dec_disp_err;

    decoder_8b10b #(
        .SPACEFIBRE_STRICT_K(1)
    ) decoder_inst (
        .clk      (rx_clk),
        .rst_n    (rst_rx_n),
        .din      (aligned_rx_10b),
        .hold     (!word_aligned),
        .rd_sync  (!rx_rd_synced),
        .dout     (dec_rx_byte),
        .kout     (dec_rx_k),
        .code_err (dec_code_err),
        .disp_err (dec_disp_err)
    );

    wire        ws_sync_ready;
    wire        ws_word_valid;
    wire [31:0] ws_word;
    wire [3:0]  ws_k;
    wire        ws_err;

    rx_word_sync u_rx_word_sync (
        .clk          (rx_clk),
        .rst_n        (rst_rx_n),
        .sync_reset   (!word_aligned || rx_path_inactive_rx),
        .sym_valid    (dec_in_valid),
        .sym_byte     (dec_rx_byte),
        .sym_k        (dec_rx_k),
        .sym_err      (dec_code_err | dec_disp_err),
        .sync_ready   (ws_sync_ready),
        .realign_req  (realign_req_sync),
        .word_valid   (ws_word_valid),
        .word_out     (ws_word),
        .word_k_out   (ws_k),
        .word_err_out (ws_err)
    );

    // Sincronizadores 2-FF de status RX: rx_clk -> clk
    reg [1:0] word_aligned_sys_sync;
    reg [1:0] ws_sync_ready_sys_sync;
    always @(posedge clk or negedge rst_int_n) begin
        if (!rst_int_n) begin
            word_aligned_sys_sync  <= 2'b00;
            ws_sync_ready_sys_sync <= 2'b00;
        end else begin
            word_aligned_sys_sync  <= {word_aligned_sys_sync[0], word_aligned};
            ws_sync_ready_sys_sync <= {ws_sync_ready_sys_sync[0], ws_sync_ready};
        end
    end
    wire word_aligned_sys  = word_aligned_sys_sync[1];
    wire ws_sync_ready_sys = ws_sync_ready_sys_sync[1];

    // ------------------------------------------------------------------------
    // Fronteira CDC Dual-Clock: Elastic Buffer (wr_clk = rx_clk -> rd_clk = clk)
    // ------------------------------------------------------------------------
    wire        eb_dout_valid;
    wire [31:0] eb_dout_word;
    wire [3:0]  eb_dout_k;
    wire        eb_dout_err;
    wire        eb_empty, eb_full, skip_deleted, skip_inserted;
    wire [3:0]  eb_wr_fill_count, eb_fill_count;

    wire eb_wr_flush = !word_aligned || rx_path_inactive_rx;
    wire eb_rd_flush = !word_aligned_sys || !cdr_en || pol_flip_pulse;

    elastic_buffer #(
        .DEPTH          (8),
        .HIGH_WATERMARK (6),
        .LOW_WATERMARK  (1),
        .START_LEVEL    (3)
    ) elastic_buffer_inst (
        .wr_clk        (rx_clk),
        .wr_rst_n      (rst_rx_n),
        .wr_flush      (eb_wr_flush),
        .wr_en         (ws_word_valid),
        .din_word      (ws_word),
        .din_k         (ws_k),
        .din_err       (ws_err),
        .full          (eb_full),
        .wr_fill_count (eb_wr_fill_count),
        .skip_deleted  (skip_deleted),
        .rd_clk        (clk),
        .rd_rst_n      (rst_int_n),
        .rd_flush      (eb_rd_flush),
        .dout_valid    (eb_dout_valid),
        .dout_word     (eb_dout_word),
        .dout_k        (eb_dout_k),
        .dout_err      (eb_dout_err),
        .empty         (eb_empty),
        .fill_count    (eb_fill_count),
        .skip_inserted (skip_inserted)
    );

    // ------------------------------------------------------------------------
    // Processador LLCW + Filtro RX para Data Link Layer (Dominio clk, ECSS 5.5.2.11)
    // ------------------------------------------------------------------------
    wire [3:0]  lism_tx_cmd;
    wire        tx_send_llcw;
    wire [3:0]  tx_cmd_mux;
    wire [31:0] tx_llcw_word;
    wire [3:0]  tx_llcw_k_flags;
    wire        tx_llcw_valid;

    wire        rx_is_llcw_space;
    wire        rx_cmd_valid;
    wire [3:0]  rx_cmd_type;
    wire        rx_llcw_err;

    llcw_processor llcw_proc_inst (
        .clk                 (clk),
        .rst_n               (rst_int_n),
        .tx_send_cmd         (tx_send_llcw),
        .tx_cmd_type         (tx_cmd_mux),
        .tx_capabilities_in  (near_end_capabilities),
        .tx_reason_in        (8'h01),
        .tx_llcw_word        (tx_llcw_word),
        .tx_llcw_k_flags     (tx_llcw_k_flags),
        .tx_word_valid       (tx_llcw_valid),
        .rx_word_in          (eb_dout_word),
        .rx_k_in             (eb_dout_k),
        .rx_word_valid       (eb_dout_valid),
        .rx_word_err         (eb_dout_err),
        .rx_is_llcw_space    (rx_is_llcw_space),
        .rx_cmd_valid        (rx_cmd_valid),
        .rx_cmd_type         (rx_cmd_type),
        .rx_capabilities_out (far_end_capabilities),
        .rx_caps_valid       (far_end_caps_valid),
        .rx_llcw_err         (rx_llcw_err)
    );

    // ECSS 5.5.2.11b.8: apenas LOST_SIGNAL, STANDBY, INIT1 ou LLCW malformada geram RXERR em Active;
    // ECSS 5.5.2.11b.9: todas as demais LLCWs (INIT3 residual em voo, SKIP, IDLE) sao filtradas.
    wire rx_abort_llcw_act = lane_active && eb_dout_valid && !eb_dout_err &&
                             ((rx_cmd_valid && ((rx_cmd_type == 4'd1) || (rx_cmd_type == 4'd2) ||
                                                (rx_cmd_type == 4'd8) || (rx_cmd_type == 4'd9))) ||
                              rx_llcw_err);

    always @(posedge clk or negedge rst_int_n) begin
        if (!rst_int_n) begin
            dl_rx_word    <= 32'd0;
            dl_rx_k_flags <= 4'd0;
            dl_rx_valid   <= 1'b0;
            dl_rx_err     <= 1'b0;
        end else begin
            dl_rx_valid <= 1'b0;
            dl_rx_err   <= 1'b0;
            if (lane_active && eb_dout_valid) begin
                if (eb_dout_err || rx_abort_llcw_act) begin
                    dl_rx_valid   <= 1'b1;
                    dl_rx_err     <= 1'b1;
                    dl_rx_word    <= 32'h0000_0000;
                    dl_rx_k_flags <= 4'b0001;
                end else if (!rx_is_llcw_space) begin
                    dl_rx_valid   <= 1'b1;
                    dl_rx_err     <= 1'b0;
                    dl_rx_word    <= eb_dout_word;
                    dl_rx_k_flags <= eb_dout_k;
                end
            end
        end
    end

    // ------------------------------------------------------------------------
    // Contador RXERR e LISM (100% sincrono ao dominio clk, ECSS 5.5.2.11b.6)
    // ------------------------------------------------------------------------
    wire rx_err_tick = lane_active && eb_dout_valid && (eb_dout_err || rx_llcw_err);
    wire threshold_exceeded;

    rxerr_counter #(
        .DEFAULT_THRESHOLD(DEFAULT_ERR_THRESHOLD)
    ) rxerr_cnt_inst (
        .clk                (clk),
        .rst_n              (rst_int_n),
        .active_state       (lane_active),
        .rx_word_tick       (eb_dout_valid),
        .rx_err_tick        (rx_err_tick),
        .clear_cnt          (!lane_active || lane_reset),
        .error_threshold    (error_threshold),
        .rxerr_cnt          (rxerr_count),
        .threshold_exceeded (threshold_exceeded)
    );

    // Serializador TX de 32 bits -> 4 simbolos de 8B/10B + gerador periodico de SKIP
    localparam SKIP_W = (SKIP_PERIOD > 1) ? $clog2(SKIP_PERIOD) : 1;
    reg [1:0]        tx_sym_idx;
    reg [SKIP_W-1:0] skip_cnt;
    reg              skip_req;

    wire tx_word_boundary = (tx_sym_idx == 2'd3);
    wire tx_insert_skip   = lane_active && tx_word_boundary && skip_req;

    assign dl_tx_ready  = lane_active && tx_word_boundary && !skip_req;
    assign tx_send_llcw = (!lane_active && (lism_tx_cmd != 4'd0)) ||
                          tx_insert_skip ||
                          (lane_active && !dl_tx_valid);
    assign tx_cmd_mux   = (!lane_active) ? lism_tx_cmd :
                          tx_insert_skip ? 4'd6 :  // CMD_SKIP
                                           4'd7;   // CMD_IDLE (ECSS 5.5.4a)

    // Compatibilidade para diagnostico de TB legado
    wire [1:0] tx_init_cmd = (lism_tx_cmd == 4'd1) ? 2'b01 :
                             (lism_tx_cmd == 4'd3) ? 2'b10 :
                             (lism_tx_cmd == 4'd5) ? 2'b11 : 2'b00;

    reg [31:0] tx_cur_word;
    reg [3:0]  tx_cur_k;
    reg [7:0]  enc_tx_byte;
    reg        enc_tx_k;

    always @(posedge clk or negedge rst_int_n) begin
        if (!rst_int_n) begin
            tx_sym_idx  <= 2'd0;
            skip_cnt    <= {SKIP_W{1'b0}};
            skip_req    <= 1'b0;
            tx_cur_word <= 32'hCFCF_CEFC;
            tx_cur_k    <= 4'b0001;
            enc_tx_byte <= 8'h00;
            enc_tx_k    <= 1'b0;
        end else begin
            tx_sym_idx  <= tx_sym_idx + 2'd1;
            enc_tx_byte <= tx_cur_word[tx_sym_idx*8 +: 8];
            enc_tx_k    <= tx_cur_k[tx_sym_idx];

            if (!lane_active) begin
                skip_cnt <= {SKIP_W{1'b0}};
                skip_req <= 1'b0;
            end else if (tx_word_boundary) begin
                if (skip_req) begin
                    skip_req <= 1'b0;
                    skip_cnt <= {SKIP_W{1'b0}};
                end else if (skip_cnt >= (SKIP_PERIOD - 2)) begin
                    skip_req <= 1'b1;
                end else begin
                    skip_cnt <= skip_cnt + 1'b1;
                end
            end

            if (tx_word_boundary) begin
                if (tx_llcw_valid) begin
                    tx_cur_word <= tx_llcw_word;
                    tx_cur_k    <= tx_llcw_k_flags;
                end else if (lane_active && dl_tx_valid) begin
                    tx_cur_word <= dl_tx_word;
                    tx_cur_k    <= dl_tx_k_flags;
                end else begin
                    tx_cur_word <= 32'hCFCF_CEFC; // IDLE LLCW
                    tx_cur_k    <= 4'b0001;
                end
            end
        end
    end

    encoder_8b10b encoder_inst (
        .clk    (clk),
        .rst_n  (rst_int_n),
        .rd_rst (!line_driver_en),
        .din    (enc_tx_byte),
        .kin    (enc_tx_k),
        .dout   (tx_10b_int)
    );

    wire rx_is_k28_7_comma = eb_dout_k[0] && (eb_dout_word[7:0] == 8'hFC);

    fsm_layer #(
        .TIMER_CLEAR_LIMIT  (TIMER_CLEAR_LIMIT),
        .HANDSHAKE_WORDS    (HANDSHAKE_WORDS),
        .INIT_TIMEOUT_WORDS (INIT_TIMEOUT_WORDS),
        .ABORT_WORDS        (ABORT_WORDS)
    ) fsm_inst (
        .clk               (clk),
        .sys_rst_n         (rst_int_n),
        .lane_reset_req    (lane_reset),
        .lane_start_en     (lane_enabled_reg),
        .auto_start_en     (auto_start),
        .pll_lock          (pll_lock_int),
        .loss_of_signal    (los_int),
        .rx_sync_ready     (ws_sync_ready_sys),
        .ber_exceeded      (threshold_exceeded),
        .tx_word_tick      (tx_word_boundary),
        .rx_word_valid     (eb_dout_valid),
        .rx_word_err       (eb_dout_err),
        .rx_is_k28_7_comma (rx_is_k28_7_comma),
        .rx_cmd_valid      (rx_cmd_valid),
        .rx_cmd_type       (rx_cmd_type),
        .line_driver_en    (line_driver_en),
        .line_rx_en        (line_rx_en),
        .cdr_en            (cdr_en),
        .invert_rx_pol     (inv_pol_int),
        .pol_flip_pulse    (pol_flip_pulse),
        .tx_llcw_cmd       (lism_tx_cmd),
        .lane_active       (lane_active),
        .current_state_o   (lane_state),
        .lism_state_ecss_o (lism_state_ecss)
    );

endmodule
