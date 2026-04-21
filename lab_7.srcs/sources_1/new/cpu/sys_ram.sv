// -----------------------------------------------------------------------------
// sys_ram.sv
//
// 64 KB single-port BRAM with byte-enable. Acts as Mac "System RAM" at
// 0x200000 .. 0x20FFFF. Replaced by a DDR3-backed BRAM bridge in Week 4 if
// timing closes.
//
// 16-bit interface to match the 68k data bus. Internally we keep the BRAM
// 16-bit wide so byte writes are a no-op on the other half.
//
// Read latency: 1 clock. Writes complete in 1 clock and still assert ready.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module sys_ram #(
    parameter int SIZE_BYTES = 64 * 1024,
    parameter int N_WORDS16  = SIZE_BYTES / 2,
    parameter int ADDR_W     = $clog2(N_WORDS16)
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        en,
    input  logic        we,
    input  logic [1:0]  be_n,       // {UDS_n, LDS_n}
    input  logic [15:0] addr_w,
    input  logic [15:0] din,
    output logic [15:0] dout,
    output logic        ready
);

    (* ram_style = "block" *)
    logic [15:0] mem [0:N_WORDS16-1];

    logic [15:0] dout_r;
    logic        ready_r;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dout_r  <= '0;
            ready_r <= 1'b0;
        end else begin
            ready_r <= en;
            if (en) begin
                if (we) begin
                    if (!be_n[1]) mem[addr_w[ADDR_W-1:0]][15:8] <= din[15:8];
                    if (!be_n[0]) mem[addr_w[ADDR_W-1:0]][ 7:0] <= din[ 7:0];
                end
                dout_r <= mem[addr_w[ADDR_W-1:0]];
            end
        end
    end

    assign dout  = dout_r;
    assign ready = ready_r;

endmodule
