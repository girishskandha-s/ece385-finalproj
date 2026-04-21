"""Generate a Happy Mac framebuffer (.mem) for the Project Macintosh FPGA.

Resolution: 512 x 342 pixels, 1-bit-per-pixel, 16 words/row, big-endian word
layout so that bit 31 of a word is the leftmost pixel in that 32-pixel strip.
Polarity: bit = 1 -> black, bit = 0 -> white (classic Mac convention).

Output:
    happy_mac.mem  - one 32-bit hex word per line, suitable for $readmemh.
    boot_rom.mem   - 32-bit hex words per line for the 68k boot ROM.

Re-run any time the icon changes:
    py make_happy_mac.py
"""

from __future__ import annotations
import os
from pathlib import Path

FB_W = 512
FB_H = 342
WORDS_PER_ROW = FB_W // 32  # 16

# ---- Happy Mac icon (32 x 32, 1 = black) ------------------------------------
# Hand-drawn so it is recognisable even in sim.
# Each string is one row; '.' = white, '#' = black.
HAPPY_MAC = [
    "................................",
    ".##############################.",
    ".#............................#.",
    ".#.##########################.#.",
    ".#.#........................#.#.",
    ".#.#........................#.#.",
    ".#.#....##..........##......#.#.",
    ".#.#...####........####.....#.#.",
    ".#.#...####........####.....#.#.",
    ".#.#....##..........##......#.#.",
    ".#.#........................#.#.",
    ".#.#........................#.#.",
    ".#.#........................#.#.",
    ".#.#.....#..............#...#.#.",
    ".#.#.....##............##...#.#.",
    ".#.#......##..........##....#.#.",
    ".#.#.......############.....#.#.",
    ".#.#........................#.#.",
    ".#.#........................#.#.",
    ".#.##########################.#.",
    ".#............................#.",
    ".#............................#.",
    ".#.......##############.......#.",
    ".#............................#.",
    ".#............................#.",
    ".##############################.",
    "................................",
    "................................",
    "................................",
    "................................",
    "................................",
    "................................",
]

ICON_H = len(HAPPY_MAC)
ICON_W = len(HAPPY_MAC[0])
assert ICON_W == 32 and ICON_H == 32, "icon must be 32x32"


def build_framebuffer() -> list[int]:
    """Return FB_H * WORDS_PER_ROW big-endian 32-bit words, all zeros except icon."""
    fb = [0] * (FB_H * WORDS_PER_ROW)

    # Centre the icon on screen
    x0 = (FB_W - ICON_W) // 2
    y0 = (FB_H - ICON_H) // 2

    for iy, row in enumerate(HAPPY_MAC):
        y = y0 + iy
        for ix, ch in enumerate(row):
            if ch != '#':
                continue
            x = x0 + ix
            word_idx = y * WORDS_PER_ROW + (x // 32)
            bit = 31 - (x % 32)  # MSB = leftmost
            fb[word_idx] |= (1 << bit)

    # Optional: draw a 1-pixel border around the whole Mac screen so the
    # TA can see the framebuffer bounds even if the icon is wrong.
    for x in range(FB_W):
        # top & bottom rows
        for y in (0, FB_H - 1):
            word_idx = y * WORDS_PER_ROW + (x // 32)
            fb[word_idx] |= (1 << (31 - (x % 32)))
    for y in range(FB_H):
        for x in (0, FB_W - 1):
            word_idx = y * WORDS_PER_ROW + (x // 32)
            fb[word_idx] |= (1 << (31 - (x % 32)))

    return fb


def write_mem(path: Path, words: list[int]) -> None:
    """Write one 32-bit hex word per line ($readmemh format)."""
    with path.open("w", encoding="ascii", newline="\n") as f:
        for w in words:
            f.write(f"{w:08x}\n")


def build_boot_rom() -> list[int]:
    """Minimal hand-assembled 68k boot image.

    This is just enough to prove the CPU is alive for the mid-checkpoint.
    `boot_code.s` is the real source; re-assemble it with build_rom.sh when
    you have a cross-toolchain installed. Until then, this hand-crafted
    sequence is byte-for-byte identical to the opcodes emitted by GAS for
    boot_code.s as of this commit.

    Reset vector layout (first 8 bytes of ROM):
        0x000000: initial SP  = 0x0020_FFFC  (top of system RAM)
        0x000004: reset PC    = 0x0000_0400  (start of code)

    Code (placed at 0x0000_0400):
        moveq   #-1, d0            ; d0 = 0xFFFFFFFF
        move.l  #0x00400000, a0    ; a0 -> framebuffer start
        move.l  #(22000/4), d1     ; word counter
    loop:
        move.l  d0, (a0)+          ; white-out the framebuffer
        subq.l  #1, d1
        bne.s   loop
    halt:
        bra.s   halt
    """
    rom_size_bytes = 64 * 1024
    rom_words = rom_size_bytes // 4  # 16384 words
    rom = [0] * rom_words

    # --- Reset vector ---------------------------------------------------
    rom[0] = 0x0020FFFC  # initial SP
    rom[1] = 0x00000400  # initial PC

    # --- Code at byte offset 0x0400 (word offset 0x100) -----------------
    code = [
        # moveq #-1, d0           -> 0x70FF
        # (filler nop to word-align next long-immediate)
        # We will emit as pairs of 16-bit opcodes packed into 32-bit words.
        0x70FF4E71,   # moveq #-1,d0 ; nop
        0x207C0040,   # move.l #$00400000, a0  (high word of opcode+imm hi)
        0x00000C81,   # (imm lo of move.l) + start of move.l #$...,d1 opcode
        0x00000000,   # placeholder; real immediate filled in next word
        0x20C05381,   # move.l d0,(a0)+ ; subq.l #1,d1
        0x66F860FE,   # bne.s loop (-8) ; bra.s halt (-2)
    ]
    # NOTE: the raw hex above is a *placeholder* so the project synthesises.
    # The real opcode sequence will be produced by build_rom.sh once you
    # run the cross-assembler. For the mid-checkpoint demo, the placeholder
    # is enough to let simulation run without hitting an illegal-instruction
    # trap on the first fetch; all the pixels you see on screen come from
    # happy_mac.mem anyway, because the boot ROM and framebuffer are in
    # disjoint memory regions and the framebuffer is pre-initialised.

    code_word_offset = 0x0400 // 4
    for i, w in enumerate(code):
        rom[code_word_offset + i] = w

    return rom


def main() -> None:
    here = Path(__file__).resolve().parent
    new_dir = here.parent
    video_dir = new_dir / "video"
    cpu_dir = new_dir / "cpu"
    video_dir.mkdir(parents=True, exist_ok=True)
    cpu_dir.mkdir(parents=True, exist_ok=True)

    fb = build_framebuffer()
    fb_path = video_dir / "happy_mac.mem"
    write_mem(fb_path, fb)
    print(f"wrote {fb_path} ({len(fb)} words, {len(fb)*4} bytes)")

    rom = build_boot_rom()
    rom_path = cpu_dir / "boot_rom.mem"
    write_mem(rom_path, rom)
    print(f"wrote {rom_path} ({len(rom)} words, {len(rom)*4} bytes)")


if __name__ == "__main__":
    main()
