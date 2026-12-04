# Adiciona a interface da ESP32 ao Block Design aberto (Vivado 2018.2+).
# Uso, com o projeto e o BD abertos, no Tcl Console:
#   source <caminho>/firmware/fpga/adicionar_ao_bd.tcl
# Depois: ligar as entradas de estado (CENTRAL_EST, ZONAn_EST...) e PED_ARMAR na central,
# e adicionar esp32_interface.xdc nas constraints.
set dir [file dirname [file normalize [info script]]]
add_files -norecurse [glob $dir/src/*.vhd]
update_compile_order -fileset sources_1

set cel [create_bd_cell -type module -reference esp32_interface esp32_if_0]

# pinos da ESP viram portas externas com o mesmo nome do XDC
foreach p {ESP_DADOS ESP_REQ ESP_ACK ESP_ARM_REQ ESP_DISARM_REQ ESP_ISO_REQ ESP_ISO_ZONA
           ESP_ISO_SENTIDO ESP_HEARTBEAT ESP_CMD_ACK ESP_CMD_RES ESP_MODO_DEGRADADO ESP_RESET} {
  make_bd_pins_external [get_bd_pins esp32_if_0/$p]
  set_property name $p [get_bd_ports ${p}_0]
}

# clock e reset: usa as portas que já existem no Projeto_SE (clk = W5, reset_geral = BTNC)
if {[llength [get_bd_ports -quiet clk]]} {
  connect_bd_net [get_bd_ports clk] [get_bd_pins esp32_if_0/clk]
}
if {[llength [get_bd_ports -quiet reset_geral]]} {
  connect_bd_net [get_bd_ports reset_geral] [get_bd_pins esp32_if_0/rst]
}
puts "esp32_if_0 criado. Falta ligar CENTRAL_EST, SIRENE, ZONAn_EST, TESTE_Z, F_Z, DEG_Z,"
puts "ORIGEM, ATRASO_S, SW_EN/EN_Z e PED_ARMAR. Entrada sem ligação fica em 0."
