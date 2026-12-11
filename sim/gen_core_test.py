#!/usr/bin/env python3
"""
gen_core_test.py -- build the self-checking test program for tb_cpu_core.sv

Outputs (written next to this script):
  core_test.hex      program image for the testbench IMEM ($readmemh), one
                     16-bit word per line, each with a // comment showing the
                     address, the encoded word and the assembly source.
  core_expected.hex  list of expected DMEM contents, one 32-bit word per line
                     = {addr[15:0], value[15:0]}, padded with FFFFFFFF to 256 entries.
  core_meta.hex      misc expected values for the testbench:
                       [0] instructions retired (incl. HALT)
                       [1] LOADs executed     (cycles with dmem_re = 1)
                       [2] STOREs executed    (cycles with dmem_we = 1)
                       [3] PC of the HALT instruction
                       [4..10] final values of r1..r7
                       [11] program length in words

The encoder here is a tiny stand-alone one (independent of the sw/ assembler)
so the core can be verified on its own.  Every result written to DMEM has a
HAND-WRITTEN expected value; the script additionally runs a small
instruction-set simulator over the program and aborts if the ISS disagrees
with any hand-written expectation (catches mistakes in this file).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

# --------------------------------------------------------------------------
# Encoder
# --------------------------------------------------------------------------
OPC = dict(ADDI=1, LOAD=2, STORE=3, BEQ=4, BNE=5, JALR=6, MOVI=7,
           LUI=8, LLI=9, JMP=10, JAL=11, HALT=15)
FUNCT = dict(ADD=0, SUB=1, AND=2, OR=3, XOR=4, SLL=5, SRL=6, SLT=7)


def chk_signed(v, bits, what):
    lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    if not lo <= v <= hi:
        raise ValueError(f"{what}: {v} out of range {lo}..{hi}")
    return v & ((1 << bits) - 1)


class Prog:
    def __init__(self):
        self.items = []     # (kind, payload, srctext)
        self.labels = {}
        self.expect = []    # (addr, value-or-callable, description)
        self.pc = 0
        self.res_ptr = None  # current DMEM result address tracked at build time

    # ---- builder primitives ----
    def label(self, name):
        assert name not in self.labels, name
        self.labels[name] = self.pc

    def _emit(self, fn, src):
        self.items.append((self.pc, fn, src))
        self.pc += 1

    def raw(self, word, src):
        self._emit(lambda L, w=word: w, src)

    def R(self, m, rd, rs1, rs2):
        self._emit(lambda L: (0 << 12) | (rd << 9) | (rs1 << 6) | (rs2 << 3) | FUNCT[m],
                   f"{m} r{rd}, r{rs1}, r{rs2}")

    def I(self, m, rd, rs1, imm):
        src = {"LOAD": f"LOAD r{rd}, {imm}(r{rs1})",
               "STORE": f"STORE r{rd}, {imm}(r{rs1})"}.get(m, f"{m} r{rd}, r{rs1}, {imm}")
        self._emit(lambda L: (OPC[m] << 12) | (rd << 9) | (rs1 << 6) | chk_signed(imm, 6, src), src)

    def BR(self, m, rd, rs1, label):
        here = self.pc
        src = f"{m} r{rd}, r{rs1}, {label}"
        self._emit(lambda L: (OPC[m] << 12) | (rd << 9) | (rs1 << 6) |
                   chk_signed(L[label] - (here + 1), 6, src), src)

    def MOVI(self, rd, imm):
        src = f"MOVI r{rd}, {imm}"
        self._emit(lambda L: (OPC["MOVI"] << 12) | (rd << 9) | chk_signed(imm, 9, src), src)

    def MOVI_L(self, rd, label, add=0):
        """MOVI rd, address-of-label (+add)."""
        src = f"MOVI r{rd}, {label}{'+%d' % add if add else ''}"
        self._emit(lambda L: (OPC["MOVI"] << 12) | (rd << 9) |
                   chk_signed(L[label] + add, 9, src), src)

    def LUI(self, rd, imm8):
        self._emit(lambda L: (OPC["LUI"] << 12) | (rd << 9) | (imm8 & 0xFF), f"LUI r{rd}, 0x{imm8:02X}")

    def LLI(self, rd, imm8):
        self._emit(lambda L: (OPC["LLI"] << 12) | (rd << 9) | (imm8 & 0xFF), f"LLI r{rd}, 0x{imm8:02X}")

    def J(self, m, label):
        here = self.pc
        src = f"{m} {label}"
        self._emit(lambda L: (OPC[m] << 12) | chk_signed(L[label] - (here + 1), 12, src), src)

    def HALT(self):
        self.raw(0xF000, "HALT")

    # ---- result-store helper: STORE rX,0(r6) ; ADDI r6,r6,1 ----
    def ST(self, reg, expected, desc):
        self.I("STORE", reg, 6, 0)
        self.I("ADDI", 6, 6, 1)
        self.expect.append((self.res_ptr, expected, desc))
        self.res_ptr += 1

    def EXPECT_MEM(self, addr, expected, desc):
        self.expect.append((addr, expected, desc))

    def assemble(self):
        words = []
        for pc, fn, src in self.items:
            w = fn(self.labels) & 0xFFFF
            words.append((pc, w, src))
        exp = []
        for addr, v, d in self.expect:
            v = v(self.labels) if callable(v) else v
            exp.append((addr, v & 0xFFFF, d))
        return words, exp


# --------------------------------------------------------------------------
# Reference ISS (written straight from SPEC section 4)
# --------------------------------------------------------------------------
def sext(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v & (1 << (bits - 1)) else v


def iss(imem, max_steps=100000):
    R = [0] * 8
    M = {}
    pc = 0
    retired = loads = stores = 0
    for _ in range(max_steps):
        ins = imem[pc] if pc < len(imem) else 0
        op, rd, rs1, rs2, f = ins >> 12, (ins >> 9) & 7, (ins >> 6) & 7, (ins >> 3) & 7, ins & 7
        i6, i9, i12 = sext(ins, 6), sext(ins, 9), sext(ins, 12)
        npc = (pc + 1) & 0xFFFF
        wr = None
        retired += 1
        if op == 0:
            a, b = R[rs1], R[rs2]
            wr = (rd, [a + b, a - b, a & b, a | b, a ^ b, a << (b & 15), a >> (b & 15),
                       1 if sext(a, 16) < sext(b, 16) else 0][f])
        elif op == 1:
            wr = (rd, R[rs1] + i6)
        elif op == 2:
            loads += 1
            wr = (rd, M.get((R[rs1] + i6) & 0xFFFF, 0))
        elif op == 3:
            stores += 1
            M[(R[rs1] + i6) & 0xFFFF] = R[rd]
        elif op == 4:
            if R[rd] == R[rs1]:
                npc = (pc + 1 + i6) & 0xFFFF
        elif op == 5:
            if R[rd] != R[rs1]:
                npc = (pc + 1 + i6) & 0xFFFF
        elif op == 6:
            wr = (rd, pc + 1)
            npc = (R[rs1] + i6) & 0xFFFF
        elif op == 7:
            wr = (rd, i9)
        elif op == 8:
            wr = (rd, (ins & 0xFF) << 8)
        elif op == 9:
            wr = (rd, (R[rd] & 0xFF00) | (ins & 0xFF))
        elif op == 10:
            npc = (pc + 1 + i12) & 0xFFFF
        elif op == 11:
            wr = (7, pc + 1)
            npc = (pc + 1 + i12) & 0xFFFF
        elif op == 15:
            return dict(R=R, M=M, retired=retired, loads=loads, stores=stores, halt_pc=pc)
        # 12..14 reserved: NOP
        if wr and wr[0] != 0:
            R[wr[0]] = wr[1] & 0xFFFF
        pc = npc
    raise RuntimeError("ISS: program did not HALT")


# --------------------------------------------------------------------------
# The test program
# --------------------------------------------------------------------------
def build():
    p = Prog()
    RES = 0x0100            # results area base
    p.res_ptr = RES

    # Jump over the subroutines placed at the start so that JAL sub1 is a
    # BACKWARD call (negative imm12) and JMP main is a forward jump.
    p.J("JMP", "main")

    # sub1: called with JAL, returns with RET (JALR r0, r7, 0)
    p.label("sub1")
    p.MOVI(1, 0x55)
    p.I("JALR", 0, 7, 0)

    p.label("main")
    p.LUI(6, RES >> 8)                       # r6 = result pointer 0x0100

    # ---- MOVI range ----
    p.MOVI(1, -256); p.ST(1, 0xFF00, "MOVI -256")
    p.MOVI(1, 255);  p.ST(1, 0x00FF, "MOVI 255")
    p.MOVI(1, -1);   p.ST(1, 0xFFFF, "MOVI -1")

    # ---- r0 write-ignore ----
    p.MOVI(0, 123)
    p.I("ADDI", 0, 0, 5)
    p.LUI(0, 0xAB)
    p.R("ADD", 2, 0, 0); p.ST(2, 0x0000, "r0 after MOVI/ADDI/LUI writes (via ADD r2,r0,r0)")
    p.ST(0, 0x0000, "r0 stored directly")

    # ---- LUI + LLI build 0xBEEF ----
    p.LUI(3, 0xBE); p.ST(3, 0xBE00, "LUI r3,0xBE")
    p.LLI(3, 0xEF); p.ST(3, 0xBEEF, "LUI+LLI = 0xBEEF")
    p.LLI(3, 0x12); p.ST(3, 0xBE12, "LLI keeps rd[15:8]")

    # ---- ADD / SUB, incl. negatives and wrap ----
    p.MOVI(1, 100); p.MOVI(2, -3)
    p.R("ADD", 3, 1, 2); p.ST(3, 97, "ADD 100+(-3)")
    p.R("SUB", 3, 1, 2); p.ST(3, 103, "SUB 100-(-3)")
    p.R("SUB", 3, 2, 1); p.ST(3, 0xFF99, "SUB -3-100 = -103")
    p.LUI(4, 0x7F); p.LLI(4, 0xFF)
    p.I("ADDI", 4, 4, 1); p.ST(4, 0x8000, "ADDI 0x7FFF+1 wraps to 0x8000")
    p.R("ADD", 4, 4, 4); p.ST(4, 0x0000, "ADD 0x8000+0x8000 wraps to 0")

    # ---- AND / OR / XOR ----
    p.LUI(1, 0xF0); p.LLI(1, 0x0F)           # 0xF00F
    p.LUI(2, 0xFF)                           # 0xFF00
    p.R("AND", 3, 1, 2); p.ST(3, 0xF000, "AND")
    p.R("OR", 3, 1, 2);  p.ST(3, 0xFF0F, "OR")
    p.R("XOR", 3, 1, 2); p.ST(3, 0x0F0F, "XOR")

    # ---- ADDI negative / positive extremes ----
    p.MOVI(1, 10)
    p.I("ADDI", 3, 1, -32); p.ST(3, 0xFFEA, "ADDI 10+(-32) = -22")
    p.I("ADDI", 3, 1, 31);  p.ST(3, 41, "ADDI 10+31")
    p.I("ADDI", 3, 0, -1);  p.ST(3, 0xFFFF, "ADDI r0+(-1)")

    # ---- SLL / SRL by 0, 4, 15 and amount taken from rs2[3:0] ----
    p.LUI(1, 0x80); p.LLI(1, 0x01)           # 0x8001
    p.MOVI(2, 0)
    p.R("SLL", 3, 1, 2); p.ST(3, 0x8001, "SLL by 0")
    p.R("SRL", 3, 1, 2); p.ST(3, 0x8001, "SRL by 0")
    p.MOVI(2, 15)
    p.R("SLL", 3, 1, 2); p.ST(3, 0x8000, "SLL by 15")
    p.R("SRL", 3, 1, 2); p.ST(3, 0x0001, "SRL by 15 (logical)")
    p.MOVI(2, 4)
    p.R("SLL", 3, 1, 2); p.ST(3, 0x0010, "SLL by 4")
    p.R("SRL", 3, 1, 2); p.ST(3, 0x0800, "SRL by 4")
    p.MOVI(2, 19)                            # 19 & 15 = 3
    p.R("SLL", 3, 1, 2); p.ST(3, 0x0008, "SLL uses rs2[3:0] (19 -> 3)")

    # ---- SLT signed ----
    p.MOVI(1, -1); p.MOVI(2, 1)
    p.R("SLT", 3, 1, 2); p.ST(3, 1, "SLT -1 < 1")
    p.R("SLT", 3, 2, 1); p.ST(3, 0, "SLT 1 < -1")
    p.R("SLT", 3, 1, 1); p.ST(3, 0, "SLT -1 < -1")
    p.LUI(4, 0x80)                           # -32768
    p.LUI(5, 0x7F); p.LLI(5, 0xFF)           # +32767
    p.R("SLT", 3, 4, 5); p.ST(3, 1, "SLT -32768 < 32767")
    p.R("SLT", 3, 5, 4); p.ST(3, 0, "SLT 32767 < -32768")

    # ---- reserved opcodes are NOPs (rd field = r1, must not change r1) ----
    p.MOVI(1, 9)
    p.raw(0xC240, "reserved op 1100 (NOP)")
    p.raw(0xD27F, "reserved op 1101 (NOP)")
    p.raw(0xEFFF, "reserved op 1110 (NOP)")
    p.ST(1, 9, "reserved opcodes do not modify r1")

    # ---- BEQ / BNE forward, taken and not taken ----
    # r5 accumulates a trace; wrong paths add bits that make the result wrong.
    p.MOVI(5, 0)
    p.MOVI(1, 7); p.MOVI(2, 7); p.MOVI(3, 8)
    p.BR("BEQ", 1, 2, "beq_fwd_ok")          # taken forward
    p.I("ADDI", 5, 5, 31)                    # skipped
    p.I("ADDI", 5, 5, 31)                    # skipped
    p.label("beq_fwd_ok")
    p.BR("BEQ", 1, 3, "bad_branch")          # not taken
    p.I("ADDI", 5, 5, 4)                     # r5 = 4
    p.BR("BNE", 1, 3, "bne_fwd_ok")          # taken forward
    p.I("ADDI", 5, 5, 16)                    # skipped
    p.label("bne_fwd_ok")
    p.BR("BNE", 1, 2, "bad_branch")          # not taken
    p.I("ADDI", 5, 5, 8)                     # r5 = 12
    p.BR("BEQ", 0, 0, "fwd_done")            # BEQ r0,r0 = always taken
    p.label("bad_branch")
    p.LUI(5, 0xDE)                           # only reached on a branch bug
    p.label("fwd_done")
    p.ST(5, 12, "forward BEQ/BNE taken + not taken trace")

    # ---- BNE backward (loop): sum 5+4+3+2+1 ----
    p.MOVI(1, 5); p.MOVI(2, 0)
    p.label("loop1")
    p.R("ADD", 2, 2, 1)
    p.I("ADDI", 1, 1, -1)
    p.BR("BNE", 1, 0, "loop1")               # backward taken 4x, then not taken
    p.ST(2, 15, "BNE backward loop sum")
    p.ST(1, 0, "BNE loop counter end")

    # ---- BEQ backward: loop while (r3 < 3) == 1 ----
    p.MOVI(3, 0); p.MOVI(1, 1); p.MOVI(2, 3)
    p.label("loop2")
    p.I("ADDI", 3, 3, 1)
    p.R("SLT", 4, 3, 2)
    p.BR("BEQ", 4, 1, "loop2")               # backward taken 2x, then not taken
    p.ST(3, 3, "BEQ backward loop count")

    # ---- JMP forward then backward ----
    p.MOVI(5, 0)
    p.J("JMP", "jfwd")                       # forward
    p.label("jback")
    p.I("ADDI", 5, 5, 2)
    p.J("JMP", "jdone")                      # forward
    p.label("jfwd")
    p.I("ADDI", 5, 5, 1)
    p.J("JMP", "jback")                      # backward
    p.label("jdone")
    p.ST(5, 3, "JMP forward/backward path")

    # ---- JAL (backward) + RET via JALR ----
    p.MOVI(1, 0)
    p.label("jal_site")
    p.J("JAL", "sub1")
    p.ST(1, 0x55, "JAL sub1 executed body")
    p.ST(7, lambda L: L["jal_site"] + 1, "JAL link r7 = PC+1")

    # ---- JALR with rd != r7 and non-zero offset (forward) ----
    p.MOVI(4, 0)
    p.MOVI_L(2, "sub2", -3)                  # r2 = sub2 - 3
    p.label("jalr_site")
    p.I("JALR", 3, 2, 3)                     # PC = r2+3 = sub2, r3 = PC+1
    p.ST(4, 0x66, "JALR rd=r3 imm=+3 executed sub2")
    p.ST(3, lambda L: L["jalr_site"] + 1, "JALR link r3 = PC+1")

    # ---- JALR with rd == rs1 (target must use OLD rs1) and negative imm ----
    p.MOVI(4, 0)
    p.MOVI_L(2, "sub3", 5)                   # r2 = sub3 + 5
    p.label("jalr2_site")
    p.I("JALR", 2, 2, -5)                    # PC = sub3, r2 = PC+1
    p.ST(4, 0x77, "JALR rd==rs1 imm=-5 executed sub3")
    p.ST(2, lambda L: L["jalr2_site"] + 1, "JALR rd==rs1 link = PC+1")

    # ---- LOAD / STORE with positive and negative offsets ----
    p.MOVI(2, 0x50)
    p.LUI(1, 0x12); p.LLI(1, 0x34)
    p.I("STORE", 1, 2, 5)                    # [0x55] = 0x1234
    p.I("LOAD", 3, 2, 5)
    p.ST(3, 0x1234, "LOAD back [0x55]")
    p.I("STORE", 3, 2, -1)                   # [0x4F] = 0x1234
    p.I("LOAD", 4, 2, -1)
    p.I("ADDI", 4, 4, 1)
    p.ST(4, 0x1235, "LOAD [0x4F] (+1)")
    p.I("LOAD", 0, 2, 5)                     # load into r0 -> ignored
    p.ST(0, 0, "LOAD into r0 ignored")
    p.I("STORE", 0, 2, 31)                   # [0x6F] = r0 = 0 (overwrite marker)
    p.I("LOAD", 5, 2, 31)
    p.ST(5, 0, "STORE r0 / LOAD max +31 offset")
    p.I("LOAD", 5, 6, -1)                    # reload the previous result slot
    p.I("ADDI", 5, 5, -7)
    p.ST(5, 0xFFF9, "LOAD -1(r6) of previous result, -7")
    p.EXPECT_MEM(0x55, 0x1234, "DMEM[0x55] after STORE 5(r2)")
    p.EXPECT_MEM(0x4F, 0x1234, "DMEM[0x4F] after STORE -1(r2)")

    # final marker then HALT; the instruction after HALT must never execute
    p.MOVI(1, 0x0AA); p.ST(1, 0x00AA, "end marker")
    p.label("halt_site")
    p.HALT()
    p.MOVI(1, -2)                            # must NOT execute
    p.I("STORE", 1, 0, 0)                    # must NOT execute ([0] stays 0)
    p.EXPECT_MEM(0x0000, 0x0000, "nothing executed after HALT")

    # subroutines placed after the main code (forward JALR targets)
    p.label("sub2")
    p.MOVI(4, 0x66)
    p.I("JALR", 0, 3, 0)
    p.label("sub3")
    p.MOVI(4, 0x77)
    p.I("JALR", 0, 2, 0)
    return p


def main():
    p = build()
    words, exp = p.assemble()
    imem = [w for _, w, _ in words]

    # ---- cross-check hand-written expectations with the ISS ----
    r = iss(imem)
    errors = 0
    for addr, v, d in exp:
        got = r["M"].get(addr, 0)
        if got != v:
            print(f"ISS mismatch @0x{addr:04X} ({d}): expected 0x{v:04X}, ISS 0x{got:04X}")
            errors += 1
    if errors:
        sys.exit(f"{errors} expectation(s) disagree with ISS -- fix gen_core_test.py")

    with open(os.path.join(HERE, "core_test.hex"), "w") as f:
        f.write("// core_test.hex -- generated by gen_core_test.py, do not edit\n")
        f.write("// addr : word : assembly\n")
        rev = {}
        for k, v in p.labels.items():
            rev.setdefault(v, []).append(k)
        for pc, w, src in words:
            lab = (" " + ", ".join(rev[pc]) + ":") if pc in rev else ""
            f.write(f"{w:04X}  // {pc:04X}:{lab} {src}\n")

    with open(os.path.join(HERE, "core_expected.hex"), "w") as f:
        f.write("// {addr, value} expected DMEM words -- generated, do not edit\n")
        for addr, v, d in exp:
            f.write(f"{addr:04X}{v:04X}  // [{addr:04X}] = {v:04X}  {d}\n")
        # pad to the testbench array size (256) so $readmemh fills it exactly
        assert len(exp) < 256
        for _ in range(256 - len(exp)):
            f.write("FFFFFFFF  // end / unused\n")

    meta = [r["retired"], r["loads"], r["stores"], r["halt_pc"]] + r["R"][1:8] + [len(words)]
    names = ["retired", "loads", "stores", "halt_pc"] + [f"r{i}" for i in range(1, 8)] + ["program length"]
    with open(os.path.join(HERE, "core_meta.hex"), "w") as f:
        f.write("// misc expected values -- generated, do not edit\n")
        for n, v in zip(names, meta):
            f.write(f"{v & 0xFFFF:04X}  // {n}\n")

    print(f"gen_core_test: {len(words)} instructions, {len(exp)} DMEM checks, "
          f"{r['retired']} instructions retired (ISS cross-check OK)")


if __name__ == "__main__":
    main()
