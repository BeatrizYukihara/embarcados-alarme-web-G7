# adiciona a interface da ESP32 no block design aberto
set dir [file dirname [file normalize [info script]]]
add_files -norecurse [glob $dir/src/*.vhd]
update_compile_order -fileset sources_1

set cel [create_bd_cell -type module -reference esp32_interface esp32_if_0]

foreach p {ESP_DADOS ESP_REQ ESP_ACK ESP_ARM_REQ ESP_DISARM_REQ ESP_ISO_REQ ESP_ISO_ZONA
           ESP_ISO_SENTIDO ESP_HEARTBEAT ESP_CMD_ACK ESP_CMD_RES ESP_MODO_DEGRADADO ESP_RESET} {
  make_bd_pins_external [get_bd_pins esp32_if_0/$p]
  set_property name $p [get_bd_ports ${p}_0]
}

if {[llength [get_bd_ports -quiet clk]]} {
  connect_bd_net [get_bd_ports clk] [get_bd_pins esp32_if_0/clk]
}
if {[llength [get_bd_ports -quiet reset_geral]]} {
  connect_bd_net [get_bd_ports reset_geral] [get_bd_pins esp32_if_0/rst]
}
