create_clock -period 10.000 -name clk_100 -waveform {0.000 5.000} [get_ports clk_100MHz]

set_property IOSTANDARD LVCMOS33 [get_ports clk_100MHz]
set_property IOSTANDARD LVCMOS25 [get_ports reset_rtl_0]
set_property IOSTANDARD LVCMOS33 [get_ports uart_rtl_0_rxd]
set_property IOSTANDARD LVCMOS33 [get_ports uart_rtl_0_txd]
set_property PACKAGE_PIN N15 [get_ports clk_100MHz]
set_property PACKAGE_PIN J2 [get_ports reset_rtl_0]
set_property PACKAGE_PIN B16 [get_ports uart_rtl_0_rxd]
set_property PACKAGE_PIN A16 [get_ports uart_rtl_0_txd]

set_property -dict { PACKAGE_PIN V17   IOSTANDARD TMDS_33 } [get_ports {hdmi_tmds_clk_n}]
set_property -dict { PACKAGE_PIN U16   IOSTANDARD TMDS_33 } [get_ports {hdmi_tmds_clk_p}]

set_property -dict { PACKAGE_PIN U18   IOSTANDARD TMDS_33  } [get_ports {hdmi_tmds_data_n[0]}]
set_property -dict { PACKAGE_PIN R17   IOSTANDARD TMDS_33  } [get_ports {hdmi_tmds_data_n[1]}]
set_property -dict { PACKAGE_PIN T14   IOSTANDARD TMDS_33  } [get_ports {hdmi_tmds_data_n[2]}]

set_property -dict { PACKAGE_PIN U17   IOSTANDARD TMDS_33  } [get_ports {hdmi_tmds_data_p[0]}]
set_property -dict { PACKAGE_PIN R16   IOSTANDARD TMDS_33  } [get_ports {hdmi_tmds_data_p[1]}]
set_property -dict { PACKAGE_PIN R14   IOSTANDARD TMDS_33  } [get_ports {hdmi_tmds_data_p[2]}]

# -----------------------------------------------------------------------------
# Project Macintosh additions: 8 debug LEDs driven by the axi_m68k_bridge
# LED_HOOK register. Pin numbers below match the Urbana v2 schematic (LD0-LD7).
# Verify against your board's user guide before synthesising -- if the pins
# are wrong, comment the whole block out and the rest of the design still builds.
# -----------------------------------------------------------------------------
set_property -dict { PACKAGE_PIN M14  IOSTANDARD LVCMOS33 } [get_ports {dbg_leds[0]}]
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS33 } [get_ports {dbg_leds[1]}]
set_property -dict { PACKAGE_PIN G14  IOSTANDARD LVCMOS33 } [get_ports {dbg_leds[2]}]
set_property -dict { PACKAGE_PIN F15  IOSTANDARD LVCMOS33 } [get_ports {dbg_leds[3]}]
set_property -dict { PACKAGE_PIN E16  IOSTANDARD LVCMOS33 } [get_ports {dbg_leds[4]}]
set_property -dict { PACKAGE_PIN E17  IOSTANDARD LVCMOS33 } [get_ports {dbg_leds[5]}]
set_property -dict { PACKAGE_PIN D14  IOSTANDARD LVCMOS33 } [get_ports {dbg_leds[6]}]
set_property -dict { PACKAGE_PIN D15  IOSTANDARD LVCMOS33 } [get_ports {dbg_leds[7]}]
