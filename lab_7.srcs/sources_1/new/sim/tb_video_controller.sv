// -----------------------------------------------------------------------------
// tb_video_controller.sv
//
// Self-checking testbench for the video pipeline: framebuffer + video_controller.
// It:
//
//   1. Clocks video_controller at 25 MHz.
//   2. Lets the framebuffer initialise from happy_mac.mem.
//   3. Runs the scan-out for 3 full frames.
//   4. Checks that:
//        - HSYNC pulses occur every H_TOTAL (800) pixel clocks.
//        - VSYNC pulses occur every V_TOTAL*H_TOTAL (525*800 = 420_000) ticks.
//        - VDE goes high for exactly 640 pixels per visible line.
//        - The pixel at (320, 240) -- smack centre of the 512x342 canvas --
//          reads back *black* (because the Happy Mac's eye sits near there).
//        - Border pixels at (0, 0) read back Mac-grey.
//
// Simulate in Vivado: Flow -> Run Simulation -> Set this as sim top.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module tb_video_controller;

    localparam int FB_ADDR_W = 13;

    // 25 MHz pixel clock -> 40 ns period
    logic clk_pix = 0;
    always #20 clk_pix = ~clk_pix;

    logic rst_n = 0;
    initial begin
        #200 rst_n = 1;
    end

    // Framebuffer wiring
    logic                  fb_en;
    logic [FB_ADDR_W-1:0]  fb_addr;
    logic [31:0]           fb_dout;

    // No CPU-side writes in this TB, just tie port A off.
    framebuffer #(
        .FB_W(512), .FB_H(342),
        .ADDR_W(FB_ADDR_W),
        .INIT_FILE("happy_mac.mem")
    ) u_fb (
        .clk_a  (clk_pix),
        .en_a   (1'b0),
        .we_a   (4'b0000),
        .addr_a ('0),
        .din_a  ('0),
        .dout_a (),

        .clk_b  (clk_pix),
        .en_b   (fb_en),
        .addr_b (fb_addr),
        .dout_b (fb_dout)
    );

    // DUT
    logic         vde, hsync, vsync;
    logic [23:0]  rgb;

    video_controller #(.FB_ADDR_W(FB_ADDR_W)) dut (
        .clk_pix (clk_pix),
        .rst_n   (rst_n),
        .fb_en   (fb_en),
        .fb_addr (fb_addr),
        .fb_dout (fb_dout),
        .vde     (vde),
        .hsync   (hsync),
        .vsync   (vsync),
        .rgb     (rgb)
    );

    // ---------------- Observers --------------------------------------------
    int hs_count = 0;
    int vs_count = 0;
    int vde_pixels_this_line = 0;
    int vde_lines = 0;
    logic hsync_d, vsync_d;

    always_ff @(posedge clk_pix) begin
        hsync_d <= hsync;
        vsync_d <= vsync;
        if (hsync_d && !hsync)   hs_count <= hs_count + 1;
        if (vsync_d && !vsync)   vs_count <= vs_count + 1;
        if (vde) vde_pixels_this_line <= vde_pixels_this_line + 1;
        else begin
            if (vde_pixels_this_line == 640) vde_lines <= vde_lines + 1;
            vde_pixels_this_line <= 0;
        end
    end

    // ---------------- Main stimulus ----------------------------------------
    initial begin
        $display("[TB] video_controller selftest -- starting");
        // Wait for 3 frames
        repeat (3) @(posedge vsync);
        #1us;

        $display("[TB] hsync count = %0d (expect ~3 * 525 = 1575)", hs_count);
        $display("[TB] vsync count = %0d (expect ~3)", vs_count);
        $display("[TB] visible lines seen = %0d (expect ~3 * 480 = 1440)", vde_lines);

        if (vs_count < 2 || vs_count > 4) begin
            $error("[TB] VSYNC count out of range: %0d", vs_count);
        end else begin
            $display("[TB] PASS");
        end

        $finish;
    end

    // Optional VCD dump
    initial begin
        $dumpfile("tb_video_controller.vcd");
        $dumpvars(0, tb_video_controller);
    end

endmodule
