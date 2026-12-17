# RELATÓRIO TÉCNICO 1 — ESPECIFICAÇÃO NORMATIVA ECSS-E-ST-50-11C, ANÁLISE COMPLETA DO RTL (LINHA A LINHA) E VERIFICAÇÃO FUNCIONAL POR CAMADA

| Campo | Descrição |
| :--- | :--- |
| **Projeto / IP Core** | SoC Transceptor SpaceFibre — Núcleo Digital Unificado (Network + Data Link + Lane) |
| **Instituições** | CTI Renato Archer / Instituto iRede |
| **Autores** | Carlos Oliveira, Cristiano Brito |
| **Norma de Referência** | ECSS-E-ST-50-11C (*SpaceFibre — Very high-speed serial link*, 15 de maio de 2019) |
| **Escopo RTL Auditado** | 20 arquivos Verilog/SystemVerilog (`3.607` linhas de código sintetizável em `rtl/`, revisão pronta para HSSL Dual-Clock) |
| **Alvos de Implementação** | ASIC SkyWater SKY130 HD (`130 nm`, `1,0 / 1,25 Gbps`) e FPGA NanoXplore NG-ULTRA |
| **Marco** | Fechamento Técnico Anual — Dezembro de 2026 |

---

## 1. Comportamento Mínimo Desejado do SpaceFibre Segundo a Norma ECSS-E-ST-50-11C

O protocolo **SpaceFibre** (norma europeia **ECSS-E-ST-50-11C**) define um barramento serial ponto-a-ponto de altíssima velocidade para aplicações espaciais de bordo (câmeras hiperespectrais, radares SAR, memórias de massa e computadores de voo), projetado como evolução retrocompatível em nível de pacotes do padrão **SpaceWire** (ECSS-E-ST-50-12C). A pilha normativa divide-se em cinco camadas bem delimitadas (Cláusula 4.2):

1. **Physical Layer (Cláusula 5.4 — Analógica / SerDes):** Responsável pela transmissão diferencial em alta velocidade (elétrica ou óptica), PLL de transmissão, equalização e recuperação de relógio e dados (**CDR — *Clock and Data Recovery***), além da detecção de perda de sinal (**`LossOfSignal`**). Interfaceia com a Lane Layer por meio de símbolos de 10 bits.
2. **Lane Layer (Cláusula 5.5 — Digital):** Responsável pela integridade do canal serial em nível de símbolos 8B/10B e palavras de 32 bits (4 símbolos). O comportamento mínimo obrigatório da norma inclui:
   - **Codificação/Decodificação 8B/10B (Cláusula 5.3.2 e Tabela 5-11):** Codificação Widmer–Franaszek garantindo balanceamento DC (*Running Disparity* — `RD-`/`RD+`) e densidade mínima de transições para o CDR; reinicialização para `RD-` quando o transmissor é desabilitado (5.3.2g); rejeição estrita dos símbolos K não utilizados pelo SpaceFibre (`K28.1`, `K28.4`, `K28.6`, `K23.7`) e substituição por `K0.0` em erro (5.5.7j/k).
   - **Alinhamento de Bits e Palavras (Cláusulas 5.5.6, 5.5.7 e 5.5.8 — Figura 5-30):** Busca das vírgulas `K28.5` e `K28.7` no fluxo serial de 10 bits (*Word Aligner*), máquina de sincronização RX (`LostSync` → `CheckSync` → `Ready`) e **regra 5.5.7l** (um erro de símbolo/disparidade na palavra $N$ invalida tanto a palavra $N$ quanto a palavra anterior $N-1$ como `RXERR`).
   - **Compensação de Deriva de Relógio — Elastic Buffer e Palavra `SKIP` (Cláusula 5.5.3):** Absorção de diferenças de frequência de até ±100 ppm entre cristais osciladores independentes de TX e RX por inserção/deleção atômica da palavra `SKIP` (`{D31.3, D31.3, D14.6, K28.7}`, disparidade líquida `ΔRD = 0`) injetada periodicamente (ao menos 1 a cada 5.000 palavras).
   - **Palavras de Controle da Lane — LLCW (Cláusula 5.3.3 e Tabela 5-3):** Montagem, reconhecimento e filtragem transparente de `INIT1`, `iINIT1`, `INIT2`, `iINIT2`, `INIT3`, `SKIP`, `IDLE`, `STANDBY` e `LOST_SIGNAL` para que nunca vazem para a Data Link Layer.
   - **Máquina de Estados de Inicialização da Lane — LISM (Cláusula 5.5.2 — Figura 5-29):** Ciclo normativo de 10 estados (`Disabled`, `ClearLine` de no mínimo `2 µs`, `Wait`, `Started` exigindo `1023` palavras `INIT1`/`INIT2` consecutivas sem erro, `InvertRxPolarity` após `3× iINIT1`/`iINIT2`, `Connecting` com `3× INIT2`, `Connected` com `3× INIT3` levando capacidades da Data Link, `Active`, `PrepareStandby` e `LossOfSignal` com 32 palavras de aborto).
   - **Monitoramento de Qualidade — RXERR/BER (Cláusula 5.5.2.11):** Contagem de erros de símbolo/LLCW em `Active`; ao ultrapassar o limiar configurado, derruba e reinicia o enlace com segurança.
3. **Multi-Lane Layer (Cláusula 5.6 — Opcional):** Agregação de 2 a 16 *lanes* paralelas com *striping* de palavras, *deskew* e operação degradada (*graceful degradation*) em caso de falha de uma *lane*. Em enlaces **1x (Single-Lane)**, esta camada é omitida conforme a própria norma (Cláusula 5.6.1).
4. **Data Link Layer (Cláusula 5.7 — Digital):** Transforma o fluxo de bytes da aplicação (*N-Chars*: dados de 8 bits + `EOP`/`EEP`) em quadros protegidos de 32 bits com controle de fluxo e detecção/recuperação de erros. Requisitos normativos:
   - **Enquadramento — Framing (Cláusulas 5.3.7, 5.3.8 e 5.7.6.1):** Delimitação de Data Frames por `SDF` (`{00, VC, D16.2, K28.7}`) e `EDF` (`{CRC_MS, CRC_LS, SEQ_NUM, K28.0}`), preenchimento de palavras incompletas com `Fill` (`K27.7 = 0xFB`), marcadores *in-band* `EOP` (`K29.7 = 0xFD`) e `EEP` (`K30.7 = 0xFE`), e quadros ociosos `SIF` (`{CRC8, SEQ_NUM, D4.2, K28.7}`) seguidos de palavras PRBS.
   - **Scrambler / Descrambler Galois e Bypass de Marcadores K (Cláusula 5.7.6.2 — Figuras 5-41 a 5-43):** Polinômio $G(x) = X^{16} + X^5 + X^4 + X^3 + 1$, semente `0xFFFF` recarregada em todo `SDF`, processamento *LSB-first* de 32 bits; **regra mandatória 5.7.6.2.1c**: caracteres de controle K (`EOP`, `EEP`, `Fill`) sofrem *bypass* e **não** passam pelo XOR, embora o LFSR avance normalmente.
   - **Proteção por CRC-16 e CRC-8 (Cláusulas 5.7.6.4 e 5.7.6.5 — Figuras 5-45 e 5-47):** CRC-16 ITU ($X^{16}+X^{12}+X^5+1$, semente `0xFFFF`, *LSB-first*, saída refletida) cobrindo `SDF`, Data Words **já embaralhadas** e os 2 primeiros bytes do `EDF`; CRC-8 ($X^8+X^2+X+1$, semente `0x00`, saída refletida) protegendo `FCT` e `SIF`.
   - **Controle de Fluxo por Créditos FCT e VCB (Cláusula 5.7.3):** Envio de palavras `FCT` (`{CRC8, SEQ_NUM, {Mult, VC}, K28.3}`) autorizando transmissão somente quando há espaço garantido no *Virtual Channel Buffer* (VCB) receptor, impedindo *overflow* por contrapressão.
   - **Perfis de Qualidade de Serviço, Retransmissão (Retry) e Broadcast (Cláusulas 5.7.4, 5.7.5, 5.7.7):** A norma prevê até 32 Canais Virtuais (VCs) com QoS (Priority, Bandwidth Reservation, Scheduled), *Retry Buffer* (`ACK`/`NACK`) e *Broadcast Frames* (`SBF`/`EBF`). Para implementações compactas sem SRAM externa, admite-se perfil reduzido de **1 VC (`VC0`) No-Retry** (com *rollback* especulativo no VCB e sinalização `EEP`, garantindo zero entrega de dados corrompidos e zero vazamento de créditos `FCT`).
5. **Network Layer (Cláusula 5.8 — Digital):** Compatível com pacotes SpaceWire (*wormhole routing*), definindo pela **Tabela 5-35**:
   - **Path Addressing (`0x00`..`0x1F`):** `0x00` seleciona a porta local interna; `0x01`..`0x1F` selecionam portas físicas de saída com **remoção obrigatória do primeiro byte (*Header Deletion*, Cláusula 5.8.3.1b/e)**.
   - **Logical Addressing (`0x20`..`0xFE`):** Roteamento via tabela interna de endereços lógicos com **preservação do cabeçalho** (Cláusula 5.8.3.2b).
   - **Endereço Reservado (`0xFF`):** Reservado pela norma e descartado caso recebido.

---

## 2. Matriz de Conformidade: Norma ECSS-E-ST-50-11C × Nosso Projeto RTL

| Cláusula ECSS | Recurso / Requisito Normativo | Status no Projeto | Módulo(s) RTL | Observação / Paralelo Arquitetural |
| :--- | :--- | :---: | :--- | :--- |
| **4.2** | Separação estrita Network / Data Link / Lane | **Atendido 100%** | `spacefibre_node_top.v` | Scrambling e Framing isolados na Data Link; Lane opera em 32b/10b |
| **5.3.2 / 5.5.7** | Codec 8B/10B, `RD-` no reset, rejeição Tab. 5-11, `K0.0` | **Atendido 100%** | `encoder_8b10b.v`, `decoder_8b10b.v` (+ sub-blocos) | `SPACEFIBRE_STRICT_K=1` rejeita `K28.1/K28.4/K28.6/K23.7` |
| **5.5.6** | Alinhador de vírgula (`K28.5` / `K28.7`) em janela de 20b | **Atendido 100%** | `word_aligner.v` | Busca exata nos 10 deslocamentos possíveis (`shift_reg_next[19:0]`) |
| **5.5.8 / 5.5.7l** | Sync FSM (`LostSync`/`CheckSync`/`Ready`) + regra `N-1` | **Atendido (Parcial)** | `rx_word_sync.v` | Regra 5.5.7l implementada; promoção `CheckSync→Ready` em 1 palavra (ver Cap. 7) |
| **5.5.3** | Elastic Buffer de palavras 32b + `SKIP` (`ΔRD=0`) | **Atendido 100% (CDC)** | `elastic_buffer.v` | FIFO assíncrona Dual-Clock (`wr_clk=rx_clk` → `rd_clk=clk`) com ponteiros Gray, validada sob deriva real |
| **5.3.3 / Tab. 5-3** | LLCW TX/RX (`INIT1/2/3`, `iINIT1/2`, `SKIP`, `IDLE`, `STANDBY`, `LOS`) | **Atendido 100%** | `llcw_processor.v` | Filtragem completa de espaço LLCW antes da Data Link |
| **5.5.2 / Fig. 5-29** | LISM completa de 10 estados + Polaridade RX automática | **Atendido 100%** | `fsm_layer.sv` | `ClearLine`, `1023× INIT1`, `InvertRxPolarity`, `INIT2`, `INIT3`, `Active`, `32× Abort` |
| **5.5.2.11** | Contador `RXERR` (monitoramento de BER) | **Atendido (Leaky-Bucket)** | `rxerr_counter.v` | Decaimento a cada `16.384` palavras; limiar configurável via `error_threshold` |
| **5.6** | Multi-Lane Layer (2–16 lanes, striping/deskew) | **Opcional (Fora 2026)** | — | Estratégia 1x validada primeiro; roadmap 2027 |
| **5.3.7 / 5.3.8** | Framing `SDF`, `EDF`, `SIF`+PRBS, `EOP`, `EEP`, `Fill` | **Atendido 100%** | `sf_datalink.v` | Formato de fio 100% aderente às Tabelas 5-5, 5-6, 5-9 e 5-10 |
| **5.7.6.2** | Scrambler/Descrambler Galois + Bypass de caracteres K | **Atendido 100%** | `sf_scrambler.v` | Polinômio $X^{16}+X^5+X^4+X^3+1$, semente `0xFFFF`, bypass exato em `k_in[j]` |
| **5.7.6.4 / 5.7.6.5** | CRC-16 ITU refletido (Data Frame) e CRC-8 refletido (`FCT`/`SIF`) | **Atendido 100%** | `sf_crc16.v`, `sf_crc8.v` | Validado contra 18/18 vetores áureos da norma (`tb_ecss_vectors.v`) |
| **5.7.3** | Controle de fluxo `FCT` + VCB especulativo (Commit/Rollback) | **Atendido (1 VC)** | `sf_datalink.v` | Zero credit leak; perfil `VC0`, `MAX_FRAME_BYTES=16` (SKY130) até `256` (nominal) |
| **5.7.4 / 5.7.5 / 5.7.7** | Multi-VC (até 32), Retry (`ACK`/`NACK`), QoS, Broadcast (`SBF`/`EBF`) | **Roadmap Futuro** | — | Perfil No-Retry adotado para fechar área SKY130 sem macros SRAM |
| **5.8.3 / Tab. 5-35** | Network Layer: Path (`0x00`/`0x01`) + Logical (`0x20..0xFE`) + `0xFF` | **Atendido (Nó 1-Porta)** | `sf_network.v` | *Header deletion* no Path, preservação no Logical, árbitro *round-robin* atômico |

---

## 3. Integração Global — Topo do SoC (`rtl/top/spacefibre_node_top.v`, 205 linhas)

O módulo [`spacefibre_node_top.v`](../rtl/top/spacefibre_node_top.v) integra toda a pilha digital em um único componente sintetizável sem dependências proprietárias, encadeando `Host (8b + flag)` ↔ `u_nw (sf_network)` ↔ `u_dl (sf_datalink)` ↔ `u_lane (spacefibre_lane_top)` ↔ `PHY SerDes / HSSL (10b Dual-Clock)`.

### 3.1 Análise Linha a Linha de `spacefibre_node_top.v`

- **Linhas 10–18 (Parâmetros configuráveis):**
  - `MAX_FRAME_BYTES = 16` (reduzido para caber em flip-flops no ASIC SKY130 sem SRAM; parametrizável até `256` nominal ECSS).
  - `RX_FRAMES = 4` (profundidade do VCB em quadros máximos, gerando 4 créditos FCT iniciais).
  - `N_ROUTES = 4` (entradas da tabela de roteamento lógico em `sf_network`).
  - `DEFAULT_ERR_THRESHOLD = 8`, **`TIMER_CLEAR_LIMIT = 250`** (`2,00 µs` exatos @ `125 MHz` / `1,25 Gbps` e `2,50 µs` @ `100 MHz`, cumprindo ECSS 5.5.2.3b.1 em ambas as taxas), `HANDSHAKE_WORDS = 1023`, `DATA_SCRAMBLED_EN = 1`.
- **Linhas 19–73 (Interface de Portas):** Agrupada em 4 domínios funcionais:
  1. *Clocks e PHY SerDes / HSSL (L19–32)*: `clk` (clock local/TX), **`rx_clk`** (clock recuperado do receptor CDR/HSSL; pode ser ligado a `clk` em loopback síncrono), `rst_n`, `line_driver_en`, `line_rx_en`, `cdr_en`, `invert_rx_polarity`, **`pll_lock`** (travamento real do PLL/CDR da PHY), `loss_of_signal`, `tx_10b_symbol[9:0]`, `rx_10b_symbol[9:0]`.
  2. *Host N-Chars (L34–42)*: canais *valid/ready* `h_tx_{data,flag,valid,ready}` e `h_rx_{data,flag,valid,ready}`.
  3. *Gestão / MIB (L44–55)*: `lane_start`, `auto_start`, `lane_reset`, `parallel_loopback_en`, `error_threshold[7:0]`, `node_addr[7:0]` e barramento de escrita da tabela lógica `cfg_{we,idx,valid,addr,port}`.
  4. *Status e Diagnóstico (L57–73)*: `lane_state[2:0]`, `lane_active`, `rxerr_count[15:0]`, `link_up`, `tx_credit[3:0]`, `far_end_capabilities[7:0]` e 10 contadores de 8 bits (`cnt_tx_frames`, `cnt_rx_frames`, `cnt_crc_err`, `cnt_seq_err`, `cnt_frame_err`, `cnt_tx_link`, `cnt_tx_local`, `cnt_rx_link`, `cnt_drop`, `cnt_misroute`).
- **Linhas 75–82 (Sincronizador de Reset `rst_sync`):** Dois flip-flops em cascata com *assert* assíncrono (`negedge rst_n`) e *deassert* síncrono (`rst_dl_n = rst_sync[1]`), eliminando risco de metaestabilidade na saída do reset para Network e Data Link (a Lane possui sincronizadores próprios para `clk` e `rx_clk`).
- **Linhas 84–96 (Barramentos Intercamadas):**
  - `n2d_*` e `d2n_*`: interface N-char (8 bits de dado + 1 bit de flag EOP/EEP) entre Network e Data Link.
  - `dl_tx_{word,k,valid,ready}` e `lane_rx_{word,k,valid,err}`: interface de palavras alinhadas de 32 bits + 4 flags K entre Data Link e Lane.
  - `near_end_caps[7:0]` e `far_end_caps_valid`: fecham a negociação de capacidades do `INIT3` (ECSS 5.7.9) diretamente entre a Data Link e a Lane.
- **Linhas 98–203 (Instanciações):** Instancia `u_nw` (`sf_network`), `u_dl` (`sf_datalink`) e `u_lane` (`spacefibre_lane_top`, recebendo `clk`, `rx_clk` e `pll_lock`). Note que `u_dl.data_scrambled_en` recebe `DATA_SCRAMBLED_EN[0]` e `u_lane.rx_polarity_status` é ligado a `rx_polarity_status_unused` (já que `invert_rx_polarity` é exposto diretamente).

---

## 4. Camada de Rede — Network Layer (`rtl/network/sf_network.v`, 255 linhas)

### 4.1 Análise Técnica Linha a Linha de `sf_network.v`

- **Linhas 14–59 (Parâmetros e Portas):** Recebe `N_ROUTES = 4` e `LINK_PATH_PORT = 8'h01`; define as duas portas lógicas internas `P_LOCAL = 1'b0` (Host RX) e `P_LINK = 1'b1` (Data Link TX).
- **Linhas 64–81 (Tabela Estática de Rotas Lógicas):** Três arrays de registradores (`rt_valid`, `rt_addr[7:0]`, `rt_port`) com profundidade `N_ROUTES`. No reset todos iniciam inválidos (`0`); quando `cfg_we == 1`, a entrada `cfg_idx` é atualizada de forma síncrona.
- **Linhas 84–104 (Função Combinacional `lookup_ecss` — Tabela 5-35 da ECSS):**
  Recebe o 1º byte `a[7:0]` do pacote e retorna o vetor de 3 bits **`{is_path, hit, port}`**:
  - `L88–92`: se `a < 8'h20` (faixa Path Addressing `0..31`), marca `is_path = 1`. Se `a == 8'h00`, retorna `{1, 1, P_LOCAL}` (porta local); se `a == 8'h01` ou `LINK_PATH_PORT`, retorna `{1, 1, P_LINK}` (porta de enlace); demais valores `0x02..0x1F` retornam `hit = 0` (sem rota neste nó de 1 porta).
  - `L93–95`: se `a == 8'hFF` (reservado pela ECSS Tabela 5-35), retorna `3'b000` (`hit = 0` → descarte).
  - `L96–97`: se `a == node_addr` (endereço lógico do próprio nó), retorna `{0, 1, P_LOCAL}` (`is_path = 0`, preservando o byte!).
  - `L98–102`: varre a tabela `rt_valid[j] && (rt_addr[j] == a)` de `N_ROUTES-1` até `0` (prioridade ao menor índice `j`) e retorna `{0, 1, rt_port[j]}`.
- **Linhas 109–165 (Caminho TX — Roteamento *Wormhole* do Host):**
  - Estados `tx_st`: `S_HDR (0)`, `S_LINK (1)`, `S_LOCAL (2)`, `S_DROP (3)`.
  - **`tx_hdr_strip` (L114):** `(tx_st == S_HDR) && h_tx_valid && !h_tx_flag && tx_lk[2] && tx_lk[1]` — sobe a `1` **somente** para pacotes Path Addressing válidos, fazendo `h_tx_ready = 1` (L124) enquanto `dl_tx_valid = 0` (L122), consumindo e descartando o byte de endereço no mesmo ciclo (*Header Deletion* da ECSS 5.8.3.1b).
  - **`tx_empty_pkt` (L115):** Detecta pacote vazio (EOP imediatamente após o cabeçalho removido) via `tx_first_after_strip`, descartando-o com segurança e incrementando `cnt_drop` (L155–156).
  - Para **Logical Addressing** (`tx_lk[2] == 0`), `tx_hdr_strip` permanece `0`: no ciclo em `S_HDR`, `tx_st` transita para `S_LINK` ou `S_LOCAL` sem consumir o byte (`h_tx_ready = 0`), e no ciclo seguinte o próprio byte de endereço é encaminhado **intacto** para o destino!
  - Quando `tx_fire && h_tx_flag` ocorre (L153), o pacote termina, `tx_st` retorna a `S_HDR` e `cnt_tx_link` ou `cnt_tx_local` é incrementado.
- **Linhas 170–218 (Caminho RX — Recepção da Data Link):**
  - Espelho simétrico com estados `R_HDR`, `R_DELIVER` e `R_DROP`.
  - Só aceita entrega ao Host local quando `rx_deliver_ok = !dl_rx_flag && rx_lk[1] && (rx_lk[0] == P_LOCAL)` (L175). Se o endereço for Path `0x00`, `rx_hdr_strip` (L176) remove o cabeçalho; se for Logical igual a `node_addr` ou mapeado para `P_LOCAL`, preserva o cabeçalho. Qualquer pacote cujo destino não seja `P_LOCAL` é drenado em `R_DROP` e contabilizado em `cnt_misroute` (L204).
- **Linhas 223–253 (Árbitro *Round-Robin* Atômico por Pacote para o Host RX):**
  - Arbitra entre tráfego de *loopback* local (`want_lb`) e tráfego vindo do enlace (`want_ln`).
  - Mantém trava atômica (`owner_valid = 1`, `owner <= sel`, L249–250) do 1º byte até `h_rx_flag == 1` (EOP/EEP, L245–247), garantindo que bytes de dois pacotes simultâneos **nunca se intercalem** na entrada do Host RX, alternando prioridade via `last <= sel`.

### 4.2 Verificação Funcional e Evidências Reais GTKWave — Camada Network

#### Comportamento Esperado Segundo a ECSS-E-ST-50-11C (Cláusula 5.8.3 / Tabela 5-35)
1. **Path Addressing:** Ao atravessar roteadores com caminho `5 -> 3 -> 2` seguido de `D0 D1 D2 EOP`, cada salto consome 1 byte da cabeça (`532D0D1D2EOP → 32D0D1D2EOP → 2D0D1D2EOP → D0D1D2EOP`), elevando `pulso_descarte = 1` em cada salto e entregando somente os dados úteis + `eop_flag = 1` no destino.
2. **Logical Addressing:** Para um endereço lógico `42 = 0x2A` (`>= 0x20`), cada roteador consulta a tabela interna (`porta_tabela`) **sem remover o cabeçalho** (`pulso_descarte = 0`, `cabecalho_preservado = 1`), entregando `0x2A, D0, D1, D2, EOP` intactos.
3. **Validação Unitária RTL (`tb_01_network_routing.v`):** `5/5 PASS` comprovando Path `0x01` (Link), Path `0x00` (Local), Logical `0x2A` (tabela → Link), Logical `0x33` (`node_addr` → Local) e descarte de `0xFF` (`cnt_drop >= 1`).

**Comandos de reprodução:**
```bash
make wave_path       # build/wave_path_addressing.vcd + tb/path_addressing.gtkw
make wave_logical    # build/wave_logical_addressing.vcd + tb/logical_addressing.gtkw
cd simulacoes_rtl && ./run_all.sh   # 01_network_routing.vcd (5/5 PASS)
```

![Figura 1 — Captura real GTKWave: Path Addressing em 3 saltos (5 -> 3 -> 2) com remoção progressiva de cabeçalho](evidencias_gtkwave/fig_01_network_path.png)

*Figura 1 (Captura real GTKWave — `wave_path_addressing.vcd`): Marcadores **A–C** (`35–55 ns`) mostram `pulso_descarte=1` removendo `05 → 03 → 02` e encolhendo `palavra_armazenada` de `532D0D1D2EOP` até `2D0D1D2EOP` (com `chegou_no_ultimo=1` em **C**); em **D** (`65 ns`) inicia a emissão limpa `D0 → D1 → D2`, encerrando com `eop_flag=1` em **E** (`95 ns`).*

![Figura 2 — Captura real GTKWave: Logical Addressing (42 = 0x2A) preservando o cabeçalho via tabela de rotas](evidencias_gtkwave/fig_02_network_logical.png)

*Figura 2 (Captura real GTKWave — `wave_logical_addressing.vcd`): Marcadores **A–C** (`35–55 ns`) mostram `endereco_logico_lido=2A`, consulta à tabela (`porta_tabela`: `05 → 03 → 00`), `cabecalho_preservado=1` e `pulso_descarte=0`; em **D** (`65 ns`) o próprio byte `2A` sai intacto seguido de `D0 → D1 → D2` e `eop_flag=1` em **E** (`105 ns`).*

> **[ESPAÇO RESERVADO PARA PRINTS / ANOTAÇÕES ADICIONAIS DA EQUIPE — CAMADA NETWORK]**
> *Caso deseje incluir capturas extras de `simulacoes_rtl/waves/01_network_routing.vcd` (ex.: arbitragem simultânea loopback + link ou descarte de `0xFF`), insira aqui na revisão final no Word.*

---

## 5. Camada de Enlace de Dados — Data Link Layer (`rtl/datalink/`, 1.136 linhas em 5 arquivos)

### 5.1 Submódulos de Apoio: `sf_fifo.v`, `sf_scrambler.v`, `sf_crc16.v` e `sf_crc8.v`

#### A. `rtl/datalink/sf_fifo.v` (46 linhas)
- **Linhas 9–28:** FIFO síncrona *show-ahead* parametrizável (`W` bits de largura, `2^AW` posições). Utiliza ponteiros de `AW+1` bits (`wp`, `rp`) onde o bit mais significativo diferencia fila vazia (`wp == rp`, L26) de fila cheia (`wp[AW] != rp[AW] && wp[AW-1:0] == rp[AW-1:0]`, L27). `dout = mem[rp[AW-1:0]]` (L28) expõe o elemento da cabeça combinacionalmente sem latência de leitura.
- **Linhas 30–45:** Escrita protegida por `if (wr && !full)` (L31); reset assíncrono `!rst_n` ou limpeza síncrona `flush` zeram `wp` e `rp`; incrementos protegidos contra *overflow* e *underflow* (L42–43). É instanciada duas vezes em `sf_datalink.v`: `u_txq` (`W=9, AW=3` → 8 posições na entrada TX) e `u_rxo` (`W=9, AW=1` → 2 posições registradas na saída RX).

#### B. `rtl/datalink/sf_scrambler.v` (46 linhas — ECSS 5.7.6.2, Figuras 5-41 a 5-43)
- **Linhas 13–21:** Módulo puramente combinacional que recebe o estado `lfsr_in[15:0]`, uma palavra `data_in[31:0]`, as flags `k_in[3:0]` e `scramble_en`, devolvendo `prbs_word[31:0]`, `data_out[31:0]` e o estado avançado em 32 passos `lfsr_out[15:0]`.
- **Linhas 27–39 (Avanço Galois de 32 passos):** Dois laços `for` (`b=0..3` bytes, `bit_idx=0..7` bits *LSB-first*) extraem `fb = s[15]` para `prbs_word[b*8+bit_idx]` e atualizam o registrador de Galois segundo $G(x)=X^{16}+X^5+X^4+X^3+1$:
  `s = {s[14:5], s[4]^fb, s[3]^fb, s[2]^fb, s[1:0], fb}` (L35).
- **Linhas 41–44 (Regra de Ouro — Bypass de Marcadores K):**
  Cada byte `j` (`0..3`) só passa pelo XOR se `(scramble_en && !k_in[j])`. Quando `k_in[j] == 1` (`K29.7 EOP`, `K30.7 EEP` ou `K27.7 Fill`), o byte atravessa inalterado (`data_in`), exatamente conforme ECSS 5.7.6.2.1c, mantendo o LFSR em passo idêntico no TX e no RX.

#### C. `rtl/datalink/sf_crc16.v` (62 linhas — ECSS 5.7.6.4, Figuras 5-44 e 5-45)
- **`sf_crc16_word` (L14–33):** Processa 32 bits (4 bytes *LSB-first*) sobre `lfsr_in[15:0]` com o polinômio ITU $G(x)=X^{16}+X^{12}+X^5+1$: `fb = c[15] ^ word_in[b*8+i]`, `c = {c[14:12], c[11]^fb, c[10:5], c[4]^fb, c[3:0], fb}` (L27–28). Aplicado no `SDF` (com semente `16'hFFFF`) e em cada Data Word já embaralhada.
- **`sf_crc16_edf` (L37–62):** Executa os últimos 16 passos sobre os 2 primeiros bytes do `EDF` (`{SEQ_NUM, K28.0}`) e aplica reflexão de saída `GEN_REFLECT16` (`crc_val_out[k] = c[15 - k]`, L59), produzindo `{CRC_MS, CRC_LS}` pronto para os bytes 3 e 2 do `EDF`.

#### D. `rtl/datalink/sf_crc8.v` (39 linhas — ECSS 5.7.6.5, Figuras 5-46 e 5-47)
- **Linhas 12–39:** Processa 24 bits (`{Byte2, Byte1, Byte0}` de `FCT` ou `SIF`) sobre `lfsr_in` (`8'h00`) usando $G(x)=X^8+X^2+X+1$ (`c = {c[6:2], c[1]^fb, c[0]^fb, fb}`, L27) e reflete os 8 bits na saída `GEN_REFLECT8` (`crc_out[k] = lfsr_out[7-k]`, L36).

---

### 5.2 Módulo Principal `rtl/datalink/sf_datalink.v` (943 linhas)

- **Linhas 69–103 (Parâmetros Derivados, Constantes ECSS, Capacidades e Créditos):**
  - `MAX_FRAME_WORDS = MAX_FRAME_BYTES / 4`; `FCT_WORDS = MAX_FRAME_WORDS`; `RX_BUF_WORDS = RX_FRAMES * MAX_FRAME_WORDS`.
  - Símbolos normativos (`L80–88`): `K28.7=0xFC`, `K28.0=0x1C` (`EDF`), `K28.2=0x5C` (`EBF`), `K28.3=0x7C` (`FCT`), `K27.7=0xFB` (`Fill`), `K29.7=0xFD` (`EOP`), `K30.7=0xFE` (`EEP`), `D16.2=0x50` (`SDF`), `D4.2=0x44` (`SIF`).
  - `link_up = lane_active & remote_alive` (L91); `near_end_capabilities = {5'b00000, data_scrambled_en, 1'b1, ~link_up}` (L95); `rx_scramble_active` adapta-se a `far_end_capabilities[2]` (L96).
  - `tx_credit` (L99–102) converte `tx_credit_words` em unidades de quadros (teto da divisão por `FCT_WORDS`, limitado a `RX_FRAMES`).
- **Linhas 107–154 (FIFO TX e Registrador de Estágio — Framing):**
  - `u_txq` armazena N-chars `{tx_flag, tx_data}` da Network Layer (`tx_ready = !src_full`, L122).
  - O registrador de estágio (`stg_word`, `stg_k`, `stg_cnt`, `stg_pkt_end`) agrupa 1 a 4 bytes. O bloco combinacional `L148–154` gera `raw_tx_dw`/`raw_tx_dk` preenchendo automaticamente qualquer slot vazio acima de `stg_cnt` com `SYM_K27_7` (`Fill`, `k=1`) conforme ECSS 5.3.7.2c.
- **Linhas 156–220 (Datapath Combinacional TX — Scrambler, PRBS Idle, CRC-16 e CRC-8):**
  - `u_tx_scrambler` embaralha `raw_tx_dw` preservando K-chars; `u_tx_idle_prbs` gera palavras PRBS contínuas para Idle Frames (`SIF`); `u_crc16_tx_word` atualiza o CRC-16 no `SDF` (semente `0xFFFF`) e em cada `scr_tx_dw`; `u_crc16_tx_edf` calcula o CRC-16 final do `EDF` com `tx_seq_inc_b`; `u_crc8_tx_fct` e `u_crc8_tx_sif` geram o byte de CRC-8 de `FCT` e `SIF`.
- **Linhas 222–300 (Árbitro Combinacional de Palavras TX — `tx_sel`):**
  Define a prioridade estrita a cada fronteira de palavra da Lane (`tx_fire = lane_active && dl_tx_ready`):
  1. Se `tx_in_frame == 1`: se o link caiu (`!link_up`), aborta emitindo `TXW_SIF`; senão, enquanto `can_send_dw` (há dados no estágio, créditos > 0, `< MAX_FRAME_WORDS` e `!tx_force_edf`), envia `TXW_DATA`; ao terminar o quadro ou pacote, fecha com `TXW_EDF`.
  2. Fora de quadro: prioridade máxima para devolver créditos pendentes (`tx_fct_pending > 0` → `TXW_FCT`, L264–267); em seguida inicia novo quadro (`can_start_df` → `TXW_SDF`, L268–271); se ocioso, alterna `TXW_SIF` e `IDLE_PRBS_WORDS` palavras `TXW_PRBS` (L272–280).
- **Linhas 305–430 (Caminho RX — Classificação, CRC-8/16, Descrambler e Filtro de Continuidade):**
  - `rx_is_ctrl_word` (L340–342) identifica palavras de controle iniciadas por `K28.7`, `K28.0`, `K28.2` ou `K28.3`.
  - `u_crc8_rx` valida `FCT`/`SIF` (`rx_crc8_ok`); `u_crc16_rx_word` e `u_crc16_rx_edf` verificam o CRC-16 **sobre os dados da linha antes do descrambler** conforme ECSS 5.7.6.4e (`rx_edf_crc_ok`); `u_rx_descrambler` desembaralha `dl_rx_word` preservando `EOP`/`EEP`/`Fill`.
  - O laço combinacional `L395–426` valida os 4 bytes de cada Data Word: marca `dw_char_invalid` para qualquer K proibido, e se o pacote anterior foi truncado por erro (`nx_w_drop_tail`), substitui a cauda órfã por `EEP` (`K30.7`) + `Fill` (`K27.7`) até encontrar o `EOP`/`EEP` original, garantindo que o Host nunca receba fragmentos misturados de pacotes distintos!
- **Linhas 434–484 (Leitor do VCB Especulativo e Saída Registrada `u_rxo`):**
  - O Host só enxerga palavras até `wr_commit_ptr`: **`vcb_has_word = (rd_ptr != wr_commit_ptr)`** (L434).
  - `b_sub[1:0]` percorre os 4 bytes da palavra `cur_vcb_w`; `slot_is_fill` e `rest_all_fill` (L437–455) saltam todos os bytes `Fill` residuais e avançam `rd_ptr` em 1 único ciclo (`vcb_word_popped`, L483).
  - `emit_eep_only` (L460–461) injeta um `EEP` sintético (`flag=1, data=8'h01`) caso um pacote aberto seja interrompido por queda de link (`los_eep_pending`) ou erro de CRC (`synth_idle_eep`).
- **Linhas 495–900 (Atualização Sequencial TX/RX — Commit vs. Rollback):**
  - *Bloco A (L554–601)*: popula `stg_word`/`stg_k` com N-chars de `u_txq`, tratando queda de link (`tx_discard`, ECSS 5.7.10a.3) e auto-preenchendo com `SYM_K27_7` no `EOP`/`EEP` (L586–591).
  - *Bloco B (L606–653)*: avança `tx_in_frame`, `tx_seq_cnt` (módulo 128), `tx_scr_lfsr`, `tx_crc16_lfsr`, `tx_words_sent` e `cnt_tx_frames`.
  - *Bloco C (L658–899)*: trata reset de enlace (`!lane_active`, L658–684), avanço de leitura do VCB (L687–702) e decodificação de cada palavra recebida:
    - `dl_rx_err` (L706–717): marca `r_frame_bad = 1` e contabiliza palavras perdidas em `spec_words`/`orphan_words` para não vazar créditos FCT.
    - `FCT` (L720–731): valida `rx_crc8_ok` e VC0, aciona `rx_got_fct = 1`, confere `exp_seq`.
    - `SIF` (L733–765): se chegou com `r_in_frame == 1` (quadro interrompido), executa **Rollback** (`wr_spec_ptr <= wr_commit_ptr`, L736) e devolve `rx_rollback_words`; verifica `exp_seq`.
    - `SDF` (L767–797): abre recepção de Data Frame (`r_in_frame <= 1`, `rx_scr_lfsr <= 16'hFFFF`, `rx_crc16_lfsr <= rx_crc16_word_nx`), fazendo rollback se um quadro anterior ficou aberto.
    - `EDF` (L799–857): ponto decisivo do **VCB Especulativo**:
      - Erro de quadro ou `r_frame_bad` (L816–824) ou **falha de CRC-16 (`!rx_edf_crc_ok`, L825–833)** ou *gap* de sequência em pacote aberto (L842–848): executa **Rollback instantâneo (`wr_spec_ptr <= wr_commit_ptr`)**, acumula `rx_rollback_words = tot_f_words` para devolver o crédito FCT, incrementa `cnt_crc_err`/`cnt_frame_err`, e programa `drop_tail_com <= 1` + `need_eep_com <= 1`.
      - **CRC-16 válido (L850–855):** executa **Commit atômico (`wr_commit_ptr <= wr_spec_ptr`)**, publica o quadro ao leitor do Host e incrementa `cnt_rx_frames`.
    - *Data Word (L874–896)*: grava `{filt_dw_k, filt_dw_bytes}` em `vcb_mem[wr_spec_ptr]` (L882) e avança `wr_spec_ptr` sem tocar em `wr_commit_ptr`.
- **Linhas 901–940 (Contabilidade Atômica de Créditos TX e Geração de FCT RX):**
  - Atualiza `tx_credit_words` somando `+FCT_WORDS` em `rx_got_fct` e subtraindo `-1` em `tx_consume_stg` (inclusive quando simultâneos no mesmo ciclo, L909–913).
  - Soma em `freed_words_acc` tanto palavras lidas pelo Host (`vcb_word_popped`) quanto palavras descartadas por rollback (`rx_rollback_words`, L924–926); cada múltiplo de `FCT_WORDS` incrementa `tx_fct_pending` (`fct_gen_cnt`), garantindo matematicamente **zero vazamento de créditos (*Zero Credit Leak*)** mesmo sob rajadas de erros no canal!

### 5.3 Verificação Funcional e Evidências Reais GTKWave — Camada Data Link

#### Comportamento Esperado Segundo a ECSS-E-ST-50-11C (Cláusulas 5.3.5–5.3.8 e 5.7)
1. **Scrambler + Bypass K (`5.7.6.2`):** Entrada constante `0x0000_0000` deve sair como palavra PRBS não-nula (`0x14C0_17FF` a partir da semente `0xFFFF`); em uma palavra mista `32'hFBFB_FD13` com `k_in = 4'b1110`, apenas o Byte 0 (`0x13`) sofre XOR (`0xEC`), enquanto `K29.7 EOP (0xFD)` e `K27.7 Fill (0xFB)` passam intactos (`0xFBFB_FDEC`); o Descrambler RX restaura exatamente `0xFBFB_FD13`.
2. **CRC-16 e CRC-8 (`5.7.6.4` / `5.7.6.5`):** Alterar 1 único bit no payload ou em uma palavra `FCT` deve alterar o CRC refletido (`crc16_ok = 0xC0BD ≠ crc16_bad = 0xDC06`; `crc8_ok = 0x22 ≠ crc8_bad = 0xE0`).
3. **Framing, FCT e VCB Commit/Rollback (`5.7.3` / `5.7.6`):** Ao subir `lane_active=1`, os 4 créditos iniciais `FCT` elevam `tx_credit` (`0 → 1 → 2 → 3 → 4`). Um pacote íntegro avança `wr_spec_ptr` e confirma em `wr_commit_ptr` (**Commit**), entregando os 5 bytes + `EOP` e devolvendo `FCT` (`tx_credit = 4`). Ao injetar 1 bit de erro no cabo, `cnt_crc_err` sobe para `1`, `wr_spec_ptr` retrocede de `4 → 2` igualando `wr_commit_ptr` (**Rollback**), `b_h_rx_valid` fica `0` (nenhum dado corrompido passa) e `tx_credit` retorna a `4` (**Zero Credit Leak**).

**Comandos de reprodução:**
```bash
cd simulacoes_rtl && ./run_all.sh   # 02_scrambler_crc (5/5 PASS) e 03_datalink_vcb_fct (6/6 PASS)
```

![Figura 3 — Captura real GTKWave: Scrambler Galois, Bypass de K29.7/K27.7 e detecção de 1 bit no CRC-16/CRC-8](evidencias_gtkwave/fig_03_datalink_scrambler_crc.png)

*Figura 3 (Captura real GTKWave — `02_datalink_scrambler_crc.vcd`): Em **A** (`5 ns`), `data_in=00000000` vira `tx_scr_out=14C017FF` e `rx_unscr_out=00000000`; em **B** (`15 ns`), `data_in=FBFBFD13` (`k_in=1110`) vira `tx_scr_out=FBFBFDEC` (marcadores `FD`/`FB` intactos!) e retorna `FBFBFD13` no RX; em **C** (`25 ns`), `crc16_ok=C0BD` vs `crc16_bad=DC06` e `crc8_ok=22` vs `crc8_bad=E0`.*

![Figura 4 — Captura real GTKWave: Visão completa da Data Link (4× FCT, Commit íntegro e Rollback em erro de bit)](evidencias_gtkwave/fig_04_datalink_vcb_fct.png)

*Figura 4 (Captura real GTKWave — `03_datalink_framing_vcb_fct.vcd`): Em **A** (`44 ns`), `lane_active=1`; até **B** (`172 ns`), `cred_a` sobe `0→1→2→3→4`; em **C** (`268 ns`), `wr_commit_ptr` acompanha `wr_spec_ptr` (Commit) entregando dados em `b_h_rx_data`; em **D** (`1580 ns`), erro injetado aciona `crc_err_b=1`, Rollback e devolução de crédito.*

![Figura 4b — Captura real GTKWave (Zoom): Prova ciclo a ciclo do Rollback no VCB e Zero Credit Leak](evidencias_gtkwave/fig_04b_datalink_rollback_zoom.png)

*Figura 4b (Captura real GTKWave — Zoom `1450–1680 ns` em `03_datalink_framing_vcb_fct.vcd`): Em **A** (`1516 ns`), `a_tx_word=B063B55E` sofre 1 bit flip em `a_to_b_word=B063B5DE` enquanto `wr_spec_ptr` avança `2→3→4` (`wr_commit_ptr` mantido em `2`); em **B** (`1548 ns`), `cred_a` cai `4→3`; em **C** (`1580 ns`), ao chegar o `EDF (0735071C)`, `crc_err_b` vai para `1`, `wr_spec_ptr` recua instantaneamente **`4→2`** (Rollback!) com `b_h_rx_valid=0`; em **D** (`1612 ns`), `cred_a` volta para **`4`** (Zero Credit Leak).*

> **[ESPAÇO RESERVADO PARA PRINTS / ANOTAÇÕES ADICIONAIS DA EQUIPE — CAMADA DATA LINK]**
> *Caso deseje anexar capturas de `wave_h_tx_flag.vcd` ou do perfil `256 B` nominal (`make regress`), insira aqui.*

---

## 6. Camada Lane — Lane Layer (`rtl/lane/`, 2.207 linhas em 13 arquivos)

### 6.1 Análise Técnica Linha a Linha de Todos os 13 Módulos da Lane

#### A. Codec 8B/10B TX (`encoder_8b10b.v` L1–54, `encoder_5b6b.v` L1–107, `encoder_3b4b.v` L1–40)
- **`encoder_5b6b.v` (L1–107):** Recebe `kin`, `rd_in` e `data_in[4:0]` (`EDCBA`), indexando a tabela Widmer–Franaszek completa (`case (sel)` em L25–105) para os 32 valores de dados e os 5 códigos K (`K23.7`, `K27.7`, `K28.y`, `K29.7`, `K30.7`). Calcula `rd_out` pela contagem de bits `1` (`ones == 4 → RD+`, `ones == 2 → RD-`, senão mantém `rd_in`, L17–22).
- **`encoder_3b4b.v` (L1–40):** Converte `data_in[2:0]` (`HGF`) em `fghj[3:0]` aplicando a exceção `D.x.A7` (`use_a7`, L18–19) para evitar sequências de 5 bits iguais consecutivos (que causariam falso `Comma`), e a inversão `k_alt = kin && !rd_mid` (L22) para `K28.{1,2,5,6}`.
- **`encoder_8b10b.v` (L1–54):** Encadeia `u_enc_5b6b` → `u_enc_3b4b` e registra `{data_6b, data_4b}` em `dout[9:0]` e `rd_next` em `rd_reg`. Quando `rd_rst == 1` (`!line_driver_en`), força `rd_reg <= 1'b0` (`RD-`, ECSS 5.3.2g).

#### B. Codec 8B/10B RX (`decoder_8b10b.v` L1–88, `decoder_6b5b.v` L1–78, `decoder_4b3b.v` L1–72)
- **`decoder_6b5b.v` (L1–78):** Decodifica `din[5:0]` (`abcdei`) em `dout[4:0]` (`EDCBA`), sinalizando `k_out=1` para `K28` (`001111`/`110000`, L56), `err_out=1` para códigos inexistentes (L60), e verificando violações de disparidade incluindo os casos especiais balanceados `D.7` (`111000`/`000111`, L71–75).
- **`decoder_4b3b.v` (L1–72):** Decodifica `din[3:0]` (`fghj`) em `dout[2:0]` (`HGF`), validando todas as restrições `K28.y`, `K.x.7` (`x ∈ {23,27,29,30}`) e `D.x.A7` (`L42–53`), e checando disparidade inclusive para `D.x.3` (`1100`/`0011`, L65–69).
- **`decoder_8b10b.v` (L1–88):** Rejeita os 4 caracteres K proibidos na Tabela 5-11 da ECSS (`K28.1=0x3C`, `K28.4=0x9C`, `K28.6=0xDC`, `K23.7=0xF7`) quando `SPACEFIBRE_STRICT_K=1` (`unused_sf_k`, L63–65). Suprime falso erro de disparidade no 1º símbolo após alinhamento via `rd_sync` (L68). Em qualquer erro (`any_err`), substitui a saída por `K0.0` (`kout=1, dout=8'h00`, L81–82, ECSS 5.5.7j/k).

#### C. `rtl/lane/word_aligner.v` (89 linhas — ECSS 5.5.6)
- **Linhas 19–35:** Mantém registrador de deslocamento de 20 bits (`shift_reg_next = {shift_reg[9:0], din_10b}`, L22) e extrai em paralelo as 10 janelas candidatas `cand[0..9]`, comparando cada uma contra os 4 padrões exatos de vírgula (`K28.5`: `10'h0FA`/`10'h305`; `K28.7`: `10'h0F8`/`10'h307`, L32–33).
- **Linhas 40–87:** Prioridade combinacional escolhe `found_offset`. Quando `!word_aligned && found_comma`, trava `word_aligned <= 1'b1` e fixa `offset_reg <= found_offset` (L73–77). Só destrava se `realign == 1` (queda de sinal, `ClearLine`, `pol_flip_pulse` ou pedido de `rx_word_sync`).

#### D. `rtl/lane/rx_word_sync.v` (185 linhas — ECSS 5.5.7 e 5.5.8, Figura 5-30)
- **Linhas 27–54:** Implementa a FSM de sincronização `SYNC_LOST (0)`, `SYNC_CHECK (1)`, `SYNC_READY (2)` (`sync_ready`), montando 4 símbolos em `{sym_byte, b2, b1, b0}`. Mantém estágio de retenção de 1 palavra (`hold_valid`, `hold_word`, `hold_k`, `hold_err`, L41–44) exclusivamente para cumprir a **Cláusula 5.5.7l**.
- **Linhas 84–121:** Em `SYNC_LOST`, aguarda `is_comma` (`K28.5` ou `K28.7` sem erro) para definir `Byte0` e avançar a `SYNC_CHECK`. Se uma vírgula aparecer fora da posição `Byte0` (`sym_idx != 0`, L94–121 — ECSS 5.5.7g), realinha imediatamente a fronteira da palavra em `Byte0`, invalida a palavra retida e atual como `RXERR` e incrementa `check_err_cnt` (disparando `realign_req` ao chegar em 4 erros).
- **Linhas 123–179:** Ao fechar o 4º símbolo (`sym_idx == 2'd3`, L142–178), emite a palavra retida $N-1$: se a palavra atual $N$ teve erro (`full_err == 1`), **tanto $N-1$ quanto $N$ são substituídas por `RXERR`** (`word_err_out = hold_err | full_err`, L149–158 — ECSS 5.5.7l!). Atualiza `sync_st` entre `SYNC_CHECK` e `SYNC_READY` (ver Achado #6 no Cap. 7 sobre o critério simplificado de 1 palavra em `SYNC_CHECK → SYNC_READY`).

#### E. `rtl/lane/elastic_buffer.v` (187 linhas — Dual-Clock Assíncrono CDC Gray, ECSS 5.5.3)
- **Linhas 12–62 (Parâmetros, Portas Dual-Clock e Conversão Gray):** FIFO assíncrona circular de 8 palavras de 37 bits (`{din_err, din_k[3:0], din_word[31:0]}`) cruzando o domínio de escrita (`wr_clk = rx_clk`, clock recuperado pelo CDR/HSSL) para o domínio de leitura (`rd_clk = clk`, clock local da FPGA/ASIC), com `HIGH_WATERMARK = 6`, `LOW_WATERMARK = 1`, `START_LEVEL = 3` (ponto médio ótimo da FIFO) e constante `WORD_SKIP = 32'h7F7F_CEFC` (`K_SKIP = 4'b0001`). Implementa as funções `bin2gray` e `gray2bin` de 4 bits (3 bits de endereço + 1 bit de volta) garantindo que apenas 1 bit transite por cruzamento de domínio.
- **Linhas 69–113 (Domínio de Escrita `wr_clk`):** Sincroniza `rd_ptr_gray` para `wr_clk` via 2 flip-flops (`rd_gray_w1`, `rd_gray_w2`), calcula a ocupação conservadora `wr_occ = wr_ptr_bin - gray2bin(rd_gray_w2)` e dispara **`do_del = wr_en && is_skip_in && (wr_occ >= 6)`**, descartando o `SKIP` antes de gravar para evitar *overflow*.
- **Linhas 115–185 (Domínio de Leitura `rd_clk`):** Sincroniza `wr_ptr_gray` para `rd_clk` via 2 flip-flops (`wr_gray_r1`, `wr_gray_r2`), calcula `rd_occ = gray2bin(wr_gray_r2) - rd_ptr_bin`, aguarda `rd_occ >= START_LEVEL (3)` para iniciar `rd_phase` e dispara **`do_ins = rd_tick && (rd_occ <= 1)`**, retendo `rd_ptr_bin` e injetando `WORD_SKIP` na saída para evitar *underflow*. Ambos os lados suportam `wr_flush` / `rd_flush` síncronos sem *gating* de reset assíncrono.

#### F. `rtl/lane/llcw_processor.v` (175 linhas — ECSS 5.3.3 e Tabela 5-3)
- **Linhas 38–62:** Define os 9 comandos LLCW e todos os 13 símbolos 8B/10B da Tabela 5-3 (`K28.5=BC`, `K28.7=FC`, `D14.6=CE`, `D17.1=31` invertido, `D6.2=46` `INIT1`, `D25.5=B9` `iINIT1`, `D6.5=A6` `INIT2`, `D25.2=59` `iINIT2`, `D24.1=38` `INIT3`, `D31.3=7F` `SKIP`, `D15.6=CF` `IDLE`, `D30.3=7E` `STANDBY`, `D4.3=64` `LOST_SIGNAL`).
- **Linhas 67–93 (Montador TX combinacional):** Monta `tx_llcw_word` com `tx_llcw_k_flags = 4'b0001`, inserindo `tx_capabilities_in` no Byte 3 de `INIT3` (L78) e `tx_reason_in` no Byte 3 de `STANDBY`/`LOST_SIGNAL` (L81–82).
- **Linhas 100–173 (Decodificador RX e Filtro LLCW):** Identifica toda palavra no espaço LLCW (`is_k28_5_word || is_k28_7_llcw` → `rx_is_llcw_space = 1`), decodifica `rx_cmd_type`, sinaliza `rx_llcw_err = 1` para LLCWs malformadas (L119, 137, 155, 158) e registra `rx_capabilities_out <= rx_b3` + `rx_caps_valid <= 1` ao receber `CMD_INIT3` (L169–171).

#### G. `rtl/lane/rxerr_counter.v` (57 linhas — ECSS 5.5.2.11)
- **Linhas 9–55:** Contador *leaky-bucket* de 16 bits (`rxerr_cnt`) ativo somente quando `active_state == 1`. Usa `error_threshold` (ou `DEFAULT_THRESHOLD=8` se `0`), levanta `threshold_exceeded = (rxerr_cnt >= effective_threshold) && (rxerr_cnt > 0)` (L29–30). Cada `rx_err_tick` soma `+1` (saturando em `0xFFFF`); a cada `DECAY_WORDS = 16384` palavras boas sem erro, decrementa `rxerr_cnt` em `1` (L45–52).

#### H. `rtl/lane/fsm_layer.sv` (397 linhas — Máquina LISM, ECSS 5.5.2 e Figura 5-29)
- **Linhas 66–77:** `typedef enum logic [3:0]` com os **10 estados normativos exatos** da ECSS Figura 5-29: `LISM_DISABLED (0)`, `LISM_CLEAR_LINE (1)`, `LISM_WAIT (2)`, `LISM_STARTED (3)`, `LISM_INVERT_RX_POL (4)`, `LISM_CONNECTING (5)`, `LISM_CONNECTED (6)`, `LISM_ACTIVE (7)`, `LISM_PREPARE_STANDBY (8)` e `LISM_LOSS_OF_SIGNAL (9)`.
- **Linhas 99–128 (Condições de Transição):**
  - `clr_done`: `clr_cnt >= TIMER_CLEAR_LIMIT - 1` (tempo de silêncio elétrico em `ClearLine`).
  - `init_timed_out`: `init_tmo_cnt >= INIT_TIMEOUT_WORDS (5000)` palavras TX.
  - `abort_tx_done`: `32` palavras `STANDBY` ou `LOST_SIGNAL` transmitidas antes de ir a `ClearLine`.
  - `rx_3x_iinit`, `rx_3x_init23`, `rx_3x_init3` (que exige **tanto 3× `INIT3` recebidos quanto 3× `INIT3` transmitidos**, L113–114!), `rx_3x_standby`, `rx_3x_los`.
  - `hsk_words_ok` (L119–120): exige `rx_sync_ready == 1`, `good_word_cnt >= HANDSHAKE_WORDS - 1` (`1023` palavras consecutivas sem erro) e ao menos 1 `INIT1`/`INIT2` visto (`next_saw_init12`).
- **Linhas 131–216 (`always_comb` de Próximo Estado):** Implementa fielmente o diagrama da Figura 5-29: prioridade global de `lane_reset_req` e `rx_3x_los`/`rx_3x_standby` → `LISM_CLEAR_LINE`; em `LISM_STARTED`, `rx_3x_iinit` → `LISM_INVERT_RX_POL` e `hsk_words_ok` → `LISM_CONNECTING`; em `LISM_CONNECTING`, `rx_3x_init23` → `LISM_CONNECTED`; em `LISM_CONNECTED`, `rx_3x_init3` → `LISM_ACTIVE`; em `LISM_ACTIVE`, `loss_of_signal || ber_exceeded || INIT1/iINIT1` → `LISM_LOSS_OF_SIGNAL`.
- **Linhas 219–320 (`always_ff` de Registradores e Contadores):** Gerencia `invert_rx_pol` e `pol_flip_pulse` (L240–245: zera em `ClearLine`, inverte na entrada em `LISM_INVERT_RX_POL`), reseta `good_word_cnt` diante de qualquer `rx_word_err` (L269–271), e atualiza todos os contadores `cnt_iinit`, `cnt_init2`, `cnt_init3`, `cnt_tx_init3`, `cnt_standby`, `cnt_lost_sig`.
- **Linhas 323–395 (`always_comb` de Saídas):** Gera `line_driver_en` (`0` em `Disabled`/`ClearLine`/`Wait`, `1` nos demais), `line_rx_en`, `cdr_en`, `tx_llcw_cmd`, `lane_active` (`1` apenas em `LISM_ACTIVE`), `lism_state_ecss_o[3:0]` e o código compacto `current_state_o[2:0]`.

#### I. `rtl/lane/spacefibre_lane_top.v` (482 linhas — Arquitetura Dual-Clock `rx_clk` / `clk`)
- **Linhas 67–148 (Sincronizadores de Reset, PHY e CDC de Controles):**
  - Sincronizadores de reset independentes para ambos os domínios (`rst_sync` em `clk` → `rst_int_n`; `rst_rx_sync` em `rx_clk` → `rst_rx_n`).
  - Sincronizadores 2-FF de entradas da PHY (`pll_lock_sync` → `pll_lock_int` e `los_sync` → `los_int`, L86–98).
  - Cruzamento CDC `clk → rx_clk` para `cdr_en_rx_sync`, `inv_pol_rx_sync` e sincronizador de pulso *toggle* `pol_flip_tog → pol_flip_rx_sync` (`pol_flip_rx_pulse`, L120–144).
  - Inversor digital de polaridade RX no domínio `rx_clk`: `wire [9:0] phy_rx_symbol = (INTERNAL_POLARITY_INV && inv_pol_rx) ? ~phy_rx_raw : phy_rx_raw;` (L148).
- **Linhas 150–266 (Front-End RX em `rx_clk` + Elastic Buffer Dual-Clock CDC):** Encadeia `word_aligner` → `decoder_8b10b` → `rx_word_sync` operando integralmente no domínio **`rx_clk`** (clock recuperado pelo CDR/HSSL). Os sinais `word_aligned` e `ws_sync_ready` cruzam para `clk` via sincronizadores 2-FF (L217–228), enquanto as palavras de 32 bits atravessam `elastic_buffer_inst` (`wr_clk = rx_clk`, `rd_clk = clk`, `START_LEVEL = 3`, L241–266).
- **Linhas 268–347 (LLCW + Filtro RX + RXERR 100% Síncrono em `clk`):** `llcw_proc_inst` e o filtro registrado para a Data Link operam no domínio `clk`. Em `Active`, somente palavras fora do espaço LLCW (`!rx_is_llcw_space`) sobem para `dl_rx_word`; `rx_err_tick = lane_active && eb_dout_valid && (eb_dout_err || rx_llcw_err)` contabiliza erros no domínio `clk` sem nenhum cruzamento combinacional assíncrono.
- **Linhas 350–480 (Serializador TX 32b→4×10b, Gerador de `SKIP` e Instância LISM):** Gira `tx_sym_idx` (`0..3`) enviando 1 byte/ciclo ao `encoder_8b10b`, injeta `CMD_SKIP` a cada `SKIP_PERIOD` palavras (`5000`), emite `CMD_IDLE` (`32'hCFCF_CEFC`) quando ocioso e conecta `.pll_lock(pll_lock_int)`, `.loss_of_signal(los_int)` e `.rx_sync_ready(ws_sync_ready_sys)` em `fsm_inst` (`TIMER_CLEAR_LIMIT = 250`).

### 6.2 Verificação Funcional e Evidências Reais GTKWave — Camada Lane

#### Comportamento Esperado Segundo a ECSS-E-ST-50-11C (Cláusulas 5.3.2–5.3.3 e 5.5)
1. **LISM Completa + Gate de `pll_lock` (`5.5.2`):** Enquanto `pll_lock = 0`, a LISM permanece retida em `Wait` com `line_driver_en = 0`. Ao travar `pll_lock = 1`, `lane_reset` entra em `CLEAR_LINE` com `line_driver_en=0` (`TX_PALAVRA="SILENCIO(0V)"`); `lane_start` avança para `STARTED(INIT1)` ligando `line_driver_en=1` e contando `good_word_cnt`; segue para `CONNECT(INIT2)` → `CONNECT(INIT3)` trocando capacidades `0x07` (`far_caps_valid=1`) → `ACTIVE` elevando `lane_active=1` e transmitindo palavras de 32 bits (`0xCAFE_A55A` / `0xDEAD_BEEF`) com `rxerr=0`.
2. **Elastic Buffer Dual-Clock CDC & `SKIP` (`5.5.3`):** Sob relógios genuinamente assíncronos (`wr_clk = 7,6 ns` vs. `rd_clk = 8,0 ns`), ponteiros Gray (`wr_ptr_gray` / `rd_ptr_gray`) transitam apenas 1 bit por vez. Com 1 palavra (`< START_LEVEL=3`), `dout_valid` fica retido; em `wr_fill_count >= 6` (`HIGH_WATERMARK`), `SKIP (7F7F_CEFC)` aciona `skip_deleted = 1`; ao drenar até `fill_count = 1` (`LOW_WATERMARK`), `skip_inserted = 1` emite `7F7F_CEFC` com 100% dos dados úteis íntegros e em ordem (`00000001..00000006`).
3. **Inversão Automática de Polaridade RX sob Clocks Assíncronos (`5.5.2.6`):** Com dois nós rodando em cristais independentes (`clk_a = 8,00 ns`, `clk_b = 8,02 ns`, `rx_clk_a = clk_b`) e cabo invertido (`rx_10b = ~tx_10b`), a LISM conta `3× iINIT1`, entra em `4` (`LISM_INVERT_RX_POL`), ativa `invert_rx_polarity = 1` e sobe o enlace até `Active` com `rxerr = 0`.
4. **8B/10B, Word Aligner, LLCW e RXERR (`5.5.6`–`5.5.7`):** Round-trip sem erro de código/disparidade, trava em vírgula `K28.7 (0x0F8)` desalinhada, decodificação de `INIT3 (0x07)`/`SKIP (7F7F_CEFC)` e disparo de `threshold_exceeded=1` ao atingir o limiar de erros.

**Comandos de reprodução:**
```bash
make wave_lism                      # build/wave_demo_lism.vcd + tb/demo_lism.gtkw
cd simulacoes_rtl && ./run_all.sh   # 32/32 PASS: 04_elastic_buffer (5/5), 05_lane_submod (6/6), 06_lane_lism_pol (5/5)
```

![Figura 5 — Captura real GTKWave: Máquina de Estados LISM completa (ClearLine -> Started -> INIT2 -> INIT3 -> Active)](evidencias_gtkwave/fig_05_lane_lism.png)

*Figura 5 (Captura real GTKWave — `wave_demo_lism.vcd`): Marcadores **A–E** evidenciam toda a sequência normativa: **A** (`52 ns`) `CLEAR_LINE` com `line_driver_en_a=0` (`SILENCIO(0V)`); **B** (`236 ns`) `STARTED(INIT1)` com `line_driver_en_a=1` e `good_word_cnt` subindo; **C** (`964 ns`) `CONNECT(INIT2)`; **D** (`1284 ns`) `CONNECT(INIT3)` carregando `far_caps_a=07` (`far_caps_valid_a=1`); **E** (`1604 ns`) `ACTIVE` com `lane_active_a=1` e `dl_tx_word_a=CAFEA55A` chegando íntegro em `dl_rx_word_b` com `rxerr_a=0`.*

![Figura 6 — Captura real GTKWave: Elastic Buffer Dual-Clock Assíncrono (CDC Gray) e palavra SKIP (HIGH=6 e LOW=1)](evidencias_gtkwave/fig_06_lane_elastic_buffer.png)

*Figura 6 (Captura real GTKWave — `04_lane_elastic_buffer_skip.vcd`): `wr_clk (7,6 ns)` e `rd_clk (8,0 ns)` operam assincronamente com `rd_ptr_gray` avançando em código Gray exato (`0000→0001→0011→0010→0110→0111→0101`). Em **A** (`52 ns`), `fill_count=1` (< `START_LEVEL=3`) retém `dout_valid=0`; em **B** (`178,6 ns`), com `wr_fill_count` em `HIGH=6/7` e chegada de `din_word=7F7FCEFC`, dispara `skip_deleted=1`; em **C** (`348 ns`), ao drenar para `fill_count=1`, dispara `skip_inserted=1` emitindo `dout_word=7F7FCEFC` após entregar intactos `00000001..00000006`.*

![Figura 7 — Captura real GTKWave: Gate de pll_lock, operação Dual-Clock assíncrona e correção automática de polaridade RX](evidencias_gtkwave/fig_07_lane_polarity.png)

*Figura 7 (Captura real GTKWave — `06_lane_lism_and_polarity.vcd`): Antes de **A** (`332 ns`), `pll_lock=0` mantém `lism_state_ecss=2 (WAIT)` e `drv_a=0`; ao subir `pll_lock=1` em **A**, o enlace assíncrono (`clk_a` vs `clk_b`) atinge `Active` em **B** (`1700 ns`). Em **C** (`2868 ns`), `invert_cable=1` inverte os 10 bits (`000→3FF`); em **D** (`3404 ns`), `lism_state_ecss=4 (InvertRxPolarity)` levanta `inv_pol_a=1`; em **E** (`4748 ns`), ambos os nós retornam a `Active` com `err_a=0` e `err_b=0`.*

![Figura 8 — Captura real GTKWave: Codec 8B/10B, Word Aligner (K28.7 desalinhada), LLCW (INIT3/SKIP) e Contador RXERR](evidencias_gtkwave/fig_08_lane_8b10b_llcw.png)

*Figura 8 (Captura real GTKWave — `05_lane_8b10b_llcw_align.vcd`): Em **A** (`36 ns`), `enc_din=FC/CE` → `enc_dout=0F8/1C6` → `dec_dout=FC/CE` com `code_err=0, disp_err=0`; em **B** (`52–60 ns`), `wa_din=00F/22A` (vírgula deslocada em bits) trava `wa_dout=0F8`, `wa_aligned=1` e `wa_comma=1`; em **C** (`68 ns`), `llcw_cmd=5` (`0738CEBC` → `llcw_rx_caps=07`) e `llcw_cmd=6` (`7F7FCEFC`); em **D** (`108 ns`), `err_cnt` atinge `4` e dispara `err_exceeded=1`.*

> **[ESPAÇO RESERVADO PARA PRINTS / ANOTAÇÕES ADICIONAIS DA EQUIPE — CAMADA LANE]**
> *Espaço disponível para eventuais capturas complementares em conjunto (ex.: perda de sinal `LossOfSignal` de `tb_spacefibre_system.v` ou injeção de erro `5.5.7l` em `rx_word_sync.v`).*

---

## 7. Auditoria Técnica: Erros Reais Encontrados, Desvios da Norma e Melhorias Futuras

A auditoria linha a linha dos 20 arquivos RTL (`3.451` linhas), do `Makefile` e da documentação de interface (`docs/icd_preliminar.md`) revelou **14 pontos concretos de melhoria**, classificados por criticidade técnica para o planejamento do próximo ciclo:

### 7.1 Pontos Críticos para Integração em FPGA (NG-ULTRA) / ASIC Real — **TODOS RESOLVIDOS NO RTL**

Os 4 bloqueios críticos identificados na auditoria inicial foram **corrigidos e revalidados** nesta entrega final, restando **exclusivamente a instanciação do wrapper/pinagem física do transceptor HSSL** no ambiente NanoXplore Impulse no momento da montagem em bancada:

| ID | Arquivo | Achado Original | Status Final | Solução Implementada e Verificada |
| :---: | :--- | :--- | :---: | :--- |
| **A1** | `spacefibre_node_top.v`, `spacefibre_lane_top.v`, `fsm_layer.sv` | `TIMER_CLEAR_LIMIT = 200` gerava apenas `1,6 µs` em `125 MHz` (abaixo dos `2,0 µs` da ECSS 5.5.2.3b.1). | **RESOLVIDO ✔** | Atualizado para **`TIMER_CLEAR_LIMIT = 250`** (`2,00 µs` @ `125 MHz` e `2,50 µs` @ `100 MHz`). |
| **A2** | `spacefibre_lane_top.v`, `spacefibre_node_top.v` | `pll_lock` fixo em `1'b1`, divergindo de `docs/icd_preliminar.md`. | **RESOLVIDO ✔** | Porta `pll_lock` exposta até o topo com sincronizador 2-FF (`pll_lock_sync`) e testada em `tb_06` (LISM retida em `Wait` enquanto `pll_lock=0`). |
| **A3** | `elastic_buffer.v`, `spacefibre_lane_top.v`, `spacefibre_node_top.v` | Elastic Buffer em domínio de clock único (sem CDC para `rx_usrclk` do SerDes HSSL). | **RESOLVIDO ✔** | Evoluído para **FIFO Assíncrona Dual-Clock (`wr_clk=rx_clk` → `rd_clk=clk`) com ponteiros Gray**, sincronizadores 2-FF de controle/status e validado sob clocks assíncronos em `tb_04` (`5/5 PASS`), `tb_06` (`5/5 PASS`) e OpenSTA Dual-Clock. |
| **A4** | `scripts/mark_dont_use.py`, `scripts/repair_fanout.py` | Scripts ausentes em `scripts/` impedindo `make synth` / `make repair`. | **RESOLVIDO ✔** | Scripts restaurados do histórico Git e `repair_fanout.py` atualizado com `--skip clk --skip rx_clk`; pipeline completo reexecutado com sucesso. |

### 7.2 Desvios Normativos ECSS-E-ST-50-11C e *Corner Cases* de Protocolo

| ID | Arquivo e Linha | Achado Técnico Real | Impacto | Correção Recomendada |
| :---: | :--- | :--- | :--- | :--- |
| **A5** | `sf_datalink.v:721,910` | **Campo `Mult` da palavra `FCT` ignorado:** O receptor confere apenas `rb1[4:0] == 5'd0` (VC0) e soma sempre `1 × FCT_WORDS`, ignorando o multiplicador `rb1[7:5]` (ECSS Tabela 5-9). | Interoperabilidade reduzida se um parceiro comercial enviar `FCT` com `Mult > 0` (concedendo múltiplos créditos por palavra). | Decodificar `Mult = rb1[7:5]` e somar `(1 << Mult) * FCT_WORDS` (ou tabela normativa ECSS 5.3.5.4). |
| **A6** | `rx_word_sync.v:161–164` | **Promoção `CheckSync → Ready` em 1 única palavra válida:** A ECSS Figura 5-30 exige múltiplas palavras válidas consecutivas sem erro para declarar `Ready`. | Maior suscetibilidade a falso travamento inicial sob rajada severa de ruído no cabo. | Adicionar contador configurável (ex.: 4 a 16 palavras válidas consecutivas) antes de promover para `SYNC_READY`. |
| **A7** | `llcw_processor.v:165–173` | **`rx_caps_valid` não limpa em `lane_reset` / `ClearLine`:** O registrador só zera em `!rst_n`, retendo capacidades da sessão anterior após uma reconexão. | Se o nó remoto reconectar com `DataScrambled` diferente, o RX pode usar o bit antigo antes do novo `INIT3`. | Adicionar entrada `clear_caps` conectada a `(lism_state_ecss == LISM_CLEAR_LINE)` para zerar `rx_caps_valid`. |
| **A8** | `sf_datalink.v:95–96` | **Assimetria na negociação do Scrambler TX vs. RX:** `rx_scramble_active` adapta-se a `far_end_capabilities[2]`, mas o TX usa `data_scrambled_en` fixo sem checar se o remoto suporta Scrambler. | Se o remoto anunciar `DataScrambled = 0`, nosso TX ainda enviará dados embaralhados. | Condicionar `tx_scramble_en = data_scrambled_en && (!far_end_caps_valid || far_end_capabilities[2])` conforme política ECSS 5.7.9. |
| **A9** | `sf_datalink.v:912,918` | **Saturação silenciosa de crédito FCT excedente:** Créditos acima de `RX_BUF_WORDS` são saturados silenciosamente sem sinalizar erro de crédito FDIR (ECSS 5.7.3.4). | Dificulta diagnóstico de falha de contabilidade no nó parceiro. | Adicionar contador de diagnóstico `cnt_credit_ovf` (ou evento FDIR). |
| **A10** | `fsm_layer.sv:356–390`, `spacefibre_node_top.v:55` | **Colapso de estados em `lane_state[2:0]`:** `CONNECTING (INIT2)` e `CONNECTED (INIT3)` compartilham o código `3'd3` na saída externa de 3 bits. | Impede distinguir `INIT2` de `INIT3` diretamente nos pinos de status da MIB. | Expor `lism_state_ecss_o[3:0]` (4 bits, todos os 10 estados) no topo `spacefibre_node_top.v`. |

### 7.3 Melhorias Arquiteturais e Roadmap para o Próximo Ciclo (2027)

| ID | Área | Melhoria Planejada | Benefício Técnico |
| :---: | :--- | :--- | :--- |
| **M1** | Data Link — Retry | Implementar **Retry Buffer** (`ACK` / `NACK` / `FULL` / `RETRY`) conforme ECSS 5.7.4. | Recuperação transparente de quadros corrompidos sem truncar pacotes com `EEP`. |
| **M2** | Data Link — Multi-VC & QoS | Expandir de `VC0` para **2–4 Virtual Channels** com árbitro de QoS (*Priority + Bandwidth Reservation + Scheduled*) e **Broadcast Frames (`SBF`/`EBF`)**. | Suporte simultâneo a telemetria crítica, dados científicos de alta banda e sincronismo de tempo (*Time-Codes*). |
| **M3** | Memória (`vcb_mem` 256 B) | Migrar `vcb_mem` para **BRAM** na FPGA NG-ULTRA e **macro SRAM OpenRAM/SKY130** no perfil ASIC `MAX_FRAME_BYTES = 256`. | Reduz drasticamente área de flip-flops (~`9,2 kbits` por VC em 256 B × 4 quadros) mantendo interoperabilidade nominal ECSS. |
| **M4** | Multi-Lane & Roteador | Evoluir `sf_network.v` para matriz *crossbar* multiporta (`0x01..0x1F`) e adicionar camada **Multi-Lane (2x/4x)** com *striping* e *deskew* (ECSS 5.6). | Escalabilidade para `2,5` a `5,0 Gbps` com redundância ativa (*graceful degradation*). |
