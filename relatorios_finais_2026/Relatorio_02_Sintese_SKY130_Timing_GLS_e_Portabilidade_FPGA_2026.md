# RELATÓRIO TÉCNICO 2 — SÍNTESE LÓGICA SKY130, ANÁLISE DE TEMPORIZAÇÃO (OPENSTA), SIMULAÇÃO GATE-LEVEL (GLS), REPRODUTIBILIDADE E PORTABILIDADE FPGA/ASIC

| Campo | Descrição |
| :--- | :--- |
| **Projeto / IP Core** | SoC Transceptor SpaceFibre — Núcleo Digital Unificado (`spacefibre_node_top`) |
| **Instituições** | CTI Renato Archer / Instituto iRede |
| **Autores** | Carlos Oliveira, Cristiano Brito |
| **Norma de Referência** | ECSS-E-ST-50-11C (*SpaceFibre — Very high-speed serial link*, 15 de maio de 2019) |
| **PDK / Biblioteca Alvo** | SkyWater SKY130 HD (`sky130_fd_sc_hd__tt_025C_1v80.lib`, 130 nm, 1,8 V, 25 °C) |
| **Alvo Secundário (Prototipagem)** | FPGA Espacial NanoXplore NG-ULTRA (`28 nm` rad-hard, SerDes HSSL) |
| **Arquitetura de Clock** | **Dual-Clock Assíncrono (CDC)** — `clk` (sistema/TX) × `rx_clk` (CDR recuperado) |
| **Ferramentas Utilizadas** | Yosys `0.69+75`, OpenSTA, Icarus Verilog (`-g2012`), GTKWave `3.3.128`, OpenLane |
| **Marco** | Fechamento Técnico Anual — Dezembro de 2026 (Revisão Pós-Upgrade CDC/FPGA) |

---

## 1. Resumo Executivo de Implementação Física e Verificação Pós-Síntese

O núcleo digital unificado (`spacefibre_node_top`, integrando **Network Layer + Data Link Layer + Lane Layer** em 20 arquivos Verilog/SystemVerilog, `3.607` linhas totais) — já atualizado com **FIFO assíncrona Dual-Clock com ponteiros Gray**, **gating `pll_lock` com sincronizador 2-FF** e **`TIMER_CLEAR_LIMIT = 250` (`≥ 2,0 µs` @ `125 MHz`)** — foi ressintetizado integralmente com ferramentas *open-source* para a biblioteca padrão **SkyWater SKY130 High Density (`sky130_fd_sc_hd`)**, reparado eletricamente quanto a fanout e drive de saída (preservando as duas árvores de clock `clk` e `rx_clk`), validado por **Análise Estática de Temporização Dual-Clock (OpenSTA)** em `100 MHz / 1,00 Gbps` e `125 MHz / 1,25 Gbps`, e comprovado funcionalmente por **Simulação Gate-Level Pós-Síntese (GLS)** em todos os 9 cenários normativos (`C1–C9`).

| Indicador de Implementação | Resultado Alcançado (Real Pós-CDC) | Meta / Referência | Status |
| :--- | :---: | :---: | :---: |
| **Área Total Pós-Síntese (`netlist`)** | `80.862,55 µm²` (`0,081 mm²`) | Sem macros SRAM externas | **APROVADO** |
| **Área Total Pós-Reparo de Fanout (`netlist_rfo`)** | `86.568,03 µm²` (`0,087 mm²`) | `max_fanout ≤ 10` (`+1,49%` vs. pré-CDC) | **APROVADO** |
| **Total de Células Padrão / Flip-Flops** | `7.583` células (`1.749` FFs + `806` buffers) | 100% *standard cells* SKY130 | **APROVADO** |
| **Timing Setup @ 100 MHz (`1,00 Gbps`)** | `clk WNS = +3,594 ns` \| `rx_clk = +5,159 ns` | `WNS ≥ 0 ns`, `TNS = 0,00 ns` | **MET** |
| **Timing Setup @ 125 MHz (`1,25 Gbps`)** | `clk WNS = +2,394 ns` \| `rx_clk = +3,559 ns` | `WNS ≥ 0 ns`, `TNS = 0,00 ns` | **MET** |
| **Timing Hold / Removal @ 100 e 125 MHz** | `Hold = +0,114 ns` \| `Removal = +0,029 ns` | `min slack ≥ 0 ns` | **MET** |
| **Frequência Máxima — Domínio `clk` (`f_max`)** | **`179,64 MHz`** (`period_min = 5,57 ns`) | `≥ 125 MHz` (`+43,7%` de margem) | **MET** |
| **Frequência Máxima — Domínio `rx_clk` (`f_max`)** | **`280,70 MHz`** (`period_min = 3,56 ns`) | `≥ 125 MHz` (`+124,6%` de margem) | **MET** |
| **Violações DRC (`max_slew`, `max_cap`, `max_fanout`)** | **`0` violações** | `0` violações | **LIMPO** |
| **Simulação Gate-Level Pós-Síntese (GLS)** | **`9 / 9` cenários (`C1–C9`) PASS** (`1.110` pacotes) | Equivalência 100% com RTL | **APROVADO** |

---

## 2. Fluxo de Síntese Lógica no Yosys e Reparo de Fanout (SKY130 HD)

### 2.1 Pipeline de Síntese (`syn/sintese_sky130.tcl`)

A síntese lógica é conduzida pelo script [`syn/sintese_sky130.tcl`](../syn/sintese_sky130.tcl) sobre todos os 20 arquivos listados em `files.f` utilizando **Yosys `0.69+75`**:

1. **Preparação da Biblioteca (`dont_use`):** O script restaurado [`scripts/mark_dont_use.py`](../scripts/mark_dont_use.py) filtra células problemáticas ou de drive insuficiente da `sky130_fd_sc_hd__tt_025C_1v80.lib` gerando `build/sky130_fd_sc_hd__tt_025C_1v80_dontuse.lib`.
2. **Leitura e Hierarquia:** `read_verilog -sv` lê os 19 arquivos `.v` e `fsm_layer.sv`; `hierarchy -check -top spacefibre_node_top` valida todas as conexões e parâmetros padrão (`MAX_FRAME_BYTES=16`, `RX_FRAMES=4`, `N_ROUTES=4`, `HANDSHAKE_WORDS=1023`, `TIMER_CLEAR_LIMIT=250`, `DATA_SCRAMBLED_EN=1`).
3. **Síntese Genérica e Achatamento:** `synth -top spacefibre_node_top` seguido de `flatten` e `opt -full` otimiza lógica entre fronteiras de módulos, preservando íntegras as cadeias de sincronização 2-FF de CDC entre `clk` e `rx_clk`.
4. **Mapeamento Tecnológico (SKY130 HD):**
   - `dfflibmap -liberty $LIB`: mapeia elementos sequenciais em flip-flops da SKY130 HD (`edfxtp_1` com enable, `dfrtp_1` com reset assíncrono ativo-baixo e `dfstp_1` com preset assíncrono ativo-baixo para seeds `0xFFFF`).
   - `abc -D 8000 -liberty $LIB`: mapeia e otimiza a lógica combinacional com alvo de atraso de `8.000 ps` (`125 MHz`), garantindo fechamento simultâneo em `100 MHz` e `125 MHz`.
5. **Higienização para Netlist Estrutural:** `setundef -zero`, `hilomap` (`sky130_fd_sc_hd__conb_1`), `splitnets`, `opt_clean -purge`, `check` e exportação limpa via `write_verilog -noattr -noexpr -nohex -nodec` em `syn/netlist_spacefibre_node_sky130.v` (`31,61 s` de tempo total, pico de memória de `118,29 MB`).

### 2.2 Reparo Elétrico de Fanout Dual-Clock e Bufferização de Saídas (`netlist_rfo`)

A etapa `make repair` executa [`scripts/repair_fanout.py`](../scripts/repair_fanout.py), atualizado com `--skip clk rx_clk` para **nunca inserir buffers de dados em nenhuma das duas árvores de clock (`clk` ou `rx_clk`)**. Para as demais redes de alto fanout (especialmente resets sincronizados `rst_dl_n` / `rst_int_n` / `rst_rx_sync`, sinais de controle e barramentos), o script constrói árvores balanceadas de buffers `sky130_fd_sc_hd__buf_4` (`217` redes reparadas, `668` buffers, **`max_fanout ≤ 10`**) e insere `138` buffers `sky130_fd_sc_hd__buf_2` nas portas de saída (`--buffer-outputs`), produzindo a netlist final [`syn/netlist_spacefibre_node_sky130_rfo.v`](../syn/netlist_spacefibre_node_sky130_rfo.v).

### 2.3 Estatísticas Reais de Área e Distribuição de Células SKY130 HD

| Métrica | Pós-Síntese (`netlist`) | Pós-Reparo (`netlist_rfo`) | Delta / Observação |
| :--- | :---: | :---: | :--- |
| **Total de Células Padrão** | `6.777` | `7.583` | `+806` buffers (`668 buf_4` + `138 buf_2`, `+11,9%`) |
| **Flip-Flops Totais** | `1.749` | `1.749` | `962 edfxtp_1` + `677 dfrtp_1` + `110 dfstp_1` (`+38` FFs de CDC/`pll_lock`) |
| **Área Total (`spacefibre_node_top`)** | `80.862,55 µm²` (`0,081 mm²`) | `86.568,03 µm²` (`0,087 mm²`) | `+5.705,47 µm²` (`+7,1%` pelo reparo de fanout) |
| **Área Sequencial (Flip-Flops)** | `48.719,23 µm²` (`60,25%`) | `48.719,23 µm²` (`56,28%`) | Dominada por `vcb_mem` (576b) + `elastic_buffer` (296b) + `u_txq` + CDC |
| **Custo de Área do Upgrade CDC/FPGA** | — | `+1.273,73 µm²` (`+1,49%`) | Comparação direta vs. versão *single-clock* (`85.294,30 µm²`) |
| **Macros SRAM Externas** | `0` | `0` | 100% implementável em fluxo digital puro *standard-cell* |

#### Principais Células Padrão na Netlist Final Reparada (`netlist_spacefibre_node_sky130_rfo.v`)

| Célula SKY130 HD | Instâncias | Função Predominante no Circuito |
| :--- | :---: | :--- |
| `sky130_fd_sc_hd__edfxtp_1` | `962` | Flip-flops com *clock enable* (`vcb_mem`, `elastic_buffer`, `u_txq`, `rt_addr`) |
| `sky130_fd_sc_hd__dfrtp_1` | `677` | Flip-flops com reset assíncrono para `0` (FSMs, contadores, pipelines, sincronizadores 2-FF de CDC) |
| `sky130_fd_sc_hd__buf_4` | `668` | Árvores de fanout (`max_fanout = 10`) inseridas pelo estágio de reparo |
| `sky130_fd_sc_hd__nand2_1` / `nor2_1` | `665` / `605` | Lógica combinacional de controle, decodificação 8B/10B e multiplexação |
| `sky130_fd_sc_hd__xnor2_1` / `xor2_1` | `533` / `302` | Árvores XOR do **Scrambler Galois**, **CRC-16 ITU**, **CRC-8** e conversão **Binário ↔ Gray** |
| `sky130_fd_sc_hd__a21oi_1` / `o21ai_0` | `392` / `348` | Portas compostas AOI/OAI de baixa área (seletores de palavra TX/RX) |
| `sky130_fd_sc_hd__buf_2` | `138` | Buffers de drive dedicados inseridos em todas as portas de saída |
| `sky130_fd_sc_hd__dfstp_1` | `110` | Flip-flops com *preset* assíncrono para `1` (sementes `16'hFFFF` do Scrambler e CRC-16) |

---

## 3. Análise Estática de Temporização Dual-Clock — OpenSTA (`100 MHz` e `125 MHz`)

### 3.1 Restrições de Tempo Dual-Clock Aplicadas (`syn/spacefibre_node_top_{100,125}mhz.sdc`)

As análises estáticas foram executadas por [`syn/run_sta.tcl`](../syn/run_sta.tcl) sobre a netlist reparada (`netlist_spacefibre_node_sky130_rfo.v`) na biblioteca `sky130_fd_sc_hd__tt_025C_1v80.lib` com restrições explícitas de dois domínios assíncronos:

- **Relógio de Sistema/TX (`clk`) e Relógio Recuperado do CDR (`rx_clk`):** Período `10,0 ns` (`100 MHz` → `1,00 Gbps`) e `8,0 ns` (`125 MHz` → `1,25 Gbps`).
- **Isolamento Assíncrono (CDC):** `set_clock_groups -asynchronous -group {clk} -group {rx_clk}`, refletindo a arquitetura com ponteiros Gray em `elastic_buffer.v` e sincronizadores 2-FF nos cruzamentos entre `rx_clk` e `clk`.
- **Incerteza e Transição de Clock:** `clock_uncertainty = 0,25 ns` (`250 ps`) e `clock_transition = 0,15 ns` (`150 ps`) aplicados a ambos os relógios.
- **Orçamento de I/O Externo:** `20%` do período tanto na entrada quanto na saída (`2,0 ns` @ `100 MHz`; `1,6 ns` @ `125 MHz`), com `rx_10b_symbol[9:0]` referenciado exclusivamente a `rx_clk` e todas as demais portas funcionais referenciadas a `clk`.
- **Modelo Elétrico de Fronteira:** `driving_cell = sky130_fd_sc_hd__buf_2` nas entradas e carga capacitiva `set_load = 0,035 pF` (`35 fF`) em todas as saídas.
- **Entradas Assíncronas Sincronizadas Internamente:** `set_false_path -from [get_ports {rst_n pll_lock loss_of_signal}]` (todos os três passam por sincronizadores 2-FF dedicados; a liberação interna dos resets sincronizados continua verificada por *Recovery/Removal*).

### 3.2 Resultados Consolidados de Timing (`syn/relatorio_sta_100mhz.log` e `125mhz.log`)

| Verificação OpenSTA | `100 MHz` (`10,0 ns` / `1,00 Gbps`) | `125 MHz` (`8,0 ns` / `1,25 Gbps`) | Status |
| :--- | :---: | :---: | :---: |
| **Setup Domínio `clk` — I/O Crítico (`WNS max`)** | **`+3,594 ns`** | **`+2,394 ns`** | **MET** |
| **Setup Domínio `clk` — Interno FF → FF** | **`+4,433 ns`** | **`+2,433 ns`** | **MET** |
| **Setup Domínio `rx_clk` (`rx_10b_symbol → FF`)** | **`+5,159 ns`** | **`+3,559 ns`** | **MET** |
| **Total Negative Slack — Setup (`TNS max`)** | `0,00 ns` | `0,00 ns` | **MET** |
| **Hold — Domínios `clk` e `rx_clk`** | **`+0,114 ns`** | **`+0,114 ns`** | **MET** |
| **Removal (Reset Sincronizado em `rx_clk`)** | **`+0,029 ns`** | **`+0,029 ns`** | **MET** |
| **Recovery (Reset Sincronizado em `clk`)** | **`+9,111 ns`** | **`+7,111 ns`** | **MET** |
| **Frequência Máxima — `clk` (`f_max`)** | `5,57 ns` / **`179,64 MHz`** | `5,57 ns` / **`179,64 MHz`** | **+43,7% folga** |
| **Frequência Máxima — `rx_clk` (`f_max`)** | `3,56 ns` / **`280,70 MHz`** | `3,56 ns` / **`280,70 MHz`** | **+124,6% folga** |
| **Violações DRC (`max_slew`, `max_cap`, `max_fanout`)** | **`0`** | **`0`** | **LIMPO** |

### 3.3 Análise dos Caminhos Críticos Reais Reportados pelo OpenSTA

1. **Caminho Crítico Global no Domínio `clk` (I/O Combinacional — `h_tx_data[7] → h_tx_ready`):**
   - **Origem/Destino:** Porta de entrada `h_tx_data[7]` → consulta combinacional `lookup_ecss()` + `tx_hdr_strip` em `sf_network.v` → porta de saída `h_tx_ready`.
   - **Atraso Real (`125 MHz`):** `1,600 ns` (input delay) + `2,156 ns` (12 estágios SKY130 até `_rfoob14_/X buf_2`) = **`3,756 ns`** de chegada contra `6,150 ns` requeridos → **folga de `+2,394 ns` (MET)**.
   - *Observação de engenharia:* Caso o barramento externo do SoC imponha atrasos maiores nos pinos de I/O, registrar `h_tx_ready` ou isolar `lookup_ecss` em 1 ciclo de pipeline ampliará ainda mais a folga de fronteira.
2. **Caminho Crítico Interno no Domínio `clk` (FF → FF — `_10935_ → _10771_`):**
   - Atravessa cadeias XOR/XNOR do cálculo paralelo de 32 bits do **Scrambler Galois / CRC-16** na Data Link, fechando com **`+2,433 ns`** em `125 MHz` (**`f_max = 179,64 MHz`**).
3. **Caminho Crítico no Domínio `rx_clk` (`rx_10b_symbol[8] → _11615_`):**
   - Percorre a lógica de entrada do **Word Aligner + Decodificador 8B/10B** na fronteira do domínio recuperado do CDR, chegando em **`4,094 ns`** contra `7,653 ns` requeridos em `125 MHz` → **folga de `+3,559 ns` (`f_max = 280,70 MHz`)**.
4. **Caminhos de Recovery (`clk`) e Removal (`rx_clk`) dos Resets Sincronizados:**
   - Em `clk`, a árvore de 2 níveis de buffers `buf_4` (`_rfob189_ → _rfob21_`) entrega o reset sincronizado em **`0,800 ns`**, fechando *Recovery* com **`+7,111 ns`** em `125 MHz`.
   - Em `rx_clk`, o reset sincronizado `rst_rx_sync` (`_11005_ → _rfob267_ → _rfob261_ → _11626_/RESET_B`) fecha *Removal* positivamente (**`+0,029 ns`**).

### 3.4 Limitações da STA Pré-Layout (Próxima Etapa de Sign-Off)

A análise atual foi fechada em **corner nominal (`tt_025C_1v80`) pré-layout** (sem parasitários de metal/interconexão `SPEF` e sem árvore de clock física `CTS`). Para *tape-out* em SKY130, será obrigatório repetir o OpenSTA após *Place & Route* no OpenLane nos corners extremos **PVT** (`ss_100C_1v60` para Setup e `ff_n40C_1v95` para Hold/Removal) com parasitários extraídos, garantindo atenção especial ao *Removal* de `rst_rx_sync` após a inserção física de CTS.

---

## 4. Simulação Gate-Level Pós-Síntese (GLS SKY130 — `syn/relatorio_gls_sky130.log`)

Para comprovar que a síntese lógica no Yosys e o reparo de fanout Dual-Clock preservaram 100% do comportamento funcional do RTL — incluindo os sincronizadores 2-FF de `pll_lock`, a FIFO assíncrona com ponteiros Gray e o novo `TIMER_CLEAR_LIMIT = 250` —, a netlist estrutural **`syn/netlist_spacefibre_node_sky130_rfo.v`** (composta exclusivamente de células primitivas `sky130_fd_sc_hd__*` com atraso unitário `#1`) foi simulada no testbench completo de sistema de 2 nós (`tb/tb_spacefibre_system.v`, comando `make gls`).

| Cenário | Descrição do Teste Pós-Síntese (2 Nós SKY130 Conectados) | Evidência Real Capturada (`relatorio_gls_sky130.log`) | Resultado |
| :---: | :--- | :--- | :---: |
| **C1** | Inicialização completa ECSS (`ClearLine 2 µs` + `1023× INIT1` + `INIT2` + `INIT3` + `4× FCT`) | Lanes A e B em `Active`, `link_up=1`, `DataScrambled` negociado, `4` créditos iniciais; **link pronto em `4.260` ciclos** | **PASS** |
| **C2** | Pacote único A → B com `EOP (K29.7)`, `Fill (K27.7)` e `CRC-16` | B recebeu pacote íntegro; `A tx_link=1`, `B rx_link=1` | **PASS** |
| **C3** | Tráfego bidirecional aleatório (`300` pacotes por sentido) | `600` pacotes íntegros e em ordem; `0` erros CRC-16/CRC-8/SEQ/`RXERR`; quadros `A tx=250 rx=233` \| `B tx=233 rx=250` | **PASS** |
| **C4** | *Backpressure* prolongado no Host B | Créditos FCT de A esgotados retendo a fonte sem descarte; entrega integral e restauração `tx_credit = 4` ao liberar Host B | **PASS** |
| **C5** | Roteamento Logical + Path Addressing (ECSS 5.8.3) | Loopback local `+3` pacotes (`cnt_tx_local=+3`), descarte em A (`cnt_drop=+1`), erro de rota em B (`cnt_misroute=+1`), Path `0x01` íntegro | **PASS** |
| **C6** | Injeção de erros de bit no canal A → B | Zero pacotes corrompidos entregues com `EOP`; B detectou `frame_err=3, rxerr=6` (`perdidos A1=3`) e truncou `2` pacotes com `EEP`; link permaneceu `Active` | **PASS** |
| **C7** | Perda de sinal (`loss_of_signal`) em B e recuperação automática | B saiu de `Active` e recuperou automaticamente (`ClearLine 2 µs + 1023 palavras`) em **`4.548` ciclos** após retorno do sinal, sem lixo | **PASS** |
| **C8** | Tráfego limpo pós-recuperação (`100 + 100` pacotes) | `200` pacotes entregues íntegros em ambos os sentidos | **PASS** |
| **C9** | Inversão de polaridade diferencial `RXp/RXn` no canal A → B | Nó B detectou `iINIT1`, ativou `InvertRxPolarity` e entregou **`30 + 30` pacotes** sem erro sobre o par invertido | **PASS** |

- **Totais consolidados da GLS (`744,165 µs` simulados):** `1.110` pacotes enviados, `1.103` entregues íntegros, `7` não entregues (estritamente nos cenários de injeção de falha `C6`/`C7`), truncados `A=1, B=2`, zero entrega silenciosa de dados corrompidos (`RESULTADO FINAL: [PASS]`).

---

## 5. Guia Completo de Reprodutibilidade e Estrutura do Repositório

### 5.1 Mapa de Diretórios para Handoff

```text
SoC-Transceptor-SpaceFibre/
├── rtl/                       # 20 módulos sintetizáveis (3.607 linhas): top/, network/, datalink/, lane/
├── scripts/                   # Scripts de síntese/reparo restaurados: mark_dont_use.py, repair_fanout.py (--skip clk rx_clk)
├── files.f                    # Lista canônica de compilação RTL
├── config.json                # Configuração base OpenLane (SKY130A, sky130_fd_sc_hd, FP_CORE_UTIL=40)
├── Makefile                   # Automação completa: sim, regress, synth, repair, sta, gls, all, wave_*
├── tb/                        # Testbenches de sistema (C1..C9), vetores áureos ECSS e demos GTKWave
├── simulacoes_rtl/            # Suíte unitária por função (6 testbenches, 32/32 PASS, run_all.sh, waves/)
├── syn/                       # Scripts Yosys/OpenSTA, SDCs Dual-Clock (100/125 MHz), netlists SKY130 e logs STA/GLS
├── docs/                      # Norma ECSS-E-ST-50-11C, especificação técnica e ICD preliminar
└── relatorios_finais_2026/    # Relatórios Técnicos 1 e 2 (.md/.docx/.pdf) + evidencias_gtkwave/ (9 PNGs reais)
```

### 5.2 Comandos Reprodutíveis (100% Executáveis do Zero)

```bash
# 1. Suíte unitária completa por função (32/32 PASS + 6 VCDs, incluindo CDC Dual-Clock real e pll_lock)
cd simulacoes_rtl && ./run_all.sh

# 2. Regressão completa (18 vetores ECSS + Lane TB + 5 seeds 16B + 256B nominal @ 125 MHz)
make regress

# 3. Demos didáticas interativas no GTKWave (com cursores e nomes ASCII prontos)
make wave_path      # Network: Path Addressing 3 saltos
make wave_logical   # Network: Logical Addressing (0x2A preservado)
make wave_flag      # Data Link: ciclo de h_tx_flag / EOP
make wave_lism      # Lane: LISM ClearLine -> Started -> INIT2 -> INIT3 -> Active

# 4. Fluxo completo SKY130 reproduzível do zero (Yosys -> Fanout Repair Dual-Clock -> OpenSTA -> GLS)
make synth
make repair
make sta
make gls
```

> **Status de Reprodutibilidade:** Os scripts [`scripts/mark_dont_use.py`](../scripts/mark_dont_use.py) e [`scripts/repair_fanout.py`](../scripts/repair_fanout.py) foram restaurados e atualizados para arquitetura Dual-Clock (`clk` + `rx_clk`). Todo o fluxo (`make regress && make synth && make repair && make sta && make gls`) foi executado de ponta a ponta com **0 erros**, encontrando-se pronto para versionamento e tag de fechamento anual (`v1.0-fechamento-2026`).

---

## 6. Roteiro Técnico de Portabilidade: FPGA NanoXplore NG-ULTRA e ASIC OpenLane/GDSII

### 6.1 Prontidão para Prototipagem em FPGA Espacial (NanoXplore NG-ULTRA — 28 nm)

As três modificações arquiteturais críticas de RTL necessárias para levar o núcleo digital à FPGA **NanoXplore NG-ULTRA** (transceptores SerDes **HSSL** em `1,25 Gbps`) **já foram concluídas e validadas em simulação RTL, síntese SKY130, OpenSTA Dual-Clock e GLS**:

| Requisito para FPGA NG-ULTRA (HSSL @ 1,25 Gbps) | Status Atual | Detalhamento Técnico |
| :--- | :---: | :--- |
| **1. Exposição e Sincronização de `pll_lock`** | **CONCLUÍDO ✔** | Porta `pll_lock` exposta no topo [`spacefibre_node_top.v`](../rtl/top/spacefibre_node_top.v) e sincronizada por 2-FF em [`spacefibre_lane_top.v`](../rtl/lane/spacefibre_lane_top.v), segurando a LISM em `Wait` até travamento da PLL (conforme `docs/icd_preliminar.md`). |
| **2. FIFO Assíncrona Dual-Clock (`rx_clk` × `clk`) com Ponteiros Gray** | **CONCLUÍDO ✔** | Front-end RX (`word_aligner` → `decoder_8b10b` → `rx_word_sync` → escrita do [`elastic_buffer.v`](../rtl/lane/elastic_buffer.v)) isolado em `rx_clk`, cruzando para `clk` via ponteiros Gray 4-bit + sincronizadores 2-FF com compensação ativa de `SKIP` (`±100 ppm` ou superior). |
| **3. Temporizador `ClearLine` de `2,0 µs` em `125 MHz`** | **CONCLUÍDO ✔** | `TIMER_CLEAR_LIMIT = 250` por padrão no topo, Lane e LISM (`2,00 µs` @ `125 MHz` e `2,50 µs` @ `100 MHz`, atendendo ECSS 5.5.2.3b.1). |
| **4. Wrapper HSSL Raw 10-bit + Pinagem da Placa (NanoXplore Impulse)** | **SOMENTE NA MONTAGEM** | Instanciar o bloco SerDes HSSL em modo *raw 10-bit parallel bypass* (desabilitando 8B/10B interno do HSSL para usar nossa Tabela 5-11/`K0.0` ECSS), mapear os pinos da placa (`clk ← TX_USRCLK`, `rx_clk ← RX_USRCLK`, `pll_lock ← PLL_LOCK`, `loss_of_signal ← LOS`, `tx_10b_symbol`, `rx_10b_symbol`) e definir restrições físicas no Impulse. |
| **5. Mapeamento Opcional de BRAM para `MAX_FRAME_BYTES = 256`** | **OTIMIZAÇÃO OPCIONAL** | Ao instanciar com quadro nominal de `256 B`, aplicar atributo de inferência de **RAM Block (BRAM)** da NG-ULTRA sobre `vcb_mem` em [`sf_datalink.v`](../rtl/datalink/sf_datalink.v) para economizar FFs/LUTs. |

**Conclusão de Prontidão FPGA:** O núcleo RTL em `rtl/` **não requer mais alterações funcionais** para operar em hardware real na NG-ULTRA — restando exclusivamente a criação do *wrapper* de placa (`fpga_top.v`) com a instância do transceptor HSSL e o arquivo de pinagem no ambiente NanoXplore Impulse.

### 6.2 Procedimento Passo a Passo de Montagem na FPGA NG-ULTRA (NanoXplore Impulse / NXmap)

Na bancada, o núcleo digital [`spacefibre_node_top`](../rtl/top/spacefibre_node_top.v) é instanciado dentro de um módulo de topo de placa (`fpga_top.v`) conectando três fronteiras:

```text
  [BIST / LEDs] <--> [spacefibre_node_top] <--> [HSSL SerDes] <--> Cabo (TX+/TX-, RX+/RX-)
   (h_tx / h_rx)      clk 125M | rx_clk CDR      PMA+PLL+CDR
```

#### Etapa 1 — Criação do Projeto e Importação dos 20 Arquivos RTL

1. Criar um novo projeto no **NanoXplore Impulse** (ou via script `nxpython` / `NXmap`) mirando o dispositivo **NG-ULTRA**.
2. Importar exatamente os **20 arquivos sintetizáveis** listados em [`files.f`](../files.f).
3. Habilitar o padrão **SystemVerilog** para [`rtl/lane/fsm_layer.sv`](../rtl/lane/fsm_layer.sv) (os outros 19 arquivos seguem Verilog-2001).

#### Etapa 2 — Configuração do Transceptor SerDes HSSL em Modo *Raw / Bypass*

Configurar o canal **HSSL** no gerador de IP do Impulse com os seguintes parâmetros obrigatórios:

- **Taxa de linha:** `1,25 Gbps` (ou `1,00 Gbps`).
- **Modo *Raw / Bypass*:** **desabilitar** o codificador/decodificador 8B/10B interno, o *comma aligner* e o *elastic buffer* do HSSL. Como o nosso RTL implementa integralmente a Tabela 5-11 estrita (incluindo `K0.0`) e o Elastic Buffer da ECSS-E-ST-50-11C, o HSSL deve operar exclusivamente como **camada PMA crua (Serializador + Deserializador + PLL + CDR)**.
- **Largura do barramento paralelo:**
  - Se o canal HSSL operar em **10 bits @ `125 MHz`**: conectar diretamente em `tx_10b_symbol[9:0]` e `rx_10b_symbol[9:0]`.
  - Se o canal HSSL operar em **20 bits @ `62,5 MHz`**: incluir no `fpga_top.v` um *gearbox* simples **2:1 no TX** (empacota 2 símbolos de 10b em 1 palavra de 20b) e **1:2 no RX** (separa 20b em 2 símbolos de 10b entregues a `125 MHz`).

| Porta de `spacefibre_node_top` | Conexão no Bloco HSSL (NG-ULTRA) | Regra Crítica de Integração |
| :--- | :--- | :--- |
| `clk` | `TX_USRCLK` (`125 MHz`) | Clock local de sistema/TX derivado do oscilador de referência da placa |
| `rx_clk` | `RX_USRCLK` (`125 MHz`) | Clock recuperado pelo CDR do canal HSSL a partir do fluxo serial recebido |
| `pll_lock` | **`TX_PLL_LOCK`** | **Atenção:** ligar apenas à trava da **TX PLL** (não fazer `AND` com `RX_CDR_LOCK`). No estado `Wait`, a LISM aguarda `pll_lock = 1` para começar a transmitir; condicionar a `RX_CDR_LOCK` causaria *deadlock* mútuo entre os dois nós. |
| `loss_of_signal` | `RX_LOS` (ou `~RX_SIGNAL_DETECT`) | Nível lógico `1` indica ausência de portadora elétrica/óptica no par diferencial RX |
| `line_driver_en` | `~TX_ELECIDLE` (invertido) | Quando `line_driver_en = 0` (`ClearLine` / `Disabled` / `Wait`), coloca o transmissor HSSL em **Electrical Idle** (`0 V` diferencial por `2,0 µs`) |
| `tx_10b_symbol[9:0]` | `HSSL_TX_DATA` | Símbolo 10b cru (confirmar convenção LSB-first vs. MSB-first no manual da macro HSSL) |
| `rx_10b_symbol[9:0]` | `HSSL_RX_DATA` | Símbolo 10b cru recuperado (mesma convenção de ordem de bits do TX) |
| `invert_rx_polarity` | *Não conectado (opcional)* | O RTL já realiza a inversão digital bit a bit em `spacefibre_lane_top.v` (`INTERNAL_POLARITY_INV = 1`). Caso deseje delegar ao HSSL, configurar `INTERNAL_POLARITY_INV = 0`. |

#### Etapa 3 — Construção do Topo de Placa (`fpga_top.v`), Gerador/Verificador BIST e LEDs
1. **Sinais de gestão para subida autônoma:** amarrar `lane_start = 1'b1`, `auto_start = 1'b1`, `lane_reset = ~btn_reset`, `node_addr = 8'h20`, `error_threshold = 8'd8` e `cfg_we = 1'b0`.
2. **Bloco BIST de Bancada (Host Gerador/Verificador):** pequeno módulo síncrono em `clk` (~60 linhas) que, quando `link_up == 1`, injeta pacotes contínuos em `h_tx_data / h_tx_flag / h_tx_valid` (cabeçalho Path `0x01` + bytes de contador sequencial + `EOP` com `h_tx_flag = 1`) e compara byte a byte os pacotes recebidos em `h_rx_data / h_rx_flag / h_rx_valid`, incrementando um contador de falhas do BIST em qualquer divergência.
3. **Painel de Diagnóstico por LEDs:**

| LED | Sinal Monitorado | Significado na Bancada |
| :---: | :--- | :--- |
| **LED 0** | `pll_lock` | PLL do HSSL travada e clock de referência estável |
| **LED 1** | `lane_active` | LISM concluiu `ClearLine → 1023× INIT1 → INIT2 → INIT3 → Active` |
| **LED 2** | `link_up` | Data Link recebeu os 4 créditos `FCT` iniciais — enlace operacional |
| **LED 3** | `cnt_crc_err != 0`, `rxerr_count != 0` ou `bist_err` | Qualquer erro de CRC-16, 8B/10B ou divergência de payload no BIST |
| **LED 4** | `cnt_rx_link[4]` (ou divisor de pacotes) | Piscando continuamente = tráfego íntegro de pacotes em andamento |

#### Etapa 4 — Pinagem Física e Restrições de Timing no Impulse
1. **Pinagem da placa:** mapear no script de restrições do Impulse os pares diferenciais `REFCLK±` do HSSL, `TX_P/N`, `RX_P/N` (SMA/FMC/SFP+), botão `rst_n`, chaves de controle (`parallel_loopback_en`) e os 5 LEDs.
2. **Restrições SDC (mesma política de [`syn/spacefibre_node_top_125mhz.sdc`](../syn/spacefibre_node_top_125mhz.sdc)):**
   - Declarar `clk` (`125 MHz`) e `rx_clk` (`125 MHz`) como domínios assíncronos (`set_clock_groups -asynchronous -group {clk} -group {rx_clk}`).
   - Aplicar `set_false_path` em `rst_n`, `pll_lock`, `loss_of_signal`, chaves e LEDs.

#### Etapa 5 — Síntese, Place & Route, Timing e Gravação do Bitstream
Executar **Synthesize → Place → Route → Static Timing Analysis** no Impulse/NXmap, confirmar `slack ≥ 0` nos domínios `clk` e `rx_clk`, gerar o *bitstream* e gravar na NG-ULTRA via JTAG. Iniciar a validação com `MAX_FRAME_BYTES = 16` (idêntico à GLS aprovada) e, após concluir os 4 degraus abaixo, habilitar `MAX_FRAME_BYTES = 256` mapeando `vcb_mem` em BRAM.

---

### 6.3 Plano de Validação Progressiva em Bancada (O Que Está Sendo Testado e Resultado Esperado)

A validação em hardware real deve ser executada estritamente em **4 degraus incrementais** (do núcleo puramente digital até o enlace assíncrono completo por cabo), permitindo isolar instantaneamente eventuais falhas de clock, *bit-order*, SerDes ou meio físico:

| Degrau | Configuração na Bancada | O Que Está Sendo Testado | Resultado Esperado (Critério de Aprovação) |
| :---: | :--- | :--- | :--- |
| **1** | **Loopback Paralelo Interno no RTL** (`parallel_loopback_en = 1`, `rx_clk = clk`, sem cabo e sem HSSL) | Integridade da síntese/P&R na FPGA, clock local (`125 MHz`), árvore de reset, LISM completa (`ClearLine → 1023× INIT1 → INIT2 → INIT3 → Active`), 8B/10B, Scrambler Galois, framing `SDF/EDF/CRC-16/FCT`, roteamento Path `0x01` e lógica do BIST. | `lane_active = 1` e `link_up = 1` em `< 50 µs` (`~4.260` ciclos); `tx_credit = 4`; `far_end_capabilities = 8'h07`; LED 4 piscando continuamente; `rxerr_count = 0`, `cnt_crc_err = 0`, `cnt_seq_err = 0`, `cnt_frame_err = 0` e `bist_err = 0`. |
| **2** | **Near-End PMA Loopback Interno do HSSL** (`parallel_loopback_en = 0`, loopback interno do HSSL ligado, sem cabo externo) | Travamento real de `TX_PLL_LOCK` (`pll_lock`), interface paralela *fabric* / HSSL (`10b` direto ou *gearbox* `10b/20b`), ordem de bits (**LSB-first vs. MSB-first** no símbolo 10b), transição `clk`/`rx_clk` do HSSL e controle de `TX_ELECIDLE`. | LED 0 (`pll_lock`) aceso fixo; `word_aligner` trava na vírgula `K28.7`; LED 1 (`lane_active`) e LED 2 (`link_up`) acesos; tráfego BIST sem interrupção com LED 3 apagado (`rxerr_count = 0`, `cnt_crc_err = 0`, `bist_err = 0`). |
| **3** | **Loopback Físico por Cabo (SMA/SFP+ TX → RX na mesma placa)** (loopback interno desligado; acoplamento AC `100 nF` se não houver na placa) | Canal físico real a `1,25 Gbps` (integridade de sinal, impedância diferencial `100 Ω`, atenuação), detecção real de `RX_LOS`, recuperação real de clock pelo **CDR** (`rx_clk`), silêncio elétrico real de `2,0 µs` em `ClearLine`, `word_aligner` sob jitter real, travessia real pelo `elastic_buffer` Dual-Clock e recuperação FDIR em desconexão física. | **Regime permanente:** `loss_of_signal = 0`, `lane_active = 1`, `link_up = 1` e operação prolongada (`≥ 10^6` quadros) com `0` erros (`rxerr_count = 0`, `cnt_crc_err = 0`, `bist_err = 0`). **Teste de *Hot-Unplug* (FDIR):** ao desconectar o cabo, `lane_active` e `link_up` apagam imediatamente; ao reconectar, o link executa `ClearLine + 1023× INIT1 + INIT2 + INIT3 + FCT` e retoma `link_up = 1` sozinho, sem reset manual e sem entregar dados corrompidos. |
| **4** | **Enlace Real entre 2 Nós Independentes + Inversão de Polaridade** (2 placas NG-ULTRA com cristais independentes, ou 2 canais HSSL cruzados `TX_A → RX_B` e `TX_B → RX_A`) | **(a)** Compensação ativa de deriva real de cristais (`±50` a `±100 ppm`) via deleção/inserção de palavras `SKIP` (`7F7F_CEFC`) no `elastic_buffer` Dual-Clock (ponteiros Gray); **(b)** Tráfego *full-duplex* simultâneo com controle de fluxo `FCT` sob *backpressure* (*Zero Credit Leak*); **(c)** Correção automática de inversão de polaridade diferencial (`TX_P` e `TX_N` trocados propositalmente no cabo, ECSS 5.5.2.6). | Ambos os nós atingem `lane_active = 1` e `link_up = 1` autonomamente; tráfego bidirecional prolongado sem nenhum erro de CRC-16, sequência ou 8B/10B (`cnt_crc_err = 0`, `cnt_seq_err = 0`, `rxerr_count = 0`, `bist_err = 0`), comprovando estabilidade do CDC sob deriva térmica; ao inverter propositalmente `P/N` no cabo, o receptor conta `3× iINIT1`, aciona `invert_rx_polarity = 1` e restabelece `link_up = 1` com `0` erros. |

#### Guia Rápido de Diagnóstico de Falhas na Bancada
- **Falha já no Degrau 1 (`lane_active = 0`):** verificar polaridade do botão de reset (`rst_n` ativo-baixo), frequência/estabilidade do clock local e se `lane_start` / `auto_start` estão efetivamente em nível `1`.
- **Degrau 1 PASS, mas Degrau 2 trava com `pll_lock = 1` e `rxerr_count` subindo:** causa clássica de **inversão da ordem dos bits no barramento 10-bit** (`tx_10b_symbol[9:0]` vs. `[0:9]`) ou esquecimento do 8B/10B interno do HSSL ainda habilitado.
- **Degrau 2 PASS, mas Degrau 3 não sobe ou acumula `rxerr_count`:** verificar presença de capacitores de acoplamento AC no cabo coaxial, nível de pré-ênfase/equalização (CTLE) do HSSL, polaridade do sinal `RX_LOS` (ativo-alto vs. ativo-baixo) e qualidade do diagrama de olho no osciloscópio.
- **Degrau 3 PASS, mas Degrau 4 falha após segundos/minutos de tráfego:** checar se `rx_clk` está realmente conectado ao `RX_USRCLK` recuperado do CDR (e não ao clock local `clk`) e se o gerador periódico de `SKIP` (`SKIP_PERIOD = 5000`) está ativo.
- **Etapa Opcional de Interoperabilidade ECSS:** após aprovação do Degrau 4, reconfigurar `MAX_FRAME_BYTES = 256` (com BRAM para `vcb_mem`) e conectar a NG-ULTRA a um analisador comercial compatível com ECSS-E-ST-50-11C (ex.: *STAR-Dundee SpaceFibre Brick/Analyser*), verificando negociação `INIT1/2/3`, troca de `FCT` e transmissão de quadros de 256 bytes sem erro.

---

### 6.4 Fechamento Físico ASIC em SkyWater SKY130 (OpenLane → GDSII)

O arquivo [`config.json`](../config.json) estrutura o projeto para o fluxo **OpenLane** (`PDK = sky130A`, `STD_CELL_LIBRARY = sky130_fd_sc_hd`, `FP_CORE_UTIL = 40`, `MAX_FANOUT_CONSTRAINT = 10`). Para fechar o layout físico (GDSII) no próximo ciclo:

1. **Atualizar `config.json` para `125 MHz` Dual-Clock (`1,25 Gbps`):** Trocar `CLOCK_PERIOD` de `10.0` para `8.0`, declarar `CLOCK_PORT = ["clk", "rx_clk"]` e apontar `PNR_SDC_FILE` e `SIGNOFF_SDC_FILE` para `syn/spacefibre_node_top_125mhz.sdc`.
2. **Executar P&R Completo com Sign-Off Multi-Corner (MCMM):** Rodar *Floorplan → Placement → CTS (duas árvores independentes `clk` e `rx_clk`) → Global/Detailed Routing → SPEF Extraction → STA Multi-Corner (`ss_100C_1v60`, `tt_025C_1v80`, `ff_n40C_1v95`) → DRC (Magic/KLayout) → LVS (Netgen)*.
3. **Integração com Macro Analógica PHY (CML + PLL + CTLE + CDR):** Conectar os pinos do `icd_preliminar.md` (`clk`, `rx_clk`, `pll_lock`, `loss_of_signal`, `tx_10b_symbol`, `rx_10b_symbol`) em nível de chip (Caravel / OpenFrame SKY130) e reexecutar simulação mista (digital + modelo comportamental Verilog-AMS/real da PHY).
