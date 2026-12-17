// ============================================================================
// Simulacao 06: Lane Completa — LISM, pll_lock, Dual-Clock Async & Polaridade RX
//               (rtl/lane/spacefibre_lane_top.v + rtl/lane/fsm_layer.sv)
// Testa:
//   1) Bloqueio por pll_lock=0: LISM aguarda em Wait sem ativar driver ate pll_lock=1
//   2) Handshake completo LISM em Dual-Clock Assincrono (clk_a=8.0ns vs clk_b=8.02ns,
//      com rx_clk_a=clk_b e rx_clk_b=clk_a): ClearLine -> Wait -> Started -> INIT2 -> INIT3 -> Active
//   3) Entrega integra de palavras de 32 bits em Active sob clocks assincronos (rxerr=0)
//   4) Cabo diferencial invertido (~tx_10b): InvertRxPolarity -> invert_rx_polarity=1 -> Active!
// ============================================================================
`timescale 1ns / 1ps

module tb_06_lane_lism_and_polarity;

    reg clk_a = 1'b0;
    reg clk_b = 1'b0;
    reg rst_n = 1'b0;
    reg pll_lock = 1'b0;
    reg lane_reset = 1'b0;
    reg lane_start = 1'b0;
    reg invert_cable = 1'b0;

    wire [9:0] tx_a_10b, tx_b_10b;
    wire [9:0] rx_a_10b = invert_cable ? ~tx_b_10b : tx_b_10b;
    wire [9:0] rx_b_10b = tx_a_10b;

    wire       drv_a, rxen_a, cdr_a, inv_pol_a, active_a, caps_v_a, ready_a, rxv_a, rxe_a, pol_st_a;
    wire       drv_b, rxen_b, cdr_b, inv_pol_b, active_b, caps_v_b, ready_b, rxv_b, rxe_b, pol_st_b;
    wire [7:0] caps_a, caps_b;
    wire [2:0] st_a, st_b;
    wire [15:0] err_a, err_b;
    wire [31:0] rxw_a, rxw_b;
    wire [3:0]  rxk_a, rxk_b;

    reg  [31:0] txw_a = 32'd0;
    reg  [3:0]  txk_a = 4'd0;
    reg         txv_a = 1'b0;

    // Dois nos com clocks locais independentes (rx_clk de A = clk de B e vice-versa!)
    spacefibre_lane_top #(
        .DEFAULT_ERR_THRESHOLD(8), .TIMER_CLEAR_LIMIT(16),
        .HANDSHAKE_WORDS(16), .ABORT_WORDS(8), .SKIP_PERIOD(24)
    ) dut_a (
        .clk(clk_a), .rx_clk(clk_b), .rst_n(rst_n),
        .line_driver_en(drv_a), .line_rx_en(rxen_a), .cdr_en(cdr_a),
        .invert_rx_polarity(inv_pol_a), .pll_lock(pll_lock), .loss_of_signal(1'b0),
        .tx_10b_symbol(tx_a_10b), .rx_10b_symbol(rx_a_10b),
        .dl_tx_word(txw_a), .dl_tx_k_flags(txk_a), .dl_tx_valid(txv_a), .dl_tx_ready(ready_a),
        .dl_rx_word(rxw_a), .dl_rx_k_flags(rxk_a), .dl_rx_valid(rxv_a), .dl_rx_err(rxe_a),
        .lane_active(active_a), .near_end_capabilities(8'h07),
        .far_end_capabilities(caps_a), .far_end_caps_valid(caps_v_a),
        .lane_start(lane_start), .auto_start(1'b0), .lane_reset(lane_reset),
        .parallel_loopback_en(1'b0), .error_threshold(8'd8),
        .lane_state(st_a), .rxerr_count(err_a), .rx_polarity_status(pol_st_a)
    );

    spacefibre_lane_top #(
        .DEFAULT_ERR_THRESHOLD(8), .TIMER_CLEAR_LIMIT(16),
        .HANDSHAKE_WORDS(16), .ABORT_WORDS(8), .SKIP_PERIOD(24)
    ) dut_b (
        .clk(clk_b), .rx_clk(clk_a), .rst_n(rst_n),
        .line_driver_en(drv_b), .line_rx_en(rxen_b), .cdr_en(cdr_b),
        .invert_rx_polarity(inv_pol_b), .pll_lock(pll_lock), .loss_of_signal(1'b0),
        .tx_10b_symbol(tx_b_10b), .rx_10b_symbol(rx_b_10b),
        .dl_tx_word(32'd0), .dl_tx_k_flags(4'd0), .dl_tx_valid(1'b0), .dl_tx_ready(ready_b),
        .dl_rx_word(rxw_b), .dl_rx_k_flags(rxk_b), .dl_rx_valid(rxv_b), .dl_rx_err(rxe_b),
        .lane_active(active_b), .near_end_capabilities(8'h07),
        .far_end_capabilities(caps_b), .far_end_caps_valid(caps_v_b),
        .lane_start(lane_start), .auto_start(1'b0), .lane_reset(lane_reset),
        .parallel_loopback_en(1'b0), .error_threshold(8'd8),
        .lane_state(st_b), .rxerr_count(err_b), .rx_polarity_status(pol_st_b)
    );

    // Clocks independentes com deriva (~2500 ppm para estressar CDC rapidamente em simulacao)
    always #4.00 clk_a = ~clk_a;
    always #4.01 clk_b = ~clk_b;

    // Rastreia todos os estados visitados pela LISM do No A
    reg seen_clear = 0, seen_wait = 0, seen_started = 0, seen_init2 = 0, seen_init3 = 0, seen_active = 0, seen_inv_pol = 0;
    integer rx_match_b = 0;

    always @(posedge clk_a) begin
        if (rst_n) begin
            case (dut_a.lism_state_ecss)
                4'd1: seen_clear   <= 1'b1;
                4'd2: seen_wait    <= 1'b1;
                4'd3: seen_started <= 1'b1;
                4'd4: seen_inv_pol <= 1'b1;
                4'd5: seen_init2   <= 1'b1;
                4'd6: seen_init3   <= 1'b1;
                4'd7: seen_active  <= 1'b1;
            endcase
        end
    end

    always @(posedge clk_b) begin
        if (rst_n && rxv_b && !rxe_b && (rxw_b == 32'hDEAD_BEEF))
            rx_match_b <= rx_match_b + 1;
    end

    integer tests = 0, errors = 0, w;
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

    initial begin
        $dumpfile("waves/06_lane_lism_and_polarity.vcd");
        $dumpvars(0, tb_06_lane_lism_and_polarity);

        $display("=== [06] SIMULACAO RTL: LANE LISM, PLL_LOCK, DUAL-CLOCK CDC & POLARIDADE ===");
        #20; rst_n = 1'b1;
        repeat (4) @(posedge clk_a);

        // 1) Pulsa lane_reset -> ClearLine -> Disabled -> lane_start com pll_lock=0 (deve ficar em Wait!)
        @(negedge clk_a); lane_reset = 1'b1;
        repeat (2) @(posedge clk_a);
        @(negedge clk_a); lane_reset = 1'b0;
        repeat (22) @(posedge clk_a);

        @(negedge clk_a); lane_start = 1'b1;
        repeat (2) @(posedge clk_a);
        @(negedge clk_a); lane_start = 1'b0;
        repeat (10) @(posedge clk_a);
        check((dut_a.lism_state_ecss == 4'd2) && !drv_a && seen_wait,
              "Gate de pll_lock=0: LISM retida em Wait com line_driver_en=0");

        // 2) Libera pll_lock=1 -> deve subir ate Active sob clocks assincronos!
        pll_lock = 1'b1;
        w = 0;
        while ((w < 500) && !(active_a && active_b)) begin @(posedge clk_a); w = w + 1; end
        @(posedge clk_a); #1;
        check(seen_clear && seen_started && seen_init2 && seen_init3 && seen_active,
              "LISM Dual-Clock percorreu ClearLine -> Wait -> Started -> INIT2 -> INIT3 -> Active");
        check(active_a && active_b && caps_v_a && (caps_a == 8'h07),
              "lane_active=1 nos dois nos assincronos e capacidades INIT3 (0x07) negociadas");

        // 3) Trafego de 32 bits em Active sob clocks assincronos
        txw_a = 32'hDEAD_BEEF; txk_a = 4'b0000; txv_a = 1'b1;
        repeat (120) @(posedge clk_a);
        txv_a = 1'b0;
        repeat (24) @(posedge clk_a);
        check((rx_match_b >= 15) && (err_a == 16'd0) && (err_b == 16'd0),
              "Trafego 32b (0xDEAD_BEEF) entregue integro em Dual-Clock com rxerr=0");

        // 4) Cabo invertido (~tx_10b) + lane_reset -> InvertRxPolarity -> Active em Dual-Clock!
        invert_cable = 1'b1;
        @(negedge clk_a); lane_reset = 1'b1;
        repeat (2) @(posedge clk_a);
        @(negedge clk_a); lane_reset = 1'b0;
        repeat (24) @(posedge clk_a);
        @(negedge clk_a); lane_start = 1'b1;
        repeat (2) @(posedge clk_a);
        @(negedge clk_a); lane_start = 1'b0;

        w = 0;
        while ((w < 600) && !(active_a && active_b)) begin @(posedge clk_a); w = w + 1; end
        check(seen_inv_pol && inv_pol_a && active_a && active_b && (err_a == 16'd0),
              "Cabo invertido (Dual-Clock): InvertRxPolarity=1 e enlace Active com rxerr=0!");

        $display("RESULTADO [06_LANE_LISM_POL]: %0d/%0d PASSOU (erros=%0d)", tests - errors, tests, errors);
        if (errors != 0) $fatal(1, "Falha em tb_06_lane_lism_and_polarity");
        $finish;
    end
endmodule
