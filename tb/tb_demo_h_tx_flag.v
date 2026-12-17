// ============================================================================
// Projeto: SoC Transceptor SpaceFibre (ECSS-E-ST-50-11C / SkyWater SKY130)
// Arquivo: tb/tb_demo_h_tx_flag.v
// Funcao : Testbench didatico passo a passo para visualizar (no terminal e no
//          GTKWave) o sinal h_tx_flag em 0 durante o endereco e os bytes de
//          dados, e mudando de 0 para 1 (EOP) no fim da mensagem, tanto em
//          simulacao RTL quanto na netlist Gate-Level SkyWater SKY130 (130 nm).
// ============================================================================
`timescale 1ns / 1ps

module tb_demo_h_tx_flag;

    localparam ADDR_A = 8'h20; // Endereco logico do No A (32)
    localparam ADDR_B = 8'h21; // Endereco logico do No B (33)

    // Relogio de 125 MHz (periodo = 8.0 ns -> taxa de linha = 1,25 Gbps)
    reg clk = 1'b0;
    always #4.0 clk = ~clk;

    reg rst_n = 1'b0;

    // Sinais entre No A e No B
    wire       a_drv, b_drv, a_rxen, b_rxen, a_cdr, b_cdr, a_inv, b_inv;
    wire [9:0] a_tx10, b_tx10;
    wire       a_los = ~b_drv;
    wire       b_los = ~a_drv;

    // Interface Host TX do No A (onde injetamos h_tx_data e h_tx_flag)
    reg  [7:0] a_htx_data  = 8'h00;
    reg        a_htx_flag  = 1'b0;
    reg        a_htx_valid = 1'b0;
    wire       a_htx_ready;

    // Interface Host RX do No B (onde recebemos h_rx_data e h_rx_flag)
    wire [7:0] b_hrx_data;
    wire       b_hrx_flag;
    wire       b_hrx_valid;
    reg        b_hrx_ready = 1'b1;

    // Host RX de A e Host TX de B (inativos nesta demonstracao)
    wire [7:0] a_hrx_data;
    wire       a_hrx_flag, a_hrx_valid, b_htx_ready;

    // Configuracao de rota e partida
    reg        a_start = 1'b0, b_start = 1'b0;
    reg        cfg_we_a = 1'b0;
    reg  [1:0] cfg_idx  = 2'd0;
    reg        cfg_valid = 1'b0;
    reg  [7:0] cfg_addr  = 8'h00;
    reg        cfg_port  = 1'b0;

    // Status e contadores
    wire [2:0]  a_state, b_state;
    wire        a_act, b_act, a_up, b_up;
    wire [3:0]  a_cred, b_cred;
    wire [15:0] a_rxerr, b_rxerr;
    wire [7:0]  a_txf, a_rxf, a_crc, a_seq, a_ferr, a_tl, a_tloc, a_rl, a_drop, a_mis, a_cap;
    wire [7:0]  b_txf, b_rxf, b_crc, b_seq, b_ferr, b_tl, b_tloc, b_rl, b_drop, b_mis, b_cap;

    // Instancia do No Transmissor A (RTL ou Gate-Level SKY130)
    spacefibre_node_top dut_a (
        .clk                  (clk),
        .rx_clk               (clk),
        .rst_n                (rst_n),
        .line_driver_en       (a_drv),
        .line_rx_en           (a_rxen),
        .cdr_en               (a_cdr),
        .invert_rx_polarity   (a_inv),
        .pll_lock             (1'b1),
        .loss_of_signal       (a_los),
        .tx_10b_symbol        (a_tx10),
        .rx_10b_symbol        (b_tx10),
        .h_tx_data            (a_htx_data),
        .h_tx_flag            (a_htx_flag),
        .h_tx_valid           (a_htx_valid),
        .h_tx_ready           (a_htx_ready),
        .h_rx_data            (a_hrx_data),
        .h_rx_flag            (a_hrx_flag),
        .h_rx_valid           (a_hrx_valid),
        .h_rx_ready           (1'b1),
        .lane_start           (a_start),
        .auto_start           (1'b0),
        .lane_reset           (1'b0),
        .parallel_loopback_en (1'b0),
        .error_threshold      (8'd8),
        .node_addr            (ADDR_A),
        .cfg_we               (cfg_we_a),
        .cfg_idx              (cfg_idx),
        .cfg_valid            (cfg_valid),
        .cfg_addr             (cfg_addr),
        .cfg_port             (cfg_port),
        .lane_state           (a_state),
        .lane_active          (a_act),
        .rxerr_count          (a_rxerr),
        .link_up              (a_up),
        .tx_credit            (a_cred),
        .far_end_capabilities (a_cap),
        .cnt_tx_frames        (a_txf),
        .cnt_rx_frames        (a_rxf),
        .cnt_crc_err          (a_crc),
        .cnt_seq_err          (a_seq),
        .cnt_frame_err        (a_ferr),
        .cnt_tx_link          (a_tl),
        .cnt_tx_local         (a_tloc),
        .cnt_rx_link          (a_rl),
        .cnt_drop             (a_drop),
        .cnt_misroute         (a_mis)
    );

    // Instancia do No Receptor B (RTL ou Gate-Level SKY130)
    spacefibre_node_top dut_b (
        .clk                  (clk),
        .rx_clk               (clk),
        .rst_n                (rst_n),
        .line_driver_en       (b_drv),
        .line_rx_en           (b_rxen),
        .cdr_en               (b_cdr),
        .invert_rx_polarity   (b_inv),
        .pll_lock             (1'b1),
        .loss_of_signal       (b_los),
        .tx_10b_symbol        (b_tx10),
        .rx_10b_symbol        (a_tx10),
        .h_tx_data            (8'h00),
        .h_tx_flag            (1'b0),
        .h_tx_valid           (1'b0),
        .h_tx_ready           (b_htx_ready),
        .h_rx_data            (b_hrx_data),
        .h_rx_flag            (b_hrx_flag),
        .h_rx_valid           (b_hrx_valid),
        .h_rx_ready           (b_hrx_ready),
        .lane_start           (b_start),
        .auto_start           (1'b0),
        .lane_reset           (1'b0),
        .parallel_loopback_en (1'b0),
        .error_threshold      (8'd8),
        .node_addr            (ADDR_B),
        .cfg_we               (1'b0),
        .cfg_idx              (2'd0),
        .cfg_valid            (1'b0),
        .cfg_addr             (8'h00),
        .cfg_port             (1'b0),
        .lane_state           (b_state),
        .lane_active          (b_act),
        .rxerr_count          (b_rxerr),
        .link_up              (b_up),
        .tx_credit            (b_cred),
        .far_end_capabilities (b_cap),
        .cnt_tx_frames        (b_txf),
        .cnt_rx_frames        (b_rxf),
        .cnt_crc_err          (b_crc),
        .cnt_seq_err          (b_seq),
        .cnt_frame_err        (b_ferr),
        .cnt_tx_link          (b_tl),
        .cnt_tx_local         (b_tloc),
        .cnt_rx_link          (b_rl),
        .cnt_drop             (b_drop),
        .cnt_misroute         (b_mis)
    );

    // Tarefa para enviar 1 N-char (1 byte + flag) em 1 ciclo de clock
    task send_nchar(input [7:0] byte_val, input flag_val, input [511:0] label);
        begin
            @(negedge clk);
            a_htx_valid = 1'b1;
            a_htx_data  = byte_val;
            a_htx_flag  = flag_val;
            @(posedge clk);
            while (!a_htx_ready) @(posedge clk);
`ifdef GLS
            $display("  [TX No A | t=%0t ns] h_tx_valid=1 | h_tx_flag=%0b | h_tx_data=0x%02X (%0s)",
                     $time, a_htx_flag, a_htx_data, label);
`else
            $display("  [TX No A | t=%0t ns] Host->Net: valid=1 flag=%0b data=0x%02X | Net->DataLink: strip=%0b n2d_valid=%0b n2d_data=0x%02X (%0s)",
                     $time, a_htx_flag, a_htx_data, dut_a.u_nw.tx_hdr_strip, dut_a.n2d_valid, dut_a.n2d_data, label);
`endif
        end
    endtask

    task stop_tx;
        begin
            @(negedge clk);
            a_htx_valid = 1'b0;
            a_htx_data  = 8'h00;
            a_htx_flag  = 1'b0;
        end
    endtask

    // Monitor automatico da recepcao no No B (mostra descarte RX e entrega ao Host B)
    always @(posedge clk) begin
`ifndef GLS
        if (rst_n && dut_b.u_nw.rx_hdr_strip) begin
            $display("  [RX No B | t=%0t ns] DataLink->NetB: d2n_valid=1 d2n_data=0x%02X | rx_hdr_strip=1 -> b_hrx_valid=0 (Path 0x00 DESCARTADO no No B!)",
                     $time, dut_b.d2n_data);
        end
`endif
        if (rst_n && b_hrx_valid && b_hrx_ready) begin
            if (b_hrx_flag)
                $display("  [RX No B | t=%0t ns] h_rx_valid=1 | h_rx_flag=1 (FIM DE PACOTE EOP!) | h_rx_data=0x%02X",
                         $time, b_hrx_data);
            else
                $display("  [RX No B | t=%0t ns] h_rx_valid=1 | h_rx_flag=0 (Byte entregue Host B)| h_rx_data=0x%02X",
                         $time, b_hrx_data);
        end
    end

    integer cyc;
    initial begin
        $timeformat(-9, 1, "", 8);
        $display("==========================================================================");
        $display(" SIMULACAO PASSO A PASSO: h_tx_flag (0 -> 1 no EOP) @ 125 MHz (1,25 Gbps)");
        $display("==========================================================================");

        // 1. Reset e programacao da tabela de rota no No A (0x21 -> Porta 1 / Link)
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (5) @(posedge clk);

        @(negedge clk);
        cfg_idx = 2'd0; cfg_valid = 1'b1; cfg_addr = ADDR_B; cfg_port = 1'b1; cfg_we_a = 1'b1;
        @(negedge clk);
        cfg_we_a = 1'b0;

        // 2. Partida e inicializacao normativa ECSS (ClearLine + 1023 palavras + INIT3 + FCTs)
        $display("\n[Etapa 1] Aguardando inicializacao do enlace ECSS (INIT1 -> INIT2 -> INIT3 -> FCT)...");
        @(negedge clk); a_start = 1'b1; b_start = 1'b1;
        @(negedge clk); a_start = 1'b0; b_start = 1'b0;

        cyc = 0;
        while (!(a_up && b_up && (a_cred == 4'd4)) && (cyc < 10000)) begin
            @(posedge clk);
            cyc = cyc + 1;
        end
        $display("  -> Link ativo em %0d ciclos (t=%0t ns)! tx_credit = %0d", cyc, $time, a_cred);

        // Comeca a gravar o arquivo VCD exatamente quando o link ja esta pronto,
        // para que o arquivo de ondas fique leve e focado na transmissao dos pacotes!
        $dumpfile("wave_h_tx_flag.vcd");
`ifdef GLS
        $dumpvars(1, tb_demo_h_tx_flag);
`else
        $dumpvars(0, tb_demo_h_tx_flag);
`endif
        repeat (10) @(posedge clk);

        // --------------------------------------------------------------------
        // PACOTE 1: Enderecamento Logico (0x21 + "CTI" + EOP)
        // --------------------------------------------------------------------
        $display("\n[Etapa 2] Enviando PACOTE 1 (Logical Addressing 0x21 + 'C','T','I' + EOP):");
        send_nchar(8'h21, 1'b0, "1o byte: Endereco Logico 0x21 (No B)");
        send_nchar(8'h43, 1'b0, "2o byte: Dado 0 = 'C'");
        send_nchar(8'h54, 1'b0, "3o byte: Dado 1 = 'T'");
        send_nchar(8'h49, 1'b0, "4o byte: Dado 2 = 'I'");
        send_nchar(8'h00, 1'b1, "5o ciclo: FIM DA MENSAGEM -> h_tx_flag MUDA DE 0 PARA 1 (EOP)!");
        stop_tx();

        repeat (80) @(posedge clk);

        // --------------------------------------------------------------------
        // PACOTE 2: Path Addressing Puro de 2 Saltos (0x01 -> 0x00 -> Dados -> EOP)
        //   - 1o salto (No A TX): remove 0x01 (Porta 1 = Link) via tx_hdr_strip=1
        //   - 2o salto (No B RX): remove 0x00 (Porta 0 = Host B) via rx_hdr_strip=1
        //   - Chega ao Host B apenas a carga util limpa (0xA5, 0x5A) + EOP!
        // --------------------------------------------------------------------
        $display("\n[Etapa 3] Enviando PACOTE 2 (Path Addressing Puro: 0x01 [Link A] + 0x00 [Local B] + Dados + EOP):");
        send_nchar(8'h01, 1'b0, "1o byte: Path 0x01 (Porta Link do No A  - DESCARTADO no No A!)");
        send_nchar(8'h00, 1'b0, "2o byte: Path 0x00 (Porta Local do No B - DESCARTADO no No B!)");
        send_nchar(8'hA5, 1'b0, "3o byte: Dado 0 = 0xA5");
        send_nchar(8'h5A, 1'b0, "4o byte: Dado 1 = 0x5A");
        send_nchar(8'h00, 1'b1, "5o ciclo: FIM DA MENSAGEM -> h_tx_flag MUDA DE 0 PARA 1 (EOP)!");
        stop_tx();

        repeat (100) @(posedge clk);

        $display("\n==========================================================================");
        $display(" SIMULACAO CONCLUIDA! Arquivo de ondas salvo em: build/wave_h_tx_flag.vcd");
        $display("==========================================================================");
        $finish;
    end

endmodule
