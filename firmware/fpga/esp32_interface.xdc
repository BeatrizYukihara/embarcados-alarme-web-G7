## Interface Basys 3 <-> ESP32 (G7). Juntar ao XDC do Block Design final.
## JC = FPGA -> ESP | JXADC = ESP -> FPGA (usado como I/O digital, XADC não é usado) | JB1 = reset da ESP
## Nomes das portas são sugestão: ajuste para os nomes do BD.

## ---------- FPGA -> ESP (Pmod JC) ----------
set_property -dict {PACKAGE_PIN K17 IOSTANDARD LVCMOS33} [get_ports {ESP_DADOS[0]}]   ;# JC1  -> GPIO36
set_property -dict {PACKAGE_PIN M18 IOSTANDARD LVCMOS33} [get_ports {ESP_DADOS[1]}]   ;# JC2  -> GPIO39
set_property -dict {PACKAGE_PIN N17 IOSTANDARD LVCMOS33} [get_ports {ESP_DADOS[2]}]   ;# JC3  -> GPIO32
set_property -dict {PACKAGE_PIN P18 IOSTANDARD LVCMOS33} [get_ports {ESP_DADOS[3]}]   ;# JC4  -> GPIO33
set_property -dict {PACKAGE_PIN L17 IOSTANDARD LVCMOS33} [get_ports {ESP_REQ}]        ;# JC7  -> GPIO34
set_property -dict {PACKAGE_PIN M19 IOSTANDARD LVCMOS33} [get_ports {ESP_CMD_ACK}]    ;# JC8  -> GPIO35
set_property -dict {PACKAGE_PIN P17 IOSTANDARD LVCMOS33} [get_ports {ESP_CMD_RES}]    ;# JC9  -> GPIO25
set_property -dict {PACKAGE_PIN R18 IOSTANDARD LVCMOS33} [get_ports {MODO_DEGRADADO}] ;# JC10 -> GPIO26

## ---------- ESP -> FPGA (Pmod JXADC) ----------
## PULLDOWN obrigatório: durante o reset/boot da ESP estes pinos flutuam e precisam valer 0.
set_property -dict {PACKAGE_PIN J3 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ACK}]         ;# JXADC1  <- GPIO23
set_property -dict {PACKAGE_PIN L3 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ARM_REQ}]     ;# JXADC2  <- GPIO22
set_property -dict {PACKAGE_PIN M2 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_DISARM_REQ}]  ;# JXADC3  <- GPIO21
set_property -dict {PACKAGE_PIN N2 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_REQ}]     ;# JXADC4  <- GPIO19
set_property -dict {PACKAGE_PIN K3 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_ZONA[0]}] ;# JXADC7  <- GPIO18
set_property -dict {PACKAGE_PIN M3 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_ZONA[1]}] ;# JXADC8  <- GPIO17
set_property -dict {PACKAGE_PIN M1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_SENTIDO}] ;# JXADC9  <- GPIO16
set_property -dict {PACKAGE_PIN N1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_HEARTBEAT}]   ;# JXADC10 <- GPIO4

## ---------- Reset da ESP pelo FPGA (Pmod JB1) ----------
## 1 = segura a ESP em reset. JB1 -> 1 k -> base de um NPN (2N2222/BC547), emissor no GND,
## coletor no pino EN da ESP. 10 k da base ao GND para não resetar enquanto o FPGA configura.
set_property -dict {PACKAGE_PIN A14 IOSTANDARD LVCMOS33} [get_ports {ESP_RESET}]      ;# JB1

## Todas as entradas vindas da ESP são assíncronas: passar por sincronizador de 2 FFs
## (condicionador_entrada.vhd já faz isso) antes de entrar em qualquer MEF.
