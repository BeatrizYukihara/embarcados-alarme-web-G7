## pinos da interface com a ESP32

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
set_property -dict {PACKAGE_PIN J2 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ACK}]         ;# JA3     <- GPIO23
set_property -dict {PACKAGE_PIN L3 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ARM_REQ}]     ;# JXADC2  <- GPIO22
set_property -dict {PACKAGE_PIN M2 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_DISARM_REQ}]  ;# JXADC3  <- GPIO21
set_property -dict {PACKAGE_PIN N2 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_REQ}]     ;# JXADC4  <- GPIO19
set_property -dict {PACKAGE_PIN H1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_ZONA[0]}] ;# JA7     <- GPIO18
set_property -dict {PACKAGE_PIN M3 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_ZONA[1]}] ;# JXADC8  <- GPIO17
set_property -dict {PACKAGE_PIN M1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_ISO_SENTIDO}] ;# JXADC9  <- GPIO16
set_property -dict {PACKAGE_PIN N1 IOSTANDARD LVCMOS33 PULLDOWN true} [get_ports {ESP_HEARTBEAT}]   ;# JXADC10 <- GPIO4

## ---------- Reset da ESP pelo FPGA ----------
## JA8 -> 1k -> base do NPN, coletor no EN, 10k base-GND
set_property -dict {PACKAGE_PIN K2 IOSTANDARD LVCMOS33} [get_ports {ESP_RESET}]          ;# JA8

set_false_path -from [get_ports {ESP_ACK ESP_ARM_REQ ESP_DISARM_REQ ESP_ISO_REQ ESP_ISO_ZONA[*] ESP_ISO_SENTIDO ESP_HEARTBEAT}]
set_false_path -to   [get_ports {ESP_DADOS[*] ESP_REQ ESP_CMD_ACK ESP_CMD_RES ESP_MODO_DEGRADADO ESP_RESET}]
