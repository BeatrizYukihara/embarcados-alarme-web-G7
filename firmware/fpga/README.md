# Interface ESP32 – lado do FPGA

Bloco `esp32_interface` para o Block Design da Basys 3. Faz o FPGA conversar com a ESP32
pelo protocolo GPIO descrito em `../README.md`, num clock só (100 MHz) e sem tirar decisão
nenhuma da central: a ESP só **pede**, quem decide é o FPGA.

```
fpga/
├── src/
│   ├── sinc_2ff.vhd          sincronizador de 2 FFs (entradas da ESP e reset)
│   ├── esp_tx_quadro.vhd     MEF que manda o quadro de 10 nibbles (DADOS + REQ/ACK)
│   ├── esp_rx_pedidos.vhd    MEF que recebe ARM/DISARM/ISO_REQ e responde CMD_ACK/CMD_RES
│   ├── esp_supervisor.vhd    MEF do heartbeat e do reset da ESP (máx. 3 tentativas)
│   └── esp32_interface.vhd   topo: junta tudo, base de tempo de 1 ms, monta o quadro
├── sim/tb_esp32_interface.vhd  testbench com um modelo da ESP igual ao firmware
├── esp32_interface.xdc       pinos (remapeados para não bater nos sensores)
└── adicionar_ao_bd.tcl       cria o bloco no BD e as portas externas
```

## Simular (GHDL)

```
ghdl -a src/sinc_2ff.vhd src/esp_tx_quadro.vhd src/esp_rx_pedidos.vhd src/esp_supervisor.vhd src/esp32_interface.vhd sim/tb_esp32_interface.vhd
ghdl -r tb_esp32_interface --stop-time=60sec
```

No Vivado: adicionar os 5 arquivos de `src/` + o TB como simulation source e rodar 25 s.
O TB usa clock de 100 kHz para ficar rápido; os tempos em ms são os reais. Ele confere 24
itens: quadro periódico e na mudança, checksum, pedido que já estava alto no reset ignorado,
arme aceito/recusado, desarme sempre recusado, isolar/reintegrar, chave da placa isolando
sem rede, reset da ESP depois de 2 s sem heartbeat, pulso de 100 ms, parada depois de 3
tentativas, volta da ESP e atraso saturado em 120.

## Colocar no Block Design

1. Com o `Projeto_SE` e o BD abertos: `source .../firmware/fpga/adicionar_ao_bd.tcl`.
   Ele adiciona os VHDL, cria `esp32_if_0` por *module reference*, faz as portas externas
   `ESP_*` e liga `clk` e `reset_geral`.
2. Adicionar `esp32_interface.xdc` às constraints.
3. Ligar as entradas de estado:

| Porta | Liga em |
|---|---|
| `CENTRAL_EST[2:0]` | estado da central: 0 DESARMADA, 1 ARMANDO, 2 ARMADA, 3 ATRASO, 4 DISPARO |
| `SIRENE` | saída da sirene/buzzer |
| `ZONA1_EST..ZONA4_EST[2:0]` | `SAIDA_ESTADO` de cada MEF_zonas |
| `TESTE_Z[3:0]` | `SAIDA_MODO_TESTE` das zonas (Concat) |
| `F_Z[3:0]` | chaves de falha (as mesmas que vão em `FALHA`) |
| `DEG_Z[3:0]` | `SAIDA_DEGRADACAO` das zonas (Concat) |
| `ORIGEM[2:0]` | por que a central mudou: 1 ESP, 2 botão, 3 chave, 4 tempo (0 se a central não tiver) |
| `ATRASO_S[6:0]` | atraso configurado em segundos |
| `SW_EN[3:0]` / `EN_Z[3:0]` | as chaves SW3–SW6 entram em `SW_EN`; `EN_Z` vai no `ZONA_HABILITADA` das zonas |
| `PED_ARMAR` | pulso de 1 ciclo: entra na central como "pedido de arme", em OU com o comando local |
| `ESP_INDISPONIVEL` | LED ou ponto decimal do display |

`PED_DESARMAR` fica sempre em 0 (generic `DESARME_REMOTO = false`): desarme é só pelo botão
físico, como o professor pediu.

## Escolhas para defender na arguição

- **Um clock só.** Todas as MEFs rodam em `clk`. Os tempos (timeouts, período do quadro,
  heartbeat) saem de um pulso `tick_ms` usado como *clock enable*. Nada de clock gerado
  por contador, que é o que dá TIMING-17 no projeto atual.
- **Sincronizador de 2 FFs** em toda entrada da ESP: o sinal muda a qualquer hora em relação
  ao clock do FPGA; o 1º FF pode ficar metaestável, o 2º entrega um nível estável para a MEF.
  `ASYNC_REG` faz o Vivado colocar os dois FFs juntos.
- **Handshake de 4 fases** em vez de temporização fixa: os dois lados não precisam ter a
  mesma velocidade. O FPGA só passa para o próximo nibble depois de ver ACK subir e descer.
  O dado é colocado um estado antes do REQ subir (dado estável quando a ESP lê).
- **Quadro fotografado** no início: se a central muda no meio do envio, o quadro sai inteiro
  com o estado antigo e o novo vai logo depois (≥ 10 ms entre quadros, maior que os 5 ms que a
  ESP espera entre nibbles, assim ela descarta um quadro pela metade e ressincroniza).
- **Checksum XOR** dos 9 nibbles: quadro corrompido ou pego pela metade é descartado na ESP.
- **Timeouts nos dois lados**: se a ESP trava no meio, o FPGA aborta em 50 ms e tenta de novo.
  A central nunca espera a ESP.
- **Pedido por borda**: um REQ que já estava em 1 quando o FPGA ligou é ignorado até voltar a 0.
  Com a ESP em reset os pinos flutuam e o PULLDOWN do XDC segura em 0. Pedido com a ESP sem
  heartbeat nem é respondido. Isso, mais a validade curta do comando na nuvem, garante que
  nenhum comando antigo é executado depois de um reset.
- **O FPGA decide**: arme só com a central desarmada; isolar/reintegrar só desarmada;
  desarme remoto recusado sempre. A chave da placa sempre isola (`EN_Z = SW_EN and not
  ISO_REMOTO`), então isolar funciona sem rede, que é o requisito; pelo app é extra.
- **Supervisor da ESP**: 2 s sem borda no heartbeat → segura o EN em 0 por 100 ms (via NPN),
  espera 5 s de boot, monitora de novo. No máximo 3 resets seguidos; depois para e acende
  `ESP_INDISPONIVEL`. As tentativas zeram depois de 30 s de heartbeat bom. Nada disso mexe na
  central: sem ESP o alarme continua armado e disparando, só não avisa a nuvem.
- **Por que NPN no EN**: o EN da ESP tem pull-up; o FPGA só puxa para o GND pelo transistor,
  nunca liga 3,3 V num pino da ESP que outro circuito também controla. O 10 kΩ na base mantém
  a ESP ligada enquanto o FPGA ainda está configurando (pinos em alta impedância).
