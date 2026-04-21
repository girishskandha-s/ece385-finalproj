// -----------------------------------------------------------------------------
// video_controller.sv
//
// 640x480 @ 60 Hz VGA timing, drives an external HDMI TX IP (Digilent
// rgb2dvi / Vivado hdmi_tx_0). Fetches pixels from the 1-bit Project
// Macintosh framebuffer and centres the 512x342 image in the middle of the
// 640x480 canvas, with a Mac-grey border everywhere else.
//
//   640x480 @ 25.175 MHz pixel clock
//     H: visible 640, FP 16, sync 96, BP 48 -> total 800
//     V: visible 480, FP 10, sync 2,  BP 33 -> total 525
//
// Signal flow per pixel:
//   1. vga_timing generates (hcount, vcount, hsync, vsync, blank).
//   2. If (hcount, vcount) is inside the centred 512x342 rectangle, map it to
//      (mac_x, mac_y) and compute the framebuffer word index.
//   3. Pipeline: registered address -> BRAM fetch (1-cycle latency) ->
//      bit-select -> 24-bit RGB. Overall 2-cycle latency from timing to
//      pixel out, so hsync/vsync/blank are also pipelined 2 cycles.
//
// Output to hdmi_tx_0: VDE (video data enable), HSYNC, VSYNC, RGB[23:0].
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module video_controller #(
    parameter int FB_W          = 512,
    parameter int FB_H          = 342,
    parameter int WORDS_PER_ROW = 16,
    parameter int FB_ADDR_W     = 13
) (
    input  logic                   clk_pix,     // 25.175 MHz
    input  logic                   rst_n,

    // --- Framebuffer read port (port B of true-dual-port BRAM) -------------
    output logic                   fb_en,
    output logic [FB_ADDR_W-1:0]   fb_addr,
    input  logic [31:0]            fb_dout,

    // --- HDMI/VGA outputs (to hdmi_tx_0) -----------------------------------
    output logic                   vde,         // video data enable
    output logic                   hsync,
    output logic                   vsync,
    output logic [23:0]            rgb
);

    // --------- VGA 640x480 constants ---------------------------------------
    localparam int H_VISIBLE = 640;
    localparam int H_FP      = 16;
    localparam int H_SYNC    = 96;
    localparam int H_BP      = 48;
    localparam int H_TOTAL   = H_VISIBLE + H_FP + H_SYNC + H_BP; // 800

    localparam int V_VISIBLE = 480;
    localparam int V_FP      = 10;
    localparam int V_SYNC    = 2;
    localparam int V_BP      = 33;
    localparam int V_TOTAL   = V_VISIBLE + V_FP + V_SYNC + V_BP; // 525

    // Mac canvas (centered inside visible area)
    localparam int MAC_X0 = (H_VISIBLE - FB_W) / 2;           // 64
    localparam int MAC_Y0 = (V_VISIBLE - FB_H) / 2;           // 69
    localparam int MAC_X1 = MAC_X0 + FB_W;                    // 576
    localparam int MAC_Y1 = MAC_Y0 + FB_H;                    // 411

    // --------- Raster counters ---------------------------------------------
    logic [10:0] hcount, vcount;

    always_ff @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            hcount <= '0;
            vcount <= '0;
        end else begin
            if (hcount == H_TOTAL - 1) begin
                hcount <= '0;
                if (vcount == V_TOTAL - 1)
                    vcount <= '0;
                else
                    vcount <= vcount + 1'b1;
            end else begin
                hcount <= hcount + 1'b1;
            end
        end
    end

    // --------- Sync + blank (stage 0) --------------------------------------
    logic hsync_s0, vsync_s0, vde_s0;
    logic in_mac_s0;
    logic [$clog2(FB_W)-1:0] mac_x_s0;
    logic [$clog2(FB_H)-1:0] mac_y_s0;

    always_comb begin
        hsync_s0 = ~((hcount >= H_VISIBLE + H_FP) &&
                     (hcount <  H_VISIBLE + H_FP + H_SYNC));
        vsync_s0 = ~((vcount >= V_VISIBLE + V_FP) &&
                     (vcount <  V_VISIBLE + V_FP + V_SYNC));
        vde_s0   = (hcount < H_VISIBLE) && (vcount < V_VISIBLE);

        in_mac_s0 = vde_s0 &&
                    (hcount >= MAC_X0) && (hcount < MAC_X1) &&
                    (vcount >= MAC_Y0) && (vcount < MAC_Y1);

        mac_x_s0 = in_mac_s0 ? (hcount[$clog2(FB_W)-1:0] - MAC_X0[$clog2(FB_W)-1:0]) : '0;
        mac_y_s0 = in_mac_s0 ? (vcount[$clog2(FB_H)-1:0] - MAC_Y0[$clog2(FB_H)-1:0]) : '0;
    end

    // Framebuffer address: row * 16 + (mac_x / 32)
    assign fb_en   = 1'b1;
    assign fb_addr = {mac_y_s0[8:0], mac_x_s0[8:5]}; // 9 bits y * 16 + 4 bits word

    // --------- Pipeline: sync/vde/bit-select (track BRAM 1-cycle latency) --
    logic hsync_s1, vsync_s1, vde_s1, in_mac_s1;
    logic [4:0] pix_in_word_s1;   // 0..31, which bit of the 32-bit word we want

    always_ff @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            hsync_s1        <= 1'b1;
            vsync_s1        <= 1'b1;
            vde_s1          <= 1'b0;
            in_mac_s1       <= 1'b0;
            pix_in_word_s1  <= '0;
        end else begin
            hsync_s1        <= hsync_s0;
            vsync_s1        <= vsync_s0;
            vde_s1          <= vde_s0;
            in_mac_s1       <= in_mac_s0;
            pix_in_word_s1  <= mac_x_s0[4:0];
        end
    end

    // --------- Stage 2: BRAM output arrives, select final pixel ------------
    logic hsync_s2, vsync_s2, vde_s2, in_mac_s2;
    logic [4:0] pix_in_word_s2;

    always_ff @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            hsync_s2       <= 1'b1;
            vsync_s2       <= 1'b1;
            vde_s2         <= 1'b0;
            in_mac_s2      <= 1'b0;
            pix_in_word_s2 <= '0;
        end else begin
            hsync_s2       <= hsync_s1;
            vsync_s2       <= vsync_s1;
            vde_s2         <= vde_s1;
            in_mac_s2      <= in_mac_s1;
            pix_in_word_s2 <= pix_in_word_s1;
        end
    end

    // Pick the pixel: MSB (bit 31) is leftmost.
    logic pix_bit;
    assign pix_bit = fb_dout[31 - pix_in_word_s2];

    // --------- Colour mapping ----------------------------------------------
    // Inside the Mac canvas:  bit=1 -> black,        bit=0 -> white
    // Outside the Mac canvas: Mac desktop grey (classic "50% dither" approximated)
    localparam logic [23:0] RGB_WHITE = 24'hFF_FF_FF;
    localparam logic [23:0] RGB_BLACK = 24'h00_00_00;
    localparam logic [23:0] RGB_GREY  = 24'hAA_AA_AA;  // Mac desktop background

    always_ff @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            rgb   <= 24'h00_00_00;
            hsync <= 1'b1;
            vsync <= 1'b1;
            vde   <= 1'b0;
        end else begin
            hsync <= hsync_s2;
            vsync <= vsync_s2;
            vde   <= vde_s2;

            if (!vde_s2)
                rgb <= 24'h00_00_00;              // blanking
            else if (in_mac_s2)
                rgb <= pix_bit ? RGB_BLACK : RGB_WHITE;
            else
                rgb <= RGB_GREY;                   // desktop border
        end
    end

endmodule
