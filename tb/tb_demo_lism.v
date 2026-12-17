// ============================================================================
// Projeto: SoC Transceptor SpaceFibre (ECSS-E-ST-50-11C)
// Arquivo: tb/tb_demo_lism.v
// Funcao : Demonstracao didatica em GTKWave da Maquina de Estados LISM:
//          ClearLine -> Disabled -> Wait -> Started (INIT1) ->
//          Connecting (INIT2) -> Connected (INIT3 + Capacidades) -> Active!
//          Inclui barramentos ASCII legiveis diretamente no GTKWave.
//
// Nota   : Para caber todo o handshake numa unica tela nitida do GTKWave,
//          TIMER_CLEAR_LIMIT e HANDSHAKE_WORDS foram escalados para 16
//          (no silicio normativo: 2 us = 250 ciclos @ 125 MHz e 1023 palavras).
// ============================================================================
`timescale 1ns / 1ps

module tb_demo_lism;

    reg        clk   = 1'b0;
    reg        rst_n = 1'b0;

    // 2 nos conectados ponto-a-ponto (No A <-> No B) via simbolos 10b
    wire [9:0] tx_a_to_b;
    wire [9:0] tx_b_to_a;

    wire       line_driver_en_a, line_rx_en_a, cdr_en_a, inv_pol_a;
    wire       line_driver_en_b, line_rx_en_b, cdr_en_b, inv_pol_b;

    reg        loss_of_signal = 1'b0;
    reg        lane_reset     = 1'b0;
    reg        lane_start     = 1'b0;

    reg  [31:0] dl_tx_word_a    = 32'd0;
    reg  [3:0]  dl_tx_k_a       = 4'd0;
    reg         dl_tx_valid_a   = 1'b0;
    wire        dl_tx_ready_a;
    wire [31:0] dl_rx_word_a;
    wire [3:0]  dl_rx_k_a;
    wire        dl_rx_valid_a, dl_rx_err_a;

    wire [31:0] dl_rx_word_b;
    wire [3:0]  dl_rx_k_b;
    wire        dl_rx_valid_b, dl_rx_err_b, dl_tx_ready_b;

    wire        lane_active_a, lane_active_b;
    wire [7:0]  far_caps_a, far_caps_b;
    wire        far_caps_valid_a, far_caps_valid_b;
    wire [2:0]  lane_state_a, lane_state_b;
    wire [15:0] rxerr_a, rxerr_b;
    wire        pol_st_a, pol_st_b;

    // Instancia No A (Principal observado no GTKWave)
    spacefibre_lane_top #(
        .DEFAULT_ERR_THRESHOLD (8),
        .TIMER_CLEAR_LIMIT     (16),   // 16 ciclos (escala didatica dos 2 us)
        .HANDSHAKE_WORDS       (16),   // 16 palavras INIT1 (escala didatica das 1023)
        .ABORT_WORDS           (8),
        .SKIP_PERIOD           (20)    // Injeta SKIP periodicamente em Active
    ) dut_a (
        .clk                   (clk),
        .rx_clk                (clk),
        .rst_n                 (rst_n),
        .line_driver_en        (line_driver_en_a),
        .line_rx_en            (line_rx_en_a),
        .cdr_en                (cdr_en_a),
        .invert_rx_polarity    (inv_pol_a),
        .pll_lock              (1'b1),
        .loss_of_signal        (loss_of_signal),
        .tx_10b_symbol         (tx_a_to_b),
        .rx_10b_symbol         (tx_b_to_a),
        .dl_tx_word            (dl_tx_word_a),
        .dl_tx_k_flags         (dl_tx_k_a),
        .dl_tx_valid           (dl_tx_valid_a),
        .dl_tx_ready           (dl_tx_ready_a),
        .dl_rx_word            (dl_rx_word_a),
        .dl_rx_k_flags         (dl_rx_k_a),
        .dl_rx_valid           (dl_rx_valid_a),
        .dl_rx_err             (dl_rx_err_a),
        .lane_active           (lane_active_a),
        .near_end_capabilities (8'h07), // Bit 0=1: Scrambler LIGADO!
        .far_end_capabilities  (far_caps_a),
        .far_end_caps_valid    (far_caps_valid_a),
        .lane_start            (lane_start),
        .auto_start            (1'b0),
        .lane_reset            (lane_reset),
        .parallel_loopback_en  (1'b0),
        .error_threshold       (8'd8),
        .lane_state            (lane_state_a),
        .rxerr_count           (rxerr_a),
        .rx_polarity_status    (pol_st_a)
    );

    // Instancia No B (Parceiro remoto respondendo INIT1 -> INIT2 -> INIT3 -> Active)
    spacefibre_lane_top #(
        .DEFAULT_ERR_THRESHOLD (8),
        .TIMER_CLEAR_LIMIT     (16),
        .HANDSHAKE_WORDS       (16),
        .ABORT_WORDS           (8),
        .SKIP_PERIOD           (20)
    ) dut_b (
        .clk                   (clk),
        .rx_clk                (clk),
        .rst_n                 (rst_n),
        .line_driver_en        (line_driver_en_b),
        .line_rx_en            (line_rx_en_b),
        .cdr_en                (cdr_en_b),
        .invert_rx_polarity    (inv_pol_b),
        .pll_lock              (1'b1),
        .loss_of_signal        (loss_of_signal),
        .tx_10b_symbol         (tx_b_to_a),
        .rx_10b_symbol         (tx_a_to_b),
        .dl_tx_word            (32'd0),
        .dl_tx_k_flags         (4'd0),
        .dl_tx_valid           (1'b0),
        .dl_tx_ready           (dl_tx_ready_b),
        .dl_rx_word            (dl_rx_word_b),
        .dl_rx_k_flags         (dl_rx_k_b),
        .dl_rx_valid           (dl_rx_valid_b),
        .dl_rx_err             (dl_rx_err_b),
        .lane_active           (lane_active_b),
        .near_end_capabilities (8'h07), // Bit 0=1: Scrambler LIGADO!
        .far_end_capabilities  (far_caps_b),
        .far_end_caps_valid    (far_caps_valid_b),
        .lane_start            (lane_start),
        .auto_start            (1'b0),
        .lane_reset            (lane_reset),
        .parallel_loopback_en  (1'b0),
        .error_threshold       (8'd8),
        .lane_state            (lane_state_b),
        .rxerr_count           (rxerr_b),
        .rx_polarity_status    (pol_st_b)
    );

    // =========================================================================
    // Sinais didaticos em ASCII para exibicao direta no GTKWave (@820)
    // =========================================================================
    wire [3:0] lism_state_ecss = dut_a.lism_state_ecss;
    wire [4:0] good_word_cnt   = dut_a.fsm_inst.good_word_cnt;
    wire [3:0] tx_cmd_mux      = dut_a.tx_cmd_mux;
    wire [3:0] rx_cmd_type     = dut_a.rx_cmd_type;
    wire       rx_cmd_valid    = dut_a.rx_cmd_valid;

    reg [8*14-1:0] LISM_ESTADO;
    reg [8*14-1:0] TX_PALAVRA;
    reg [8*14-1:0] RX_PALAVRA;

    always @(*) begin
        case (lism_state_ecss)
            4'd0: LISM_ESTADO = "DISABLED      ";
            4'd1: LISM_ESTADO = "CLEAR_LINE    ";
            4'd2: LISM_ESTADO = "WAIT          ";
            4'd3: LISM_ESTADO = "STARTED(INIT1)";
            4'd4: LISM_ESTADO = "INVERT_RX_POL ";
            4'd5: LISM_ESTADO = "CONNECT(INIT2)";
            4'd6: LISM_ESTADO = "CONNECT(INIT3)";
            4'd7: LISM_ESTADO = "ACTIVE        ";
            4'd8: LISM_ESTADO = "PREP_STANDBY  ";
            4'd9: LISM_ESTADO = "LOSS_OF_SIG   ";
            default: LISM_ESTADO = "UNKNOWN       ";
        endcase
    end

    always @(*) begin
        if (!line_driver_en_a) begin
            TX_PALAVRA = "SILENCIO(0V)  ";
        end else if (lane_active_a && dl_tx_valid_a && !dut_a.tx_insert_skip) begin
            TX_PALAVRA = "DADOS(32b)    ";
        end else begin
            case (tx_cmd_mux)
                4'd1: TX_PALAVRA = "INIT1         ";
                4'd3: TX_PALAVRA = "INIT2         ";
                4'd5: TX_PALAVRA = "INIT3 (0x07)  ";
                4'd6: TX_PALAVRA = "SKIP (dRD=0)  ";
                4'd7: TX_PALAVRA = "IDLE          ";
                default: TX_PALAVRA = "OUTRO         ";
            endcase
        end
    end

    always @(*) begin
        if (!line_rx_en_a || !cdr_en_a) begin
            RX_PALAVRA = "OFF           ";
        end else if (lane_active_a && dl_rx_valid_a) begin
            RX_PALAVRA = "DADOS(32b)    ";
        end else if (rx_cmd_valid) begin
            case (rx_cmd_type)
                4'd1: RX_PALAVRA = "INIT1         ";
                4'd3: RX_PALAVRA = "INIT2         ";
                4'd5: RX_PALAVRA = "INIT3 (0x07)  ";
                4'd6: RX_PALAVRA = "SKIP          ";
                4'd7: RX_PALAVRA = "IDLE          ";
                default: RX_PALAVRA = "OUTRO         ";
            endcase
        end else begin
            RX_PALAVRA = "SINCRONIZANDO ";
        end
    end

    // Clock 125 MHz (periodo 8 ns)
    always #4 clk = ~clk;

    // Logger de transicoes de estado no terminal com timestamp exato
    reg [3:0] prev_state = 4'hF;
    always @(posedge clk) begin
        if (rst_n && (lism_state_ecss !== prev_state)) begin
            $display("  [t=%0t] LISM No A -> %0s | driver=%0b | good_cnt=%0d | caps_rx=0x%02h (v=%0b) | lane_active=%0b",
                     $time, LISM_ESTADO, line_driver_en_a, good_word_cnt, far_caps_a, far_caps_valid_a, lane_active_a);
            prev_state <= lism_state_ecss;
        end
    end

    integer w;
    initial begin
        $dumpfile("wave_demo_lism.vcd");
        $dumpvars(0, tb_demo_lism);

        $display("====================================================================");
        $display(" DEMO GTKWAVE: MAQUINA DE ESTADOS LISM (ECSS-E-ST-50-11C)");
        $display("====================================================================");

        // 1. Reset inicial
        #20;
        rst_n = 1'b1;
        repeat (4) @(posedge clk);

        // 2. Pulsa lane_reset para entrar explicitamente em CLEAR_LINE (silencio eletrico!)
        @(negedge clk); lane_reset = 1'b1;
        @(negedge clk); lane_reset = 1'b0;

        // Aguarda concluir o tempo de ClearLine (16 ciclos) e voltar a Disabled
        repeat (20) @(posedge clk);

        // 3. Dispara lane_start -> Wait -> Started (INIT1) -> Connecting (INIT2) -> Connected (INIT3) -> Active!
        @(negedge clk); lane_start = 1'b1;
        @(negedge clk); lane_start = 1'b0;

        // Aguarda subir para Active
        w = 0;
        while ((w < 400) && !lane_active_a) begin
            @(posedge clk);
            w = w + 1;
        end

        // 4. Ja em Active, envia palavras de 32 bits (simulando inicio da Data Link) + deixa passar 1 SKIP!
        repeat (8) @(posedge clk);
        dl_tx_word_a  = 32'hCAFE_A55A;
        dl_tx_k_a     = 4'b0000;
        dl_tx_valid_a = 1'b1;
        repeat (100) @(posedge clk);
        dl_tx_valid_a = 1'b0;
        repeat (20) @(posedge clk);

        $display("====================================================================");
        $display(" FIM DA DEMO LISM | lane_active_a=%0b | far_caps_a=0x%02h | rxerr=%0d",
                 lane_active_a, far_caps_a, rxerr_a);
        $display("====================================================================");
        $finish;
    end

endmodule
