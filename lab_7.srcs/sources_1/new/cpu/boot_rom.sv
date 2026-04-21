// -----------------------------------------------------------------------------
// boot_rom.sv
//
// 64 KB single-port BRAM initialised from boot_rom.mem (produced by
// sw/make_happy_mac.py as a placeholder, and overwritten by build_rom.sh once
// you have a real 68k assembler installed).
//
// Presented as a 16-bit port because the 68k's external data bus is 16-bit.
// Each 32-bit word in the .mem file holds TWO 68k words, high word first
// (big-endian, because the 68k is big-endian). `addr_w` selects a 16-bit word;
// we derive the 32-bit word index and pick the half.
//
// Read latency: 1 clock. `ready` asserts one clock after `en`.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module boot_rom #(
    parameter int SIZE_BYTES = 64 * 1024,
    parameter int N_WORDS32  = SIZE_BYTES / 4,
    parameter int ADDR_W32   = $clog2(N_WORDS32),
    parameter string INIT_FILE = "boot_rom.mem"
) (
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    en,
    input  logic [15:0]             addr_w,   // 16-bit word address (byte addr >> 1)
    output logic [15:0]             dout,
    output logic                    ready
);

    (* rom_style = "block" *)
    logic [31:0] mem [0:N_WORDS32-1];

    initial begin
        $readmemh(INIT_FILE, mem);
    end

    logic        odd_word_r;
    logic [31:0] word32_r;
    logic        ready_r;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            word32_r   <= '0;
            odd_word_r <= 1'b0;
            ready_r    <= 1'b0;
        end else begin
            ready_r <= en;
            if (en) begin
                word32_r   <= mem[addr_w[ADDR_W32:1]];
                odd_word_r <= addr_w[0];
            end
        end
    end

    // Big-endian word ordering: word 0 in the 32-bit line = high 16 bits
    always_comb begin
        dout = odd_word_r ? word32_r[15:0] : word32_r[31:16];
    end

    assign ready = ready_r;

endmodule
