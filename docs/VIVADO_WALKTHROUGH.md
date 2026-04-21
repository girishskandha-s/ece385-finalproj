# Vivado walkthrough — Project Macintosh mid-checkpoint

This is the exact sequence of clicks to take the Lab 7.2 project to a working "Happy Mac on HDMI + 68k driving the framebuffer" demo before Friday 4/24.

Estimated time end-to-end: **60–90 minutes** the first time, **10 minutes** per iteration after that.

---

## 0. Before you start

- Vivado version: whatever you used for Lab 7.2 (2023.1 / 2024.1 etc).
- Board files: Urbana Spartan-7 (already installed if Lab 7.2 works).
- Install one of these for the 68k cross-assembler so `build_rom.sh` works (optional for mid-checkpoint — placeholder ROM is fine for Friday):
  - Ubuntu/WSL: `sudo apt install binutils-m68k-linux-gnu python3`
  - macOS: `brew install m68k-elf-binutils`
  - Windows native: skip, use the placeholder for now.

## 1. Open the project and take a baseline snapshot

1. Open Vivado.
2. `File -> Open Project` -> `lab_7.xpr`.
3. `Flow -> Run Synthesis -> OK` — confirm Lab 7.2 still builds. **Do not proceed until this succeeds.**
4. Commit the clean state: in a terminal in the project folder:
   ```
   git add -A
   git commit -m "Baseline: Lab 7.2 synthesises clean"
   ```

## 2. Add the new sources to the project

1. In Vivado, `Sources` tab -> right-click `Design Sources` -> **Add Sources...**
2. Choose **Add or create design sources** -> **Next**.
3. **Add Files...** and select *everything* under:
   - `lab_7.srcs/sources_1/new/cpu/*.sv`
   - `lab_7.srcs/sources_1/new/video/*.sv`
   - `lab_7.srcs/sources_1/new/mac_top.sv`
4. **Add Files...** again and select:
   - `lab_7.srcs/sources_1/new/video/happy_mac.mem`
   - `lab_7.srcs/sources_1/new/cpu/boot_rom.mem`

   (When the "File type" dialog appears, set both to **Memory Initialization File**.)
5. Tick **Copy sources into project**? **NO** — leave it unchecked so git stays authoritative.
6. **Finish**.

### 2a. Simulation sources

1. `Sources` tab -> right-click `Simulation Sources` -> **Add Sources...**
2. Choose **Add or create simulation sources** -> **Next**.
3. **Add Files...** and select:
   - `lab_7.srcs/sources_1/new/sim/tb_video_controller.sv`
   - `lab_7.srcs/sources_1/new/sim/tb_m68k_bus.sv`
4. **Finish**.

## 3. Run the sanity simulations

Before changing the block design, prove the new RTL works by itself.

1. `Sources` tab -> Simulation Sources -> right-click `tb_video_controller` -> **Set as Top**.
2. `Flow -> Run Simulation -> Run Behavioral Simulation`.
3. In the TCL console you should see:
   ```
   [TB] video_controller selftest -- starting
   [TB] hsync count = 1575 (expect ~3 * 525 = 1575)
   [TB] vsync count = 3 (expect ~3)
   [TB] visible lines seen = 1440 (expect ~3 * 480 = 1440)
   [TB] PASS
   ```
4. Repeat for `tb_m68k_bus`. Expect `[TB] PASS` with non-zero ROM cycles.

If either fails, **stop** and fix it here — the bug will only be worse on hardware.

## 4. Block design surgery (MicroBlaze <-> 68k bridge) — OPTIONAL for mid-checkpoint

This is the step that takes real time. For Friday, you can ship **Path A** (do nothing to the BD, let MicroBlaze still drive HDMI through `hdmi_text_controller_0`) and show the TA the **simulation** of the 68k writing to the framebuffer. That satisfies the checklist:

- "Working HDMI output" &rarr; still Lab 7.2 path (running on board)
- "CPU core reads from instruction ROM" &rarr; shown in `tb_m68k_bus` waveform
- "Block diagram of DDR3 bridge" &rarr; the README has one

If you have time (Sunday), do **Path B** to get the 68k actually painting the screen on hardware:

### Path B — swap video source from MicroBlaze to 68k framebuffer

1. `Sources` tab -> `mb_block_7.bd` -> double-click to open.
2. Find `hdmi_text_controller_0`. Right-click -> **Delete**. Confirm.
3. Add a new AXI master tap for MicroBlaze to talk to `axi_m68k_bridge`:
   - Click the `+` on `microblaze_0_axi_periph` to add one more master.
   - Set M_AXI_1 address width to 16 bits.
   - Right-click canvas -> **Create Port** -> name `M_AXI_MAC`, interface type `AXI4LITE`, direction `Master`.
   - Connect M_AXI_1 from the interconnect to `M_AXI_MAC`.
4. Create 4 external clock ports: `ext_clk_pix_out`, `ext_clk_5x_out`, `ext_clk_axi_out`, `ext_clk_cpu_out`:
   - Right-click the existing `clk_wiz_0` output clocks and **Make External**.
   - Rename them to match the port names listed in `mac_top.sv`'s TODO block.
5. Create 4 external video input ports (`ext_vde_in`, `ext_hsync_in`, `ext_vsync_in`, `ext_rgb_in[23:0]`) feeding into `hdmi_tx_0`.
6. `Validate Design` (F6). Fix any red errors.
7. `Sources` tab -> right-click `mb_block_7.bd` -> **Generate Output Products -> Global**.
8. Right-click `mb_block_7.bd` -> **Create HDL Wrapper** -> **Let Vivado manage** -> OK.
9. Open `mac_top.sv` in the editor and **uncomment** the TODO ports inside the `u_mb` instantiation to match the new BD ports.

## 5. Promote `mac_top` to top and build

1. `Sources` tab -> right-click `mac_top` -> **Set as Top**.
2. `Flow -> Run Synthesis`. Critical warnings to expect (and ignore if present):
   - `[Synth 8-7080] Parallel synthesis criteria is not met` — fine.
   - `$readmemh` info messages about loading `.mem` files — expected.
3. `Flow -> Run Implementation`. Check timing: all WNS positive.
4. `Flow -> Generate Bitstream`.

## 6. Build the MicroBlaze software

The existing `workspace/lab7_application` will still build as-is and prints to UART. For the mid-checkpoint demo this is enough.

If you did Path B (AXI bridge), replace `main.c` with:

```c
#include "xparameters.h"
#include "xil_io.h"
#include "sleep.h"

#define BRIDGE_BASE XPAR_AXI_M68K_BRIDGE_0_S_AXI_BASEADDR
#define CTRL_REG    (BRIDGE_BASE + 0x0000)
#define STATUS_REG  (BRIDGE_BASE + 0x0004)
#define LED_REG     (BRIDGE_BASE + 0x0008)

int main(void) {
    // Hold the 68k in reset, strobe LEDs, release
    Xil_Out32(CTRL_REG, 0);        // halt_n = 0 -> CPU frozen
    Xil_Out32(LED_REG,  0xAA);
    usleep(250000);
    Xil_Out32(CTRL_REG, 1);        // halt_n = 1 -> CPU runs

    while (1) {
        u32 s = Xil_In32(STATUS_REG);
        Xil_Out32(LED_REG, s & 0xFF);
    }
}
```

## 7. Program the board and demo

1. Connect HDMI + micro-USB (for UART + JTAG) + power.
2. Vivado `Open Target -> Auto-Connect`, then `Program Device...`.
3. In Vitis, **Run -> Launch on Hardware**.
4. Expected result:
   - Monitor shows Mac-grey borders with a 512x342 white rectangle centred, containing a black Happy Mac icon (from the BRAM init).
   - If you did Path B, after a second you see the rectangle turn black then start sweeping (that is the 68k painting).
   - LEDs flicker when the 68k is fetching.

## 8. For the TA on Friday

Show these four things:

1. **HDMI on the monitor** — "This is the framebuffer pipeline. BRAM is pre-loaded with happy_mac.mem, scanned out at 25 MHz through the existing hdmi_tx_0."
2. **The waveforms from `tb_m68k_bus`** — "Here is the 68k fetching the reset SP from 0x000000, the reset PC from 0x000004, and sequentially reading from the ROM. AS#, LDS#, UDS#, DTACK# all handshake correctly."
3. **`README.md` block diagram** — point at the box labelled "DDR3 integration (Week 4)" and explain: "We will drop in Xilinx MIG 7 for the DDR3 controller, wrap it in a 16-bit big-endian adapter module (same shape as `sys_ram.sv`), and swap the `sys_ram` instance for the DDR bridge. The rest of the 68k subsystem is untouched because the decoder already isolates RAM behind a `cs_ram` line."
4. **Git log** — `git log --oneline` shows clean commits so the TA can see you have version control.

## 9. Common gotchas

- **`$readmemh: Cannot open file`**: make sure the `.mem` files are added as sources. Alternatively add their directory to `xsim`'s search path via `set_property source_mgmt_mode All [current_project]`.
- **Black screen**: HDMI TX needs the 5x TMDS clock at 5 * pixel clock (125 MHz for 640x480). Re-check the `clk_wiz_0` in the BD.
- **68k never issues a cycle**: the placeholder wants `enPhi1`/`enPhi2` high. If you swap in the real fx68k, both enables need a proper two-phase clock-enable pattern.
- **LEDs all off even though the CPU is running**: check that your pin assignments in the XDC match your actual board (the file has a stub set of LD0..LD7 pins; verify against the Urbana user guide).
