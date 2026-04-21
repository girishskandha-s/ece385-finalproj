// -----------------------------------------------------------------------------
// address_decoder.sv
//
// Macintosh-style partial-address decoder for the 68000. Looks at the top
// 4 bits of the 24-bit address bus to pick one of four chip-selects, plus a
// "none" catch-all that returns 0xFFFF (open bus) so an illegal access does
// not hang the CPU.
//
// Matches the table in README.md:
//   A[23:20]  Region          CS            Access
//   0x0       Boot ROM        cs_rom        read-only
//   0x2       System RAM      cs_ram        read/write
//   0x4       Framebuffer     cs_vram       read/write
//   0xB       IO  (VIA stub)  cs_io         read/write
//   other     unmapped        cs_none       read -> 0xFFFF
//
// The decoder is combinational. It drives the *byte* address bus of each
// device; each device is responsible for its own word-alignment logic and
// DTACK handshake. This module only picks who talks to the 68k this cycle
// and muxes their read data back.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module address_decoder (
    // --- from 68k bus ------------------------------------------------------
    input  logic [23:0] cpu_addr,       // byte address
    input  logic        cpu_as_n,       // address strobe (active low)
    input  logic        cpu_rw,         // 1 = read, 0 = write
    input  logic [15:0] cpu_data_out,   // CPU write data (68k is 16-bit)
    input  logic        cpu_uds_n,      // upper data strobe (byte 1, A0=0)
    input  logic        cpu_lds_n,      // lower data strobe (byte 0, A0=1)

    // --- to 68k bus --------------------------------------------------------
    output logic [15:0] cpu_data_in,
    output logic        cpu_dtack_n,

    // --- Boot ROM ----------------------------------------------------------
    output logic        cs_rom,
    output logic [15:0] rom_addr_w,     // word address into ROM
    input  logic [15:0] rom_dout,
    input  logic        rom_ready,

    // --- System RAM --------------------------------------------------------
    output logic        cs_ram,
    output logic [15:0] ram_addr_w,
    output logic [15:0] ram_din,
    output logic [1:0]  ram_be_n,       // {UDS_n, LDS_n} passed through
    output logic        ram_we,
    input  logic [15:0] ram_dout,
    input  logic        ram_ready,

    // --- Framebuffer (viewed as 16-bit words by CPU) -----------------------
    output logic        cs_vram,
    output logic [15:0] vram_addr_w,
    output logic [15:0] vram_din,
    output logic [1:0]  vram_be_n,
    output logic        vram_we,
    input  logic [15:0] vram_dout,
    input  logic        vram_ready,

    // --- IO stub -----------------------------------------------------------
    output logic        cs_io,
    output logic [15:0] io_addr_w,
    output logic [15:0] io_din,
    output logic        io_we,
    input  logic [15:0] io_dout,
    input  logic        io_ready
);

    // ------------------------------------------------------------------
    // Region select from A[23:20]
    // ------------------------------------------------------------------
    logic [3:0] region;
    assign region = cpu_addr[23:20];

    logic bus_active;
    assign bus_active = ~cpu_as_n;

    always_comb begin
        cs_rom  = 1'b0;
        cs_ram  = 1'b0;
        cs_vram = 1'b0;
        cs_io   = 1'b0;
        if (bus_active) begin
            unique case (region)
                4'h0: cs_rom  = 1'b1;
                4'h2: cs_ram  = 1'b1;
                4'h4: cs_vram = 1'b1;
                4'hB: cs_io   = 1'b1;
                default: ;   // unmapped, all cs stay low
            endcase
        end
    end

    // Word-aligned address inside each region (16 bits = 128 KB window)
    // We drop bit 0 because the 68k bus is 16-bit and A0 is encoded in
    // UDS/LDS rather than on the address bus.
    logic [15:0] word_addr;
    assign word_addr = cpu_addr[16:1];

    assign rom_addr_w  = word_addr;
    assign ram_addr_w  = word_addr;
    assign vram_addr_w = word_addr;
    assign io_addr_w   = word_addr;

    // Write-enables (writes require AS low, R/W low, and at least one DS low)
    logic any_ds_active;
    assign any_ds_active = ~cpu_uds_n | ~cpu_lds_n;

    assign ram_we  = cs_ram  & ~cpu_rw & any_ds_active;
    assign vram_we = cs_vram & ~cpu_rw & any_ds_active;
    assign io_we   = cs_io   & ~cpu_rw & any_ds_active;

    assign ram_din  = cpu_data_out;
    assign vram_din = cpu_data_out;
    assign io_din   = cpu_data_out;

    assign ram_be_n  = {cpu_uds_n, cpu_lds_n};
    assign vram_be_n = {cpu_uds_n, cpu_lds_n};

    // ------------------------------------------------------------------
    // Read-data mux and DTACK generation
    // ------------------------------------------------------------------
    always_comb begin
        unique case (1'b1)
            cs_rom:  begin cpu_data_in = rom_dout;  cpu_dtack_n = ~rom_ready;  end
            cs_ram:  begin cpu_data_in = ram_dout;  cpu_dtack_n = ~ram_ready;  end
            cs_vram: begin cpu_data_in = vram_dout; cpu_dtack_n = ~vram_ready; end
            cs_io:   begin cpu_data_in = io_dout;   cpu_dtack_n = ~io_ready;   end
            default: begin cpu_data_in = 16'hFFFF;  cpu_dtack_n = cpu_as_n;    end
        endcase
    end

endmodule
