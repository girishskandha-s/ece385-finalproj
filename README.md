# Project Macintosh — ECE 385 Final Project

A hardware recreation of the original Apple Macintosh (128k/Plus) on the **Urbana Spartan-7 FPGA board**. Runs an open-source Motorola 68000 core (`fx68k`) alongside a MicroBlaze SoC used as a housekeeping/peripheral controller.

**Team:** `rb45`, `gss7`

---

## Status — Mid-Project Checkpoint (Fri 4/24)

| Milestone | Status |
|---|---|
| HDMI output @ 640×480 working (Lab 7.2 base) | Done |
| 512×342 1-bit framebuffer, centered in 640×480 | Ready (RTL + sim TB) |
| Happy Mac bitmap loaded into BRAM | Ready (`happy_mac.mem`) |
| `fx68k` CPU core wired to boot ROM + RAM | Ready (wrapper RTL) |
| 68k address decoder (ROM / RAM / Video / IO) | Ready (`address_decoder.sv`) |
| 68k boot code writes to framebuffer | Ready (`boot_code.s`) |
| MicroBlaze ↔ 68k AXI bridge (for loader/debug) | Ready (`axi_m68k_bridge.sv`) |
| DDR3 integration | **Week 3 stretch** — design pessimistically, keep BRAM fallback |
| USB keyboard via MicroBlaze | **Week 3** |

---

## Block Diagram

```
                         +-------------------------+
                         |   Urbana Spartan-7      |
                         |                         |
  100 MHz ---> clk_wiz --+-> 100 MHz (AXI/CPU)     |
                        +--> 25 MHz  (pixel)       |
                        +--> 125 MHz (HDMI serdes) |
                         |                         |
 USB-UART <=====> MicroBlaze SoC (housekeeping)    |
  keyboard        |   - axi_uartlite               |
                  |   - axi_intc                   |
                  |   - lmb_bram  (16 KB)          |
                  |   - AXI master -> AXI bridge --|--+
                  +------------------------+         |
                                                     |
                                                     v
                          +------ Mac 68k Subsystem ----+
                          |                             |
                          |   fx68k (M68000 core)       |
                          |      |  CPU bus             |
                          |      v                      |
                          |   address_decoder.sv        |
                          |      |                      |
                          |      +-> Boot ROM (BRAM)    |  0x000000 .. 0x00FFFF
                          |      +-> System RAM (BRAM)  |  0x200000 .. 0x20FFFF
                          |      +-> Framebuffer (BRAM) |  0x400000 .. 0x4055FF
                          |      +-> IO (VIA stub)      |  0xBFE000 .. 0xBFFFFF
                          |                             |
                          |   axi_m68k_bridge.sv <------+--- from MicroBlaze
                          +-----------------------------+
                                    |
                                    | framebuffer port B (read-only)
                                    v
                          +------ Video Pipeline -------+
                          | vga_timing (25 MHz, 640x480)|
                          |   -> framebuffer read       |
                          |   -> 1-bit -> 24-bit colour |
                          |   -> hdmi_tx (TMDS)         |
                          +-----------------------------+
                                    |
                                    v
                               HDMI connector
```

## Memory Map (Macintosh-style)

| Range                  | Size   | Device              | Notes                                |
|------------------------|--------|---------------------|--------------------------------------|
| `0x000000`–`0x00FFFF`  | 64 KB  | Boot ROM (BRAM)     | Reset vector @ `0x000000`, PC @ `0x000004` |
| `0x200000`–`0x20FFFF`  | 64 KB  | System RAM (BRAM)   | Stretch: moved to DDR3 in Week 3–4    |
| `0x400000`–`0x4055FF`  | ~22 KB | Framebuffer (BRAM)  | 1-bit, 512×342 = 21,904 B (512/8 = 64 B/row × 342) |
| `0xBFE000`–`0xBFFFFF`  | 8 KB   | IO / VIA stub       | Placeholder; MicroBlaze-backed peripherals |

Partial-decode scheme: the decoder looks at `A[23:20]` for coarse region, then `A[15:0]` inside each region. Unused bits are aliased (authentic Mac behaviour).

## Address Decoder — Chip Selects

```
A[23:20]  Region          CS line            RW behaviour
----------------------------------------------------------------
 0x0      Boot ROM        cs_rom             read-only
 0x2      System RAM      cs_ram             read/write
 0x4      Framebuffer     cs_vram            read/write (CPU can scribble)
 0xB      IO / VIA        cs_io              read/write (stub)
 else     unmapped        cs_none            returns 0xFFFF (open bus)
```

## Pipeline Overview

1. **Reset**: `fx68k` fetches the reset SP from `0x000000` and PC from `0x000004`.
2. **Boot code** (`boot_code.s`) initialises stack, then enters a loop that writes all-1s into the framebuffer — the screen goes white. When that works, we replace it with a pattern drawer to hand-verify the address decoder.
3. **MicroBlaze boot handshake**: `axi_m68k_bridge.sv` exposes a 32-bit window. MicroBlaze can hold `cpu_reset_n` low, upload a bigger boot image into RAM, then release reset. (Used for fast turnaround without re-running Vivado.)
4. **Video scan-out**: `video_controller.sv` runs VGA timing at 25 MHz. During visible area, it checks whether `(x, y)` falls inside the centered 512×342 Mac rectangle. If so, it addresses the framebuffer (port B) and outputs 1-bit → 24-bit colour. Otherwise it outputs the border colour (classic Mac grey).
5. **HDMI**: Same `hdmi_tx_0` IP from Lab 7.2 is reused — we only replaced the text controller's pixel source.

## File Layout (new sources)

```
lab_7.srcs/sources_1/new/
  mac_top.sv               # new top-level (replaces top_level.sv going forward)
  top_level.sv             # old Lab 7.2 top (kept, still synthesizable)

  video/
    video_controller.sv    # 25MHz VGA timing + framebuffer fetch + 1->24-bit colour
    framebuffer.sv         # true dual-port BRAM, 1-bit, 512x342 (22 Kbit)
    happy_mac.mem          # initial contents: Happy Mac icon centered on white

  cpu/
    m68k_subsystem.sv      # wraps fx68k + decoder + ROM/RAM/VRAM ports
    address_decoder.sv     # Mac 68k chip-select logic
    boot_rom.sv            # 64 KB BRAM, initialised from boot_rom.mem
    sys_ram.sv             # 64 KB BRAM (DDR3 placeholder)
    axi_m68k_bridge.sv     # AXI-Lite slave -> 68k bus master (loader/debug)
    fx68k_placeholder.sv   # stub so project synthesises before you drop in fx68k.sv

  sw/
    boot_code.s            # 68k assembly: reset vector + framebuffer painter
    boot_rom.mem           # hand-assembled placeholder, overwritten by build.sh
    build_rom.sh           # assembles boot_code.s -> boot_rom.mem
    make_happy_mac.py      # generates happy_mac.mem from a PNG

  sim/
    tb_video_controller.sv # drives 640x480 timing, captures pixels to CSV
    tb_m68k_bus.sv         # exercises address_decoder + boot_rom
```

## Build / Run (Mid-Checkpoint Demo)

1. **Open** `lab_7.xpr` in Vivado.
2. Follow the step-by-step in [`docs/VIVADO_WALKTHROUGH.md`](docs/VIVADO_WALKTHROUGH.md) — add new sources, set `mac_top` as top, regenerate bitstream.
3. Flash the board.
4. Monitor should show a centered 512×342 white box with the **Happy Mac** in the middle, surrounded by classic Mac grey.
5. If you short-press `BTN0` (reset), the 68k re-boots and re-paints — proof the CPU is the one driving the framebuffer.

## Risk Register

| Risk                                   | Mitigation                                      |
|----------------------------------------|-------------------------------------------------|
| fx68k timing closure on Spartan-7      | Clock CPU at 25 MHz first; bump later           |
| DDR3 controller won't close timing     | Keep RAM in BRAM; DDR3 is Week-4 stretch only   |
| 68k `DTACK` handshake glitches         | Extensive simulation (`tb_m68k_bus.sv`)         |
| VRAM contention (CPU vs scan-out)      | True dual-port BRAM, port A CPU, port B video  |
| MicroBlaze-68k clock crossing          | AXI-Lite bridge with `axis_clock_converter` or run both at 100 MHz |
