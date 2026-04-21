// -----------------------------------------------------------------------------
// framebuffer.sv
//
// True-dual-port BRAM framebuffer for Project Macintosh.
//
// Port A (CPU side, clk_cpu)   : 32-bit read/write, byte-enable, used by the
//                                68k bus and the MicroBlaze->68k AXI bridge.
// Port B (Video side, clk_pix) : 32-bit read-only, used by video_controller.sv
//                                to stream pixels to HDMI.
//
// Geometry
//   512 wide x 342 tall, 1 bit per pixel, MSB = leftmost pixel.
//   Stored as 32-bit big-endian words, 16 words per row => 5472 words total.
//   Addressed by a 13-bit word index (N_WORDS = 5472, ceil_log2 = 13).
//
// Initialised from happy_mac.mem so Vivado has something to draw even before
// the 68k CPU starts writing. When the CPU later paints the buffer itself,
// those writes just overwrite the initial image.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module framebuffer #(
    parameter int FB_W        = 512,
    parameter int FB_H        = 342,
    parameter int WORDS_PER_ROW = FB_W / 32,                 // 16
    parameter int N_WORDS       = WORDS_PER_ROW * FB_H,      // 5472
    parameter int ADDR_W        = 13,                        // ceil_log2(5472) = 13
    parameter string INIT_FILE  = "happy_mac.mem"
) (
    // --- Port A: CPU / AXI bridge ------------------------------------------
    input  logic              clk_a,
    input  logic              en_a,
    input  logic [3:0]        we_a,        // byte-enable
    input  logic [ADDR_W-1:0] addr_a,
    input  logic [31:0]       din_a,
    output logic [31:0]       dout_a,

    // --- Port B: video scan-out --------------------------------------------
    input  logic              clk_b,
    input  logic              en_b,
    input  logic [ADDR_W-1:0] addr_b,
    output logic [31:0]       dout_b
);

    // Infer BRAM. Vivado recognises this pattern as a true dual-port
    // block RAM with byte-write on port A.
    (* ram_style = "block" *)
    logic [31:0] mem [0:N_WORDS-1];

    initial begin
        // Pre-load the Happy Mac image. Path is resolved by Vivado from the
        // project .mem search path (the file lives next to this .sv).
        $readmemh(INIT_FILE, mem);
    end

    // ---------------- Port A (CPU, read/write w/ byte-enable) --------------
    always_ff @(posedge clk_a) begin
        if (en_a) begin
            if (we_a[0]) mem[addr_a][ 7: 0] <= din_a[ 7: 0];
            if (we_a[1]) mem[addr_a][15: 8] <= din_a[15: 8];
            if (we_a[2]) mem[addr_a][23:16] <= din_a[23:16];
            if (we_a[3]) mem[addr_a][31:24] <= din_a[31:24];
            dout_a <= mem[addr_a];
        end
    end

    // ---------------- Port B (video, read-only) ----------------------------
    always_ff @(posedge clk_b) begin
        if (en_b) begin
            dout_b <= mem[addr_b];
        end
    end

endmodule
