## Interface Basys 3 <-> ESP32 (G7). Juntar ao XDC do Block Design final.
## Nomes das portas = portas externas criadas por adicionar_ao_bd.tcl.
##
## 04/12: remapeado porque os sensores do Projeto_SE ocupam JC1, JC7, JXADC1, JXADC7 e JB1.
## Só 5 sinais mudaram de pino no FPGA (DADOS[0], REQ, ACK, ISO_ZONA[0], ESP_RESET -> Pmod JA).
## Do lado da ESP32 nada mudou (mesmos GPIOs do config.h).
## Pinos de sensor que ficam onde estão: JA4 G2, JA10 G3, JB1 A14, JB7 A15, JB9 C15,
## JC1 K17, JC7 L17, JXADC1 J3, JXADC7 K3.

## ---------- FPGA -> ESP ----------
set_property -dict {PACKAGE_PIN J1  IOSTANDARD LVCMOS33} [get_ports {ESP_DADOS[0]}]      ;# JA1  -> GPIO36
set_property -dict {PACKAGE_PIN M18 IOSTANDARD LVCMOS33} [get_ports {ESP_DADOS[1]}]      ;# JC2  -> GPIO39
set_property -dict {PACKAGE_PIN N17 IOSTANDARD LVCMOS33} [get_ports {ESP_DADOS[2]}]      ;# JC3  -> GPIO32
set_property -dict {PACKAGE_PIN P18 IOSTANDARD LVCMOS33} [get_ports {ESP_DADOS[3]}]      ;# JC4  -> GPIO33
set_property -dict {PACKAGE_PIN L2  IOSTANDARD LVCMOS33} [get_ports {ESP_REQ}]           ;# JA2  -> GPIO34
set_property -dict {PACKAGE_PIN M19 IOSTANDARD LVCMOS33} [get_ports {ESP_CMD_ACK}]       ;# JC8  -> GPIO35
set_property -dict {PACKAGE_PIN P17 IOSTANDARD LVCMOS33} [get_ports {ESP_CMD_RES}]       ;# JC9  -> GPIO25
set_property -dict {PACKAGE_PIN R18 IOSTANDARD LVCMOS33} [get_ports {ESP_MODO_DEGRADADO}] ;# JC10 -> GPIO26

## ---------- ESP -> FPGA ----------
## PULLDOWN obrigatório: durante o reset/boot da ESP estes pinos flutuam e precisam valer 0.
set_property -dict {PACKAGE_PIN J2 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ACK}]         ;# JA3     <- GPIO23
set_property -dict {PACKAGE_PIN L3 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ARM_REQ}]     ;# JXADC2  <- GPIO22
set_property -dict {PACKAGE_PIN M2 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_DISARM_REQ}]  ;# JXADC3  <- GPIO21
set_property -dict {PACKAGE_PIN N2 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_REQ}]     ;# JXADC4  <- GPIO19
set_property -dict {PACKAGE_PIN H1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_ZONA[0]}] ;# JA7     <- GPIO18
set_property -dict {PACKAGE_PIN M3 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_ZONA[1]}] ;# JXADC8  <- GPIO17
set_property -dict {PACKAGE_PIN M1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_SENTIDO}] ;# JXADC9  <- GPIO16
set_property -dict {PACKAGE_PIN N1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_HEARTBEAT}]   ;# JXADC10 <- GPIO4

## ---------- Reset da ESP pelo FPGA ----------
## 1 = segura a ESP em reset. JA8 -> 1 k -> base de um NPN (2N2222/BC547), emissor no GND,
## coletor no pino EN da ESP. 10 k da base ao GND para não resetar enquanto o FPGA configura.
set_property -dict {PACKAGE_PIN K2 IOSTANDARD LVCMOS33} [get_ports {ESP_RESET}]          ;# JA8

## Entradas e saídas da ESP são assíncronas ao clock do FPGA (handshake, não há relação de
## tempo): o VHDL sincroniza com 2 FFs (sinc_2ff.vhd). Sem isso o Vivado reclama de I/O sem
## restrição; estes falsos caminhos deixam isso explícito.
set_false_path -from [get_ports {ESP_ACK ESP_ARM_REQ ESP_DISARM_REQ ESP_ISO_REQ ESP_ISO_ZONA[*] ESP_ISO_SENTIDO ESP_HEARTBEAT}]
set_false_path -to   [get_ports {ESP_DADOS[*] ESP_REQ ESP_CMD_ACK ESP_CMD_RES ESP_MODO_DEGRADADO ESP_RESET}]
