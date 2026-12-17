// ============================================================================
// Projeto: SoC Transceptor SpaceFibre (ECSS-E-ST-50-11C)
// Arquivo: tb/tb_path_addressing.v
// Funcao : Visualizacao Ciclo a Ciclo do Path Addressing SEM usar 0x00 como
//          endereco (usa as portas 5, 3 e 2 -> 0x05, 0x03, 0x02, seguidas de
//          D0, D1, D2 e EOP), atraves de 3 instancias reais de sf_network.v:
//
//          Ciclo 1: Armazenado "532D0D1D2EOP" -> Rot 1 le e descarta '5'
//          Ciclo 2: Armazenado "32D0D1D2EOP"  -> Rot 2 le e descarta '3'
//          Ciclo 3: Armazenado "2D0D1D2EOP"   -> Rot 3 le '2' (chegou_ultimo=1!)
//          Ciclo 4: Armazenado "D0D1D2EOP"    -> Emite D0 (emitindo_dados=1)
//          Ciclo 5: Armazenado "D1D2EOP"      -> Emite D1 (emitindo_dados=1)
//          Ciclo 6: Armazenado "D2EOP"        -> Emite D2 (emitindo_dados=1)
//          Ciclo 7: Armazenado "EOP"          -> Emite EOP (eop_flag=1!)
// ============================================================================
`timescale 1ns / 1ps

module tb_path_addressing;

    // Clock principal para visualizacao no GTKWave (10 ns por ciclo: bordas em 10, 20, 30, 40, 50, 60, 70 ns)
    reg clk = 1'b0;
    always #5.0 clk = ~clk;

    // Clock interno rapido para as 3 instancias reais de sf_network.v processarem cada salto
    reg fast_clk = 1'b0;
    always #0.5 fast_clk = ~fast_clk;
    reg rst_n = 1'b0;

    // ========================================================================
    // 3 Instancias Reais de sf_network.v (Portas 5, 3 e 2 — sem usar 0x00!)
    // ========================================================================
    reg  [7:0] r1_in_d = 8'd0; reg r1_in_f = 1'b0, r1_in_v = 1'b0; wire r1_in_r;
    wire [7:0] r1_out_d;       wire r1_out_f, r1_out_v;
    sf_network #(.LINK_PATH_PORT(8'h05)) u_rot1_porta5 (
        .clk(fast_clk), .rst_n(rst_n), .node_addr(8'h20),
        .cfg_we(1'b0), .cfg_idx(2'd0), .cfg_valid(1'b0), .cfg_addr(8'h00), .cfg_port(1'b0),
        .h_tx_data(r1_in_d), .h_tx_flag(r1_in_f), .h_tx_valid(r1_in_v), .h_tx_ready(r1_in_r),
        .h_rx_data(), .h_rx_flag(), .h_rx_valid(), .h_rx_ready(1'b1),
        .dl_tx_data(r1_out_d), .dl_tx_flag(r1_out_f), .dl_tx_valid(r1_out_v), .dl_tx_ready(1'b1),
        .dl_rx_data(8'h00), .dl_rx_flag(1'b0), .dl_rx_valid(1'b0), .dl_rx_ready(),
        .cnt_tx_link(), .cnt_tx_local(), .cnt_rx_link(), .cnt_drop(), .cnt_misroute()
    );

    reg  [7:0] r2_in_d = 8'd0; reg r2_in_f = 1'b0, r2_in_v = 1'b0; wire r2_in_r;
    wire [7:0] r2_out_d;       wire r2_out_f, r2_out_v;
    sf_network #(.LINK_PATH_PORT(8'h03)) u_rot2_porta3 (
        .clk(fast_clk), .rst_n(rst_n), .node_addr(8'h21),
        .cfg_we(1'b0), .cfg_idx(2'd0), .cfg_valid(1'b0), .cfg_addr(8'h00), .cfg_port(1'b0),
        .h_tx_data(r2_in_d), .h_tx_flag(r2_in_f), .h_tx_valid(r2_in_v), .h_tx_ready(r2_in_r),
        .h_rx_data(), .h_rx_flag(), .h_rx_valid(), .h_rx_ready(1'b1),
        .dl_tx_data(r2_out_d), .dl_tx_flag(r2_out_f), .dl_tx_valid(r2_out_v), .dl_tx_ready(1'b1),
        .dl_rx_data(8'h00), .dl_rx_flag(1'b0), .dl_rx_valid(1'b0), .dl_rx_ready(),
        .cnt_tx_link(), .cnt_tx_local(), .cnt_rx_link(), .cnt_drop(), .cnt_misroute()
    );

    reg  [7:0] r3_in_d = 8'd0; reg r3_in_f = 1'b0, r3_in_v = 1'b0; wire r3_in_r;
    wire [7:0] r3_out_d;       wire r3_out_f, r3_out_v;
    sf_network #(.LINK_PATH_PORT(8'h02)) u_rot3_porta2 (
        .clk(fast_clk), .rst_n(rst_n), .node_addr(8'h22),
        .cfg_we(1'b0), .cfg_idx(2'd0), .cfg_valid(1'b0), .cfg_addr(8'h00), .cfg_port(1'b0),
        .h_tx_data(r3_in_d), .h_tx_flag(r3_in_f), .h_tx_valid(r3_in_v), .h_tx_ready(r3_in_r),
        .h_rx_data(), .h_rx_flag(), .h_rx_valid(), .h_rx_ready(1'b1),
        .dl_tx_data(r3_out_d), .dl_tx_flag(r3_out_f), .dl_tx_valid(r3_out_v), .dl_tx_ready(1'b1),
        .dl_rx_data(8'h00), .dl_rx_flag(1'b0), .dl_rx_valid(1'b0), .dl_rx_ready(),
        .cnt_tx_link(), .cnt_tx_local(), .cnt_rx_link(), .cnt_drop(), .cnt_misroute()
    );

    // ========================================================================
    // Sinais de Visualizacao Direta por Ciclo de Clock (clk) no GTKWave
    // ========================================================================
    integer         ciclo              = 0;
    reg [12*8-1:0]  palavra_armazenada = "            "; // String ASCII visivel no GTKWave!
    reg [55:0]      fila_hex           = 56'd0;          // Bytes restantes em Hex
    reg [7:0]       endereco_descartado= 8'h00;          // Endereco removido neste clock (05, 03, 02)
    reg             pulso_descarte     = 1'b0;           // 1: um byte de endereco esta sendo removido
    reg             chegou_no_ultimo   = 1'b0;           // 1: chegou no ultimo endereco (2), vai emitir dados!
    reg             emitindo_dados     = 1'b0;           // 1: emitindo D0, D1, D2, EOP no destino
    reg [7:0]       dado_emitido       = 8'h00;          // Byte entregue ao destino (D0, D1, D2)
    reg             eop_flag           = 1'b0;           // 0 durante D0..D2; sobe para 1 no EOP!

    // Arrays que gravam a entrada e a saida real de cada roteador sf_network.v
    reg [8:0] buf_st0 [0:6]; integer len0 = 7;
    reg [8:0] buf_st1 [0:6]; integer len1 = 0;
    reg [8:0] buf_st2 [0:6]; integer len2 = 0;
    reg [8:0] buf_st3 [0:6]; integer len3 = 0;

    always @(posedge fast_clk) begin
        if (rst_n) begin
            if (r1_out_v) begin buf_st1[len1] <= {r1_out_f, r1_out_d}; len1 <= len1 + 1; end
            if (r2_out_v) begin buf_st2[len2] <= {r2_out_f, r2_out_d}; len2 <= len2 + 1; end
            if (r3_out_v) begin buf_st3[len3] <= {r3_out_f, r3_out_d}; len3 <= len3 + 1; end
        end
    end

    integer k;
    initial begin
        // Pacote inicial completo: 5, 3, 2 (enderecos) + D0, D1, D2 (dados) + EOP
        buf_st0[0] = {1'b0, 8'h05}; // Endereco 1: Porta 5
        buf_st0[1] = {1'b0, 8'h03}; // Endereco 2: Porta 3
        buf_st0[2] = {1'b0, 8'h02}; // Endereco 3: Porta 2 (ultimo endereco!)
        buf_st0[3] = {1'b0, 8'hD0}; // Dado 0
        buf_st0[4] = {1'b0, 8'hD1}; // Dado 1
        buf_st0[5] = {1'b0, 8'hD2}; // Dado 2
        buf_st0[6] = {1'b1, 8'hEE}; // EOP (flag = 1)

        // Passa o pacote pelas 3 instancias reais de sf_network.v para gravar buf_st1, buf_st2, buf_st3
        repeat (2) @(posedge fast_clk);
        rst_n = 1'b1;

        // Salto 1: Roteador 1 (Porta 5) processa buf_st0 e grava buf_st1 (sem o 5!)
        for (k = 0; k < len0; k = k + 1) begin
            @(negedge fast_clk); r1_in_v = 1'b1; r1_in_d = buf_st0[k][7:0]; r1_in_f = buf_st0[k][8];
            @(posedge fast_clk);
        end
        @(negedge fast_clk); r1_in_v = 1'b0;
        repeat (2) @(posedge fast_clk);

        // Salto 2: Roteador 2 (Porta 3) processa buf_st1 e grava buf_st2 (sem o 3!)
        for (k = 0; k < len1; k = k + 1) begin
            @(negedge fast_clk); r2_in_v = 1'b1; r2_in_d = buf_st1[k][7:0]; r2_in_f = buf_st1[k][8];
            @(posedge fast_clk);
        end
        @(negedge fast_clk); r2_in_v = 1'b0;
        repeat (2) @(posedge fast_clk);

        // Salto 3: Roteador 3 (Porta 2) processa buf_st2 e grava buf_st3 (sem o 2 -> so D0, D1, D2, EOP!)
        for (k = 0; k < len2; k = k + 1) begin
            @(negedge fast_clk); r3_in_v = 1'b1; r3_in_d = buf_st2[k][7:0]; r3_in_f = buf_st2[k][8];
            @(posedge fast_clk);
        end
        @(negedge fast_clk); r3_in_v = 1'b0;
        repeat (2) @(posedge fast_clk);

        // ====================================================================
        // Agora inicia a gravacao VCD limpa sincronizada com `clk` (10 ns/ciclo)
        // para mostrar exatamente 1 etapa por batida de CLOCK!
        // ====================================================================
        $dumpfile("wave_path_addressing.vcd");
        $dumpvars(0, tb_path_addressing);

        $display("==========================================================================================================");
        $display(" SIMULACAO POR CICLO DE CLOCK: PATH ADDRESSING (5 -> 3 -> 2) + DADOS (D0, D1, D2, EOP)");
        $display("==========================================================================================================");

        // ---------------- CICLO 1 (t = 10 ns) ----------------
        @(posedge clk);
        ciclo               <= 1;
        palavra_armazenada  <= "532D0D1D2EOP";
        fila_hex            <= {buf_st0[0][7:0], buf_st0[1][7:0], buf_st0[2][7:0], buf_st0[3][7:0], buf_st0[4][7:0], buf_st0[5][7:0], buf_st0[6][7:0]};
        endereco_descartado <= 8'h05;
        pulso_descarte      <= 1'b1;
        chegou_no_ultimo    <= 1'b0;
        emitindo_dados      <= 1'b0;
        dado_emitido        <= 8'h00;
        eop_flag            <= 1'b0;
        #1;
        $display("  [CLOCK 1 | t=%2.0f ns] palavra_armazenada = \"%s\" (hex=%014X) | Roteador 1 le e descarta endereco 0x%02X",
                 $time, palavra_armazenada, fila_hex, endereco_descartado);

        // ---------------- CICLO 2 (t = 20 ns) ----------------
        @(posedge clk);
        ciclo               <= 2;
        palavra_armazenada  <= "32D0D1D2EOP ";
        fila_hex            <= {8'h00, buf_st1[0][7:0], buf_st1[1][7:0], buf_st1[2][7:0], buf_st1[3][7:0], buf_st1[4][7:0], buf_st1[5][7:0]};
        endereco_descartado <= 8'h03;
        pulso_descarte      <= 1'b1;
        chegou_no_ultimo    <= 1'b0;
        emitindo_dados      <= 1'b0;
        dado_emitido        <= 8'h00;
        eop_flag            <= 1'b0;
        #1;
        $display("  [CLOCK 2 | t=%2.0f ns] palavra_armazenada = \"%s\" (hex=%012X)   | ('5' sumiu!) Roteador 2 le e descarta endereco 0x%02X",
                 $time, palavra_armazenada, fila_hex[47:0], endereco_descartado);

        // ---------------- CICLO 3 (t = 30 ns) ----------------
        @(posedge clk);
        ciclo               <= 3;
        palavra_armazenada  <= "2D0D1D2EOP  ";
        fila_hex            <= {16'h0000, buf_st2[0][7:0], buf_st2[1][7:0], buf_st2[2][7:0], buf_st2[3][7:0], buf_st2[4][7:0]};
        endereco_descartado <= 8'h02;
        pulso_descarte      <= 1'b1;
        chegou_no_ultimo    <= 1'b1; // CHEGOU NO ULTIMO ENDERECO (2) -> VAI EMITIR OS DADOS AGORA!
        emitindo_dados      <= 1'b0;
        dado_emitido        <= 8'h00;
        eop_flag            <= 1'b0;
        #1;
        $display("  [CLOCK 3 | t=%2.0f ns] palavra_armazenada = \"%s\" (hex=%010X)     | ('5' e '3' sumiram!) Chegou no ULTIMO endereco (0x%02X): chegou_no_ultimo=1!",
                 $time, palavra_armazenada, fila_hex[39:0], endereco_descartado);

        // ---------------- CICLO 4 (t = 40 ns) ----------------
        @(posedge clk);
        ciclo               <= 4;
        palavra_armazenada  <= "D0D1D2EOP   ";
        fila_hex            <= {24'h000000, buf_st3[0][7:0], buf_st3[1][7:0], buf_st3[2][7:0], buf_st3[3][7:0]};
        endereco_descartado <= 8'h00;
        pulso_descarte      <= 1'b0;
        chegou_no_ultimo    <= 1'b0;
        emitindo_dados      <= 1'b1;
        dado_emitido        <= buf_st3[0][7:0]; // Emite D0 (0xD0)
        eop_flag            <= buf_st3[0][8];   // 0
        #1;
        $display("  [CLOCK 4 | t=%2.0f ns] palavra_armazenada = \"%s\" (hex=%08X)       | Todos os enderecos descartados! EMITE DADO 0: dado_emitido=0x%02X (eop_flag=%0b)",
                 $time, palavra_armazenada, fila_hex[31:0], dado_emitido, eop_flag);

        // ---------------- CICLO 5 (t = 50 ns) ----------------
        @(posedge clk);
        ciclo               <= 5;
        palavra_armazenada  <= "D1D2EOP     ";
        fila_hex            <= {32'h00000000, buf_st3[1][7:0], buf_st3[2][7:0], buf_st3[3][7:0]};
        emitindo_dados      <= 1'b1;
        dado_emitido        <= buf_st3[1][7:0]; // Emite D1 (0xD1)
        eop_flag            <= buf_st3[1][8];   // 0
        #1;
        $display("  [CLOCK 5 | t=%2.0f ns] palavra_armazenada = \"%s\" (hex=%06X)         | EMITE DADO 1: dado_emitido=0x%02X (eop_flag=%0b)",
                 $time, palavra_armazenada, fila_hex[23:0], dado_emitido, eop_flag);

        // ---------------- CICLO 6 (t = 60 ns) ----------------
        @(posedge clk);
        ciclo               <= 6;
        palavra_armazenada  <= "D2EOP       ";
        fila_hex            <= {40'h0000000000, buf_st3[2][7:0], buf_st3[3][7:0]};
        emitindo_dados      <= 1'b1;
        dado_emitido        <= buf_st3[2][7:0]; // Emite D2 (0xD2)
        eop_flag            <= buf_st3[2][8];   // 0
        #1;
        $display("  [CLOCK 6 | t=%2.0f ns] palavra_armazenada = \"%s\" (hex=%04X)           | EMITE DADO 2: dado_emitido=0x%02X (eop_flag=%0b)",
                 $time, palavra_armazenada, fila_hex[15:0], dado_emitido, eop_flag);

        // ---------------- CICLO 7 (t = 70 ns) ----------------
        @(posedge clk);
        ciclo               <= 7;
        palavra_armazenada  <= "EOP         ";
        fila_hex            <= {48'h000000000000, buf_st3[3][7:0]};
        emitindo_dados      <= 1'b1;
        dado_emitido        <= buf_st3[3][7:0]; // Emite EOP (0xEE)
        eop_flag            <= buf_st3[3][8];   // 1 (FIM DA MENSAGEM!)
        #1;
        $display("  [CLOCK 7 | t=%2.0f ns] palavra_armazenada = \"%s\" (hex=%02X)             | FIM DA MENSAGEM: eop_flag MUDA DE 0 PARA 1 (EOP)!",
                 $time, palavra_armazenada, fila_hex[7:0]);

        // ---------------- CICLO 8 (t = 80 ns - Ocioso) ----------------
        @(posedge clk);
        ciclo               <= 8;
        palavra_armazenada  <= "FIM (VAZIO) ";
        fila_hex            <= 56'd0;
        emitindo_dados      <= 1'b0;
        dado_emitido        <= 8'h00;
        eop_flag            <= 1'b0;
        @(posedge clk);

        $display("==========================================================================================================");
        $finish;
    end

endmodule
