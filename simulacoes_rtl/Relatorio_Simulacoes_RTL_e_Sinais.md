# Relatório de Simulações RTL e Dicionário Detalhado de Sinais — SoC Transceptor SpaceFibre (ECSS-E-ST-50-11C)

## 1. Resumo Executivo da Suíte de Simulações RTL

Todas as funções arquiteturais apresentadas nos slides (**Network Layer**, **Data Link Layer** e **Lane Layer**) foram verificadas individualmente em simulação RTL (`Icarus Verilog -g2012`) dentro da pasta dedicada `simulacoes_rtl/`.

- **Script executor:** `simulacoes_rtl/run_all.sh`
- **Log completo de execução:** `simulacoes_rtl/resultados_simulacao.log`
- **Formas de onda (GTKWave):** `simulacoes_rtl/waves/*.vcd`
- **Resultado consolidado:** **32 / 32 verificações aprovadas (`0` erros)** — incluindo validação real **Dual-Clock Assíncrono (CDC Gray)** e **gate de `pll_lock`**

| # | Testbench | Módulos RTL Testados | Funções Verificadas | Resultado | VCD Gerado |
| :-: | :--- | :--- | :--- | :-: | :--- |
| 01 | `tb_01_network_routing.v` | `sf_network.v` | Path Addressing (`0x01` Link, `0x00` Local com remoção de cabeçalho), Logical Addressing (`0x2A` via tabela, `0x33` próprio nó preservando cabeçalho) e descarte de `0xFF` | **5 / 5 PASS** | `waves/01_network_routing.vcd` |
| 02 | `tb_02_datalink_scrambler_crc.v` | `sf_scrambler.v`, `sf_crc16.v`, `sf_crc8.v` | Scrambler Galois (`0x0000_0000` → PRBS), Bypass de marcadores K (`K29.7 EOP` e `K27.7 Fill` intactos), Descrambler RX, detecção de erro de 1 bit no CRC-16 e CRC-8 | **5 / 5 PASS** | `waves/02_datalink_scrambler_crc.vcd` |
| 03 | `tb_03_datalink_framing_vcb_fct.v` | `sf_datalink.v`, `sf_fifo.v`, `sf_scrambler.v`, `sf_crc16.v`, `sf_crc8.v` | Troca inicial dos 4 créditos `FCT`, Framing + `Fill` + `SDF`/`EDF`, VCB Commit (quadro íntegro), injeção de 1 bit de erro → CRC-16 falha + VCB Rollback + zero credit leak | **6 / 6 PASS** | `waves/03_datalink_framing_vcb_fct.vcd` |
| 04 | `tb_04_lane_elastic_buffer_skip.v` | `elastic_buffer.v` | Dual-Clock CDC Gray (`wr_clk=7,6 ns` vs `rd_clk=8,0 ns`), retenção inicial (`START_LEVEL=3`), deleção de `SKIP` em `HIGH_WATERMARK=6`, inserção de `SKIP` em `LOW_WATERMARK=1` e ordem exata dos dados | **5 / 5 PASS** | `waves/04_lane_elastic_buffer_skip.vcd` |
| 05 | `tb_05_lane_8b10b_llcw_align.v` | `encoder_8b10b.v`, `decoder_8b10b.v`, `word_aligner.v`, `llcw_processor.v`, `rxerr_counter.v` | Round-trip 8B/10B (`K28.7`, `D14.6`), alinhamento de vírgula `K28.7` desalinhada, montagem/decodificação de `INIT3 (0x07)` e `SKIP`, contador `RXERR` disparando limiar | **6 / 6 PASS** | `waves/05_lane_8b10b_llcw_align.vcd` |
| 06 | `tb_06_lane_lism_and_polarity.v` | `spacefibre_lane_top.v`, `fsm_layer.sv` e todos os submódulos da Lane | Gate de `pll_lock=0` retendo em `Wait`, LISM Dual-Clock assíncrona (`clk_a` vs `clk_b`), capacidades `0x07`, tráfego 32b (`0xDEAD_BEEF`, `rxerr=0`) e cabo invertido (`InvertRxPolarity`) | **5 / 5 PASS** | `waves/06_lane_lism_and_polarity.vcd` |

---

## 2. Dicionário Detalhado de Sinais por Módulo (com Nomes Completos)

### 2.1 Sinais Globais e do Topo Integrado (`rtl/top/spacefibre_node_top.v`)

| Sinal | Nome Completo (Sem Abreviação) | Direção / Largura | O Que Faz Exatamente |
| :--- | :--- | :---: | :--- |
| `clk` | **System / Transmit Clock** (Relógio Local e de Transmissão) | Entrada · 1 bit | Relógio local da FPGA/ASIC que sincroniza Network, Data Link, lado TX/LISM da Lane e lado de leitura do Elastic Buffer (100 MHz = 1,0 Gbps ou 125 MHz = 1,25 Gbps). |
| `rx_clk` | **Receive Recovered Clock** (Relógio Recuperado de Recepção / SerDes `RX_USRCLK`) | Entrada · 1 bit | Relógio recuperado pelo CDR/HSSL que sincroniza o front-end RX (`word_aligner`, `decoder_8b10b`, `rx_word_sync`) e o lado de escrita do Elastic Buffer Dual-Clock (pode ser ligado a `clk` em modo síncrono/loopback). |
| `pll_lock` | **Phase-Locked Loop Lock** (Travamento do PLL / CDR da PHY) | Entrada · 1 bit | Sinal vindo da PHY/HSSL indicando clock estável; passa por sincronizador 2-FF (`pll_lock_sync`) e libera a saída da LISM do estado `Wait` para `Started`. |
| `rst_n` | **Reset Active-Low** (Reinicialização Ativa em Nível Baixo) | Entrada · 1 bit | Quando em `0`, coloca todos os registradores e máquinas de estados no estado inicial conhecido; em `1`, libera operação normal. Passa por sincronizador interno de 2 estágios (`rst_sync`). |
| `n2d_data`, `n2d_flag`, `n2d_valid`, `n2d_ready` | **Network-to-Data-Link Data / Flag / Valid / Ready** | Interno · 8b / 1b / 1b / 1b | Barramento interno de handshake *valid/ready* que leva N-chars (bytes + flag de EOP/EEP) da camada de Rede (`u_nw`) para a camada Data Link (`u_dl`). |
| `d2n_data`, `d2n_flag`, `d2n_valid`, `d2n_ready` | **Data-Link-to-Network Data / Flag / Valid / Ready** | Interno · 8b / 1b / 1b / 1b | Barramento interno de handshake *valid/ready* que entrega N-chars já validados pelo CRC-16 da camada Data Link (`u_dl`) para a camada de Rede (`u_nw`). |

---

### 2.2 Camada de Rede — Network Layer (`rtl/network/sf_network.v`)

| Sinal | Nome Completo (Sem Abreviação) | Direção / Largura | O Que Faz Exatamente |
| :--- | :--- | :---: | :--- |
| `node_addr` | **Node Logical Address** (Endereço Lógico do Próprio Nó) | Entrada · 8 bits | Endereço lógico (faixa `0x20..0xFE`) atribuído a este nó. Se um pacote chegar com este byte na cabeça, é entregue localmente ao Host sem remover o cabeçalho. |
| `cfg_we` | **Configuration Write Enable** (Habilitação de Escrita na Tabela de Rotas) | Entrada · 1 bit | Quando em `1` na borda de subida do clock, grava uma nova entrada na tabela estática de roteamento lógico (`rt_valid`, `rt_addr`, `rt_port`). |
| `cfg_idx` | **Configuration Index** (Índice da Entrada da Tabela de Rotas) | Entrada · 2 bits | Seleciona qual das 4 entradas (`0..3`) da tabela de roteamento será programada. |
| `cfg_valid` | **Configuration Valid** (Validade da Entrada da Tabela) | Entrada · 1 bit | Marca se a rota gravada em `cfg_idx` está ativa (`1`) ou desabilitada (`0`). |
| `cfg_addr` | **Configuration Logical Address** (Endereço Lógico da Rota) | Entrada · 8 bits | Valor do endereço lógico (ex.: `0x2A` = 42) que a tabela deve reconhecer. |
| `cfg_port` | **Configuration Output Port** (Porta de Saída da Rota) | Entrada · 1 bit | Define o destino da rota configurada: `0` = Porta Local (Host RX), `1` = Porta do Enlace (Data Link TX). |
| `h_tx_data` | **Host Transmit Data** (Byte de Dados Enviado pelo Host) | Entrada · 8 bits | Byte de entrada vindo da aplicação/Host. Pode ser endereço, payload ou indicador de fim de pacote (`0x00` = EOP, `0x01` = EEP quando `h_tx_flag=1`). |
| `h_tx_flag` | **Host Transmit Control Flag** (Indicador de Caractere de Controle do Host TX) | Entrada · 1 bit | `0` indica byte normal de dados/endereço; `1` indica marcador de fim de pacote (`EOP` ou `EEP`), encerrando o roteamento *wormhole* do pacote atual. |
| `h_tx_valid` | **Host Transmit Valid** (Dado Válido do Host TX) | Entrada · 1 bit | Indica que `h_tx_data` e `h_tx_flag` contêm um N-char válido pronto para ser aceito pela Network Layer. |
| `h_tx_ready` | **Host Transmit Ready** (Pronto para Receber do Host TX) | Saída · 1 bit | Contrapressão (*backpressure*) para o Host: a transferência ocorre apenas no ciclo em que `h_tx_valid && h_tx_ready == 1`. |
| `h_rx_data`, `h_rx_flag`, `h_rx_valid`, `h_rx_ready` | **Host Receive Data / Flag / Valid / Ready** | Saída / Entrada | Interface de entrega de pacotes recebidos (do link remoto ou de loopback local) para o Host, usando o mesmo protocolo N-char de 9 bits (`{flag, data}`). |
| `dl_tx_data`, `dl_tx_flag`, `dl_tx_valid`, `dl_tx_ready` | **Data Link Transmit Data / Flag / Valid / Ready** | Saída / Entrada | Interface de saída da Network Layer para a Data Link Layer (somente pacotes roteados para a porta do enlace `P_LINK`). |
| `dl_rx_data`, `dl_rx_flag`, `dl_rx_valid`, `dl_rx_ready` | **Data Link Receive Data / Flag / Valid / Ready** | Entrada / Saída | Interface que recebe pacotes vindos do enlace remoto através da Data Link Layer. |
| `cnt_tx_link` | **Counter Transmit Link Packets** (Contador de Pacotes Enviados ao Enlace) | Saída · 8 bits | Incrementa a cada pacote completo roteado do Host para a Data Link. |
| `cnt_tx_local` | **Counter Transmit Local Packets** (Contador de Pacotes em Loopback Local) | Saída · 8 bits | Incrementa a cada pacote enviado pelo Host cujo destino era o próprio nó local. |
| `cnt_rx_link` | **Counter Receive Link Packets** (Contador de Pacotes Recebidos do Enlace) | Saída · 8 bits | Incrementa a cada pacote válido vindo do enlace remoto e entregue ao Host RX. |
| `cnt_drop` | **Counter Dropped Packets** (Contador de Pacotes Descartados) | Saída · 8 bits | Incrementa quando chega pacote com endereço reservado (`0xFF`) ou sem rota válida. |
| `cnt_misroute` | **Counter Misrouted Packets** (Contador de Pacotes com Erro de Rota) | Saída · 8 bits | Registra tentativas de roteamento para portas inexistentes ou endereços desconhecidos. |
| `tx_hdr_strip` *(interno)* | **Transmit Header Strip** (Remoção do Byte de Cabeçalho no TX) | Interno · 1 bit | Fica em `1` apenas no 1º byte de um pacote **Path Addressing** (`a < 0x20`), suprimindo esse byte na saída para que o próximo roteador receba o próximo salto na cabeça. |
| `tx_st` *(interno)* | **Transmit State** (Estado da Máquina de Roteamento TX) | Interno · 2 bits | Estados: `S_HDR` (lendo cabeçalho), `S_LINK` (encaminhando ao enlace), `S_LOCAL` (loopback local), `S_DROP` (descartando até o EOP). |

---

### 2.3 Camada de Enlace — Data Link Layer (`sf_datalink.v`, `sf_scrambler.v`, `sf_crc16.v`, `sf_crc8.v`)

#### A. Módulo Principal `sf_datalink.v`

| Sinal | Nome Completo (Sem Abreviação) | Direção / Largura | O Que Faz Exatamente |
| :--- | :--- | :---: | :--- |
| `data_scrambled_en` | **Data Scrambler Enable** (Habilitação do Embaralhador de Dados) | Entrada · 1 bit | Habilita o Scrambler Galois ECSS 5.7.6.2 (`1` = ligado) e sinaliza essa capacidade no bit `INIT3DataScrambled` enviado à Lane. |
| `lane_active` | **Lane Active** (Camada Lane Ativa) | Entrada · 1 bit | Vem da LISM (`fsm_layer.sv`). Enquanto `0`, mantém a Data Link em reset lógico; quando sobe para `1`, libera a emissão dos 4 créditos `FCT` iniciais e quadros de dados. |
| `near_end_capabilities` | **Near-End Capabilities** (Capacidades Locais) | Saída · 8 bits | Byte de capacidades enviado pela Data Link para a Lane carregar dentro da palavra `INIT3` (ex.: `0x07` informando suporte a Scrambler). |
| `far_end_capabilities` | **Far-End Capabilities** (Capacidades do Nó Remoto) | Entrada · 8 bits | Byte de capacidades recebido do outro lado na palavra `INIT3` durante o handshake da Lane. |
| `far_end_caps_valid` | **Far-End Capabilities Valid** (Capacidades Remotas Válidas) | Entrada · 1 bit | Indica que `far_end_capabilities` já foi recebido e validado na palavra `INIT3`. |
| `dl_tx_word` | **Data Link Transmit 32-bit Word** (Palavra de 32 bits Transmitida para a Lane) | Saída · 32 bits | Palavra de 4 bytes pronta para a Lane: pode ser `SDF`, palavra de dados (já embaralhada), `EDF + CRC-16`, `FCT + CRC-8` ou `SIF` (Idle Frame). |
| `dl_tx_k_flags` | **Data Link Transmit K-Character Flags** (Flags de Caractere Especial K por Byte no TX) | Saída · 4 bits | 1 bit por byte de `dl_tx_word` (`[3:0]`): `0` = byte de dado normal (D), `1` = caractere especial de controle 8B/10B (ex.: `K28.7`, `K28.0`, `K29.7 EOP`, `K27.7 Fill`). |
| `dl_tx_valid` / `dl_tx_ready` | **Data Link Transmit Valid / Ready** | Saída / Entrada · 1 bit | Controle de fluxo palavra-a-palavra entre Data Link TX e o serializador da Lane Layer. |
| `dl_rx_word` | **Data Link Receive 32-bit Word** (Palavra de 32 bits Recebida da Lane) | Entrada · 32 bits | Palavra de 32 bits entregue pela Lane após alinhamento, Elastic Buffer e filtragem de `SKIP`/`IDLE`. |
| `dl_rx_k_flags` | **Data Link Receive K-Character Flags** (Flags de Caractere Especial K por Byte no RX) | Entrada · 4 bits | Indica quais dos 4 bytes de `dl_rx_word` são caracteres K (`1`) ou dados D (`0`). |
| `dl_rx_valid` | **Data Link Receive Valid** (Palavra Recebida Válida) | Entrada · 1 bit | Pulso de 1 ciclo indicando chegada de uma nova palavra de 32 bits vinda da Lane. |
| `dl_rx_err` | **Data Link Receive Error** (Erro de Recepção na Palavra) | Entrada · 1 bit | Sinaliza que a Lane detectou erro de código/disparidade 8B/10B naquela palavra, forçando o descarte/rollback do quadro em curso. |
| `tx_data`, `tx_flag`, `tx_valid`, `tx_ready` | **Network-Interface Transmit Data / Flag / Valid / Ready** | Entrada / Saída | Entrada de N-chars vindos da Network Layer para serem empacotados (*Framing*) em quadros SpaceFibre. |
| `rx_data`, `rx_flag`, `rx_valid`, `rx_ready` | **Network-Interface Receive Data / Flag / Valid / Ready** | Saída / Entrada | Saída de N-chars já desembaralhados, verificados pelo CRC-16 e confirmados (Commit) no VCB para a Network Layer. |
| `link_up` | **Data Link Up** (Enlace de Dados Operacional) | Saída · 1 bit | Sobe para `1` quando `lane_active == 1` e o enlace de dados completou sua inicialização. |
| `tx_credit` | **Transmit Flow Control Credit Counter** (Contador de Créditos FCT Disponíveis para Transmissão) | Saída · 4 bits | Quantos quadros máximos (até `4`) o nó remoto já autorizou receber via palavras `FCT`. Cada quadro enviado decrementa 1; cada `FCT` recebido incrementa 1. |
| `cnt_tx_frames` / `cnt_rx_frames` | **Counter Transmitted / Received Data Frames** | Saída · 8 bits | Contadores de quadros de dados enviados com sucesso e recebidos com CRC-16 válido (Commit). |
| `cnt_crc_err` | **Counter Cyclic Redundancy Check Errors** (Contador de Erros de CRC) | Saída · 8 bits | Incrementa toda vez que o CRC-16 de um quadro de dados (ou CRC-8 de controle) falha no receptor, acionando Rollback no VCB. |
| `cnt_seq_err` | **Counter Sequence Number Errors** (Contador de Erros de Número de Sequência) | Saída · 8 bits | Incrementa se o número de sequência (`SEQ`) no `EDF`/`FCT` não bater com o esperado. |
| `cnt_frame_err` | **Counter Framing Protocol Errors** (Contador de Erros de Enquadramento) | Saída · 8 bits | Incrementa se ocorrer violação de estrutura de quadro (ex.: `EDF` sem `SDF` prévio ou erro de linha no meio de um quadro). |
| `stg_word`, `stg_k` *(internos)* | **Staging Word / Staging K-Flags** (Registrador de Montagem de 32 bits do Framing) | Interno · 32b / 4b | Acumula 1 byte solto por ciclo até fechar 4 bytes (32 bits); se chegar `EOP`/`EEP` antes de fechar 4 bytes, preenche o restante com `K27.7 Fill` (`8'hFB`). |
| `wr_spec_ptr` *(interno)* | **Write Speculative Pointer** (Ponteiro de Escrita Especulativa do VCB) | Interno | Aponta onde o receptor grava as palavras do quadro que ainda está chegando — invisível ao Host enquanto o CRC-16 não fecha. |
| `wr_commit_ptr` *(interno)* | **Write Commit Pointer** (Ponteiro de Escrita Confirmada do VCB) | Interno | Limite visível para leitura do Host (`vcb_has_word = (rd_ptr != wr_commit_ptr)`). Se CRC-16 bater: `wr_commit_ptr <= wr_spec_ptr` (**Commit**). Se falhar: `wr_spec_ptr <= wr_commit_ptr` (**Rollback**). |

#### B. Submódulos `sf_scrambler.v`, `sf_crc16.v` e `sf_crc8.v`

| Sinal | Nome Completo (Sem Abreviação) | Direção / Largura | O Que Faz Exatamente |
| :--- | :--- | :---: | :--- |
| `lfsr_in` / `lfsr_out` | **Linear Feedback Shift Register Input / Output** (Estado de Entrada / Saída do Registrador de Deslocamento) | Entrada / Saída · 16b (ou 8b no CRC-8) | Estado atual e próximo estado do registrador polinomial Galois (semente `16'hFFFF` no Scrambler e CRC-16; `8'h00` no CRC-8). |
| `data_in` / `data_out` | **32-bit Word Data Input / Output** | Entrada / Saída · 32 bits | Palavra de 4 bytes entrando e saindo do Scrambler/Descrambler. |
| `k_in` | **K-Character Input Flags** (Flags de Caractere de Controle na Entrada) | Entrada · 4 bits | Controla o **Bypass** byte a byte: quando `k_in[j] == 1` (`EOP`/`EEP`/`Fill`), o XOR com `prbs_word` é bloqueado e o caractere K passa intacto. |
| `scramble_en` | **Scramble Enable** (Habilitação do Embaralhamento) | Entrada · 1 bit | `1` aplica XOR nos bytes de dados (`k_in[j] == 0`); `0` deixa toda a palavra passar sem alteração. |
| `prbs_word` | **Pseudo-Random Binary Sequence Word** (Palavra Pseudoaleatória de 32 bits) | Saída · 32 bits | Sequência pseudoaleatória pura gerada pelo LFSR (usada no XOR dos dados e também como preenchimento de Idle Frames `SIF`). |
| `word_in` | **32-bit Input Word for CRC-16** | Entrada · 32 bits | Palavra de 32 bits (`SDF` ou Data Word) processada bit a bit (LSB-first) por `sf_crc16_word`. |
| `edf_hdr_in` | **End of Data Frame Header Input** (Cabeçalho do EDF: `{SEQ_NUM, K28.0}`) | Entrada · 16 bits | Os 2 primeiros bytes do `EDF` (`K28.0 = 0x1C` e número de sequência) alimentados em `sf_crc16_edf` para fechar o cálculo final. |
| `crc_val_out` | **Reflected CRC-16 Value Output** (Valor Final Refletido do CRC-16) | Saída · 16 bits | Os 2 bytes finais `{CRC_MS, CRC_LS}` já refletidos conforme Figura 5-45 da ECSS para inserção ou conferência no `EDF`. |
| `data_24b` / `crc_out` | **24-bit Control Word Input / Reflected CRC-8 Output** | Entrada 24b / Saída 8b | Calcula o byte de proteção CRC-8 sobre os 3 primeiros bytes de palavras de controle como `FCT` e `SIF`. |

---

### 2.4 Camada Física Lógica — Lane Layer (`spacefibre_lane_top.v` e submódulos)

#### A. Topo da Lane (`spacefibre_lane_top.v`) e Máquina LISM (`fsm_layer.sv`)

| Sinal | Nome Completo (Sem Abreviação) | Direção / Largura | O Que Faz Exatamente |
| :--- | :--- | :---: | :--- |
| `line_driver_en` | **Line Driver Enable** (Habilitação do Transmissor Elétrico de Linha) | Saída · 1 bit | `0` em `Disabled` e `ClearLine` (garantindo os 2 µs de silêncio elétrico no cabo); `1` a partir de `Started` para transmitir símbolos 10b. |
| `line_rx_en` | **Line Receiver Enable** (Habilitação do Receptor Elétrico de Linha) | Saída · 1 bit | Habilita o estágio analógico/digital de recepção da PHY. |
| `cdr_en` | **Clock and Data Recovery Enable** (Habilitação da Recuperação de Relógio e Dados) | Saída · 1 bit | Ativa o circuito de recuperação de relógio/alinhamento a partir do estado `Started` em diante. |
| `invert_rx_polarity` (`invert_rx_pol`) | **Invert Receive Polarity** (Inversão da Polaridade de Recepção) | Saída · 1 bit | Acionado automaticamente quando a LISM detecta `3× iINIT1`/`iINIT2` e entra em `LISM_INVERT_RX_POL`, invertendo todos os 10 bits recebidos (`~phy_rx_raw`) em hardware. |
| `pol_flip_pulse` | **Polarity Flip Pulse** (Pulso de Inversão de Polaridade) | Saída · 1 bit | Pulso de 1 ciclo disparado no instante em que a polaridade vira, forçando o `word_aligner` a re-sincronizar com os bits já corrigidos. |
| `loss_of_signal` | **Loss of Signal** (Perda de Sinal Elétrico na Entrada RX) | Entrada · 1 bit | Indica ausência de sinal óptico/elétrico no cabo; se ativado em `Active`, faz a LISM ir para `LossOfSignal` e depois `ClearLine`. |
| `tx_10b_symbol` / `rx_10b_symbol` | **Transmit / Receive 10-bit 8B/10B Symbol** | Saída / Entrada · 10 bits | Interface paralela de 10 bits por ciclo (1 símbolo 8B/10B por clock = 1,25 Gbps @ 125 MHz) ligada ao SerDes externo. |
| `lane_start` | **Lane Start Command** (Comando de Inicialização da Lane) | Entrada · 1 bit | Comando da MIB/gestão que tira a LISM de `Disabled` → `Wait` → `Started` para iniciar o handshake. |
| `auto_start` | **Automatic Start Enable** (Inicialização Automática ao Detectar Sinal) | Entrada · 1 bit | Quando em `1`, permite que a Lane suba automaticamente assim que detectar sinal válido no cabo (`!loss_of_signal`), sem precisar de `lane_start`. |
| `lane_reset` (`lane_reset_req`) | **Lane Reset Request** (Pedido de Reinicialização da Lane) | Entrada · 1 bit | Força transição imediata para `LISM_CLEAR_LINE`, desligando o transmissor por `TIMER_CLEAR_LIMIT` ciclos. |
| `parallel_loopback_en` | **Parallel Loopback Enable** (Habilitação de Retorno Paralelo Interno) | Entrada · 1 bit | Quando `1`, conecta `tx_10b_int` direto em `phy_rx_raw` para autoteste interno sem cabo externo. |
| `pll_lock` | **Phase-Locked Loop Lock** (Travamento do Sintetizador de Clock) | Entrada · 1 bit | Indica que o clock de alta velocidade da PHY está estável, permitindo sair de `Wait` para `Started`. |
| `rx_sync_ready` | **Receive Word Synchronizer Ready** (Sincronizador de Palavra de 32 bits Travado) | Entrada · 1 bit | Indica que `rx_word_sync.v` já encontrou fronteira consistente de 4 símbolos (32 bits) sem erros. |
| `ber_exceeded` | **Bit Error Rate Threshold Exceeded** (Limiar de Taxa de Erro Excedido) | Entrada · 1 bit | Vem de `rxerr_counter.v`: quando `1` em `Active`, derruba o enlace com segurança para `LossOfSignal` → `ClearLine`. |
| `tx_word_tick` | **Transmit Word Boundary Tick** (Pulso de Fronteira de Palavra TX) | Entrada · 1 bit | Pulso de 1 ciclo a cada 4 símbolos enviados, sincronizando contadores de palavras da LISM. |
| `tx_llcw_cmd` | **Transmit Lane Layer Control Word Command** | Saída · 4 bits | Comando selecionado pela LISM (`CMD_INIT1=1`, `CMD_INIT2=3`, `CMD_INIT3=5`, `CMD_STANDBY=8`, `CMD_LOST_SIGNAL=9`) para `llcw_processor.v` montar. |
| `lane_state` (`current_state_o`) | **Compact Lane State Code** (Código Compacto de Estado da Lane) | Saída · 3 bits | Resumo de 3 bits do estado da Lane para leitura pela MIB. |
| `lism_state_ecss_o` | **Lane Initialisation State Machine ECSS State** (Estado Completo de 10 Estados ECSS) | Saída · 4 bits | Código exato dos 10 estados normativos (`0=Disabled`, `1=ClearLine`, `2=Wait`, `3=Started`, `4=InvertRxPolarity`, `5=Connecting/INIT2`, `6=Connected/INIT3`, `7=Active`, `8=PrepareStandby`, `9=LossOfSignal`). |
| `good_word_cnt` *(interno)* | **Consecutive Good Words Counter** (Contador de Palavras Boas Consecutivas) | Interno | Conta quantas palavras `INIT1` válidas seguidas foram recebidas em `Started` até atingir `HANDSHAKE_WORDS` (1023 na norma). |

#### B. Elastic Buffer Dual-Clock Assíncrono (`elastic_buffer.v`)

| Sinal | Nome Completo (Sem Abreviação) | Direção / Largura | O Que Faz Exatamente |
| :--- | :--- | :---: | :--- |
| `wr_clk` / `wr_rst_n` / `wr_flush` | **Write Domain Clock / Write Reset Active-Low / Write Synchronous Flush** | Entrada · 1 bit | Relógio (`rx_clk`), reset sincronizado e limpeza síncrona do domínio de escrita (CDR/RX). |
| `rd_clk` / `rd_rst_n` / `rd_flush` | **Read Domain Clock / Read Reset Active-Low / Read Synchronous Flush** | Entrada · 1 bit | Relógio (`clk`), reset sincronizado e limpeza síncrona do domínio de leitura (local). |
| `wr_en` | **Write Enable** (Habilitação de Escrita) | Entrada · 1 bit | Pulso em `wr_clk` indicando chegada de 1 palavra de 32 bits vinda de `rx_word_sync.v`. |
| `din_word`, `din_k`, `din_err` | **Data Input Word / K-Flags / Error Flag** | Entrada · 32b / 4b / 1b | Palavra de 32 bits, seus 4 bits K e flag de erro entrando na FIFO assíncrona. |
| `dout_valid`, `dout_word`, `dout_k`, `dout_err` | **Data Output Valid / Word / K-Flags / Error Flag** | Saída · 1b / 32b / 4b / 1b | Palavra entregue no ritmo do relógio **local** `rd_clk` (`rd_tick`, 1 palavra a cada 4 ciclos após atingir `START_LEVEL=3`). |
| `empty` / `full` | **Buffer Empty / Buffer Full** | Saída · 1 bit | Indicam se a FIFO está vazia (no domínio `rd_clk`) ou cheia (no domínio `wr_clk`), calculados a partir dos ponteiros Gray sincronizados. |
| `wr_fill_count` / `fill_count` | **Write-Side / Read-Side Buffer Fill Count** | Saída · 4 bits | Ocupação conservadora (`0..8`) observada em `wr_clk` (comparada contra `HIGH_WATERMARK=6`) e em `rd_clk` (comparada contra `LOW_WATERMARK=1` e `START_LEVEL=3`). |
| `wr_ptr_gray` / `rd_ptr_gray` *(internos)* | **Write / Read Gray-Coded Pointer** (Ponteiros em Código Gray para CDC) | Interno · 4 bits | Ponteiros onde apenas 1 bit muda a cada avanço, sincronizados por 2 flip-flops entre `wr_clk` e `rd_clk` para travessia livre de metaestabilidade. |
| `skip_deleted` | **SKIP Word Deleted Pulse** (Pulso de Deleção de Palavra SKIP) | Saída · 1 bit | Pulso em `wr_clk` quando `wr_fill_count >= 6` e chega `SKIP` (`32'h7F7F_CEFC`), descartando-o antes da escrita para evitar *overflow*. |
| `skip_inserted` | **SKIP Word Inserted Pulse** (Pulso de Inserção de Palavra SKIP) | Saída · 1 bit | Pulso em `rd_clk` quando `fill_count <= 1` no `rd_tick`, injetando `SKIP` na saída para evitar *underflow* sem perder dados reais. |

#### C. Alinhamento, Codec 8B/10B, LLCW e Contador RXERR (`word_aligner.v`, `encoder_8b10b.v`, `decoder_8b10b.v`, `llcw_processor.v`, `rxerr_counter.v`)

| Sinal | Nome Completo (Sem Abreviação) | Direção / Largura | O Que Faz Exatamente |
| :--- | :--- | :---: | :--- |
| `realign` | **Re-Align Request** (Pedido de Novo Alinhamento de Vírgula) | Entrada · 1 bit | Destrava o `word_aligner` para buscar novamente a sequência de vírgula `K28.5`/`K28.7` no fluxo de 10 bits. |
| `din_10b` / `dout_10b` | **10-bit Input / Aligned 10-bit Output Symbol** | Entrada / Saída · 10 bits | Símbolo bruto possivelmente desalinhado em bits na entrada e símbolo perfeitamente alinhado na saída. |
| `word_aligned` | **Word Aligned Status** (Alinhamento de Símbolo Travado) | Saída · 1 bit | `1` assim que o `word_aligner` encontra uma vírgula (`K28.5`/`K28.7`) e fixa o deslocamento (`offset_reg`). |
| `comma_det` | **Comma Detected Pulse** (Detecção de Vírgula) | Saída · 1 bit | Pulso de `1` sempre que o símbolo alinhado entregue em `dout_10b` é uma vírgula `K28.5` ou `K28.7`. |
| `rd_rst` | **Running Disparity Reset** (Reinicialização da Disparidade Corrente) | Entrada · 1 bit | No `encoder_8b10b`, força a disparidade inicial para negativa (`RD-`) quando o transmissor está desligado (ECSS 5.3.2g). |
| `kin` / `din` / `dout` *(encoder)* | **K-Character Input / 8-bit Data Input / 10-bit Encoded Output** | Entrada / Saída | Converte 1 byte (8b + flag K) em 1 símbolo 10b balanceado em DC via `encoder_5b6b` + `encoder_3b4b`. |
| `hold` / `rd_sync` *(decoder)* | **Decoder Hold / Running Disparity Synchronize** | Entrada · 1 bit | `hold` congela a disparidade quando não há símbolo válido; `rd_sync` sincroniza a disparidade inicial no 1º símbolo após o alinhamento. |
| `kout` / `code_err` / `disp_err` | **K-Character Output / Code Error / Running Disparity Error** | Saída · 1 bit | No `decoder_8b10b`, indica se o byte decodificado é controle (`kout`), se o símbolo 10b não existe na tabela SpaceFibre (`code_err`) ou se violou a disparidade corrente (`disp_err`). |
| `tx_send_cmd`, `tx_cmd_type`, `tx_capabilities_in`, `tx_reason_in` | **Transmit Send Command / Command Type / Capabilities / Reason** | Entrada | Entradas do `llcw_processor.v` para montar combinacionalmente a palavra de controle de 32 bits (`tx_llcw_word`, `tx_llcw_k_flags`, `tx_word_valid`). |
| `rx_is_llcw_space` | **Receive Is Lane Layer Control Word Space** | Saída · 1 bit | `1` quando a palavra recebida pertence ao espaço de controle da Lane (`INIT1/2/3`, `SKIP`, `IDLE`, etc.), instruindo a Lane a **filtrá-la** para que nunca chegue à Data Link. |
| `rx_cmd_valid`, `rx_cmd_type`, `rx_capabilities_out`, `rx_caps_valid`, `rx_llcw_err` | **Receive Command Valid / Type / Capabilities Out / Capabilities Valid / LLCW Error** | Saída | Saídas decodificadas pelo `llcw_processor.v` que alimentam a máquina LISM (`fsm_layer.sv`) e entregam as capacidades do `INIT3` à Data Link. |
| `active_state`, `rx_word_tick`, `rx_err_tick`, `clear_cnt`, `error_threshold`, `rxerr_cnt`, `threshold_exceeded` | **Active State / RX Word Tick / RX Error Tick / Clear Counter / Error Threshold / RX Error Count / Threshold Exceeded** | Entradas / Saídas | Sinais do contador *leaky-bucket* `rxerr_counter.v`: incrementa `rxerr_cnt` a cada erro (`rx_err_tick`) em `Active`, decai lentamente após `DECAY_WORDS` palavras boas e levanta `threshold_exceeded=1` se atingir `error_threshold`. |
