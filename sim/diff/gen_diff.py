#!/usr/bin/env python3
"""Random differential test: RTL cpu_core vs sw/iss.py on random programs.
Each program: init r1..r7 with random 16-bit values, then N random instructions
(all ALU ops, ADDI, LOAD/STORE in DMEM 0..63, forward BEQ/BNE, JAL+JALR call/return,
MOVI/LUI/LLI), then store r1..r7 to DMEM 25..31 and HALT. Compare DMEM[0..63]."""
import os, random, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "sw"))
import asm, iss

R = ["ADD", "SUB", "AND", "OR", "XOR", "SLL", "SRL", "SLT"]
def reg(): return "r%d" % random.randint(0, 7)
def wreg(): return "r%d" % random.randint(1, 5)        # keep r6,r7 for addressing/link

def program(seed, n=60):
    random.seed(seed)
    L = []
    for r in range(1, 8):
        L.append(f"LI r{r}, {random.randint(0, 0xFFFF)}")
    lab = 0
    i = 0
    while i < n:
        k = random.random()
        if k < 0.35:
            L.append(f"{random.choice(R)} {wreg()}, {reg()}, {reg()}")
        elif k < 0.45:
            L.append(f"ADDI {wreg()}, {reg()}, {random.randint(-32, 31)}")
        elif k < 0.52:
            L.append(f"MOVI {wreg()}, {random.randint(-256, 255)}")
        elif k < 0.57:
            L.append(f"{random.choice(['LUI', 'LLI'])} {wreg()}, {random.randint(0, 255)}")
        elif k < 0.67:                       # STORE to 0..31 via r0, or via masked r6
            L.append(f"STORE {reg()}, {random.randint(0, 31)}(r0)")
        elif k < 0.77:
            L.append(f"LOAD {wreg()}, {random.randint(0, 31)}(r0)")
        elif k < 0.80:                       # base+offset addressing: r6 = 32 + small
            L.append(f"MOVI r6, {random.randint(32, 50)}")
            L.append(f"STORE {reg()}, {random.randint(-8, 5)}(r6)")
            L.append(f"LOAD {wreg()}, {random.randint(-8, 5)}(r6)")
        elif k < 0.92:                       # forward branch over 1..3 instrs
            skip = random.randint(1, 3); lab += 1
            L.append(f"{random.choice(['BEQ', 'BNE'])} {reg()}, {reg()}, L{lab}")
            for _ in range(skip):
                L.append(f"{random.choice(R)} {wreg()}, {reg()}, {reg()}")
            L.append(f"L{lab}:")
        else:                                # call / return
            lab += 1
            L.append(f"JAL F{lab}")
            L.append(f"JMP E{lab}")
            L.append(f"F{lab}: ADDI {wreg()}, {reg()}, {random.randint(-32, 31)}")
            L.append("RET")
            L.append(f"E{lab}:")
        i += 1
    for r in range(1, 8):
        L.append(f"STORE r{r}, {24 + r}(r0)")   # r1..r7 -> DMEM 25..31
    L.append("HALT")
    return "\n".join(L) + "\n"

def run(seed):
    src = os.path.join(HERE, "prog.s"); hexf = os.path.join(HERE, "prog.hex")
    open(src, "w").write(program(seed))
    subprocess.run([sys.executable, os.path.join(ROOT, "sw", "asm.py"), src, "-o", hexf, "--pad", "1024"],
                   check=True, capture_output=True)
    sim = iss.Simulator(iss.load_hex(hexf)); sim.run(max_cycles=20000)
    ref = ["%04x" % sim.dmem[i] for i in range(64)]
    subprocess.run(["vvp", "-n", os.path.join(HERE, "..", "diff.vvp")], cwd=os.path.join(HERE, ".."),
                   check=True, capture_output=True)
    got = open(os.path.join(HERE, "rtl.txt")).read().split()
    halted = got[-1]; got = got[:64]
    bad = [i for i in range(64) if got[i] != ref[i]]
    return bad, halted, ref, got

if __name__ == "__main__":
    N = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    fails = 0
    for s in range(N):
        bad, halted, ref, got = run(s)
        if bad or halted != "halted=1":
            fails += 1
            print(f"seed {s}: MISMATCH at {bad[:6]} ({halted}) ref={[ref[i] for i in bad[:6]]} rtl={[got[i] for i in bad[:6]]}")
            if fails >= 5: break
    print(f"{N if fails < 5 else s+1} programs, {fails} mismatches")
