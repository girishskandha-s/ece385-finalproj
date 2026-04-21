// -----------------------------------------------------------------------------
// mac_top.sv
//
// Top-level for Project Macintosh. Glues together:
//   * MicroBlaze SoC (re-used from Lab 7.2)
//   * m68k subsystem (fx68k placeholder, boot ROM, sys RAM, VRAM adapter)
//   * axi_m68k_bridge (MicroBlaze <-> 68k VRAM loader + reset control)
//   * framebuffer BRAM (true dual-port, 32-bit)
//   * video_controller + hdmi_tx_0 for the HDMI pixel path
//
// This file replaces top_level.sv going forward. The old top_level.sv is kept
// on disk so you can diff it and fall back to Lab 7.2 output if the new path
// has issues an hour before the demo.
//
// Vivado steps to promote this to top:
//   1. Add this file + everything in cpu/, video/ to the `sources_1` fileset.
//   2. Right-click mac_top in the Sources tab -> "Set as Top".
//   3. Re-run synthesis + implementation + generate bitstream.
//   4. Re-export hardware + launch Vitis to recompile the MicroBlaze SW.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module mac_top (
    input  logic        clk_100MHz,
    input  logic        reset_rtl_0,

    input  logic        uart_rtl_0_rxd,
    output logic        uart_rtl_0_txd,

    output logic        hdmi_tmds_clk_n,
    output logic        hdmi_tmds_clk_p,
    output logic [2:0]  hdmi_tmds_data_n,
    output logic [2:0]  hdmi_tmds_data_p,

    output logic [7:0]  dbg_leds          // tie to board LEDs for TA demo
);

    // -----------------------------------------------------------------------
    // Resets / clocks
    // -----------------------------------------------------------------------
    logic reset_n;
    assign reset_n = ~reset_rtl_0;

    // Pixel clock from the Lab 7.2 clk_wiz. For now we reuse the MicroBlaze
    // block's internal 25 MHz tap (already routed through hdmi_tx_0). If your
    // BD exposes a separate 25 MHz pixel_clk net, hook it up here.
    logic clk_pix;           // 25 MHz pixel
    logic clk_cpu;           // 25 MHz CPU (same domain, simplifies arbitration)
    logic clk_axi;           // 100 MHz AXI / MicroBlaze
    logic hdmi_clk_5x;       // 125 MHz for HDMI TMDS serdes

    // -----------------------------------------------------------------------
    // Framebuffer BRAM (true dual-port)
    // -----------------------------------------------------------------------
    localparam int FB_ADDR_W = 13;

    // Port A (arbitrated CPU <-> AXI bridge)
    logic                  fbA_en;
    logic [3:0]            fbA_we;
    logic [FB_ADDR_W-1:0]  fbA_addr;
    logic [31:0]           fbA_din, fbA_dout;

    // Port B (video scan-out)
    logic                  fbB_en;
    logic [FB_ADDR_W-1:0]  fbB_addr;
    logic [31:0]           fbB_dout;

    framebuffer #(
        .FB_W(512), .FB_H(342),
        .ADDR_W(FB_ADDR_W),
        .INIT_FILE("happy_mac.mem")
    ) u_framebuffer (
        .clk_a  (clk_cpu),
        .en_a   (fbA_en),
        .we_a   (fbA_we),
        .addr_a (fbA_addr),
        .din_a  (fbA_din),
        .dout_a (fbA_dout),

        .clk_b  (clk_pix),
        .en_b   (fbB_en),
        .addr_b (fbB_addr),
        .dout_b (fbB_dout)
    );

    // -----------------------------------------------------------------------
    // 68k subsystem
    // -----------------------------------------------------------------------
    logic                  cpu_fb_en;
    logic [3:0]            cpu_fb_we;
    logic [FB_ADDR_W-1:0]  cpu_fb_addr;
    logic [31:0]           cpu_fb_din, cpu_fb_dout;
    logic                  cpu_halt_n;
    logic [23:0]           dbg_cpu_addr;
    logic                  dbg_cpu_as_n, dbg_cpu_rw, dbg_bus_active;

    m68k_subsystem #(.FB_ADDR_W(FB_ADDR_W)) u_m68k (
        .clk           (clk_cpu),
        .rst_n         (reset_n),
        .cpu_halt_n    (cpu_halt_n),

        .cpu_fb_en     (cpu_fb_en),
        .cpu_fb_we     (cpu_fb_we),
        .cpu_fb_addr   (cpu_fb_addr),
        .cpu_fb_din    (cpu_fb_din),
        .cpu_fb_dout   (cpu_fb_dout),

        .dbg_cpu_addr    (dbg_cpu_addr),
        .dbg_cpu_as_n    (dbg_cpu_as_n),
        .dbg_cpu_rw      (dbg_cpu_rw),
        .dbg_bus_active  (dbg_bus_active)
    );

    // -----------------------------------------------------------------------
    // AXI-Lite bridge: MicroBlaze master <-> FB port A arbitration + CTRL regs
    // -----------------------------------------------------------------------
    // The AXI-Lite port on this bridge connects to an AXI master interface
    // exposed by the mb_block_7 BD. See VIVADO_WALKTHROUGH.md step 4b for
    // how to add the AXI slave in the block design.
    //
    // For now we tie off the AXI ports so the hierarchy elaborates cleanly
    // even before you re-open the BD. Replace the tie-offs with real signals
    // once you wire the new AXI master in Vivado.

    logic [15:0] s_axi_awaddr  = '0;
    logic        s_axi_awvalid = 1'b0;
    logic        s_axi_awready;
    logic [31:0] s_axi_wdata   = '0;
    logic [3:0]  s_axi_wstrb   = 4'b0000;
    logic        s_axi_wvalid  = 1'b0;
    logic        s_axi_wready;
    logic [1:0]  s_axi_bresp;
    logic        s_axi_bvalid;
    logic        s_axi_bready  = 1'b1;
    logic [15:0] s_axi_araddr  = '0;
    logic        s_axi_arvalid = 1'b0;
    logic        s_axi_arready;
    logic [31:0] s_axi_rdata;
    logic [1:0]  s_axi_rresp;
    logic        s_axi_rvalid;
    logic        s_axi_rready  = 1'b1;

    axi_m68k_bridge #(.FB_ADDR_W(FB_ADDR_W)) u_bridge (
        .s_axi_aclk    (clk_axi),
        .s_axi_aresetn (reset_n),

        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),

        .cpu_halt_n    (cpu_halt_n),

        .cpu_fb_en     (cpu_fb_en),
        .cpu_fb_we     (cpu_fb_we),
        .cpu_fb_addr   (cpu_fb_addr),
        .cpu_fb_din    (cpu_fb_din),
        .cpu_fb_dout   (cpu_fb_dout),

        .fb_en         (fbA_en),
        .fb_we         (fbA_we),
        .fb_addr       (fbA_addr),
        .fb_din        (fbA_din),
        .fb_dout       (fbA_dout),

        .dbg_leds      (dbg_leds),
        .dbg_bus_active(dbg_bus_active)
    );

    // -----------------------------------------------------------------------
    // Video path
    // -----------------------------------------------------------------------
    logic         vde, hsync, vsync;
    logic [23:0]  rgb;

    video_controller #(.FB_ADDR_W(FB_ADDR_W)) u_video (
        .clk_pix (clk_pix),
        .rst_n   (reset_n),

        .fb_en   (fbB_en),
        .fb_addr (fbB_addr),
        .fb_dout (fbB_dout),

        .vde     (vde),
        .hsync   (hsync),
        .vsync   (vsync),
        .rgb     (rgb)
    );

    // -----------------------------------------------------------------------
    // MicroBlaze SoC (Lab 7.2 block design)
    //
    // The mb_block_7 BD still drives the HDMI TMDS pins directly in the Lab
    // 7.2 version because its hdmi_text_controller sits between MicroBlaze
    // and hdmi_tx_0. For the final project we want *our* video_controller
    // driving hdmi_tx_0 instead.
    //
    // Two integration paths (see VIVADO_WALKTHROUGH.md step 4):
    //   Path A (fast, for checkpoint):
    //     Leave the BD as-is, export (vde, hsync, vsync, rgb, clk_pix,
    //     hdmi_clk_5x) ports from the BD, and wire them here. The BD
    //     instantiates hdmi_tx_0 internally.
    //   Path B (clean, for final):
    //     Remove hdmi_text_controller from the BD, pull hdmi_tx_0 out to
    //     this top-level, and let mac_top own the whole video path.
    //
    // The instantiation below assumes Path A; ports that don't exist yet
    // are marked with TODO comments so you can see what to expose in the BD.
    // -----------------------------------------------------------------------

    mb_block_7 u_mb (
        .clk_100MHz         (clk_100MHz),
        .reset_rtl_0        (reset_n),

        .uart_rtl_0_rxd     (uart_rtl_0_rxd),
        .uart_rtl_0_txd     (uart_rtl_0_txd),

        .HDMI_0_tmds_clk_n  (hdmi_tmds_clk_n),
        .HDMI_0_tmds_clk_p  (hdmi_tmds_clk_p),
        .HDMI_0_tmds_data_n (hdmi_tmds_data_n),
        .HDMI_0_tmds_data_p (hdmi_tmds_data_p)

        // TODO (BD changes required, see walkthrough step 4):
        // .ext_clk_pix_out       (clk_pix),
        // .ext_clk_5x_out        (hdmi_clk_5x),
        // .ext_clk_axi_out       (clk_axi),
        // .ext_clk_cpu_out       (clk_cpu),
        // .ext_vde_in            (vde),
        // .ext_hsync_in          (hsync),
        // .ext_vsync_in          (vsync),
        // .ext_rgb_in            (rgb),
        // .M_AXI_MAC_awaddr      (s_axi_awaddr),
        // .M_AXI_MAC_awvalid     (s_axi_awvalid),
        // ... etc for the rest of the AXI bundle
    );

    // -----------------------------------------------------------------------
    // Temporary clock tie-offs until the BD exports the new ports.
    // This lets `mac_top` elaborate and simulate stand-alone.
    // -----------------------------------------------------------------------
    assign clk_pix = clk_100MHz;   // WRONG RATE, but keeps sim alive. Replace!
    assign clk_cpu = clk_100MHz;
    assign clk_axi = clk_100MHz;
    assign hdmi_clk_5x = clk_100MHz;

endmodule
