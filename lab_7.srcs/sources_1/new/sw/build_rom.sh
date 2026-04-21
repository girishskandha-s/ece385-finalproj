#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# build_rom.sh
#
# Assemble boot_code.s into boot_rom.mem, ready for $readmemh. Requires the
# GNU m68k cross-toolchain:
#
#   sudo apt install binutils-m68k-linux-gnu        (Debian/Ubuntu)
#   brew install m68k-elf-binutils                  (macOS with Homebrew tap)
#   (Windows: use WSL or msys2 with m68k-elf-binutils)
#
# Outputs:
#   boot_rom.elf     - intermediate ELF (for disassembly)
#   boot_rom.bin     - raw big-endian binary, 64 KB zero-padded
#   boot_rom.lst     - assembly listing
#   boot_rom.mem     - 32-bit hex words, one per line, for Vivado
# -----------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CPU_DIR="${HERE}/../cpu"
mkdir -p "${CPU_DIR}"

# Pick the first available m68k assembler.
AS=""
for candidate in m68k-elf-as m68k-linux-gnu-as m68k-unknown-elf-as; do
  if command -v "${candidate}" >/dev/null 2>&1; then
    AS="${candidate}"
    break
  fi
done
if [[ -z "${AS}" ]]; then
  echo "ERROR: no m68k assembler found on PATH." >&2
  echo "Install binutils-m68k-linux-gnu (or m68k-elf-binutils) and retry." >&2
  exit 1
fi
LD="${AS/-as/-ld}"
OBJCOPY="${AS/-as/-objcopy}"
OBJDUMP="${AS/-as/-objdump}"

cd "${HERE}"

"${AS}" -march=68000 -o boot_code.o boot_code.s
"${LD}" --oformat=elf32-m68k -Ttext=0 -o boot_rom.elf boot_code.o
"${OBJDUMP}" -d boot_rom.elf > boot_rom.lst
"${OBJCOPY}" -O binary boot_rom.elf boot_rom.bin

# Pad to exactly 64 KB
python3 - <<'PY'
import pathlib
p = pathlib.Path("boot_rom.bin")
data = p.read_bytes()
target = 64 * 1024
if len(data) < target:
    data = data + bytes(target - len(data))
elif len(data) > target:
    raise SystemExit(f"boot_rom.bin is {len(data)} bytes (max {target})")
p.write_bytes(data)
print(f"padded boot_rom.bin to {len(data)} bytes")

mem_lines = []
for i in range(0, len(data), 4):
    word = int.from_bytes(data[i:i+4], "big")
    mem_lines.append(f"{word:08x}")
out = pathlib.Path("../cpu/boot_rom.mem")
out.write_text("\n".join(mem_lines) + "\n", encoding="ascii")
print(f"wrote {out}  ({len(mem_lines)} words)")
PY

echo "OK -- boot_rom.mem regenerated from boot_code.s"
