// ============================================================================
// Simulacao 04: Elastic Buffer Dual-Clock Assincrono (CDC Gray) & Palavra SKIP
//               (rtl/lane/elastic_buffer.v)
// Testa:
//   1) START_LEVEL = 3: retem leitura ate acumular 3 palavras sincronizadas
//   2) Modo TX Mais Rapido (wr_clk mais rapido que rd_clk): ocupacao sobe ate
//      HIGH_WATERMARK (6/8) e palavra SKIP (32'h7F7F_CEFC) e DELETADA (skip_deleted=1)
//   3) Modo TX Mais Lento (wr_clk parado/lento vs rd_clk): ocupacao cai ate
//      LOW_WATERMARK (1/8) e SKIP e INSERIDO (skip_inserted=1, dout_word=7F7F_CEFC)
//   4) Integridade CDC Gray: todos os dados uteis saem em ordem sem perda/corrupcao
// ============================================================================
`timescale 1ns / 1ps

module tb_04_lane_elastic_buffer_skip;

    reg         wr_clk = 1'b0;
    reg         rd_clk = 1'b0;
    reg         rst_n  = 1'b0;
    reg         wr_flush = 1'b0;
    reg         rd_flush = 1'b0;
    reg         wr_en = 1'b0;
    reg  [31:0] din_word = 32'd0;
    reg  [3:0]  din_k = 4'd0;
    reg         din_err = 1'b0;

    wire        dout_valid;
    wire [31:0] dout_word;
    wire [3:0]  dout_k;
    wire        dout_err;
    wire        empty, full;
    wire [3:0]  wr_fill_count;
    wire [3:0]  fill_count;
    wire        skip_deleted, skip_inserted;

    localparam [31:0] WORD_SKIP = 32'h7F7F_CEFC;

    elastic_buffer #(
        .DEPTH          (8),
        .HIGH_WATERMARK (6),
        .LOW_WATERMARK  (1),
        .START_LEVEL    (3)
    ) dut (
        .wr_clk        (wr_clk),
        .wr_rst_n      (rst_n),
        .wr_flush      (wr_flush),
        .wr_en         (wr_en),
        .din_word      (din_word),
        .din_k         (din_k),
        .din_err       (din_err),
        .full          (full),
        .wr_fill_count (wr_fill_count),
        .skip_deleted  (skip_deleted),
        .rd_clk        (rd_clk),
        .rd_rst_n      (rst_n),
        .rd_flush      (rd_flush),
        .dout_valid    (dout_valid),
        .dout_word     (dout_word),
        .dout_k        (dout_k),
        .dout_err      (dout_err),
        .empty         (empty),
        .fill_count    (fill_count),
        .skip_inserted (skip_inserted)
    );

    // Relogios genuinamente assincronos: wr_clk = 7.6 ns (~131.6 MHz) vs rd_clk = 8.0 ns (125.0 MHz)
    always #3.8 wr_clk = ~wr_clk;
    always #4.0 rd_clk = ~rd_clk;

    integer tests = 0, errors = 0;
    integer seen_del = 0, seen_ins = 0, seen_ins_word = 0;
    integer data_out_cnt = 0;
    integer data_order_err = 0;

    always @(posedge wr_clk) begin
        if (rst_n && skip_deleted) seen_del <= seen_del + 1;
    end

    always @(posedge rd_clk) begin
        if (rst_n) begin
            if (skip_inserted) begin
                seen_ins <= seen_ins + 1;
                if (dout_valid && (dout_word == WORD_SKIP) && (dout_k == 4'b0001))
                    seen_ins_word <= seen_ins_word + 1;
            end
            if (dout_valid && (dout_k == 4'b0000)) begin
                if (dout_word !== (32'h0000_0001 + data_out_cnt))
                    data_order_err <= data_order_err + 1;
                data_out_cnt <= data_out_cnt + 1;
            end
        end
    end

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

    task push_word(input [31:0] w, input [3:0] k);
        begin
            @(negedge wr_clk);
            wr_en    = 1'b1;
            din_word = w;
            din_k    = k;
            @(posedge wr_clk);
            @(negedge wr_clk);
            wr_en    = 1'b0;
        end
    endtask

    integer i;
    initial begin
        $dumpfile("waves/04_lane_elastic_buffer_skip.vcd");
        $dumpvars(0, tb_04_lane_elastic_buffer_skip);

        $display("=== [04] SIMULACAO RTL: ELASTIC BUFFER DUAL-CLOCK CDC (GRAY) & SKIP ===");
        #20; rst_n = 1'b1;
        repeat (2) @(posedge wr_clk);

        // 1) Primeira palavra (< START_LEVEL=3): ainda nao libera leitura em rd_clk
        push_word(32'h0000_0001, 4'b0000);
        repeat (4) @(posedge rd_clk);
        check((fill_count == 4'd1) && !dout_valid,
              "START_LEVEL=3 (CDC): com 1 palavra no buffer, leitura em rd_clk ainda retida");

        // 2) Modo TX Mais Rapido (wr_clk 7.6 ns vs rd_clk 8.0 ns): enche ate wr_fill_count >= 6
        for (i = 2; i <= 14; i = i + 1) begin
            if (wr_fill_count < 4'd7)
                push_word(32'h0000_0000 + i, 4'b0000);
        end
        #1;
        check(wr_fill_count >= 4'd6,
              "Modo TX Mais Rapido (Dual-Clock): wr_fill_count atingiu HIGH_WATERMARK (>= 6/8)");

        // Envia SKIP com buffer >= 6 -> deve deletar o SKIP (skip_deleted == 1)
        push_word(WORD_SKIP, 4'b0001);
        @(posedge wr_clk); #1;
        check((seen_del >= 1) && !full,
              "SKIP deletado em HIGH_WATERMARK no dominio wr_clk (skip_deleted=1)");

        // 3) Modo TX Mais Lento: pausa escrita e deixa rd_clk drenar ate LOW_WATERMARK (<=1)
        repeat (50) @(posedge rd_clk);
        check((seen_ins >= 1) && (seen_ins_word >= 1),
              "Modo TX Mais Lento (Dual-Clock): SKIP inserido em LOW_WATERMARK (skip_inserted=1)");
        check((data_out_cnt >= 6) && (data_order_err == 0),
              "Integridade CDC Gray: todos os dados sairam em ordem exata sem corrupcao");

        $display("RESULTADO [04_ELASTIC_BUFFER]: %0d/%0d PASSOU (erros=%0d)", tests - errors, tests, errors);
        if (errors != 0) $fatal(1, "Falha em tb_04_lane_elastic_buffer_skip");
        $finish;
    end
endmodule
