`timescale 1ns / 1ps

module top_level (
    input  logic clk_100MHz,
    input  logic reset_rtl_0,

    input  logic uart_rtl_0_rxd,
    output logic uart_rtl_0_txd,

    output logic hdmi_tmds_clk_n,
    output logic hdmi_tmds_clk_p,
    output logic [2:0] hdmi_tmds_data_n,
    output logic [2:0] hdmi_tmds_data_p
);

    logic reset_n;
    assign reset_n = ~reset_rtl_0;

    mb_block_7 mb_block_7_i (
        .clk_100MHz(clk_100MHz),
        .reset_rtl_0(reset_n),

        .uart_rtl_0_rxd(uart_rtl_0_rxd),
        .uart_rtl_0_txd(uart_rtl_0_txd),

        .HDMI_0_tmds_clk_n(hdmi_tmds_clk_n),
        .HDMI_0_tmds_clk_p(hdmi_tmds_clk_p),
        .HDMI_0_tmds_data_n(hdmi_tmds_data_n),
        .HDMI_0_tmds_data_p(hdmi_tmds_data_p)
    );

endmodule
