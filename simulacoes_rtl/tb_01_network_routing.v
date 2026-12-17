// ============================================================================
// Simulacao 01: Network Layer (rtl/network/sf_network.v)
// Testa:
//   1) Path Addressing -> Link (0x01): remove o byte de cabecalho (tx_hdr_strip=1)
//   2) Path Addressing -> Local (0x00): remove o byte de cabecalho e faz loopback
//   3) Logical Addressing -> Tabela de Rotas (0x2A -> Link): PRESERVA 0x2A!
//   4) Logical Addressing -> Endereco proprio (node_addr = 0x33 -> Local): PRESERVA 0x33!
//   5) Endereco Reservado 0xFF -> Descartado (cnt_drop incrementa)
// ============================================================================
`timescale 1ns / 1ps

module tb_01_network_routing;

    reg        clk = 1'b0;
    reg        rst_n = 1'b0;
    reg [7:0]  node_addr = 8'h33;
    reg        cfg_we = 1'b0;
    reg [1:0]  cfg_idx = 2'd0;
    reg        cfg_valid = 1'b0;
    reg [7:0]  cfg_addr = 8'h00;
    reg        cfg_port = 1'b0;

    reg [7:0]  h_tx_data = 8'h00;
    reg        h_tx_flag = 1'b0;
    reg        h_tx_valid = 1'b0;
    wire       h_tx_ready;

    wire [7:0] h_rx_data;
    wire       h_rx_flag;
    wire       h_rx_valid;
    reg        h_rx_ready = 1'b1;

    wire [7:0] dl_tx_data;
    wire       dl_tx_flag;
    wire       dl_tx_valid;
    reg        dl_tx_ready = 1'b1;

    reg [7:0]  dl_rx_data = 8'h00;
    reg        dl_rx_flag = 1'b0;
    reg        dl_rx_valid = 1'b0;
    wire       dl_rx_ready;

    wire [7:0] cnt_tx_link, cnt_tx_local, cnt_rx_link, cnt_drop, cnt_misroute;

    sf_network #(.N_ROUTES(4)) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .node_addr    (node_addr),
        .cfg_we       (cfg_we),
        .cfg_idx      (cfg_idx),
        .cfg_valid    (cfg_valid),
        .cfg_addr     (cfg_addr),
        .cfg_port     (cfg_port),
        .h_tx_data    (h_tx_data),
        .h_tx_flag    (h_tx_flag),
        .h_tx_valid   (h_tx_valid),
        .h_tx_ready   (h_tx_ready),
        .h_rx_data    (h_rx_data),
        .h_rx_flag    (h_rx_flag),
        .h_rx_valid   (h_rx_valid),
        .h_rx_ready   (h_rx_ready),
        .dl_tx_data   (dl_tx_data),
        .dl_tx_flag   (dl_tx_flag),
        .dl_tx_valid  (dl_tx_valid),
        .dl_tx_ready  (dl_tx_ready),
        .dl_rx_data   (dl_rx_data),
        .dl_rx_flag   (dl_rx_flag),
        .dl_rx_valid  (dl_rx_valid),
        .dl_rx_ready  (dl_rx_ready),
        .cnt_tx_link  (cnt_tx_link),
        .cnt_tx_local (cnt_tx_local),
        .cnt_rx_link  (cnt_rx_link),
        .cnt_drop     (cnt_drop),
        .cnt_misroute (cnt_misroute)
    );

    always #4 clk = ~clk; // 125 MHz

    integer tests = 0, errors = 0;
    reg [7:0] link_cap [0:15];
    reg       link_flg [0:15];
    integer   link_len = 0;
    reg [7:0] loc_cap  [0:15];
    reg       loc_flg  [0:15];
    integer   loc_len  = 0;

    always @(posedge clk) begin
        if (rst_n && dl_tx_valid && dl_tx_ready) begin
            link_cap[link_len] <= dl_tx_data;
            link_flg[link_len] <= dl_tx_flag;
            link_len <= link_len + 1;
        end
        if (rst_n && h_rx_valid && h_rx_ready) begin
            loc_cap[loc_len] <= h_rx_data;
            loc_flg[loc_len] <= h_rx_flag;
            loc_len <= loc_len + 1;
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

    task send_nchar(input [7:0] d, input f);
        begin
            @(negedge clk);
            h_tx_data  = d;
            h_tx_flag  = f;
            h_tx_valid = 1'b1;
            @(posedge clk);
            while (!h_tx_ready) @(posedge clk);
            @(negedge clk);
            h_tx_valid = 1'b0;
        end
    endtask

    initial begin
        $dumpfile("waves/01_network_routing.vcd");
        $dumpvars(0, tb_01_network_routing);

        $display("=== [01] SIMULACAO RTL: NETWORK LAYER (sf_network.v) ===");
        #20; rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // Configura rota logica: endereco 42 (0x2A) -> Porta LINK (1)
        @(negedge clk);
        cfg_we = 1'b1; cfg_idx = 2'd0; cfg_valid = 1'b1; cfg_addr = 8'h2A; cfg_port = 1'b1;
        @(posedge clk);
        @(negedge clk); cfg_we = 1'b0;

        // 1) Path Addressing -> Link (0x01 D0 D1 EOP) => deve sair D0 D1 EOP (0x01 removido!)
        link_len = 0;
        send_nchar(8'h01, 1'b0);
        send_nchar(8'hD0, 1'b0);
        send_nchar(8'hD1, 1'b0);
        send_nchar(8'h00, 1'b1); // EOP
        repeat (3) @(posedge clk);
        check((link_len == 3) && (link_cap[0] == 8'hD0) && (link_cap[1] == 8'hD1) && (link_flg[2] == 1'b1),
              "Path Addressing (0x01): removeu cabecalho e entregou D0, D1, EOP ao Link");

        // 2) Path Addressing -> Local (0x00 A1 EOP) => loopback local sem 0x00!
        loc_len = 0;
        send_nchar(8'h00, 1'b0);
        send_nchar(8'hA1, 1'b0);
        send_nchar(8'h00, 1'b1); // EOP
        repeat (3) @(posedge clk);
        check((loc_len == 2) && (loc_cap[0] == 8'hA1) && (loc_flg[1] == 1'b1),
              "Path Addressing (0x00): removeu cabecalho e entregou A1, EOP ao Host Local");

        // 3) Logical Addressing -> Link (0x2A B1 B2 EOP) => PRESERVA 0x2A!
        link_len = 0;
        send_nchar(8'h2A, 1'b0);
        send_nchar(8'hB1, 1'b0);
        send_nchar(8'hB2, 1'b0);
        send_nchar(8'h00, 1'b1); // EOP
        repeat (3) @(posedge clk);
        check((link_len == 4) && (link_cap[0] == 8'h2A) && (link_cap[1] == 8'hB1) && (link_flg[3] == 1'b1),
              "Logical Addressing (0x2A): consultou tabela e PRESERVOU byte 0x2A no Link");

        // 4) Logical Addressing -> Proprio no (node_addr=0x33) => PRESERVA 0x33 no Host Local!
        loc_len = 0;
        send_nchar(8'h33, 1'b0);
        send_nchar(8'hC5, 1'b0);
        send_nchar(8'h00, 1'b1); // EOP
        repeat (3) @(posedge clk);
        check((loc_len == 3) && (loc_cap[0] == 8'h33) && (loc_cap[1] == 8'hC5) && (loc_flg[2] == 1'b1),
              "Logical Addressing (node_addr=0x33): PRESERVOU 0x33 para o Host Local");

        // 5) Endereco Reservado 0xFF => descartado (cnt_drop aumenta)
        send_nchar(8'hFF, 1'b0);
        send_nchar(8'h99, 1'b0);
        send_nchar(8'h00, 1'b1); // EOP
        repeat (3) @(posedge clk);
        check((cnt_drop >= 8'd1) && (cnt_tx_link == 8'd2) && (cnt_tx_local == 8'd2),
              "Endereco reservado 0xFF descartado com contadores corretos");

        $display("RESULTADO [01_NETWORK]: %0d/%0d PASSOU (erros=%0d)", tests - errors, tests, errors);
        if (errors != 0) $fatal(1, "Falha em tb_01_network_routing");
        $finish;
    end
endmodule
