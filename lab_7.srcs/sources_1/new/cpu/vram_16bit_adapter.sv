// -----------------------------------------------------------------------------
// vram_16bit_adapter.sv
//
// The framebuffer is a 32-bit-wide true-dual-port BRAM (for fast video scan-
// out), but the 68k talks in 16-bit words. This adapter converts between the
// two formats on the CPU-side port.
//
//   word_addr_16 -> word_addr_32 = word_addr_16 >> 1
//                   half-select  = word_addr_16[0]  (0 = high half, big-endian)
//
// Byte-enables pass through so the 68k's UDS/LDS correctly mask the top/bot
// byte of each 16-bit half-word.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module vram_16bit_adapter #(
    parameter int FB_ADDR_W = 13       // 32-bit words, 5472 < 2^13
) (
    // 68k side (16-bit)
    input  logic                   clk,
    input  logic                   rst_n,
    input  logic                   en,
    input  logic                   we,
    input  logic [1:0]             be_n,      // {UDS_n, LDS_n}
    input  logic [15:0]            addr_w16,  // 16-bit word address into VRAM
    input  logic [15:0]            din,
    output logic [15:0]            dout,
    output logic                   ready,

    // BRAM side (32-bit)
    output logic                   fb_en,
    output logic [3:0]             fb_we,
    output logic [FB_ADDR_W-1:0]   fb_addr,
    output logic [31:0]            fb_din,
    input  logic [31:0]            fb_dout
);

    logic half_r;   // 0 = upper 16 bits (big-endian word 0), 1 = lower
    logic ready_r;

    assign fb_en   = en;
    assign fb_addr = addr_w16[FB_ADDR_W:1];   // drop bit 0 -> 32b word

    // Route the 16-bit write data to the correct half of the 32-bit BRAM,
    // and drive the 4 byte-enables accordingly.
    always_comb begin
        fb_din = {din, din};        // duplicate so either half is correct
        fb_we  = 4'b0000;
        if (en && we) begin
            if (addr_w16[0] == 1'b0) begin
                // upper half of 32-bit word (bytes 3 and 2)
                fb_we[3] = ~be_n[1]; // UDS -> high byte of 16-bit word
                fb_we[2] = ~be_n[0]; // LDS -> low  byte of 16-bit word
            end else begin
                fb_we[1] = ~be_n[1];
                fb_we[0] = ~be_n[0];
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            half_r  <= 1'b0;
            ready_r <= 1'b0;
        end else begin
            half_r  <= addr_w16[0];
            ready_r <= en;
        end
    end

    assign dout  = half_r ? fb_dout[15:0] : fb_dout[31:16];
    assign ready = ready_r;

endmodule
