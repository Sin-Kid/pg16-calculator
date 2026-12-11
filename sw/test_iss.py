#!/usr/bin/env python3
"""Unit tests for the PG-16 ISS semantics (python3 -m unittest sw/test_iss.py)."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asm  # noqa: E402
from iss import Simulator, disasm  # noqa: E402


def run(src, **kw):
    sim = Simulator(asm.assemble(src, "t.s").word_list(), **kw)
    reason = sim.run(100000)
    return sim, reason


class TestISS(unittest.TestCase):
    def test_alu(self):
        sim, reason = run("""
            LI r1, 0x8001
            MOVI r2, 1
            ADD r3, r1, r1      ; wraps -> 0x0002
            SUB r4, r0, r2      ; 0xFFFF
            SLT r5, r1, r2      ; signed: 0x8001 < 1 -> 1
            MOVI r6, 17         ; shift amount uses rs2[3:0] = 1
            SLL r7, r2, r6      ; 2
            HALT""")
        self.assertEqual(reason, "halt")
        self.assertEqual(sim.regs[1:8], [0x8001, 1, 2, 0xFFFF, 1, 17, 2])

    def test_logic_shift(self):
        sim, _ = run("""
            LI r1, 0xF0F0
            LI r2, 0x0FF0
            AND r3, r1, r2
            OR  r4, r1, r2
            XOR r5, r1, r2
            MOVI r7, 4
            SRL r6, r1, r7      ; logical
            HALT""")
        self.assertEqual(sim.regs[3:7], [0x00F0, 0xFFF0, 0xFF00, 0x0F0F])

    def test_r0_hardwired_and_lli(self):
        sim, _ = run("MOVI r0, 5\nADDI r0, r0, 3\nLUI r1, 0x12\nLLI r1, 0x34\nMOVI r2, -1\nLLI r2, 0\nHALT")
        self.assertEqual(sim.regs[0], 0)
        self.assertEqual(sim.regs[1], 0x1234)
        self.assertEqual(sim.regs[2], 0xFF00)

    def test_branch_jal_jalr(self):
        sim, _ = run("""
            MOVI r1, 3
        lp: DEC r1
            BNE r1, r0, lp
            CALL fn           ; at address 3 -> r7 = 4
            MOVI r3, 9
            HALT
        fn: MOVI r2, 7
            RET""")
        self.assertEqual(sim.regs[1:4], [0, 7, 9])
        self.assertEqual(sim.regs[7], 4)
        # JALR with rd == rs1: target uses old rs1, rd gets PC+1
        sim, _ = run("MOVI r1, 3\nJALR r1, r1, 1\nHALT\nHALT\nHALT")
        self.assertEqual(sim.pc, 4)
        self.assertEqual(sim.regs[1], 2)

    def test_halt_and_cycles(self):
        sim, reason = run("NOP\nNOP\nHALT\nMOVI r1, 1")
        self.assertEqual((reason, sim.cycle, sim.pc), ("halt", 3, 2))
        sim.step()
        self.assertEqual(sim.cycle, 3)

    def test_reserved_is_nop(self):
        sim, _ = run(".word 0xC123, 0xD000, 0xEFFF\nHALT")
        self.assertEqual(sim.regs, [0] * 8)
        self.assertEqual(sim.pc, 3)
        self.assertIn("reserved", disasm(0xC123))

    def test_memory_map(self):
        sim, _ = run("""
            MOVI r1, 0x55
            STORE r1, 0x10(r0)
            LOAD r2, 0x10(r0)
            LI r3, 0x0400       ; beyond DMEM: write ignored, read 0
            STORE r1, 0(r3)
            LOAD r4, 0(r3)
            LUI r5, 0xF0
            LI r6, 0x1F41       ; colour 0xF (bits above 11 dropped), 'A'
            STORE r6, 1(r5)
            LOAD r7, 1(r5)      ; text buffer reads 0 by default
            HALT""")
        self.assertEqual(sim.dmem[0x10], 0x55)
        self.assertEqual(sim.regs[2], 0x55)
        self.assertEqual(sim.regs[4], 0)
        self.assertEqual(sim.textbuf[1], 0xF41)
        self.assertEqual(sim.regs[7], 0)
        self.assertEqual(sim.screen_lines()[0][1], "A")

    def test_mmio_cycles_keys_leds(self):
        sim, _ = run("""
            MOVI r5, -256
            NOP
            LOAD r1, 3(r5)      ; executes in cycle 2
            LOAD r2, 4(r5)
            LOAD r3, 0(r5)      ; key waiting
            LOAD r4, 1(r5)      ; code, clears status
            LOAD r6, 0(r5)
            MOVI r7, 0x7F
            STORE r7, 2(r5)
            HALT""", keys="7", idle_exit=False)
        self.assertEqual(sim.regs[1:5], [2, 0, 1, 7])
        self.assertEqual(sim.regs[6], 0)
        self.assertEqual(sim.leds, 0x3F)

    def test_idle_exit(self):
        sim, reason = run("MOVI r5, -256\nlp: LOAD r1, 0(r5)\nBEQ r1, r0, lp\nLOAD r2, 1(r5)\nJMP lp",
                          keys="5")
        self.assertEqual(reason, "idle")
        self.assertEqual(sim.regs[2], 5)

    def test_uart_busy(self):
        sim, _ = run("""
            MOVI r5, -256
            MOVI r1, 'H'
            STORE r1, 5(r5)     ; cycle 2
            LOAD r2, 6(r5)      ; cycle 3: busy
            MOVI r1, 'i'
        w:  LOAD r3, 6(r5)
            BNE r3, r0, w
            STORE r1, 5(r5)
            HALT""", uart_cycles=10)
        self.assertEqual(bytes(sim.uart), b"Hi")
        self.assertEqual(sim.regs[2], 1)
        self.assertEqual(sim.uart_overruns, 0)

    def test_fib_demo(self):
        here = os.path.dirname(os.path.abspath(__file__))
        prog = asm.assemble_file(os.path.join(here, "programs", "fib.s")).word_list()
        sim = Simulator(prog)
        self.assertEqual(sim.run(10000), "halt")
        exp, a, b = [], 0, 1
        for _ in range(25):
            exp.append(a)
            a, b = b, (a + b) & 0xFFFF
        self.assertEqual(sim.dmem[0x100:0x119], exp)


if __name__ == "__main__":
    unittest.main()
