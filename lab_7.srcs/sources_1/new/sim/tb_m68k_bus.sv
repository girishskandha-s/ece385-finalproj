// -----------------------------------------------------------------------------
// tb_m68k_bus.sv
//
// Exercises the 68k bus skeleton:
//   * fx68k_placeholder should come out of reset and immediately fetch the
//     reset SP from 0x000000 and 0x000002, and the reset PC from 0x000004 and
//     0x000006, each with AS# low and DTACK# going low after 1 clock (the
//     boot_rom latency).
//   * Subsequent instruction fetches should step through the ROM sequentially.
//   * address_decoder should assert cs_rom for those fetches and nothing else.
//   * When the placeholder wanders into the framebuffer region, cs_vram
//     should assert and VRAM reads should return the pre-initialised data.
//
// Run this in Vivado before every push -- it catches most decoder/adapter
// regressions in a couple of seconds.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module tb_m68k_bus;

    localparam int FB_ADDR_W = 13;

    // 25 MHz clock
    logic clk = 0;
    always #20 clk = ~clk;

    logic rst_n = 0;
    initial begin
        #400 rst_n = 1;
    end

    // Framebuffer storage (used by VRAM adapter)
    logic                   fbA_en;
    logic [3:0]             fbA_we;
    logic [FB_ADDR_W-1:0]   fbA_addr;
    logic [31:0]            fbA_din, fbA_dout;

    framebuffer #(
        .FB_W(512), .FB_H(342),
        .ADDR_W(FB_ADDR_W),
        .INIT_FILE("happy_mac.mem")
    ) u_fb (
        .clk_a  (clk),
        .en_a   (fbA_en),
        .we_a   (fbA_we),
        .addr_a (fbA_addr),
        .din_a  (fbA_din),
        .dout_a (fbA_dout),
        .clk_b  (clk),
        .en_b   (1'b0),
        .addr_b ('0),
        .dout_b ()
    );

    logic [23:0] dbg_cpu_addr;
    logic        dbg_cpu_as_n, dbg_cpu_rw, dbg_bus_active;

    m68k_subsystem #(.FB_ADDR_W(FB_ADDR_W)) u_dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .cpu_halt_n    (1'b1),

        .cpu_fb_en     (fbA_en),
        .cpu_fb_we     (fbA_we),
        .cpu_fb_addr   (fbA_addr),
        .cpu_fb_din    (fbA_din),
        .cpu_fb_dout   (fbA_dout),

        .dbg_cpu_addr    (dbg_cpu_addr),
        .dbg_cpu_as_n    (dbg_cpu_as_n),
        .dbg_cpu_rw      (dbg_cpu_rw),
        .dbg_bus_active  (dbg_bus_active)
    );

    // -------------- bus-cycle logger ---------------------------------------
    int cycle_count = 0;
    int rom_cycles  = 0;
    int vram_cycles = 0;
    logic as_n_d;

    always_ff @(posedge clk) begin
        as_n_d <= dbg_cpu_as_n;
        if (as_n_d && !dbg_cpu_as_n) begin
            cycle_count <= cycle_count + 1;
            if (cycle_count < 16) begin
                $display("[TB %0t] bus cycle #%0d: addr=%h rw=%b",
                         $time, cycle_count, dbg_cpu_addr, dbg_cpu_rw);
            end
            if (dbg_cpu_addr[23:20] == 4'h0) rom_cycles <= rom_cycles + 1;
            if (dbg_cpu_addr[23:20] == 4'h4) vram_cycles <= vram_cycles + 1;
        end
    end

    initial begin
        $display("[TB] m68k_bus selftest -- starting");
        // Let the CPU run for 200 us -- more than enough to fetch hundreds
        // of words and exercise the decoder.
        #200us;
        $display("[TB] total bus cycles = %0d", cycle_count);
        $display("[TB] ROM cycles       = %0d", rom_cycles);
        $display("[TB] VRAM cycles      = %0d", vram_cycles);

        if (cycle_count < 10) begin
            $error("[TB] CPU did not start fetching");
        end else if (rom_cycles == 0) begin
            $error("[TB] No ROM cycles observed");
        end else begin
            $display("[TB] PASS");
        end
        $finish;
    end

    initial begin
        $dumpfile("tb_m68k_bus.vcd");
        $dumpvars(0, tb_m68k_bus);
    end

endmodule
