#!/usr/bin/env python3
"""End-to-end tests of the calculator firmware (calc.s) on the ISS.

Run:  python3 -m unittest sw/test_calc.py    (or python3 sw/test_calc.py)
"""
import os
import random
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import asm  # noqa: E402
from iss import Simulator  # noqa: E402

WHITE, YELLOW, CYAN, GREEN, RED, INVERSE = 0, 1, 2, 3, 4, 7
PROGRAM = None


def program():
    global PROGRAM
    if PROGRAM is None:
        res = asm.assemble_file(os.path.join(HERE, "calc.s"))
        PROGRAM = res.word_list()
    return PROGRAM


def calc(keys, **kw):
    sim = Simulator(program(), keys=keys, **kw)
    reason = sim.run(20_000_000)
    assert reason == "idle", "calculator did not return to the key poll loop (%s)" % reason
    return sim


def field(sim, row, col=0, width=16):
    return sim.screen_lines()[row][col:col + width].rstrip()


def ref(a, op, b):
    """Python reference: signed 16-bit result or None for ERR."""
    if op == "+": r = a + b
    elif op == "-": r = a - b
    elif op == "*": r = a * b
    else:
        if b == 0:
            return None
        r = abs(a) // abs(b)
        r = r if (a < 0) == (b < 0) else -r
    return r if -32768 <= r <= 32767 else None


class TestCalcBasics(unittest.TestCase):
    def assertResult(self, keys, shown, uart_line):
        sim = calc(keys)
        self.assertEqual(field(sim, 6), "= " + shown)
        self.assertEqual(field(sim, 10), uart_line)
        self.assertEqual(bytes(sim.uart), (uart_line + "\r\n").encode())
        return sim

    def test_boot_screen(self):
        sim = calc("")
        self.assertEqual(field(sim, 0), "   PG-16 CALC")
        self.assertEqual(sim.cell(0, 3), ("P", YELLOW))
        self.assertEqual(field(sim, 2), "A: 0")
        self.assertEqual(field(sim, 3), "B:")
        self.assertEqual(field(sim, 4), "OP: + - * /")
        self.assertEqual(field(sim, 6), "=")
        self.assertEqual(field(sim, 9), "HISTORY")
        self.assertEqual(sim.cell(9, 0), ("H", CYAN))
        self.assertEqual(field(sim, 19), "OK    CYC:0")
        self.assertEqual(sim.cell(19, 0), ("O", GREEN))
        self.assertEqual(sim.leds & 1, 1)            # waiting for key
        self.assertEqual(sim.uart, b"")

    def test_add(self):
        sim = self.assertResult("12+5=", "17", "12+5=17")
        self.assertEqual(field(sim, 2), "A: 12")
        self.assertEqual(field(sim, 3), "B: 5")
        self.assertEqual(sim.cell(6, 2), ("1", GREEN))
        self.assertEqual(sim.cell(6, 3), ("7", GREEN))
        self.assertEqual(sim.cell(4, 4), ("+", INVERSE))
        self.assertEqual(sim.cell(4, 6), ("-", WHITE))
        status = field(sim, 19)
        self.assertTrue(status.startswith("OK    CYC:"), status)
        self.assertGreater(int(status.split(":")[1]), 0)
        self.assertEqual(sim.leds, 0b000101)         # waiting, state 2

    def test_sub_negative(self):
        self.assertResult("7-20=", "-13", "7-20=-13")

    def test_mul(self):
        sim = self.assertResult("125*17=", "2125", "125*17=2125")
        self.assertEqual(sim.cell(4, 8), ("*", INVERSE))

    def test_div(self):
        sim = self.assertResult("999/7=", "142", "999/7=142")
        self.assertEqual(sim.cell(4, 10), ("/", INVERSE))

    def test_div_by_zero(self):
        sim = self.assertResult("5/0=", "ERR", "5/0=ERR")
        self.assertEqual(sim.cell(6, 2), ("E", RED))
        self.assertEqual(field(sim, 19, 0, 3), "ERR")
        self.assertEqual(sim.cell(19, 0), ("E", RED))
        self.assertEqual(sim.leds, 0b001101)         # waiting, state 2, error

    def test_mul_overflow(self):
        sim = self.assertResult("300*300=", "ERR", "300*300=ERR")
        self.assertEqual(sim.cell(6, 2), ("E", RED))

    def test_operator_highlight_while_entering(self):
        sim = calc("12-")
        self.assertEqual(sim.cell(4, 6), ("-", INVERSE))
        self.assertEqual(sim.cell(4, 4), ("+", WHITE))
        self.assertEqual(field(sim, 3), "B:")
        self.assertEqual(sim.leds, 0b000011)         # waiting, state 1
        sim = calc("12-+")                            # operator replaced
        self.assertEqual(sim.cell(4, 4), ("+", INVERSE))
        self.assertEqual(sim.cell(4, 6), ("-", WHITE))

    def test_clear(self):
        sim = calc("12+5=C")
        self.assertEqual(field(sim, 2), "A: 0")
        self.assertEqual(field(sim, 3), "B:")
        self.assertEqual(field(sim, 6), "=")
        self.assertEqual(field(sim, 4), "OP: + - * /")
        self.assertTrue(all(sim.cell(4, c)[1] == WHITE for c in (4, 6, 8, 10)))
        self.assertEqual(field(sim, 10), "12+5=17")   # history survives
        sim = calc("5/0=C")
        self.assertEqual(field(sim, 19, 0, 3), "OK")
        sim = calc("12+5C7+1=")                       # clear mid-entry
        self.assertEqual(field(sim, 6), "= 8")

    def test_new_number_after_result(self):
        sim = calc("12+5=3*3=")
        self.assertEqual(field(sim, 6), "= 9")
        self.assertEqual(field(sim, 10), "3*3=9")
        self.assertEqual(field(sim, 11), "12+5=17")

    def test_chain_after_equals(self):
        sim = calc("12+5=*2=")
        self.assertEqual(field(sim, 2), "A: 17")
        self.assertEqual(field(sim, 6), "= 34")
        self.assertEqual(bytes(sim.uart), b"12+5=17\r\n17*2=34\r\n")
        sim = calc("7-20=*3=")
        self.assertEqual(field(sim, 6), "= -39")
        self.assertEqual(field(sim, 10), "-13*3=-39")

    def test_chain_without_equals(self):
        sim = calc("2+3*4=")                          # evaluates left to right
        self.assertEqual(field(sim, 6), "= 20")
        self.assertEqual(bytes(sim.uart), b"2+3=5\r\n5*4=20\r\n")
        sim = calc("2+3*")                            # intermediate shown as A
        self.assertEqual(field(sim, 2), "A: 5")
        self.assertEqual(field(sim, 6), "=")
        self.assertEqual(sim.cell(4, 8), ("*", INVERSE))

    def test_error_then_operator_ignored_then_digit_restarts(self):
        sim = calc("5/0=+")
        self.assertEqual(field(sim, 6), "= ERR")
        sim = calc("5/0=+4+4=")
        self.assertEqual(field(sim, 6), "= 8")
        self.assertEqual(field(sim, 19, 0, 3), "OK")

    def test_equals_ignored_when_incomplete(self):
        self.assertEqual(calc("12=").uart, b"")
        self.assertEqual(calc("12+=").uart, b"")
        self.assertEqual(field(calc("12+=3="), 6), "= 15")

    def test_four_digit_limit_and_leading_zeros(self):
        sim = calc("123456+1=")
        self.assertEqual(field(sim, 6), "= 1235")
        sim = calc("00009999+0001=")
        self.assertEqual(field(sim, 10), "9999+1=10000")

    def test_signed_limits(self):
        self.assertEqual(field(calc("8192*4="), 6), "= ERR")          # +32768
        sim = calc("0-8192=*4=")
        self.assertEqual(field(sim, 6), "= -32768")
        self.assertEqual(field(calc("0-8192=*4=/1="), 6), "= -32768")
        self.assertEqual(field(calc("0-8192=*4=-1="), 6), "= ERR")    # sub overflow
        self.assertEqual(field(calc("9999*3=+9999="), 6), "= ERR")    # add overflow
        self.assertEqual(field(calc("9999*3=+2770="), 6), "= 32767")
        self.assertEqual(field(calc("0-7=/2="), 6), "= -3")            # truncation
        self.assertEqual(field(calc("0-9999=-9999="), 6), "= -19998")
        sim = calc("0-9999=-9999=")
        # 17-character line: full text on UART, history truncated to 16 columns
        self.assertIn(b"-9999-9999=-19998\r\n", bytes(sim.uart))
        self.assertEqual(field(sim, 10), "-9999-9999=-1999")

    def test_history_keeps_last_four(self):
        sim = calc("1+1=2+2=3+3=4+4=5+5=")
        self.assertEqual([field(sim, r) for r in range(10, 14)],
                         ["5+5=10", "4+4=8", "3+3=6", "2+2=4"])
        self.assertEqual(sim.uart.count(b"\r\n"), 5)

    def test_random_against_reference(self):
        rng = random.Random(1234)
        keys, expect = [], []
        for _ in range(25):
            a, b = rng.randint(0, 9999), rng.randint(0, 9999)
            if rng.random() < 0.3:
                b = rng.randint(0, 20)
            op = rng.choice("+-*/")
            r = ref(a, op, b)
            keys.append("%d%s%d=" % (a, op, b))
            expect.append("%d%s%d=%s" % (a, op, b, "ERR" if r is None else r))
        sim = calc("".join(keys))
        got = bytes(sim.uart).decode().split("\r\n")[:-1]
        self.assertEqual(got, expect)
        self.assertEqual(sim.uart_overruns, 0)

    def test_fits_imem(self):
        self.assertLessEqual(len(program()), 1024)


if __name__ == "__main__":
    unittest.main()
