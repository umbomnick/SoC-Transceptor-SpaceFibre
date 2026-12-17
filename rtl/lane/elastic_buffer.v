// ============================================================================
// Projeto: SoC Transceptor SpaceFibre
// Arquivo: rtl/lane/elastic_buffer.v
// Padrao : ECSS-E-ST-50-11C (Clausula 5.5.3)
// Funcao : Elastic Buffer Dual-Clock Assincrono (CDC com ponteiros Gray) em
//          nivel de palavra de 32 bits para compensacao de deriva de clock
//          (+-100 ppm) entre rx_clk (CDR/SerDes) e clk local por insercao /
//          remocao atomica de SKIP ({D31.3, D31.3, D14.6, K28.7}, DeltaRD = 0).
// ============================================================================
`timescale 1ns / 1ps

module elastic_buffer #(
    parameter DEPTH          = 8,   // Deve ser potencia de 2 (padrao 8 palavras)
    parameter HIGH_WATERMARK = 6,   // Deleta SKIP quando ocupacao >= 6
    parameter LOW_WATERMARK  = 1,   // Insere SKIP quando ocupacao <= 1
    parameter START_LEVEL    = 3    // Acumulo inicial antes de liberar leitura
)(
    // Dominio de Escrita (Clock recuperado RX / SerDes rx_usrclk)
    input  wire        wr_clk,
    input  wire        wr_rst_n,
    input  wire        wr_flush,       // Limpeza sincrona no dominio de escrita
    input  wire        wr_en,          // Pulso de escrita (1 palavra a cada 4 ciclos RX)
    input  wire [31:0] din_word,
    input  wire [3:0]  din_k,
    input  wire        din_err,
    output wire        full,
    output wire [3:0]  wr_fill_count,
    output reg         skip_deleted,

    // Dominio de Leitura (Clock local da FPGA/ASIC / tx_clk)
    input  wire        rd_clk,
    input  wire        rd_rst_n,
    input  wire        rd_flush,       // Limpeza sincrona no dominio de leitura
    output reg         dout_valid,     // Pulso de leitura (1 palavra a cada 4 ciclos locais)
    output reg  [31:0] dout_word,
    output reg  [3:0]  dout_k,
    output reg         dout_err,
    output wire        empty,
    output wire [3:0]  fill_count,     // Ocupacao observada no dominio de leitura
    output reg         skip_inserted
);

    localparam [31:0] WORD_SKIP = 32'h7F7F_CEFC; // {D31.3, D31.3, D14.6, K28.7}
    localparam [3:0]  K_SKIP    = 4'b0001;
    localparam        PTR_W     = $clog2(DEPTH); // 3 para DEPTH=8

    // Funcoes auxiliares Binario <-> Codigo Gray (largura PTR_W+1 = 4 bits)
    function [PTR_W:0] bin2gray(input [PTR_W:0] b);
        begin
            bin2gray = b ^ (b >> 1);
        end
    endfunction

    function [PTR_W:0] gray2bin(input [PTR_W:0] g);
        integer idx;
        begin
            gray2bin[PTR_W] = g[PTR_W];
            for (idx = PTR_W - 1; idx >= 0; idx = idx - 1)
                gray2bin[idx] = gray2bin[idx + 1] ^ g[idx];
        end
    endfunction

    // Memoria circular de palavras de 37 bits {err, k[3:0], word[31:0]}
    reg [36:0] mem [0:DEPTH-1];

    // Ponteiros em codigo Gray compartilhados entre os dois dominios (declarados antes do uso)
    reg [PTR_W:0] wr_ptr_bin, wr_ptr_gray;
    reg [PTR_W:0] rd_ptr_bin, rd_ptr_gray;

    // ------------------------------------------------------------------------
    // Dominio de Escrita (wr_clk)
    // ------------------------------------------------------------------------
    reg [PTR_W:0] rd_gray_w1, rd_gray_w2;

    wire [PTR_W:0] rd_bin_in_wr = gray2bin(rd_gray_w2);
    wire [PTR_W:0] wr_occ       = wr_ptr_bin - rd_bin_in_wr;

    assign wr_fill_count = wr_occ;
    assign full          = (wr_occ >= DEPTH[PTR_W:0]);

    wire is_skip_in = !din_err && (din_k == K_SKIP) && (din_word == WORD_SKIP);
    wire do_del     = wr_en && is_skip_in && (wr_occ >= HIGH_WATERMARK[PTR_W:0]);
    wire do_wr      = wr_en && !do_del && !full;

    wire [PTR_W:0] wr_ptr_bin_next = wr_ptr_bin + {{PTR_W{1'b0}}, 1'b1};

    always @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_ptr_bin   <= {(PTR_W+1){1'b0}};
            wr_ptr_gray  <= {(PTR_W+1){1'b0}};
            rd_gray_w1   <= {(PTR_W+1){1'b0}};
            rd_gray_w2   <= {(PTR_W+1){1'b0}};
            skip_deleted <= 1'b0;
        end else if (wr_flush) begin
            wr_ptr_bin   <= {(PTR_W+1){1'b0}};
            wr_ptr_gray  <= {(PTR_W+1){1'b0}};
            rd_gray_w1   <= {(PTR_W+1){1'b0}};
            rd_gray_w2   <= {(PTR_W+1){1'b0}};
            skip_deleted <= 1'b0;
        end else begin
            // Sincronizador CDC de 2 estagios: rd_ptr_gray (rd_clk) -> wr_clk
            rd_gray_w1   <= rd_ptr_gray;
            rd_gray_w2   <= rd_gray_w1;
            skip_deleted <= do_del;

            if (do_wr) begin
                mem[wr_ptr_bin[PTR_W-1:0]] <= {din_err, din_k, din_word};
                wr_ptr_bin                 <= wr_ptr_bin_next;
                wr_ptr_gray                <= bin2gray(wr_ptr_bin_next);
            end
        end
    end

    // ------------------------------------------------------------------------
    // Dominio de Leitura (rd_clk)
    // ------------------------------------------------------------------------
    reg [PTR_W:0] wr_gray_r1, wr_gray_r2;
    reg [1:0]     rd_phase;
    reg           started;

    wire [PTR_W:0] wr_bin_in_rd = gray2bin(wr_gray_r2);
    wire [PTR_W:0] rd_occ       = wr_bin_in_rd - rd_ptr_bin;

    assign fill_count = rd_occ;
    assign empty      = (rd_occ == {(PTR_W+1){1'b0}});

    wire rd_tick = started && (rd_phase == 2'd3);
    wire do_ins  = rd_tick && (rd_occ <= LOW_WATERMARK[PTR_W:0]);
    wire do_rd   = rd_tick && !do_ins && !empty;

    wire [PTR_W:0] rd_ptr_bin_next = rd_ptr_bin + {{PTR_W{1'b0}}, 1'b1};

    always @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_ptr_bin    <= {(PTR_W+1){1'b0}};
            rd_ptr_gray   <= {(PTR_W+1){1'b0}};
            wr_gray_r1    <= {(PTR_W+1){1'b0}};
            wr_gray_r2    <= {(PTR_W+1){1'b0}};
            rd_phase      <= 2'd0;
            started       <= 1'b0;
            dout_valid    <= 1'b0;
            dout_word     <= 32'd0;
            dout_k        <= 4'd0;
            dout_err      <= 1'b0;
            skip_inserted <= 1'b0;
        end else if (rd_flush) begin
            rd_ptr_bin    <= {(PTR_W+1){1'b0}};
            rd_ptr_gray   <= {(PTR_W+1){1'b0}};
            wr_gray_r1    <= {(PTR_W+1){1'b0}};
            wr_gray_r2    <= {(PTR_W+1){1'b0}};
            rd_phase      <= 2'd0;
            started       <= 1'b0;
            dout_valid    <= 1'b0;
            skip_inserted <= 1'b0;
        end else begin
            // Sincronizador CDC de 2 estagios: wr_ptr_gray (wr_clk) -> rd_clk
            wr_gray_r1    <= wr_ptr_gray;
            wr_gray_r2    <= wr_gray_r1;
            dout_valid    <= 1'b0;
            skip_inserted <= do_ins;

            if (!started) begin
                if (rd_occ >= START_LEVEL[PTR_W:0]) begin
                    started  <= 1'b1;
                    rd_phase <= 2'd0;
                end
            end else begin
                rd_phase <= rd_phase + 2'd1;
            end

            if (do_ins) begin
                dout_valid <= 1'b1;
                dout_word  <= WORD_SKIP;
                dout_k     <= K_SKIP;
                dout_err   <= 1'b0;
            end else if (do_rd) begin
                dout_valid  <= 1'b1;
                dout_word   <= mem[rd_ptr_bin[PTR_W-1:0]][31:0];
                dout_k      <= mem[rd_ptr_bin[PTR_W-1:0]][35:32];
                dout_err    <= mem[rd_ptr_bin[PTR_W-1:0]][36];
                rd_ptr_bin  <= rd_ptr_bin_next;
                rd_ptr_gray <= bin2gray(rd_ptr_bin_next);
            end
        end
    end

endmodule
