#!/usr/bin/env python3
"""PG-16 instruction-set simulator -- the golden reference model.

Usage:
    python3 sw/iss.py prog.hex [--keys "12+5="] [--trace] [--dump-regs]
                               [--dump-mem 0x100:16] [--max-cycles N]

The program may also be given as a .s file; it is then assembled in-process.

Model (docs/SPEC.md)
--------------------
* Single-cycle core: one instruction per clock, so the cycle counter equals
  the number of instructions executed so far.  An instruction executing in
  cycle k (k = 0 for the first instruction after reset) that reads CYCLE_LO
  gets k & 0xFFFF; CYCLE_HI then returns (k >> 16) latched at that read.
* HALT counts as one executed instruction/cycle; afterwards the PC stays put.
* Reserved opcodes 0xC..0xE execute as NOP.  r0 always reads 0.
* IMEM fetch address is taken modulo the IMEM size (default 1024 words).
* Data space: DMEM 0x0000-0x03FF; TEXTBUF 0xF000-0xF13F (write-only by default:
  reads return 0 unless --textbuf-readable; writes keep bits [11:0]);
  MMIO 0xFF00-0xFF06; everything else reads 0 and ignores writes.
* Keypad: the --keys string is a queue.  KEY_STATUS.bit0 = 1 while a key is
  available; reading KEY_DATA returns its code and removes it; the next key
  becomes available --key-interval cycles later (default 0 = next cycle).
  Reading KEY_DATA with nothing pending returns the last code (latched).
  Key characters: 0-9, '+', '-', '*' or 'x', '/', '=', 'C' (clear); spaces ignored.
* UART: writing UART_TX in cycle k starts a byte if the transmitter is idle;
  UART_STATUS.bit0 then reads 1 for cycles k+1 .. k+--uart-cycles (default
  2340 = 10 bits x 234 clocks @ 27 MHz / 115200).  A write while busy is
  dropped (and counted as an overrun), as the hardware would.
* Run ends on HALT, on --max-cycles, or (default, disable with --no-idle-exit)
  when the program polls KEY_STATUS after the key queue is exhausted ("idle").
"""

import argparse
import os
import sys
from collections import deque

MASK = 0xFFFF
IMEM_WORDS = 1024
DMEM_WORDS = 1024
TB_BASE, TB_COLS, TB_ROWS = 0xF000, 16, 20
TB_SIZE = TB_COLS * TB_ROWS
KEY_STATUS, KEY_DATA, LEDS, CYCLE_LO, CYCLE_HI, UART_TX, UART_STATUS = range(0xFF00, 0xFF07)

R_NAMES = ["ADD", "SUB", "AND", "OR", "XOR", "SLL", "SRL", "SLT"]
KEYMAP = {str(d): d for d in range(10)}
KEYMAP.update({"+": 0xA, "-": 0xB, "*": 0xC, "x": 0xC, "X": 0xC, "/": 0xD,
               "=": 0xE, "C": 0xF, "c": 0xF})
COLOR_NAMES = ["white", "yellow", "cyan", "green", "red", "orange", "grey", "inverse"]
ANSI = ["97", "93", "96", "92", "91", "33", "90", "30;107"]


def sext(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v & (1 << (bits - 1)) else v


def disasm(w, pc=None):
    """Disassemble one 16-bit word.  With pc given, branch/jump targets are
    shown as absolute addresses (re-assemblable); otherwise as '.+off'."""
    w &= MASK
    op = w >> 12
    rd, rs1, rs2, funct = (w >> 9) & 7, (w >> 6) & 7, (w >> 3) & 7, w & 7

    def tgt(off):
        return "0x%04X" % ((pc + 1 + off) & MASK) if pc is not None else ".%+d" % off

    if op == 0:
        if w == 0:
            return "NOP"
        if funct == 0 and rs2 == 0 and rs1 != 0:
            return "MOV r%d, r%d" % (rd, rs1)
        return "%s r%d, r%d, r%d" % (R_NAMES[funct], rd, rs1, rs2)
    imm6 = sext(w, 6)
    if op == 1:
        if rd == rs1 and imm6 in (1, -1):
            return "%s r%d" % ("INC" if imm6 == 1 else "DEC", rd)
        return "ADDI r%d, r%d, %d" % (rd, rs1, imm6)
    if op == 2:
        return "LOAD r%d, %d(r%d)" % (rd, imm6, rs1)
    if op == 3:
        return "STORE r%d, %d(r%d)" % (rd, imm6, rs1)
    if op in (4, 5):
        return "%s r%d, r%d, %s" % ("BEQ" if op == 4 else "BNE", rd, rs1, tgt(imm6))
    if op == 6:
        if rd == 0 and rs1 == 7 and imm6 == 0:
            return "RET"
        return "JALR r%d, r%d, %d" % (rd, rs1, imm6)
    if op == 7:
        return "MOVI r%d, %d" % (rd, sext(w, 9))
    if op == 8:
        return "LUI r%d, 0x%02X" % (rd, w & 0xFF)
    if op == 9:
        return "LLI r%d, 0x%02X" % (rd, w & 0xFF)
    if op in (0xA, 0xB):
        return "%s %s" % ("JMP" if op == 0xA else "JAL", tgt(sext(w, 12)))
    if op == 0xF:
        return "HALT"
    return ".word 0x%04X ; reserved (NOP)" % w


def load_hex(path):
    """Read a $readmemh-style file (supports // comments and @addr)."""
    words, addr = {}, 0
    with open(path) as f:
        for lineno, line in enumerate(f, 1):
            line = line.split("//")[0].strip()
            for tok in line.split():
                if tok.startswith("@"):
                    addr = int(tok[1:], 16)
                    continue
                try:
                    words[addr] = int(tok, 16) & MASK
                except ValueError:
                    raise ValueError("%s:%d: bad hex word '%s'" % (path, lineno, tok))
                addr += 1
    n = (max(words) + 1) if words else 0
    return [words.get(a, 0) for a in range(n)]


def parse_keys(s):
    codes = []
    for ch in s:
        if ch.isspace():
            continue
        if ch not in KEYMAP:
            raise ValueError("unknown key character %r (use 0-9 + - * x / = C)" % ch)
        codes.append(KEYMAP[ch])
    return codes


class Simulator:
    def __init__(self, program, imem_size=IMEM_WORDS, keys="", key_interval=0,
                 uart_cycles=2340, idle_exit=True, textbuf_readable=False, trace=None):
        if len(program) > imem_size:
            raise ValueError("program (%d words) larger than IMEM (%d words)" % (len(program), imem_size))
        self.imem = list(program) + [0] * (imem_size - len(program))
        self.imem_size = imem_size
        self.regs = [0] * 8
        self.pc = 0
        self.cycle = 0
        self.halted = False
        self.dmem = [0] * DMEM_WORDS
        self.textbuf = [0] * TB_SIZE
        self.leds = 0
        self.uart = bytearray()
        self.uart_overruns = 0
        self.uart_cycles = uart_cycles
        self.uart_busy_until = 0          # busy while cycle < this
        self.cycle_hi_latch = 0
        self.keys = deque(parse_keys(keys) if isinstance(keys, str) else keys)
        self.key_interval = key_interval
        self.key_ready_at = 0
        self.last_key = 0
        self.idle_exit = idle_exit
        self.idle = False
        self.textbuf_readable = textbuf_readable
        self.trace = trace                # file-like or None
        self._mem_log = None

    # -- data bus --------------------------------------------------------
    def _key_available(self):
        return bool(self.keys) and self.cycle >= self.key_ready_at

    def read(self, addr):
        addr &= MASK
        if addr < DMEM_WORDS:
            return self.dmem[addr]
        if TB_BASE <= addr < TB_BASE + TB_SIZE:
            return self.textbuf[addr - TB_BASE] if self.textbuf_readable else 0
        if addr == KEY_STATUS:
            if self._key_available():
                return 1
            if not self.keys:
                self.idle = True
            return 0
        if addr == KEY_DATA:
            if self._key_available():
                self.last_key = self.keys.popleft()
                self.key_ready_at = self.cycle + 1 + self.key_interval
            return self.last_key & 0xF
        if addr == CYCLE_LO:
            self.cycle_hi_latch = (self.cycle >> 16) & MASK
            return self.cycle & MASK
        if addr == CYCLE_HI:
            return self.cycle_hi_latch
        if addr == UART_STATUS:
            return 1 if self.cycle < self.uart_busy_until else 0
        return 0

    def peek(self, addr):
        """Read without side effects (for dumps): DMEM, TEXTBUF, else 0."""
        addr &= MASK
        if addr < DMEM_WORDS:
            return self.dmem[addr]
        if TB_BASE <= addr < TB_BASE + TB_SIZE:
            return self.textbuf[addr - TB_BASE]
        return 0

    def write(self, addr, val):
        addr &= MASK
        val &= MASK
        if self._mem_log is not None:
            self._mem_log.append("[%04X]<=%04X" % (addr, val))
        if addr < DMEM_WORDS:
            self.dmem[addr] = val
        elif TB_BASE <= addr < TB_BASE + TB_SIZE:
            self.textbuf[addr - TB_BASE] = val & 0x0FFF
        elif addr == LEDS:
            self.leds = val & 0x3F
        elif addr == UART_TX:
            if self.cycle < self.uart_busy_until:
                self.uart_overruns += 1
                print("iss: warning: UART_TX written while busy at cycle %d (byte 0x%02X dropped)"
                      % (self.cycle, val & 0xFF), file=sys.stderr)
            else:
                self.uart.append(val & 0xFF)
                self.uart_busy_until = self.cycle + 1 + self.uart_cycles

    # -- execution -------------------------------------------------------
    def step(self):
        """Execute one instruction (no-op once halted)."""
        if self.halted:
            return
        pc = self.pc
        w = self.imem[pc % self.imem_size]
        r = self.regs
        op = w >> 12
        rd = (w >> 9) & 7
        rs1 = (w >> 6) & 7
        npc = (pc + 1) & MASK
        wb = None                         # (reg, value)
        if self.trace:
            old = list(r)
            self._mem_log = []
        if op == 0:
            a, b = r[rs1], r[(w >> 3) & 7]
            f = w & 7
            if f == 0: v = a + b
            elif f == 1: v = a - b
            elif f == 2: v = a & b
            elif f == 3: v = a | b
            elif f == 4: v = a ^ b
            elif f == 5: v = a << (b & 15)
            elif f == 6: v = a >> (b & 15)
            else: v = 1 if sext(a, 16) < sext(b, 16) else 0
            wb = (rd, v)
        elif op == 1:
            wb = (rd, r[rs1] + sext(w, 6))
        elif op == 2:
            wb = (rd, self.read(r[rs1] + sext(w, 6)))
        elif op == 3:
            self.write(r[rs1] + sext(w, 6), r[rd])
        elif op == 4:
            if r[rd] == r[rs1]:
                npc = (pc + 1 + sext(w, 6)) & MASK
        elif op == 5:
            if r[rd] != r[rs1]:
                npc = (pc + 1 + sext(w, 6)) & MASK
        elif op == 6:
            t = pc + 1
            npc = (r[rs1] + sext(w, 6)) & MASK
            wb = (rd, t)
        elif op == 7:
            wb = (rd, sext(w, 9))
        elif op == 8:
            wb = (rd, (w & 0xFF) << 8)
        elif op == 9:
            wb = (rd, (r[rd] & 0xFF00) | (w & 0xFF))
        elif op == 0xA:
            npc = (pc + 1 + sext(w, 12)) & MASK
        elif op == 0xB:
            wb = (7, pc + 1)
            npc = (pc + 1 + sext(w, 12)) & MASK
        elif op == 0xF:
            self.halted = True
            npc = pc
        # 0xC..0xE: reserved -> NOP
        if wb is not None and wb[0] != 0:
            r[wb[0]] = wb[1] & MASK
        if self.trace:
            ch = ["r%d:%04X->%04X" % (i, old[i], r[i]) for i in range(8) if old[i] != r[i]]
            ch += self._mem_log
            if npc != ((pc + 1) & MASK) and not self.halted:
                ch.append("pc->%04X" % npc)
            self.trace.write("%8d  %04X: %04X  %-28s %s\n" % (self.cycle, pc, w, disasm(w, pc), " ".join(ch)))
            self._mem_log = None
        self.pc = npc
        self.cycle += 1

    def run(self, max_cycles=10_000_000):
        """Run until HALT, idle (keys exhausted) or max_cycles. Returns reason."""
        limit = self.cycle + max_cycles
        step = self.step
        while self.cycle < limit:
            step()
            if self.halted:
                return "halt"
            if self.idle and self.idle_exit:
                return "idle"
        return "max_cycles"

    # -- inspection ------------------------------------------------------
    def screen_lines(self):
        out = []
        for row in range(TB_ROWS):
            s = ""
            for col in range(TB_COLS):
                c = self.textbuf[row * TB_COLS + col] & 0xFF
                s += chr(c) if 0x20 <= c <= 0x7E else " "
            out.append(s)
        return out

    def cell(self, row, col):
        """(char, colour index) of a text buffer cell."""
        v = self.textbuf[row * TB_COLS + col]
        return chr(v & 0xFF), (v >> 8) & 0x7

    def screen_text(self, ansi=False):
        lines = ["+" + "-" * TB_COLS + "+"]
        for row in range(TB_ROWS):
            if ansi:
                s = ""
                for col in range(TB_COLS):
                    ch, colr = self.cell(row, col)
                    ch = ch if 0x20 <= ord(ch) <= 0x7E else " "
                    s += "\x1b[%sm%s\x1b[0m" % (ANSI[colr], ch)
            else:
                s = self.screen_lines()[row]
            lines.append("|" + s + "|  %2d" % row)
        lines.append("+" + "-" * TB_COLS + "+")
        return "\n".join(lines)

    def regs_text(self):
        return "  ".join("r%d=%04X" % (i, v) for i, v in enumerate(self.regs)) + "  pc=%04X" % self.pc


def main(argv=None):
    ap = argparse.ArgumentParser(description="PG-16 instruction-set simulator")
    ap.add_argument("program", help=".hex file (or .s source, assembled on the fly)")
    ap.add_argument("--keys", default="", help='keypad input, e.g. "12+5=" (C = clear, * or x = multiply)')
    ap.add_argument("--key-interval", type=int, default=0, help="cycles between key availability")
    ap.add_argument("--max-cycles", type=int, default=10_000_000)
    ap.add_argument("--uart-cycles", type=int, default=2340, help="UART busy time per byte in cycles")
    ap.add_argument("--no-idle-exit", action="store_true", help="do not stop when keys are exhausted")
    ap.add_argument("--textbuf-readable", action="store_true", help="TEXTBUF reads return stored value")
    ap.add_argument("--imem-size", type=int, default=IMEM_WORDS)
    ap.add_argument("--trace", action="store_true", help="per-instruction trace to stdout")
    ap.add_argument("--trace-file", help="write trace to this file instead")
    ap.add_argument("--dump-regs", action="store_true")
    ap.add_argument("--dump-mem", action="append", default=[], metavar="ADDR[:COUNT]",
                    help="dump data memory words (e.g. 0x100:16)")
    ap.add_argument("--no-screen", action="store_true", help="do not print the text buffer")
    ap.add_argument("--ansi", action="store_true", help="colour the screen dump with ANSI codes")
    args = ap.parse_args(argv)

    if args.program.endswith((".s", ".asm")):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import asm
        try:
            prog = asm.assemble_file(args.program, args.imem_size).word_list()
        except asm.AsmErrors as e:
            print(e, file=sys.stderr)
            return 1
    else:
        prog = load_hex(args.program)

    tf = None
    if args.trace_file:
        tf = open(args.trace_file, "w")
    elif args.trace:
        tf = sys.stdout
    sim = Simulator(prog, imem_size=args.imem_size, keys=args.keys, key_interval=args.key_interval,
                    uart_cycles=args.uart_cycles, idle_exit=not args.no_idle_exit,
                    textbuf_readable=args.textbuf_readable, trace=tf)
    reason = sim.run(args.max_cycles)
    if tf and tf is not sys.stdout:
        tf.close()

    if not args.no_screen:
        print(sim.screen_text(ansi=args.ansi))
    if sim.uart:
        print("UART (%d bytes):" % len(sim.uart))
        sys.stdout.write(sim.uart.decode("latin-1").replace("\r\n", "\n"))
        if not sim.uart.endswith(b"\n"):
            print()
        print("UART raw: %r" % bytes(sim.uart))
    print("LEDS: 0b{:06b}".format(sim.leds))
    for spec in args.dump_mem:
        a, _, n = spec.partition(":")
        a, n = int(a, 0), int(n, 0) if n else 1
        for i in range(0, n, 8):
            vals = [sim.peek(a + j) for j in range(i, min(n, i + 8))]
            print("MEM[%04X]: %s" % (a + i, " ".join("%04X" % v for v in vals)))
    if args.dump_regs:
        print(sim.regs_text())
    stop = {"halt": "HALT", "idle": "idle (key queue exhausted)", "max_cycles": "max cycles reached"}[reason]
    print("Stopped: %s after %d cycles (pc=%04X)" % (stop, sim.cycle, sim.pc))
    if sim.uart_overruns:
        print("UART overruns: %d" % sim.uart_overruns)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except BrokenPipeError:          # e.g. piped into head
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        sys.exit(1)
