## esp32 por uart + botoes novos (complementa o pinos.xdc do Projeto_SE)
## tudo 3,3 V: a esp32 tambem e 3,3 V, ligacao direta com GND comum

## uart 115200 8N1
set_property -dict {PACKAGE_PIN M1 IOSTANDARD LVCMOS33} [get_ports UART_TX]               ;# JXADC9  -> GPIO16 (RX2)
set_property -dict {PACKAGE_PIN M3 IOSTANDARD LVCMOS33 PULLUP true} [get_ports UART_RX]   ;# JXADC8  <- GPIO17 (TX2), repouso em 1 com a esp em reset

## diagnostico separado da comunicacao
set_property -dict {PACKAGE_PIN N1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports ESP_HEARTBEAT] ;# JXADC10 <- GPIO4
set_property -dict {PACKAGE_PIN R18 IOSTANDARD LVCMOS33} [get_ports ESP_MODO_DEGRADADO]          ;# JC10    -> GPIO26
set_property -dict {PACKAGE_PIN K2 IOSTANDARD LVCMOS33} [get_ports ESP_RESET]                    ;# JA8 -> 1k -> base NPN, coletor no EN

set_false_path -from [get_ports {UART_RX ESP_HEARTBEAT}]
set_false_path -to   [get_ports {UART_TX ESP_MODO_DEGRADADO ESP_RESET}]

## botoes
set_property -dict {PACKAGE_PIN U17 IOSTANDARD LVCMOS33} [get_ports botao_desarme]                  ;# BTND
set_property -dict {PACKAGE_PIN T17 IOSTANDARD LVCMOS33} [get_ports botao_reconhece]                ;# BTNR
set_property -dict {PACKAGE_PIN A16 IOSTANDARD LVCMOS33 PULLUP true} [get_ports botao_desarme_casa] ;# JB2, botao para o GND
set_false_path -from [get_ports {botao_desarme botao_reconhece botao_desarme_casa}]
