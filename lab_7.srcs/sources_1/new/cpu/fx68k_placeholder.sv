// -----------------------------------------------------------------------------
// fx68k_placeholder.sv
//
// *** PLACEHOLDER — REPLACE BEFORE FINAL DEMO ***
//
// A tiny stand-in for Jorge Cwik's fx68k core so the project synthesises and
// simulates while you are still downloading fx68k.sv. It fetches the reset
// vector, then the reset PC, then *just reads sequential words* from memory
// forever. That is enough to exercise:
//
//   * address decoding (you will see cs_rom toggle for every fetch)
//   * DTACK handshake (the bus goes idle whenever AS# is high)
//   * the VRAM read path (when the PC wanders into framebuffer space)
//
// Protocol is a simplified subset of the real 68000 bus:
//     1. drive AS# low + address + R/W high (read)
//     2. wait for DTACK# low
//     3. capture data, deassert AS#
//
// Swap this file for fx68k.sv from https://github.com/ijor/fx68k and delete
// this one. The port list is compatible (subset) with the real fx68k, plus
// a stub for the signals we do not exercise here.
// -----------------------------------------------------------------------------

`timescale 1ns / 1ps

module fx68k_placeholder (
    input  logic        clk,
    input  logic        extReset,   // async reset, active high (matches fx68k)
    input  logic        pwrUp,      // assert high for at least one cycle at boot
    input  logic        enPhi1,     // phi1 enable
    input  logic        enPhi2,     // phi2 enable

    // Bus
    output logic        eRWn,       // 1 = read, 0 = write
    output logic        ASn,        // address strobe, active low
    output logic        LDSn,
    output logic        UDSn,
    output logic [23:1] eab,        // external address bus (word addr)
    output logic [15:0] oEdb,       // data out
    input  logic [15:0] iEdb,       // data in
    input  logic        DTACKn,

    // FC / interrupt / bus error -- unused in placeholder
    output logic [2:0]  FC,
    input  logic        BERRn,
    input  logic        BRn,
    input  logic        BGACKn,
    output logic        BGn,
    input  logic [2:0]  IPLn,
    input  logic        VPAn,
    output logic        E,
    output logic        VMAn,
    output logic        HALTn
);

    // FSM
    typedef enum logic [2:0] {
        S_RESET_FETCH_SP_HI,
        S_RESET_FETCH_SP_LO,
        S_RESET_FETCH_PC_HI,
        S_RESET_FETCH_PC_LO,
        S_RUN_DRIVE_ADDR,
        S_RUN_WAIT_DTACK
    } state_t;

    state_t      state, next_state;
    logic [31:0] pc;
    logic [31:0] sp;
    logic [23:1] addr_r;
    logic        as_r, lds_r, uds_r;

    // Sequencing: one state transition per bus cycle.
    always_ff @(posedge clk or posedge extReset) begin
        if (extReset) begin
            state  <= S_RESET_FETCH_SP_HI;
            pc     <= '0;
            sp     <= '0;
            addr_r <= 23'd0;
            as_r   <= 1'b1;
            lds_r  <= 1'b1;
            uds_r  <= 1'b1;
        end else if (enPhi2) begin
            state <= next_state;
            case (state)
                S_RESET_FETCH_SP_HI: if (~DTACKn) begin
                    sp[31:16] <= iEdb;
                end
                S_RESET_FETCH_SP_LO: if (~DTACKn) begin
                    sp[15:0]  <= iEdb;
                end
                S_RESET_FETCH_PC_HI: if (~DTACKn) begin
                    pc[31:16] <= iEdb;
                end
                S_RESET_FETCH_PC_LO: if (~DTACKn) begin
                    pc[15:0]  <= iEdb;
                end
                S_RUN_WAIT_DTACK: if (~DTACKn) begin
                    // bump PC by 2 bytes; if we stepped into VRAM (0x400000+)
                    // just loop back to RAM. This makes the placeholder
                    // well-behaved without a full instruction decoder.
                    if (pc[23:20] == 4'h4 || pc[23:20] >= 4'hC) begin
                        pc <= 32'h0000_0400;
                    end else begin
                        pc <= pc + 32'd2;
                    end
                end
                default: ;
            endcase
        end
    end

    // Combinational next-state + bus drive
    always_comb begin
        next_state = state;
        addr_r     = 23'd0;
        as_r       = 1'b1;
        lds_r      = 1'b1;
        uds_r      = 1'b1;

        case (state)
            S_RESET_FETCH_SP_HI: begin
                addr_r = 23'h000000 >> 1;       // byte 0x000000
                as_r = 1'b0; uds_r = 1'b0; lds_r = 1'b0;
                if (~DTACKn) next_state = S_RESET_FETCH_SP_LO;
            end
            S_RESET_FETCH_SP_LO: begin
                addr_r = (23'h000002 >> 1);
                as_r = 1'b0; uds_r = 1'b0; lds_r = 1'b0;
                if (~DTACKn) next_state = S_RESET_FETCH_PC_HI;
            end
            S_RESET_FETCH_PC_HI: begin
                addr_r = (23'h000004 >> 1);
                as_r = 1'b0; uds_r = 1'b0; lds_r = 1'b0;
                if (~DTACKn) next_state = S_RESET_FETCH_PC_LO;
            end
            S_RESET_FETCH_PC_LO: begin
                addr_r = (23'h000006 >> 1);
                as_r = 1'b0; uds_r = 1'b0; lds_r = 1'b0;
                if (~DTACKn) next_state = S_RUN_DRIVE_ADDR;
            end
            S_RUN_DRIVE_ADDR: begin
                addr_r = pc[23:1];
                as_r = 1'b0; uds_r = 1'b0; lds_r = 1'b0;
                next_state = S_RUN_WAIT_DTACK;
            end
            S_RUN_WAIT_DTACK: begin
                addr_r = pc[23:1];
                as_r = 1'b0; uds_r = 1'b0; lds_r = 1'b0;
                if (~DTACKn) next_state = S_RUN_DRIVE_ADDR;
            end
        endcase
    end

    assign eab  = addr_r;
    assign ASn  = as_r;
    assign LDSn = lds_r;
    assign UDSn = uds_r;
    assign eRWn = 1'b1;                  // placeholder only reads
    assign oEdb = 16'h0000;
    assign FC   = 3'b101;                // supervisor program by default
    assign BGn  = 1'b1;
    assign E    = 1'b0;
    assign VMAn = 1'b1;
    assign HALTn = 1'b1;

endmodule
