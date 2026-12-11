; fib.s -- store Fibonacci numbers F(0)..F(24) into DMEM[0x100..0x118], then HALT.
; F(24) = 46368 = 0xB520 still fits in 16 bits (unsigned).
; Run:  python3 sw/asm.py sw/programs/fib.s -o fib.hex
;       python3 sw/iss.py fib.hex --dump-mem 0x100:25 --dump-regs --no-screen

.equ BASE,  0x100
.equ COUNT, 25

        .org 0
start:  LI    r1, BASE          ; r1 = write pointer
        LI    r4, BASE + COUNT  ; r4 = end pointer
        MOVI  r2, 0             ; r2 = F(n)
        MOVI  r3, 1             ; r3 = F(n+1)
loop:   STORE r2, 0(r1)
        ADD   r5, r2, r3        ; F(n+2)
        MOV   r2, r3
        MOV   r3, r5
        INC   r1
        BNE   r1, r4, loop
        HALT
