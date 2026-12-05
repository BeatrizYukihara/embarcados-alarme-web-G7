# integra controle_central e esp32_uart no Projeto_SE.bd (as MEF_zonas e a Zona_Geral nao mudam)
# uso: abrir o Projeto_SE no vivado e, no tcl console:
#   source C:/caminho/integracao_uart/integrar_uart.tcl
set dir [file dirname [file normalize [info script]]]

import_files -norecurse [glob $dir/src/*.vhd]
update_compile_order -fileset sources_1
import_files -fileset constrs_1 -norecurse $dir/pinos_uart_esp32.xdc

open_bd_design [get_files Projeto_SE.bd]

proc solta {pin} {
  set n [get_bd_nets -quiet -of_objects $pin]
  if {$n ne ""} { disconnect_bd_net $n $pin }
}
proc liga {a b} { connect_bd_net $a $b }
proc pino {p} { return [get_bd_pins $p] }

create_bd_cell -type module -reference controle_central controle_central_0
create_bd_cell -type module -reference esp32_uart esp32_uart_0

set vconcat [lindex [lsort [get_ipdefs -all xilinx.com:ip:xlconcat:*]] end]
set vslice  [lindex [lsort [get_ipdefs -all xilinx.com:ip:xlslice:*]] end]
foreach c {concat_en concat_deg concat_f concat_teste} {
  create_bd_cell -type ip -vlnv $vconcat $c
  set_property CONFIG.NUM_PORTS 4 [get_bd_cells $c]
}
for {set i 0} {$i < 4} {incr i} {
  create_bd_cell -type ip -vlnv $vslice slice_en_$i
  set_property -dict [list CONFIG.DIN_WIDTH 4 CONFIG.DIN_FROM $i CONFIG.DIN_TO $i CONFIG.DOUT_WIDTH 1] [get_bd_cells slice_en_$i]
}

# clock e reset (BTNC)
foreach c {controle_central_0 esp32_uart_0} {
  liga [get_bd_ports clk] [pino $c/clk]
  liga [get_bd_ports reset_geral] [pino $c/rst]
}

# arme: o SW15 (seg) passa pelo controle_central; a Zona_Geral recebe ARMADA
solta [pino Zona_Geral_0/seg]
liga [get_bd_ports seg] [pino controle_central_0/SW_ARME]
liga [pino controle_central_0/ARMADA] [pino Zona_Geral_0/seg]
liga [get_bd_ports tempo_zona_geral] [pino controle_central_0/SEL_ATRASO]
liga [pino Zona_Geral_0/alarme] [pino controle_central_0/ALARME_CENTRAL]
liga [pino Zona_Geral_0/stemp]  [pino controle_central_0/STEMP]

create_bd_port -dir I botao_desarme
create_bd_port -dir I botao_desarme_casa
create_bd_port -dir I botao_reconhece
liga [get_bd_ports botao_desarme]      [pino controle_central_0/BTN_DESARME]
liga [get_bd_ports botao_desarme_casa] [pino controle_central_0/BTN_DESARME_N]
liga [get_bd_ports botao_reconhece]    [pino controle_central_0/BTN_RECONHECE]

# zonas: CENTRAL e ARM_ACEITO = ARMADA, habilitacao e reconhecimento pelo controle_central
# (o SW0 "central" fica sem uso; DIAGNOSTICO_OK continua na constante)
for {set i 0} {$i < 4} {incr i} {
  set z MEF_zonas_$i
  set n [expr {$i + 1}]
  solta [pino $z/CENTRAL]
  solta [pino $z/ARM_ACEITO]
  solta [pino $z/RECONHECE_DEG]
  solta [pino $z/ZONA_HABILITADA]
  liga [pino controle_central_0/ARMADA]        [pino $z/CENTRAL]
  liga [pino controle_central_0/ARMADA]        [pino $z/ARM_ACEITO]
  liga [pino controle_central_0/RECONHECE_DEG] [pino $z/RECONHECE_DEG]
  liga [pino slice_en_$i/Dout] [pino $z/ZONA_HABILITADA]
  liga [pino controle_central_0/EN_Z] [pino slice_en_$i/Din]

  liga [get_bd_ports zona_${n}_habilitada] [pino concat_en/In$i]
  liga [get_bd_ports falha_zona_$n]        [pino concat_f/In$i]
  liga [pino $z/SAIDA_DEGRADACAO] [pino concat_deg/In$i]
  liga [pino $z/SAIDA_MODO_TESTE] [pino concat_teste/In$i]
  liga [pino $z/SAIDA_ESTADO]     [pino esp32_uart_0/ZONA${n}_EST]
}
liga [pino concat_en/dout]    [pino controle_central_0/SW_EN]
liga [pino concat_deg/dout]   [pino esp32_uart_0/DEG_Z]
liga [pino concat_f/dout]     [pino esp32_uart_0/F_Z]
liga [pino concat_teste/dout] [pino esp32_uart_0/TESTE_Z]
liga [pino controle_central_0/EN_Z] [pino esp32_uart_0/EN_Z]

# controle_central <-> esp32_uart
liga [pino controle_central_0/CENTRAL_EST] [pino esp32_uart_0/CENTRAL_EST]
liga [pino controle_central_0/ORIGEM]      [pino esp32_uart_0/ORIGEM]
liga [pino controle_central_0/ATRASO_S]    [pino esp32_uart_0/ATRASO_S]
liga [pino Zona_Geral_0/alarme]            [pino esp32_uart_0/SIRENE]
liga [pino esp32_uart_0/PED_VALIDO]        [pino controle_central_0/PED_VALIDO]
liga [pino esp32_uart_0/PED_ACAO]          [pino controle_central_0/PED_ACAO]
liga [pino esp32_uart_0/PED_ZONA]          [pino controle_central_0/PED_ZONA]
liga [pino controle_central_0/RESP_VALIDA] [pino esp32_uart_0/RESP_VALIDA]
liga [pino controle_central_0/RESP_ACEITO] [pino esp32_uart_0/RESP_ACEITO]
liga [pino controle_central_0/RESP_MOTIVO] [pino esp32_uart_0/RESP_MOTIVO]

# pinos da esp32
foreach p {UART_TX UART_RX ESP_HEARTBEAT ESP_MODO_DEGRADADO ESP_RESET} {
  make_bd_pins_external [pino esp32_uart_0/$p]
  set_property name $p [get_bd_ports ${p}_0]
}

regenerate_bd_layout
validate_bd_design
save_bd_design
make_wrapper -files [get_files Projeto_SE.bd] -top -force
puts "ok: controle_central_0 e esp32_uart_0 no bd. rode a sintese."
