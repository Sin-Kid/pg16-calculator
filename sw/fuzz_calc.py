#!/usr/bin/env python3
"""Fuzz the calculator firmware (via iss.py) against an independent model of its rules."""
import random, sys
import iss

def ref(a, op, b):
    if op == "+": r = a + b
    elif op == "-": r = a - b
    elif op == "*": r = a * b
    else:
        if b == 0: return None
        r = abs(a) // abs(b); r = r if (a < 0) == (b < 0) else -r
    return r if -32768 <= r <= 32767 else None

def model(keys):
    A, op, B, after_eq, err, out = 0, None, None, False, False, []
    def emit(a, o, b, r): out.append(f"{a}{o}{b}={'ERR' if r is None else r}")
    for k in keys:
        if k.isdigit():
            d = int(k)
            if after_eq or err:
                A, op, B, after_eq, err = d, None, None, False, False
            elif op is None:
                if A < 1000: A = A * 10 + d
            else:
                B = d if B is None else (B * 10 + d if B < 1000 else B)
        elif k in "+-*/":
            if err: continue
            if op is not None and B is not None:
                r = ref(A, op, B); emit(A, op, B, r)
                if r is None: err = True; op = None; B = None; continue
                A, B = r, None
            op, after_eq = k, False
        elif k == "=":
            if err or op is None or B is None: continue
            r = ref(A, op, B); emit(A, op, B, r)
            if r is None: err = True
            else: A = r
            op, B, after_eq = None, None, True
        elif k == "C":
            A, op, B, after_eq, err = 0, None, None, False, False
    return "".join(l + "\r\n" for l in out).encode()

def firmware(keys):
    sim = iss.Simulator(iss.load_hex("calc.hex"), keys=keys)
    sim.run(max_cycles=50_000_000)
    return bytes(sim.uart)

def rand_keys(rng):
    toks = []
    for _ in range(rng.randint(1, 8)):
        n = rng.choice([rng.randint(0, 9), rng.randint(0, 99), rng.randint(0, 9999), rng.randint(0, 99999)])
        s = str(n)
        if rng.random() < 0.1: s = "0" * rng.randint(1, 3) + s
        toks.append(s)
        toks.append(rng.choice(["+", "-", "*", "/", "=", "=", "C", "++", "=+", "/0="]))
    return "".join(toks)

if __name__ == "__main__":
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 7)
    N = int(sys.argv[1]) if len(sys.argv) > 1 else 300
    bad = 0
    for i in range(N):
        k = rand_keys(rng); exp = model(k); got = firmware(k)
        if exp != got:
            bad += 1
            print(f"MISMATCH keys={k!r}\n  model   ={exp!r}\n  firmware={got!r}")
            if bad >= 6: break
    print(f"{i+1} sequences, {bad} mismatches")
