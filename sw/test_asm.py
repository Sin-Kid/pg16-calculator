#!/usr/bin/env python3
"""Unit tests for the PG-16 assembler (python3 -m unittest sw/test_asm.py).

Expected words are hand-computed from the SPEC section 3 field layout:
  R: op[15:12]=0 rd[11:9] rs1[8:6] rs2[5:3] funct[2:0]
  I: op rd rs1 imm6      M: op rd imm9      J: op imm12
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asm  # noqa: E402
from iss import disasm  # noqa: E402


def words(src):
    return asm.assemble(src, "t.s").word_list()


def one(src):
    w = words(src)
    assert len(w) == 1, w
    return w[0]


class TestEncodings(unittest.TestCase):
    def test_rtype(self):
        # rd=1 -> 0x200, rs1=2 -> 0x080, rs2=3 -> 0x018
        cases = {"ADD": 0x0298, "SUB": 0x0299, "AND": 0x029A, "OR": 0x029B,
                 "XOR": 0x029C, "SLL": 0x029D, "SRL": 0x029E, "SLT": 0x029F}
        for m, exp in cases.items():
            self.assertEqual(one("%s r1, r2, r3" % m), exp, m)
        self.assertEqual(one("add r7, r7, r7"), 0x0FF8)
        self.assertEqual(one("ADD r0, r0, r0"), 0x0000)

    def test_addi(self):
        self.assertEqual(one("ADDI r1, r2, -1"), 0x12BF)
        self.assertEqual(one("ADDI r3, r4, 31"), 0x171F)
        self.assertEqual(one("ADDI r1, r1, -32"), 0x1260)
        self.assertEqual(one("ADDI r5, r0, 0"), 0x1A00)

    def test_load_store(self):
        self.assertEqual(one("LOAD r1, 5(r2)"), 0x2285)
        self.assertEqual(one("STORE r3, -1(r6)"), 0x37BF)
        self.assertEqual(one("LOAD r1, (r2)"), 0x2280)
        self.assertEqual(one("LOAD r1, r2, 5"), 0x2285)
        self.assertEqual(one(".equ X, 4\nSTORE r1, X+1(r0)"), 0x3205)
        self.assertEqual(one("LOAD r1, (2+3)(r2)"), 0x2285)

    def test_branches(self):
        # BEQ at 0 -> target 4: offset 4-(0+1)=3
        self.assertEqual(words("BEQ r1, r2, t\nNOP\nNOP\nNOP\nt: NOP")[0], 0x4283)
        # BNE at 2 -> target 0: offset 0-3 = -3 = 0x3D
        self.assertEqual(words("top: NOP\nNOP\nBNE r1, r0, top")[2], 0x523D)
        # branch to next instruction: offset 0
        self.assertEqual(words("BEQ r0, r0, n\nn: HALT")[0], 0x4000)
        # max ranges
        src = "BEQ r0, r0, f\n" + "NOP\n" * 31 + "f: HALT"
        self.assertEqual(words(src)[0], 0x401F)
        src = "b: " + "NOP\n" * 31 + "BNE r0, r0, b"
        self.assertEqual(words(src)[31], 0x5020)

    def test_jalr_movi_lui_lli(self):
        self.assertEqual(one("JALR r0, r7, 0"), 0x61C0)
        self.assertEqual(one("JALR r1, r2, 3"), 0x6283)
        self.assertEqual(one("JALR r1, r2"), 0x6280)
        self.assertEqual(one("MOVI r1, -256"), 0x7300)
        self.assertEqual(one("MOVI r1, 255"), 0x72FF)
        self.assertEqual(one("MOVI r7, -1"), 0x7FFF)
        self.assertEqual(one("MOVI r2, 'A'"), 0x7441)
        self.assertEqual(one("LUI r2, 0xAB"), 0x84AB)
        self.assertEqual(one("LLI r2, 0xCD"), 0x94CD)

    def test_jumps_halt(self):
        self.assertEqual(one("x: JMP x"), 0xAFFF)
        w = words("JAL f\n" + "NOP\n" * 9 + "f: HALT")
        self.assertEqual(w[0], 0xB009)
        w = words("b: NOP\nNOP\nJMP b")
        self.assertEqual(w[2], 0xAFFD)
        self.assertEqual(one("HALT"), 0xF000)

    def test_case_insensitive_and_aliases(self):
        self.assertEqual(one("aDd R1, r2, R3"), 0x0298)
        self.assertEqual(one("STORE lr, 0(sp)"), 0x3F80)


class TestPseudo(unittest.TestCase):
    def test_simple(self):
        self.assertEqual(one("NOP"), 0x0000)
        self.assertEqual(one("MOV r1, r2"), 0x0280)
        self.assertEqual(one("RET"), 0x61C0)
        self.assertEqual(one("INC r3"), 0x16C1)
        self.assertEqual(one("DEC r3"), 0x16FF)
        self.assertEqual(words("CALL f\nf: HALT")[0], 0xB000)
        self.assertEqual(words("CALL f\nf: HALT"), words("JAL f\nf: HALT"))

    def test_li(self):
        self.assertEqual(words("LI r1, 5"), [0x7205])
        self.assertEqual(words("LI r1, -1"), [0x73FF])
        self.assertEqual(words("LI r1, 0xFFFF"), [0x73FF])
        self.assertEqual(words("LI r1, 0xFF00"), [0x7300])     # = -256
        self.assertEqual(words("LI r1, 255"), [0x72FF])
        self.assertEqual(words("LI r1, -256"), [0x7300])
        self.assertEqual(words("LI r1, 256"), [0x8201, 0x9200])
        self.assertEqual(words("LI r1, 0x1234"), [0x8212, 0x9234])
        self.assertEqual(words("LI r1, 300"), [0x8201, 0x922C])
        self.assertEqual(words("LI r1, -257"), [0x82FE, 0x92FF])
        self.assertEqual(words("LI r1, 0x8000"), [0x8280, 0x9200])
        self.assertEqual(words("LI r1, -32768"), [0x8280, 0x9200])

    def test_li_forward_reference_uses_two_words(self):
        w = words("LI r1, later\nlater: HALT")
        self.assertEqual(w, [0x8200, 0x9202, 0xF000])
        w = words("LI r1, K\nHALT\n.equ K, 3")   # equ defined later
        self.assertEqual(w, [0x8200, 0x9203, 0xF000])
        # backward reference fits MOVI
        self.assertEqual(words("x: LI r1, x"), [0x7200])

    def test_li_affects_label_addresses(self):
        r = asm.assemble("LI r1, 0x1234\nLI r2, 1\nend: JMP end", "t.s")
        self.assertEqual(r.symbols["end"], 3)


class TestDirectivesAndSyntax(unittest.TestCase):
    def test_word_string_org(self):
        self.assertEqual(words(".word 1, 0xBEEF, -1, 'a'"), [1, 0xBEEF, 0xFFFF, 97])
        self.assertEqual(words('.string "Hi;\\n"'), [72, 105, 59, 10, 0])
        self.assertEqual(words("NOP\n.org 3\nHALT"), [0, 0, 0, 0xF000])
        self.assertEqual(words(".org 2\nx: .word x"), [0, 0, 2])

    def test_equ_and_expressions(self):
        self.assertEqual(one(".equ A, 3\n.equ B A*2+1\nMOVI r1, B<<1"), 0x720E)
        self.assertEqual(one("MOVI r1, (1|2) ^ 0x10 & 0xFF"), 0x7213)
        self.assertEqual(one("MOVI r1, -(3)"), 0x73FD)
        self.assertEqual(one("MOVI r1, 7/2"), 0x7203)

    def test_comments_and_labels(self):
        src = "start:  ; only a label\n  MOVI r1, ';' ; comment\nl1: l2: HALT\n"
        r = asm.assemble(src, "t.s")
        self.assertEqual(r.word_list(), [0x723B, 0xF000])
        self.assertEqual(r.symbols["start"], 0)
        self.assertEqual(r.symbols["l1"], 1)
        self.assertEqual(r.symbols["l2"], 1)

    def test_hex_output_and_listing(self):
        r = asm.assemble("MOVI r1, 1\nHALT", "t.s")
        self.assertEqual(r.hex_text(), "7201\nf000\n")
        self.assertEqual(len(r.hex_text(pad=8).split()), 8)
        lst = r.listing()
        self.assertIn("0000  7201", lst)
        self.assertIn("HALT", lst)

    def test_disasm_roundtrip(self):
        src = """
        ADD r1, r2, r3
        SLT r7, r0, r5
        ADDI r4, r5, -7
        LOAD r1, -3(r6)
        STORE r2, 12(r0)
        top: BEQ r1, r2, top
        BNE r3, r4, top
        JALR r7, r3, -2
        MOVI r6, -100
        LUI r1, 0xF0
        LLI r1, 0x12
        JMP top
        JAL top
        HALT
        """
        r = asm.assemble(src, "t.s")
        w = r.word_list()
        regen = "\n".join(disasm(x, pc) for pc, x in enumerate(w))
        self.assertEqual(asm.assemble(regen, "re.s").word_list(), w)


class TestErrors(unittest.TestCase):
    def assertAsmError(self, src, fragment, line=None):
        with self.assertRaises(asm.AsmErrors) as cm:
            asm.assemble(src, "bad.s")
        text = str(cm.exception)
        self.assertIn(fragment, text)
        if line is not None:
            self.assertIn("bad.s:%d:" % line, text)

    def test_immediate_ranges(self):
        self.assertAsmError("NOP\nADDI r1, r1, 32", "out of range -32..31", 2)
        self.assertAsmError("ADDI r1, r1, -33", "out of range")
        self.assertAsmError("LOAD r1, 32(r2)", "LOAD offset")
        self.assertAsmError("MOVI r1, 256", "out of range -256..255")
        self.assertAsmError("MOVI r1, -257", "MOVI immediate")
        self.assertAsmError("LUI r1, 256", "LUI immediate")
        self.assertAsmError("LI r1, 0x10000", "LI immediate")
        self.assertAsmError("JALR r1, r2, 40", "JALR immediate")
        self.assertAsmError(".word 0x10000", ".word value")

    def test_branch_range(self):
        src = "BEQ r0, r0, f\n" + "NOP\n" * 32 + "f: HALT"
        self.assertAsmError(src, "out of range: offset 32", 1)
        src = "b: " + "NOP\n" * 32 + "BNE r0, r0, b"
        self.assertAsmError(src, "offset -33", 33)
        src = "JMP f\n.org 2100\nf: HALT"
        with self.assertRaises(asm.AsmErrors) as cm:
            asm.assemble(src, "bad.s", imem_words=4096)
        self.assertIn("-2048..2047", str(cm.exception))

    def test_symbols(self):
        self.assertAsmError("JMP nowhere", "undefined symbol 'nowhere'", 1)
        self.assertAsmError("x: NOP\nx: NOP", "defined twice", 2)
        self.assertAsmError("r1: NOP", "register name")
        self.assertAsmError(".equ A, B\n.equ B, A\nNOP", "circular")

    def test_syntax(self):
        self.assertAsmError("ADD r1, r2, r8", "expected register")
        self.assertAsmError("ADD r1, r2", "expects 3 operands")
        self.assertAsmError("FOO r1", "unknown instruction 'FOO'")
        self.assertAsmError(".bogus 1", "unknown directive")
        self.assertAsmError("LOAD r1, 5", "memory operand")
        self.assertAsmError("MOVI r1, 3 +", "expression")
        self.assertAsmError("MOVI r1, r2", "register 'r2' used where a value")
        self.assertAsmError("HALT r1", "expects 0 operands")
        self.assertAsmError(".org 4\n.org 2", "backwards", 2)

    def test_multiple_errors_reported(self):
        with self.assertRaises(asm.AsmErrors) as cm:
            asm.assemble("ADDI r1, r1, 99\nNOP\nJMP nope", "bad.s")
        self.assertEqual(len(cm.exception.errors), 2)

    def test_imem_overflow(self):
        self.assertAsmError(".org 1024\nHALT", "does not fit in IMEM")
        self.assertEqual(len(asm.assemble(".org 1023\nHALT", "t.s").word_list()), 1024)


if __name__ == "__main__":
    unittest.main()
