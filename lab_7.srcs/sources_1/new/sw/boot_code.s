| -----------------------------------------------------------------------------
| boot_code.s
|
| Tiny 68000 boot program for Project Macintosh. Matches the Mac reset vector
| layout: the first 8 bytes of ROM are the initial supervisor stack pointer
| and the initial program counter. After the reset vector, the code sits at
| byte offset 0x0400, which gives us a 1 KB table at the start of the ROM for
| the exception vectors (unused for now; filled with the "halt" loop so any
| unexpected trap just wedges cleanly).
|
| Assemble with GNU binutils (m68k-elf-as). See build_rom.sh.
|
| Memory map reminder (from address_decoder.sv):
|   0x000000 - Boot ROM     (this file)
|   0x200000 - System RAM   (64 KB)
|   0x400000 - Framebuffer  (1-bit, 22 KB)
|   0xBFE000 - IO stub
|
| What this code does:
|   1. Fill the framebuffer with 0xFFFFFFFF (all 1s = all BLACK pixels). The
|      background should turn completely black if the CPU is alive.
|   2. Then XOR sweep the framebuffer with a moving vertical bar pattern so
|      the TA can see live movement, proving we are not just reading the
|      pre-initialised Happy Mac bitmap.
|   3. Spin forever; any exception drops us into `halt`.
| -----------------------------------------------------------------------------

	.title	"Project Macintosh boot ROM"

	.equ	STACK_TOP, 0x0020FFFC
	.equ	CODE_BASE, 0x00000400
	.equ	FB_BASE,   0x00400000
	.equ	FB_SIZE,   22000            | bytes, rounded up to multiple of 4

	.text
	.org	0x0000

| -----------------------------------------------------------------------------
| Reset vector (exceptions 0 and 1)
| -----------------------------------------------------------------------------
reset_vec:
	.long	STACK_TOP          | initial SSP
	.long	start              | initial PC

| Exceptions 2..255 all jump to `halt` for now. 256 vectors * 4 bytes = 1 KB.
	.rept	254
	.long	halt
	.endr

| -----------------------------------------------------------------------------
| Start of code at byte 0x0400
| -----------------------------------------------------------------------------
	.org	CODE_BASE

start:
	| Initialise SP (redundant; reset already loaded it, but harmless)
	move.l	#STACK_TOP, %sp

	| ------------------------------------------------------------------
	| Phase 1 -- paint the whole framebuffer black (all 1 bits)
	| ------------------------------------------------------------------
	move.l	#FB_BASE, %a0
	move.l	#(FB_SIZE/4 - 1), %d1
	move.l	#0xFFFFFFFF, %d0
paint_loop:
	move.l	%d0, (%a0)+
	dbra	%d1, paint_loop

	| ------------------------------------------------------------------
	| Phase 2 -- sweep a vertical bar pattern
	| ------------------------------------------------------------------
	moveq	#0, %d2            | frame counter
sweep_frame:
	move.l	#FB_BASE, %a0
	move.l	#(FB_SIZE/4 - 1), %d1

sweep_row:
	move.l	(%a0), %d0
	eor.l	%d2, %d0           | XOR in the frame counter as a pattern
	move.l	%d0, (%a0)+
	dbra	%d1, sweep_row

	addq.l	#1, %d2

	| crude delay: ~1M 68k cycles so the sweep is watchable
	move.l	#200000, %d3
delay:
	subq.l	#1, %d3
	bne.b	delay

	bra.b	sweep_frame

| -----------------------------------------------------------------------------
| Halt - any unexpected exception lands here.
| -----------------------------------------------------------------------------
halt:
	bra.b	halt

	.end
