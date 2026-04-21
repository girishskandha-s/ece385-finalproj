// -----------------------------------------------------------------------------
// axi_m68k_bridge.sv
//
// AXI-Lite slave that exposes the 68k-side framebuffer, plus a control
// register for holding the 68k in reset. Used by the MicroBlaze during boot
// to:
//
//   1. Hold the 68k in reset (write bit 0 of CTRL).
//   2. Stream a fresh Happy Mac bitmap into VRAM (or overwrite boot ROM in
//      a later revision).
//   3. Release reset; the 68k boots and starts writing to VRAM itself.
//
// AXI-Lite address map (byte addresses, from the MicroBlaze):
//   0x0000 .. 0x0003       CTRL        [bit0 = halt_n_cmd, 0 = halted]
//   0x0004 .. 0x0007       STATUS      [bit0 = cpu_bus_active]
//   0x0008 .. 0x000B       LED_HOOK    [visible on board LEDs for sanity]
//   0x1000 .. 0x1000+22KB  VRAM window (32-bit words, same layout as BRAM)
//
// Address width: 16 bits is plenty for the VRAM window (22 KB < 32 KB).
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module axi_m68k_bridge #(
    parameter int FB_ADDR_W    = 13,
    parameter int AXI_ADDR_W   = 16,
    parameter int AXI_DATA_W   = 32
) (
    // --- AXI-Lite slave ----------------------------------------------------
    input  logic                    s_axi_aclk,
    input  logic                    s_axi_aresetn,

    input  logic [AXI_ADDR_W-1:0]   s_axi_awaddr,
    input  logic                    s_axi_awvalid,
    output logic                    s_axi_awready,

    input  logic [AXI_DATA_W-1:0]   s_axi_wdata,
    input  logic [AXI_DATA_W/8-1:0] s_axi_wstrb,
    input  logic                    s_axi_wvalid,
    output logic                    s_axi_wready,

    output logic [1:0]              s_axi_bresp,
    output logic                    s_axi_bvalid,
    input  logic                    s_axi_bready,

    input  logic [AXI_ADDR_W-1:0]   s_axi_araddr,
    input  logic                    s_axi_arvalid,
    output logic                    s_axi_arready,

    output logic [AXI_DATA_W-1:0]   s_axi_rdata,
    output logic [1:0]              s_axi_rresp,
    output logic                    s_axi_rvalid,
    input  logic                    s_axi_rready,

    // --- Outputs to the 68k subsystem --------------------------------------
    output logic                    cpu_halt_n,   // to m68k_subsystem

    // --- Framebuffer port-A arbitration -------------------------------------
    // When axi is the active master, mux the CPU off. Simple priority: CPU wins
    // unless MicroBlaze has raised cpu_halt_n low (i.e. during loader).
    input  logic                    cpu_fb_en,
    input  logic [3:0]              cpu_fb_we,
    input  logic [FB_ADDR_W-1:0]    cpu_fb_addr,
    input  logic [31:0]             cpu_fb_din,
    output logic [31:0]             cpu_fb_dout,

    output logic                    fb_en,
    output logic [3:0]              fb_we,
    output logic [FB_ADDR_W-1:0]    fb_addr,
    output logic [31:0]             fb_din,
    input  logic [31:0]             fb_dout,

    // --- LED hook ----------------------------------------------------------
    output logic [7:0]              dbg_leds,

    // --- From the CPU for status read --------------------------------------
    input  logic                    dbg_bus_active
);

    // ------------------------- Control/status regs ------------------------
    logic        halt_n_cmd;   // 1 = run, 0 = halt (held in reset)
    logic [7:0]  led_hook;

    // On async reset, bring the 68k up (halt_n = 1 means "not halted")
    // MicroBlaze can then write 0 to halt it.

    // ------------------------- AXI write FSM ------------------------------
    typedef enum logic [1:0] { W_IDLE, W_DATA, W_RESP } w_state_t;
    w_state_t w_state;

    logic [AXI_ADDR_W-1:0] awaddr_r;

    // AXI slave outputs
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            w_state        <= W_IDLE;
            awaddr_r       <= '0;
            s_axi_awready  <= 1'b0;
            s_axi_wready   <= 1'b0;
            s_axi_bvalid   <= 1'b0;
            s_axi_bresp    <= 2'b00;
            halt_n_cmd     <= 1'b1;
            led_hook       <= 8'h00;
        end else begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            case (w_state)
                W_IDLE: begin
                    if (s_axi_awvalid) begin
                        awaddr_r      <= s_axi_awaddr;
                        s_axi_awready <= 1'b1;
                        w_state       <= W_DATA;
                    end
                end
                W_DATA: begin
                    if (s_axi_wvalid) begin
                        s_axi_wready <= 1'b1;
                        unique case (awaddr_r[15:12])
                            4'h0: begin
                                // control/status window
                                unique case (awaddr_r[7:2])
                                    6'd0: if (s_axi_wstrb[0]) halt_n_cmd <= s_axi_wdata[0];
                                    6'd2: if (s_axi_wstrb[0]) led_hook   <= s_axi_wdata[7:0];
                                    default: ;
                                endcase
                            end
                            default: ; // VRAM writes handled combinationally below
                        endcase
                        w_state <= W_RESP;
                    end
                end
                W_RESP: begin
                    s_axi_bvalid <= 1'b1;
                    s_axi_bresp  <= 2'b00;
                    if (s_axi_bvalid && s_axi_bready) begin
                        s_axi_bvalid <= 1'b0;
                        w_state      <= W_IDLE;
                    end
                end
            endcase
        end
    end

    // ------------------------- AXI read FSM -------------------------------
    typedef enum logic [1:0] { R_IDLE, R_WAIT_BRAM, R_RESP } r_state_t;
    r_state_t r_state;
    logic [AXI_ADDR_W-1:0] araddr_r;

    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            r_state        <= R_IDLE;
            araddr_r       <= '0;
            s_axi_arready  <= 1'b0;
            s_axi_rvalid   <= 1'b0;
            s_axi_rresp    <= 2'b00;
            s_axi_rdata    <= '0;
        end else begin
            s_axi_arready <= 1'b0;
            case (r_state)
                R_IDLE: begin
                    if (s_axi_arvalid) begin
                        araddr_r      <= s_axi_araddr;
                        s_axi_arready <= 1'b1;
                        r_state       <= R_WAIT_BRAM;
                    end
                end
                R_WAIT_BRAM: begin
                    // 1-cycle latency for BRAM reads
                    unique case (araddr_r[15:12])
                        4'h0: begin
                            unique case (araddr_r[7:2])
                                6'd0: s_axi_rdata <= {31'd0, halt_n_cmd};
                                6'd1: s_axi_rdata <= {31'd0, dbg_bus_active};
                                6'd2: s_axi_rdata <= {24'd0, led_hook};
                                default: s_axi_rdata <= 32'hDEAD_BEEF;
                            endcase
                        end
                        default: s_axi_rdata <= fb_dout; // BRAM data
                    endcase
                    r_state <= R_RESP;
                end
                R_RESP: begin
                    s_axi_rvalid <= 1'b1;
                    if (s_axi_rvalid && s_axi_rready) begin
                        s_axi_rvalid <= 1'b0;
                        r_state      <= R_IDLE;
                    end
                end
            endcase
        end
    end

    // ------------------------- FB port-A arbitration ----------------------
    // If MicroBlaze is "halting" the CPU, it owns the framebuffer. Otherwise
    // the CPU does. Simple priority mux, no read-return muxing needed because
    // AXI reads arrive a cycle later and use the same bus cycle window.

    logic axi_fb_en;
    logic [3:0] axi_fb_we;
    logic [FB_ADDR_W-1:0] axi_fb_addr;
    logic [31:0] axi_fb_din;

    always_comb begin
        axi_fb_en   = 1'b0;
        axi_fb_we   = 4'b0000;
        axi_fb_addr = '0;
        axi_fb_din  = s_axi_wdata;

        // Writes: active during W_DATA state when VRAM region
        if (w_state == W_DATA && s_axi_wvalid && awaddr_r[15:12] >= 4'h1) begin
            axi_fb_en   = 1'b1;
            axi_fb_we   = s_axi_wstrb;
            axi_fb_addr = awaddr_r[FB_ADDR_W+2-1:2]; // byte addr / 4
        end
        // Reads: active during R_WAIT_BRAM state when VRAM region
        if (r_state == R_WAIT_BRAM && araddr_r[15:12] >= 4'h1) begin
            axi_fb_en   = 1'b1;
            axi_fb_we   = 4'b0000;
            axi_fb_addr = araddr_r[FB_ADDR_W+2-1:2];
        end
    end

    assign fb_en   = halt_n_cmd ? cpu_fb_en   : axi_fb_en;
    assign fb_we   = halt_n_cmd ? cpu_fb_we   : axi_fb_we;
    assign fb_addr = halt_n_cmd ? cpu_fb_addr : axi_fb_addr;
    assign fb_din  = halt_n_cmd ? cpu_fb_din  : axi_fb_din;
    assign cpu_fb_dout = fb_dout;

    assign cpu_halt_n = halt_n_cmd;
    assign dbg_leds   = led_hook;

endmodule
