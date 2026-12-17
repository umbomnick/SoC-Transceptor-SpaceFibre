#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p build waves

SIM=$(command -v iverilog 2>/dev/null || echo /tools/iverilog/bin/iverilog)
VVP=$(command -v vvp      2>/dev/null || echo /tools/iverilog/bin/vvp)
FLAGS="-g2012"

LOG="resultados_simulacao.log"
: > "$LOG"

run_tb() {
    local name="$1"
    shift
    echo ">>> Compilando e executando $name ..." | tee -a "$LOG"
    "$SIM" $FLAGS -o "build/${name}.vvp" "$@"
    "$VVP" "build/${name}.vvp" | tee -a "$LOG"
    echo "" | tee -a "$LOG"
}

run_tb 01_network \
    ../rtl/network/sf_network.v \
    tb_01_network_routing.v

run_tb 02_scrambler_crc \
    ../rtl/datalink/sf_scrambler.v \
    ../rtl/datalink/sf_crc16.v \
    ../rtl/datalink/sf_crc8.v \
    tb_02_datalink_scrambler_crc.v

run_tb 03_datalink_vcb_fct \
    ../rtl/datalink/sf_datalink.v \
    ../rtl/datalink/sf_fifo.v \
    ../rtl/datalink/sf_scrambler.v \
    ../rtl/datalink/sf_crc16.v \
    ../rtl/datalink/sf_crc8.v \
    tb_03_datalink_framing_vcb_fct.v

run_tb 04_elastic_buffer \
    ../rtl/lane/elastic_buffer.v \
    tb_04_lane_elastic_buffer_skip.v

run_tb 05_lane_submod \
    ../rtl/lane/encoder_8b10b.v \
    ../rtl/lane/encoder_5b6b.v \
    ../rtl/lane/encoder_3b4b.v \
    ../rtl/lane/decoder_8b10b.v \
    ../rtl/lane/decoder_6b5b.v \
    ../rtl/lane/decoder_4b3b.v \
    ../rtl/lane/word_aligner.v \
    ../rtl/lane/llcw_processor.v \
    ../rtl/lane/rxerr_counter.v \
    tb_05_lane_8b10b_llcw_align.v

run_tb 06_lane_lism_pol \
    ../rtl/lane/spacefibre_lane_top.v \
    ../rtl/lane/fsm_layer.sv \
    ../rtl/lane/word_aligner.v \
    ../rtl/lane/rx_word_sync.v \
    ../rtl/lane/elastic_buffer.v \
    ../rtl/lane/encoder_8b10b.v \
    ../rtl/lane/encoder_5b6b.v \
    ../rtl/lane/encoder_3b4b.v \
    ../rtl/lane/decoder_8b10b.v \
    ../rtl/lane/decoder_6b5b.v \
    ../rtl/lane/decoder_4b3b.v \
    ../rtl/lane/llcw_processor.v \
    ../rtl/lane/rxerr_counter.v \
    tb_06_lane_lism_and_polarity.v

echo "=== TODAS AS 6 SIMULACOES RTL CONCLUIDAS COM SUCESSO! ===" | tee -a "$LOG"
