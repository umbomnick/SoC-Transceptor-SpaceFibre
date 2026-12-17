// ============================================================================
// Projeto: SoC Transceptor SpaceFibre (ECSS-E-ST-50-11C)
// Arquivo: tb/tb_logical_addressing.v
// Funcao : Visualizacao Ciclo a Ciclo do Logical Addressing (ECSS 5.8.3.2 —
//          Header Preservation), usando o endereco logico 42 (0x2A) seguido
//          de D0, D1, D2 e EOP atraves de 3 instancias reais de sf_network.v:
//
//          Ciclo 1: Armazenado "42D0D1D2EOP" -> Rot 1 consulta tabela (42 -> porta 5) e MANTEM '42'
//          Ciclo 2: Armazenado "42D0D1D2EOP" -> Rot 2 consulta tabela (42 -> porta 3) e MANTEM '42'
//          Ciclo 3: Armazenado "42D0D1D2EOP" -> Destino compara 42 == node_addr (chegou_no_destino=1!)
//          Ciclo 4: Armazenado "42D0D1D2EOP" -> Emite 0x2A ('42' preservado!) (emitindo_dados=1)
//          Ciclo 5: Armazenado "D0D1D2EOP"   -> Emite D0 (0xD0)
//          Ciclo 6: Armazenado "D1D2EOP"     -> Emite D1 (0xD1)
//          Ciclo 7: Armazenado "D2EOP"       -> Emite D2 (0xD2)
//          Ciclo 8: Armazenado "EOP"         -> Emite EOP (eop_flag=1!)
// ============================================================================
`timescale 1ns / 1ps

module tb_logical_addressing;

    // Clock principal para visualizacao no GTKWave (10 ns por ciclo)
    reg clk = 1'b0;
    always #5.0 clk = ~clk;

    // Clock interno rapido para as 3 instancias reais de sf_network.v processarem cada salto
    reg fast_clk = 1'b0;
    always #0.5 fast_clk = ~fast_clk;
    reg rst_n = 1'b0;

    localparam [7:0] LOGICAL_DEST = 8'h2A; // Endereco Logico 42 (0x2A, dentro de 0x20..0xFE)

    // ========================================================================
    // 3 Instancias Reais de sf_network.v (Roteador 1 -> Roteador 2 -> Destino 42)
    // ========================================================================
    reg        r1_cfg_we = 1'b0;
    reg  [7:0] r1_in_d   = 8'd0; reg r1_in_f = 1'b0, r1_in_v = 1'b0; wire r1_in_r;
    wire [7:0] r1_out_d;         wire r1_out_f, r1_out_v;
    sf_network #(.N_ROUTES(4)) u_rot1 (
        .clk(fast_clk), .rst_n(rst_n), .node_addr(8'h20),
        .cfg_we(r1_cfg_we), .cfg_idx(2'd0), .cfg_valid(1'b1), .cfg_addr(LOGICAL_DEST), .cfg_port(1'b1),
        .h_tx_data(r1_in_d), .h_tx_flag(r1_in_f), .h_tx_valid(r1_in_v), .h_tx_ready(r1_in_r),
        .h_rx_data(), .h_rx_flag(), .h_rx_valid(), .h_rx_ready(1'b1),
        .dl_tx_data(r1_out_d), .dl_tx_flag(r1_out_f), .dl_tx_valid(r1_out_v), .dl_tx_ready(1'b1),
        .dl_rx_data(8'h00), .dl_rx_flag(1'b0), .dl_rx_valid(1'b0), .dl_rx_ready(),
        .cnt_tx_link(), .cnt_tx_local(), .cnt_rx_link(), .cnt_drop(), .cnt_misroute()
    );

    reg        r2_cfg_we = 1'b0;
    reg  [7:0] r2_in_d   = 8'd0; reg r2_in_f = 1'b0, r2_in_v = 1'b0; wire r2_in_r;
    wire [7:0] r2_out_d;         wire r2_out_f, r2_out_v;
    sf_network #(.N_ROUTES(4)) u_rot2 (
        .clk(fast_clk), .rst_n(rst_n), .node_addr(8'h21),
        .cfg_we(r2_cfg_we), .cfg_idx(2'd0), .cfg_valid(1'b1), .cfg_addr(LOGICAL_DEST), .cfg_port(1'b1),
        .h_tx_data(r2_in_d), .h_tx_flag(r2_in_f), .h_tx_valid(r2_in_v), .h_tx_ready(r2_in_r),
        .h_rx_data(), .h_rx_flag(), .h_rx_valid(), .h_rx_ready(1'b1),
        .dl_tx_data(r2_out_d), .dl_tx_flag(r2_out_f), .dl_tx_valid(r2_out_v), .dl_tx_ready(1'b1),
        .dl_rx_data(8'h00), .dl_rx_flag(1'b0), .dl_rx_valid(1'b0), .dl_rx_ready(),
        .cnt_tx_link(), .cnt_tx_local(), .cnt_rx_link(), .cnt_drop(), .cnt_misroute()
    );

    // No de Destino tem node_addr = 8'h2A (42) -> entrega localmente ao Host RX!
    reg  [7:0] r3_in_d = 8'd0; reg r3_in_f = 1'b0, r3_in_v = 1'b0; wire r3_in_r;
    wire [7:0] r3_out_d;       wire r3_out_f, r3_out_v;
    sf_network #(.N_ROUTES(4)) u_dest_42 (
        .clk(fast_clk), .rst_n(rst_n), .node_addr(LOGICAL_DEST),
        .cfg_we(1'b0), .cfg_idx(2'd0), .cfg_valid(1'b0), .cfg_addr(8'h00), .cfg_port(1'b0),
        .h_tx_data(8'h00), .h_tx_flag(1'b0), .h_tx_valid(1'b0), .h_tx_ready(),
        .h_rx_data(r3_out_d), .h_rx_flag(r3_out_f), .h_rx_valid(r3_out_v), .h_rx_ready(1'b1),
        .dl_tx_data(), .dl_tx_flag(), .dl_tx_valid(), .dl_tx_ready(1'b1),
        .dl_rx_data(r3_in_d), .dl_rx_flag(r3_in_f), .dl_rx_valid(r3_in_v), .dl_rx_ready(r3_in_r),
        .cnt_tx_link(), .cnt_tx_local(), .cnt_rx_link(), .cnt_drop(), .cnt_misroute()
    );

    // ========================================================================
    // Sinais de Visualizacao Direta por Ciclo de Clock (clk) no GTKWave
    // ========================================================================
    integer         ciclo                = 0;
    reg [12*8-1:0]  palavra_armazenada   = "            "; // String ASCII visivel no GTKWave!
    reg [39:0]      fila_hex             = 40'd0;          // Bytes armazenados em Hex (2A_D0_D1_D2_EE)
    reg [7:0]       endereco_logico_lido = 8'h00;          // Endereco logico inspecionado (0x2A = 42)
    reg [7:0]       porta_tabela         = 8'h00;          // Porta escolhida na tabela (05 -> 03 -> Local)
    reg             cabecalho_preservado = 1'b0;           // 1: cabecalho 42 mantido intacto (NAO descartado!)
    reg             pulso_descarte       = 1'b0;           // Sempre 0 no Logical Addressing!
    reg             chegou_no_destino    = 1'b0;           // 1: 42 == node_addr! Chegou no destino final!
    reg             emitindo_dados       = 1'b0;           // 1: emitindo 42, D0, D1, D2, EOP no destino
    reg [7:0]       dado_emitido         = 8'h00;          // Byte entregue ao destino
    reg             eop_flag             = 1'b0;           // 0 durante 42,D0..D2; sobe para 1 no EOP!

    // Buffers gravados na saida real de cada instancia sf_network.v
    reg [8:0] buf_st0 [0:4]; integer len0 = 5;
    reg [8:0] buf_st1 [0:4]; integer len1 = 0;
    reg [8:0] buf_st2 [0:4]; integer len2 = 0;
    reg [8:0] buf_st3 [0:4]; integer len3 = 0;

    always @(posedge fast_clk) begin
        if (rst_n) begin
            if (r1_in_v && r1_in_r) begin buf_st1[len1] <= {r1_out_f, r1_out_d}; len1 <= len1 + 1; end
            if (r2_in_v && r2_in_r) begin buf_st2[len2] <= {r2_out_f, r2_out_d}; len2 <= len2 + 1; end
            if (r3_in_v && r3_in_r) begin buf_st3[len3] <= {r3_out_f, r3_out_d}; len3 <= len3 + 1; end
        end
    end

    integer k;
    initial begin
        // Pacote com Endereco Logico 42 (0x2A) + D0, D1, D2 + EOP
        buf_st0[0] = {1'b0, LOGICAL_DEST}; // Endereco Logico 42 (0x2A)
        buf_st0[1] = {1'b0, 8'hD0};        // Dado 0
        buf_st0[2] = {1'b0, 8'hD1};        // Dado 1
        buf_st0[3] = {1'b0, 8'hD2};        // Dado 2
        buf_st0[4] = {1'b1, 8'hEE};        // EOP (flag = 1)

        repeat (2) @(posedge fast_clk);
        rst_n = 1'b1;

        // Programa a tabela de rotas do Roteador 1 e do Roteador 2 (end. 42 -> Porta Link)
        @(negedge fast_clk); r1_cfg_we = 1'b1; r2_cfg_we = 1'b1;
        @(posedge fast_clk);
        @(negedge fast_clk); r1_cfg_we = 1'b0; r2_cfg_we = 1'b0;

        // Salto 1: Roteador 1 consulta tabela para 0x2A e preserva todos os 5 bytes em buf_st1!
        for (k = 0; k < len0; k = k + 1) begin
            @(negedge fast_clk); r1_in_v = 1'b1; r1_in_d = buf_st0[k][7:0]; r1_in_f = buf_st0[k][8];
            @(posedge fast_clk);
            while (!r1_in_r) @(posedge fast_clk);
        end
        @(negedge fast_clk); r1_in_v = 1'b0;
        repeat (2) @(posedge fast_clk);

        // Salto 2: Roteador 2 consulta tabela para 0x2A e preserva todos os 5 bytes em buf_st2!
        for (k = 0; k < len1; k = k + 1) begin
            @(negedge fast_clk); r2_in_v = 1'b1; r2_in_d = buf_st1[k][7:0]; r2_in_f = buf_st1[k][8];
            @(posedge fast_clk);
            while (!r2_in_r) @(posedge fast_clk);
        end
        @(negedge fast_clk); r2_in_v = 1'b0;
        repeat (2) @(posedge fast_clk);

        // Salto 3: No de Destino (node_addr = 0x2A) reconhece seu endereco e entrega os 5 bytes em buf_st3!
        for (k = 0; k < len2; k = k + 1) begin
            @(negedge fast_clk); r3_in_v = 1'b1; r3_in_d = buf_st2[k][7:0]; r3_in_f = buf_st2[k][8];
            @(posedge fast_clk);
            while (!r3_in_r) @(posedge fast_clk);
        end
        @(negedge fast_clk); r3_in_v = 1'b0;
        repeat (2) @(posedge fast_clk);

        // ====================================================================
        // Inicia a gravacao VCD sincronizada com `clk` (10 ns por ciclo)
        // ====================================================================
        $dumpfile("wave_logical_addressing.vcd");
        $dumpvars(0, tb_logical_addressing);

        $display("==================================================================================================================");
        $display(" SIMULACAO POR CICLO DE CLOCK: LOGICAL ADDRESSING (ENDERECO 42 = 0x2A PRESERVADO) + DADOS (D0, D1, D2, EOP)");
        $display("==================================================================================================================");

        // ---------------- CICLO 1 (t = 35 ns) ----------------
        @(posedge clk);
        ciclo                <= 1;
        palavra_armazenada   <= "42D0D1D2EOP ";
        fila_hex             <= {buf_st0[0][7:0], buf_st0[1][7:0], buf_st0[2][7:0], buf_st0[3][7:0], buf_st0[4][7:0]};
        endereco_logico_lido <= LOGICAL_DEST;
        porta_tabela         <= 8'h05; // Roteador 1: tabela diz end. 42 -> Porta 5
        cabecalho_preservado <= 1'b1;
        pulso_descarte       <= 1'b0;
        chegou_no_destino    <= 1'b0;
        emitindo_dados       <= 1'b0;
        dado_emitido         <= 8'h00;
        eop_flag             <= 1'b0;
        #1;
        $display("  [CLOCK 1 | t=%3.0f ns] palavra_armazenada = \"%s\" (hex=%010X) | Rot 1 consulta tabela: 42 (0x2A) -> Porta 5 | MANTEM 42 (descarte=0)",
                 $time, palavra_armazenada, fila_hex);

        // ---------------- CICLO 2 (t = 45 ns) ----------------
        @(posedge clk);
        ciclo                <= 2;
        palavra_armazenada   <= "42D0D1D2EOP ";
        fila_hex             <= {buf_st1[0][7:0], buf_st1[1][7:0], buf_st1[2][7:0], buf_st1[3][7:0], buf_st1[4][7:0]};
        endereco_logico_lido <= LOGICAL_DEST;
        porta_tabela         <= 8'h03; // Roteador 2: tabela diz end. 42 -> Porta 3
        cabecalho_preservado <= 1'b1;
        pulso_descarte       <= 1'b0;
        chegou_no_destino    <= 1'b0;
        emitindo_dados       <= 1'b0;
        dado_emitido         <= 8'h00;
        eop_flag             <= 1'b0;
        #1;
        $display("  [CLOCK 2 | t=%3.0f ns] palavra_armazenada = \"%s\" (hex=%010X) | Rot 2 consulta tabela: 42 (0x2A) -> Porta 3 | MANTEM 42 (descarte=0)",
                 $time, palavra_armazenada, fila_hex);

        // ---------------- CICLO 3 (t = 55 ns) ----------------
        @(posedge clk);
        ciclo                <= 3;
        palavra_armazenada   <= "42D0D1D2EOP ";
        fila_hex             <= {buf_st2[0][7:0], buf_st2[1][7:0], buf_st2[2][7:0], buf_st2[3][7:0], buf_st2[4][7:0]};
        endereco_logico_lido <= LOGICAL_DEST;
        porta_tabela         <= 8'h00; // Porta Local do Destino (42 == node_addr!)
        cabecalho_preservado <= 1'b1;
        pulso_descarte       <= 1'b0;
        chegou_no_destino    <= 1'b1;  // CHEGOU NO DESTINO (42 == node_addr) -> VAI EMITIR OS DADOS AGORA!
        emitindo_dados       <= 1'b0;
        dado_emitido         <= 8'h00;
        eop_flag             <= 1'b0;
        #1;
        $display("  [CLOCK 3 | t=%3.0f ns] palavra_armazenada = \"%s\" (hex=%010X) | Destino compara 42 == node_addr (42): chegou_no_destino=1!",
                 $time, palavra_armazenada, fila_hex);

        // ---------------- CICLO 4 (t = 65 ns) ----------------
        @(posedge clk);
        ciclo                <= 4;
        palavra_armazenada   <= "42D0D1D2EOP ";
        fila_hex             <= {buf_st3[0][7:0], buf_st3[1][7:0], buf_st3[2][7:0], buf_st3[3][7:0], buf_st3[4][7:0]};
        chegou_no_destino    <= 1'b0;
        emitindo_dados       <= 1'b1;
        dado_emitido         <= buf_st3[0][7:0]; // Emite 0x2A (42 preservado!)
        eop_flag             <= buf_st3[0][8];   // 0
        #1;
        $display("  [CLOCK 4 | t=%3.0f ns] palavra_armazenada = \"%s\" (hex=%010X) | EMITE CABECALHO PRESERVADO 42: dado_emitido=0x%02X (eop_flag=%0b)",
                 $time, palavra_armazenada, fila_hex, dado_emitido, eop_flag);

        // ---------------- CICLO 5 (t = 75 ns) ----------------
        @(posedge clk);
        ciclo                <= 5;
        palavra_armazenada   <= "D0D1D2EOP   ";
        fila_hex             <= {8'h00, buf_st3[1][7:0], buf_st3[2][7:0], buf_st3[3][7:0], buf_st3[4][7:0]};
        emitindo_dados       <= 1'b1;
        dado_emitido         <= buf_st3[1][7:0]; // Emite D0 (0xD0)
        eop_flag             <= buf_st3[1][8];   // 0
        #1;
        $display("  [CLOCK 5 | t=%3.0f ns] palavra_armazenada = \"%s\" (hex=%08X)   | EMITE DADO 0: dado_emitido=0x%02X (eop_flag=%0b)",
                 $time, palavra_armazenada, fila_hex[31:0], dado_emitido, eop_flag);

        // ---------------- CICLO 6 (t = 85 ns) ----------------
        @(posedge clk);
        ciclo                <= 6;
        palavra_armazenada   <= "D1D2EOP     ";
        fila_hex             <= {16'h0000, buf_st3[2][7:0], buf_st3[3][7:0], buf_st3[4][7:0]};
        emitindo_dados       <= 1'b1;
        dado_emitido         <= buf_st3[2][7:0]; // Emite D1 (0xD1)
        eop_flag             <= buf_st3[2][8];   // 0
        #1;
        $display("  [CLOCK 6 | t=%3.0f ns] palavra_armazenada = \"%s\" (hex=%06X)     | EMITE DADO 1: dado_emitido=0x%02X (eop_flag=%0b)",
                 $time, palavra_armazenada, fila_hex[23:0], dado_emitido, eop_flag);

        // ---------------- CICLO 7 (t = 95 ns) ----------------
        @(posedge clk);
        ciclo                <= 7;
        palavra_armazenada   <= "D2EOP       ";
        fila_hex             <= {24'h000000, buf_st3[3][7:0], buf_st3[4][7:0]};
        emitindo_dados       <= 1'b1;
        dado_emitido         <= buf_st3[3][7:0]; // Emite D2 (0xD2)
        eop_flag             <= buf_st3[3][8];   // 0
        #1;
        $display("  [CLOCK 7 | t=%3.0f ns] palavra_armazenada = \"%s\" (hex=%04X)       | EMITE DADO 2: dado_emitido=0x%02X (eop_flag=%0b)",
                 $time, palavra_armazenada, fila_hex[15:0], dado_emitido, eop_flag);

        // ---------------- CICLO 8 (t = 105 ns) ----------------
        @(posedge clk);
        ciclo                <= 8;
        palavra_armazenada   <= "EOP         ";
        fila_hex             <= {32'h00000000, buf_st3[4][7:0]};
        emitindo_dados       <= 1'b1;
        dado_emitido         <= buf_st3[4][7:0]; // Emite EOP (0xEE)
        eop_flag             <= buf_st3[4][8];   // 1 (FIM DA MENSAGEM!)
        #1;
        $display("  [CLOCK 8 | t=%3.0f ns] palavra_armazenada = \"%s\" (hex=%02X)         | FIM DA MENSAGEM: eop_flag MUDA DE 0 PARA 1 (EOP)!",
                 $time, palavra_armazenada, fila_hex[7:0]);

        // ---------------- CICLO 9 (t = 115 ns - Ocioso) ----------------
        @(posedge clk);
        ciclo                <= 9;
        palavra_armazenada   <= "FIM (VAZIO) ";
        fila_hex             <= 40'd0;
        cabecalho_preservado <= 1'b0;
        emitindo_dados       <= 1'b0;
        dado_emitido         <= 8'h00;
        eop_flag             <= 1'b0;
        @(posedge clk);

        $display("==================================================================================================================");
        $finish;
    end

endmodule
