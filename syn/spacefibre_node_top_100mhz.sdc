# ============================================================================
# SDC - SpaceFibre Node Top (Network + Data Link + Lane) - ECSS-E-ST-50-11C
# Alvo nominal: 100 MHz (10.0 ns -> 1.0 Gbps na PHY SerDes 10b, Dual-Clock CDC)
# ============================================================================
create_clock -name clk    -period 10.0 [get_ports clk]
create_clock -name rx_clk -period 10.0 [get_ports rx_clk]

set_clock_uncertainty 0.25 [get_clocks {clk rx_clk}]
set_clock_transition  0.15 [get_clocks {clk rx_clk}]

# Dominios assincronos (tx/sys clk vs rx_clk recuperado pelo CDR/HSSL; CDC via Gray/2-FF)
set_clock_groups -asynchronous -group [get_clocks clk] -group [get_clocks rx_clk]

# Orcamento de 20% do periodo (2.0 ns) para interfaces externas em seus respectivos dominios
set_input_delay  -clock rx_clk 2.0 [get_ports rx_10b_symbol*]
set_input_delay  -clock clk    2.0 [delete_from_list [all_inputs] [get_ports {clk rx_clk rst_n pll_lock loss_of_signal rx_10b_symbol*}]]
set_output_delay -clock clk    2.0 [all_outputs]

# Entradas assincronas sincronizadas internamente por 2 FFs
set_false_path -from [get_ports {rst_n pll_lock loss_of_signal}]

set_driving_cell -lib_cell sky130_fd_sc_hd__buf_2 -pin X [delete_from_list [all_inputs] [get_ports {clk rx_clk}]]
set_load 0.035 [all_outputs]
