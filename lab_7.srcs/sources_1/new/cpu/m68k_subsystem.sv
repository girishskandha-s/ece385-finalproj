// -----------------------------------------------------------------------------
// m68k_subsystem.sv
//
// Bundles the 68k CPU, address decoder, boot ROM, system RAM and framebuffer
// port-A adapter into a single module. Exposes:
//
//   * CPU reset control (so MicroBlaze can hold the 68k down while it
//     uploads a fresh boot image via axi_m68k_bridge).
//   * The framebuffer's 32-bit BRAM port A so axi_m68k_bridge can share the
//     same VRAM with the 68k (arbitrated by a simple priority mux).
//   * A bus-activity monitor signal so the top level can light an LED when
//     the CPU is actually fetching (great for the TA demo).
//
// NOTE: this module ONLY uses the fx68k placeholder by default. Swap the
// instantiation comment block to drop in the real fx68k core once you have
// it synthesised.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module m68k_subsystem #(
    parameter int FB_ADDR_W = 13
) (
    input  logic                   clk,          // CPU clock (25 MHz to start)
    input  logic                   rst_n,        // system reset (active low)
    input  logic                   cpu_halt_n,   // held low by MicroBlaze during loader

    // --- Framebuffer port A (shared with axi_m68k_bridge) ------------------
    output logic                   cpu_fb_en,
    output logic [3:0]             cpu_fb_we,
    output logic [FB_ADDR_W-1:0]   cpu_fb_addr,
    output logic [31:0]            cpu_fb_din,
    input  logic [31:0]            cpu_fb_dout,

    // --- Debug visibility --------------------------------------------------
    output logic [23:0]            dbg_cpu_addr,
    output logic                   dbg_cpu_as_n,
    output logic                   dbg_cpu_rw,
    output logic                   dbg_bus_active
);

    // ----- CPU signals -----------------------------------------------------
    logic        cpu_rwn;
    logic        cpu_as_n, cpu_uds_n, cpu_lds_n;
    logic [23:1] cpu_eab;
    logic [15:0] cpu_edb_out, cpu_edb_in;
    logic        cpu_dtack_n;

    logic [23:0] cpu_addr;
    assign cpu_addr = {cpu_eab, 1'b0};

    // ----- Reset sequencing: hold extReset high for 16 cycles -------------
    logic [4:0] rst_cnt;
    logic       ext_reset;
    logic       pwr_up;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rst_cnt <= '0;
        end else if (rst_cnt != 5'd31) begin
            rst_cnt <= rst_cnt + 1'b1;
        end
    end

    assign ext_reset = (rst_cnt < 5'd16) || ~cpu_halt_n;
    assign pwr_up    = (rst_cnt < 5'd4);

    // ----- CPU instance (placeholder) -------------------------------------
    // To swap in the real fx68k, replace the module name below with `fx68k`
    // and confirm port ordering matches your chosen fx68k commit.
    fx68k_placeholder u_cpu (
        .clk       (clk),
        .extReset  (ext_reset),
        .pwrUp     (pwr_up),
        .enPhi1    (1'b1),
        .enPhi2    (1'b1),

        .eRWn      (cpu_rwn),
        .ASn       (cpu_as_n),
        .LDSn      (cpu_lds_n),
        .UDSn      (cpu_uds_n),
        .eab       (cpu_eab),
        .oEdb      (cpu_edb_out),
        .iEdb      (cpu_edb_in),
        .DTACKn    (cpu_dtack_n),

        .FC        (),
        .BERRn     (1'b1),
        .BRn       (1'b1),
        .BGACKn    (1'b1),
        .BGn       (),
        .IPLn      (3'b111),
        .VPAn      (1'b1),
        .E         (),
        .VMAn      (),
        .HALTn     ()
    );

    // ----- Address decoder ------------------------------------------------
    logic        cs_rom, cs_ram, cs_vram, cs_io;

    // Boot ROM
    logic [15:0] rom_addr_w, rom_dout;
    logic        rom_ready;

    // System RAM
    logic [15:0] ram_addr_w, ram_din, ram_dout;
    logic [1:0]  ram_be_n;
    logic        ram_we, ram_ready;

    // Framebuffer (16-bit view)
    logic [15:0] vram_addr_w, vram_din, vram_dout;
    logic [1:0]  vram_be_n;
    logic        vram_we, vram_ready;

    // IO stub
    logic [15:0] io_addr_w, io_din, io_dout;
    logic        io_we, io_ready;

    address_decoder u_dec (
        .cpu_addr    (cpu_addr),
        .cpu_as_n    (cpu_as_n),
        .cpu_rw      (cpu_rwn),
        .cpu_data_out(cpu_edb_out),
        .cpu_uds_n   (cpu_uds_n),
        .cpu_lds_n   (cpu_lds_n),

        .cpu_data_in (cpu_edb_in),
        .cpu_dtack_n (cpu_dtack_n),

        .cs_rom      (cs_rom),
        .rom_addr_w  (rom_addr_w),
        .rom_dout    (rom_dout),
        .rom_ready   (rom_ready),

        .cs_ram      (cs_ram),
        .ram_addr_w  (ram_addr_w),
        .ram_din     (ram_din),
        .ram_be_n    (ram_be_n),
        .ram_we      (ram_we),
        .ram_dout    (ram_dout),
        .ram_ready   (ram_ready),

        .cs_vram     (cs_vram),
        .vram_addr_w (vram_addr_w),
        .vram_din    (vram_din),
        .vram_be_n   (vram_be_n),
        .vram_we     (vram_we),
        .vram_dout   (vram_dout),
        .vram_ready  (vram_ready),

        .cs_io       (cs_io),
        .io_addr_w   (io_addr_w),
        .io_din      (io_din),
        .io_we       (io_we),
        .io_dout     (io_dout),
        .io_ready    (io_ready)
    );

    // ----- Boot ROM --------------------------------------------------------
    boot_rom u_rom (
        .clk   (clk),
        .rst_n (rst_n),
        .en    (cs_rom),
        .addr_w(rom_addr_w),
        .dout  (rom_dout),
        .ready (rom_ready)
    );

    // ----- System RAM ------------------------------------------------------
    sys_ram u_ram (
        .clk   (clk),
        .rst_n (rst_n),
        .en    (cs_ram),
        .we    (ram_we),
        .be_n  (ram_be_n),
        .addr_w(ram_addr_w),
        .din   (ram_din),
        .dout  (ram_dout),
        .ready (ram_ready)
    );

    // ----- VRAM 16-bit adapter --------------------------------------------
    vram_16bit_adapter #(.FB_ADDR_W(FB_ADDR_W)) u_vram_adpt (
        .clk     (clk),
        .rst_n   (rst_n),
        .en      (cs_vram),
        .we      (vram_we),
        .be_n    (vram_be_n),
        .addr_w16(vram_addr_w),
        .din     (vram_din),
        .dout    (vram_dout),
        .ready   (vram_ready),

        .fb_en   (cpu_fb_en),
        .fb_we   (cpu_fb_we),
        .fb_addr (cpu_fb_addr),
        .fb_din  (cpu_fb_din),
        .fb_dout (cpu_fb_dout)
    );

    // ----- IO stub --------------------------------------------------------
    // For now this returns 0 and always acks. Replace with a real VIA model
    // once we start wiring the keyboard and mouse in Week 3.
    assign io_dout  = 16'h0000;
    assign io_ready = cs_io;

    // ----- Debug outputs ---------------------------------------------------
    assign dbg_cpu_addr   = cpu_addr;
    assign dbg_cpu_as_n   = cpu_as_n;
    assign dbg_cpu_rw     = cpu_rwn;
    assign dbg_bus_active = ~cpu_as_n;

endmodule
