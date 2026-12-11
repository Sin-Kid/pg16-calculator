; =============================================================================
; calc.s -- PG-16 handheld calculator firmware
;
; Keys: 0-9 digits, + - x / operators, = evaluate, C clear (SPEC section 7).
; Numbers are typed as unsigned decimals (max 4 digits, 0..9999).  Results are
; signed 16-bit; overflow or divide-by-zero shows ERR (red).  Pressing an
; operator after '=' (or after a complete "A op B") chains: the result becomes A.
;
; Screen (16x20):
;   row 0   PG-16 CALC        (yellow)
;   row 2   A: <value>
;   row 3   B: <value>
;   row 4   OP: + - * /       (selected operator in inverse colour 7)
;   row 6   = <result>        (green, or ERR in red)
;   row 9   HISTORY           (cyan)
;   row 10-13  last 4 calculations, newest first
;   row 19  OK/ERR  CYC: <cycles of last calculation>
; Each finished calculation is also sent over the UART as e.g. "12+5=17\r\n".
; LEDS: bit0 = waiting for a key, bits[2:1] = state, bit3 = error.
;
; ----------------------------------------------------------------------------
; CALLING CONVENTION
;   r0      zero
;   r1-r3   arguments; r1 = return value (r2 = error flag for the math routines)
;   r1-r5   caller-saved (any subroutine may clobber them unless its header
;           says otherwise)
;   r6      stack pointer, full-descending into DMEM: initialised to 0x0400,
;           first push lands at 0x03FF.
;             push rX:  ADDI r6, r6, -1   /  STORE rX, 0(r6)
;             pop  rX:  LOAD rX, 0(r6)    /  ADDI r6, r6, 1
;   r7      link register (JAL/CALL writes it, RET = JALR r0, r7, 0).
;           A routine that calls another routine (or uses r7 as a scratch
;           register) must push r7 on entry and pop it before RET.
; All long-lived state is kept in DMEM variables (below), not in registers.
;
; NOTE: This is a Harvard machine; LOAD cannot read IMEM, so all strings are
; built with MOVI + STORE (or the putc helper) rather than .string.
; =============================================================================

; ---- MMIO (offsets from base register loaded with MOVI rX, -256 = 0xFF00) ---
.equ IO_KEY_STATUS, 0
.equ IO_KEY_DATA,   1
.equ IO_LEDS,       2
.equ IO_CYCLE_LO,   3
.equ IO_CYCLE_HI,   4
.equ IO_UART_TX,    5
.equ IO_UART_STAT,  6

.equ TB,        0xF000          ; text buffer base, addr = TB + row*16 + col
.equ STACK_TOP, 0x0400

; ---- colours, pre-shifted into bits [11:8] ----
.equ C_WHITE,  0x000
.equ C_YELLOW, 0x100
.equ C_CYAN,   0x200
.equ C_GREEN,  0x300
.equ C_RED,    0x400
.equ C_INV,    0x700

; ---- key codes ----
.equ K_ADD, 0xA
.equ K_SUB, 0xB
.equ K_MUL, 0xC
.equ K_DIV, 0xD
.equ K_EQ,  0xE
.equ K_CLR, 0xF

; ---- DMEM variables (addresses 0..31 are reachable as imm6(r0)) ----
.equ V_A,     0                 ; operand A (V_B must be V_A+1)
.equ V_B,     1                 ; operand B
.equ V_OP,    2                 ; operator key code (0 = none)
.equ V_STATE, 3                 ; 0 = entering A, 1 = entering B, 2 = result shown
.equ V_HASB,  4                 ; 1 once a digit of B was typed
.equ V_NDIG,  5                 ; digits typed in the current number
.equ V_RES,   6                 ; last result
.equ V_ERR,   7                 ; 1 = last calculation failed
.equ V_CYC,   8                 ; cycles taken by the last calculation
.equ OPTAB,   16                ; OPTAB+0..3 = '+','-','*','/' (indexed by code-10)
.equ NUMBUF,  0x20              ; 8 words: number formatting scratch
.equ LINE,    0x30              ; 24 words: "A op B = R" line
.equ HIST,    0x50              ; 4 entries x HLEN words (newest first)
.equ HLEN,    17
.equ VARS_END, HIST + 4*HLEN

; =============================================================================
        .org 0
reset:
        LI    r6, STACK_TOP
        MOVI  r1, 0                 ; zero all variables / buffers
        LI    r2, VARS_END
rs_clr: STORE r0, 0(r1)
        INC   r1
        BNE   r1, r2, rs_clr
        MOVI  r1, '+'               ; operator character table
        STORE r1, OPTAB+0(r0)
        MOVI  r1, '-'
        STORE r1, OPTAB+1(r0)
        MOVI  r1, '*'
        STORE r1, OPTAB+2(r0)
        MOVI  r1, '/'
        STORE r1, OPTAB+3(r0)
        CALL  clear_screen
        CALL  draw_static
        CALL  redraw

; ---- main loop: poll the keypad ---------------------------------------------
main_loop:
        LOAD  r1, V_STATE(r0)       ; LEDS = err<<3 | state<<1 | 1
        ADD   r1, r1, r1
        LOAD  r2, V_ERR(r0)
        ADD   r2, r2, r2
        ADD   r2, r2, r2
        ADD   r2, r2, r2
        OR    r1, r1, r2
        INC   r1                    ; bit0 = waiting for key
        MOVI  r5, -256              ; r5 = 0xFF00 MMIO base
        STORE r1, IO_LEDS(r5)
        MOVI  r3, 1
poll:   LOAD  r2, IO_KEY_STATUS(r5)
        AND   r2, r2, r3
        BEQ   r2, r0, poll
        LOAD  r4, IO_KEY_DATA(r5)
        DEC   r1                    ; clear "waiting" LED while busy
        STORE r1, IO_LEDS(r5)
        MOVI  r3, 15
        AND   r4, r4, r3            ; r4 = key code
        MOVI  r3, 10
        SLT   r2, r4, r3
        BEQ   r2, r0, mk_nd
        MOV   r1, r4                ; digit
        CALL  do_digit
        JMP   mk_done
mk_nd:  MOVI  r3, K_EQ
        BNE   r4, r3, mk_ne
        LOAD  r1, V_STATE(r0)       ; '=' only valid as "A op B ="
        MOVI  r3, 1
        BNE   r1, r3, mk_done
        LOAD  r1, V_HASB(r0)
        BEQ   r1, r0, mk_done
        CALL  do_equals
        JMP   mk_done
mk_ne:  MOVI  r3, K_CLR
        BNE   r4, r3, mk_op
        CALL  clear_entry
        JMP   mk_done
mk_op:  MOV   r1, r4                ; operator 0xA..0xD
        CALL  do_op
mk_done:
        CALL  redraw
        JMP   main_loop

; =============================================================================
; clear_entry: reset A, B, OP, STATE, HASB, NDIG, RES, ERR.  Leaf.
; =============================================================================
clear_entry:
        STORE r0, V_A(r0)
        STORE r0, V_B(r0)
        STORE r0, V_OP(r0)
        STORE r0, V_STATE(r0)
        STORE r0, V_HASB(r0)
        STORE r0, V_NDIG(r0)
        STORE r0, V_RES(r0)
        STORE r0, V_ERR(r0)
        RET

; =============================================================================
; do_digit(r1 = digit 0..9): append a digit to the number being entered.
; =============================================================================
do_digit:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        LOAD  r2, V_STATE(r0)
        MOVI  r3, 2
        BNE   r2, r3, dd_1
        ADDI  r6, r6, -1            ; result shown: start a new calculation
        STORE r1, 0(r6)
        CALL  clear_entry
        LOAD  r1, 0(r6)
        ADDI  r6, r6, 1
        MOVI  r2, 0
dd_1:   LOAD  r3, V_A(r2)           ; r2 = 0 (A) or 1 (B): cur = MEM[r2]
        LOAD  r4, V_NDIG(r0)
        BNE   r3, r0, dd_2
        MOVI  r4, 0                 ; leading zeros do not count
dd_2:   MOVI  r5, 4
        BEQ   r4, r5, dd_done       ; already 4 digits: ignore
        INC   r4
        STORE r4, V_NDIG(r0)
        ADD   r3, r3, r3            ; cur = cur*10 + digit
        ADD   r5, r3, r3
        ADD   r5, r5, r5
        ADD   r3, r3, r5
        ADD   r3, r3, r1
        STORE r3, V_A(r2)
        BEQ   r2, r0, dd_done
        MOVI  r5, 1
        STORE r5, V_HASB(r0)
dd_done:
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; do_op(r1 = operator key code 0xA..0xD)
; =============================================================================
do_op:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        LOAD  r2, V_STATE(r0)
        BEQ   r2, r0, op_set        ; entering A: select operator
        MOVI  r3, 1
        BNE   r2, r3, op_chain      ; result shown: chain
        LOAD  r3, V_HASB(r0)
        BEQ   r3, r0, op_set1       ; no B yet: just replace operator
        ADDI  r6, r6, -1            ; "A op B op2": evaluate first, then chain
        STORE r1, 0(r6)
        CALL  do_equals
        LOAD  r1, 0(r6)
        ADDI  r6, r6, 1
op_chain:
        LOAD  r3, V_ERR(r0)
        BNE   r3, r0, op_done       ; after an error operators are ignored
        LOAD  r3, V_RES(r0)
        STORE r3, V_A(r0)           ; result becomes A
op_set: STORE r0, V_B(r0)
        STORE r0, V_HASB(r0)
        STORE r0, V_NDIG(r0)
        MOVI  r3, 1
        STORE r3, V_STATE(r0)
op_set1:
        STORE r1, V_OP(r0)
op_done:
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; do_equals: RES/ERR = A op B, measure cycles, log to UART and history.
; =============================================================================
do_equals:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        MOVI  r5, -256
        LOAD  r1, IO_CYCLE_LO(r5)   ; start time
        STORE r1, V_CYC(r0)
        LOAD  r1, V_A(r0)
        LOAD  r2, V_B(r0)
        LOAD  r3, V_OP(r0)
        MOVI  r4, K_ADD
        BNE   r3, r4, eq_1
        CALL  add16
        JMP   eq_done
eq_1:   MOVI  r4, K_SUB
        BNE   r3, r4, eq_2
        CALL  sub16
        JMP   eq_done
eq_2:   MOVI  r4, K_MUL
        BNE   r3, r4, eq_3
        CALL  mul16
        JMP   eq_done
eq_3:   CALL  div16
eq_done:
        MOVI  r5, -256
        LOAD  r3, IO_CYCLE_LO(r5)   ; end time
        LOAD  r4, V_CYC(r0)
        SUB   r3, r3, r4
        STORE r3, V_CYC(r0)
        STORE r1, V_RES(r0)
        STORE r2, V_ERR(r0)
        MOVI  r3, 2
        STORE r3, V_STATE(r0)
        CALL  build_line
        MOVI  r1, LINE
        CALL  uart_puts
        CALL  push_history
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; Arithmetic.  In: r1 = a, r2 = b (signed).  Out: r1 = result, r2 = 1 on
; error (overflow / divide by zero; r1 = 0 then), else 0.
; =============================================================================
; add16 / sub16: leaf.  Signed overflow when operands have the same sign
; (add) / different signs (sub) and the result's sign differs from a.
add16:  ADD   r3, r1, r2
        XOR   r4, r1, r3
        XOR   r5, r2, r3
        AND   r4, r4, r5
        SLT   r2, r4, r0
        MOV   r1, r3
        RET

sub16:  SUB   r3, r1, r2
        XOR   r4, r1, r2
        XOR   r5, r1, r3
        AND   r4, r4, r5
        SLT   r2, r4, r0
        MOV   r1, r3
        RET

; mul16: shift-and-add, 16 iterations, on magnitudes.  32-bit product kept in
; hi:lo = r3:r2 (multiplier is shifted out of lo while product bits shift in).
; Since |a| <= 0x8000 the invariant hi < |a| holds, so hi + |a| never carries.
mul16:  ADDI  r6, r6, -1
        STORE r7, 0(r6)
        XOR   r3, r1, r2            ; result sign
        SLT   r3, r3, r0
        ADDI  r6, r6, -1
        STORE r3, 0(r6)
        SLT   r3, r1, r0            ; r1 = |a|
        BEQ   r3, r0, m_a
        SUB   r1, r0, r1
m_a:    SLT   r3, r2, r0            ; r2 = |b|
        BEQ   r3, r0, m_b
        SUB   r2, r0, r2
m_b:    MOVI  r3, 0                 ; hi
        MOVI  r4, 16                ; bit counter
        MOVI  r5, 1
m_lp:   AND   r7, r2, r5
        BEQ   r7, r0, m_noadd
        ADD   r3, r3, r1            ; hi += |a|
m_noadd:
        AND   r7, r3, r5            ; shift hi:lo right by one
        SRL   r3, r3, r5
        SRL   r2, r2, r5
        BEQ   r7, r0, m_nob
        LI    r7, 0x8000
        OR    r2, r2, r7
m_nob:  DEC   r4
        BNE   r4, r0, m_lp
        LOAD  r4, 0(r6)             ; r4 = sign
        ADDI  r6, r6, 1
        BNE   r3, r0, m_ovf         ; hi != 0 -> overflow
        SLT   r5, r2, r0
        BEQ   r5, r0, m_ok          ; lo < 0x8000 always fits
        BEQ   r4, r0, m_ovf         ; positive result >= 32768
        LI    r5, 0x8000
        BNE   r2, r5, m_ovf         ; only -32768 fits
m_ok:   MOV   r1, r2
        BEQ   r4, r0, m_pos
        SUB   r1, r0, r1
m_pos:  MOVI  r2, 0
        JMP   m_ret
m_ovf:  MOVI  r1, 0
        MOVI  r2, 1
m_ret:  LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; div16: restoring long division on magnitudes, quotient truncated toward
; zero (C semantics).  Unsigned compare rem < b done as
; (rem ^ 0x8000) <s (b ^ 0x8000); r2 holds b ^ 0x8000, and
; (rem ^ 0x8000) - (b ^ 0x8000) = rem - b.
div16:  ADDI  r6, r6, -1
        STORE r7, 0(r6)
        BNE   r2, r0, d_nz
        MOVI  r1, 0                 ; divide by zero
        MOVI  r2, 1
        JMP   d_ret
d_nz:   XOR   r3, r1, r2            ; result sign
        SLT   r3, r3, r0
        ADDI  r6, r6, -1
        STORE r3, 0(r6)
        SLT   r3, r1, r0
        BEQ   r3, r0, d_a
        SUB   r1, r0, r1
d_a:    SLT   r3, r2, r0
        BEQ   r3, r0, d_b
        SUB   r2, r0, r2
d_b:    MOVI  r3, 0                 ; remainder
        MOVI  r4, 16
        LI    r7, 0x8000
        XOR   r2, r2, r7
d_lp:   SLT   r5, r1, r0            ; r5 = msb of dividend
        ADD   r1, r1, r1            ; dividend/quotient <<= 1
        ADD   r3, r3, r3            ; rem = rem<<1 | msb
        OR    r3, r3, r5
        XOR   r5, r3, r7
        SLT   r5, r5, r2            ; rem < b ?
        BNE   r5, r0, d_ns
        XOR   r3, r3, r7
        SUB   r3, r3, r2            ; rem -= b
        INC   r1                    ; quotient bit = 1
d_ns:   DEC   r4
        BNE   r4, r0, d_lp
        LOAD  r4, 0(r6)             ; sign
        ADDI  r6, r6, 1
        SLT   r5, r1, r0            ; q = 0x8000 ?
        BEQ   r5, r0, d_ok
        BEQ   r4, r0, d_ovf         ; +32768 does not fit (-32768 / -1)
d_ok:   BEQ   r4, r0, d_pos
        SUB   r1, r0, r1
d_pos:  MOVI  r2, 0
        JMP   d_ret
d_ovf:  MOVI  r1, 0
        MOVI  r2, 1
d_ret:  LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; fmt_num(r1 = signed value, r2 = DMEM dest): write decimal text + NUL.
; Returns r1 = address of the terminating NUL.
; =============================================================================
fmt_num:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        SLT   r3, r1, r0
        BEQ   r3, r0, f_pos
        MOVI  r3, '-'
        STORE r3, 0(r2)
        INC   r2
        SUB   r1, r0, r1            ; magnitude (-32768 -> 0x8000 unsigned)
f_pos:  MOVI  r4, 0                 ; "digit emitted" flag
        LI    r3, 10000
        CALL  emit_digit
        LI    r3, 1000
        CALL  emit_digit
        MOVI  r3, 100
        CALL  emit_digit
        MOVI  r3, 10
        CALL  emit_digit
        MOVI  r4, 1                 ; always print the units digit
        MOVI  r3, 1
        CALL  emit_digit
        STORE r0, 0(r2)
        MOV   r1, r2
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; emit_digit (internal helper of fmt_num, non-standard registers):
; r1 = unsigned value, r3 = power of ten, r2 = dest ptr, r4 = emitted flag.
; Emits floor(r1/r3) by repeated subtraction (suppressing leading zeros),
; leaves r1 = r1 mod r3, advances r2, updates r4.  Clobbers r5.
emit_digit:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        MOVI  r5, '0'
ed_lp:  SLT   r7, r1, r0            ; value >= 0x8000: certainly >= power
        BNE   r7, r0, ed_sub
        SLT   r7, r1, r3
        BNE   r7, r0, ed_out
ed_sub: SUB   r1, r1, r3
        INC   r5
        JMP   ed_lp
ed_out: MOVI  r7, '0'
        BNE   r5, r7, ed_emit
        BEQ   r4, r0, ed_ret
ed_emit:
        STORE r5, 0(r2)
        INC   r2
        MOVI  r4, 1
ed_ret: LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; build_line: LINE = "<A><op><B>=<RES>" or "<A><op><B>=ERR", NUL-terminated.
; =============================================================================
build_line:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        LOAD  r1, V_A(r0)
        MOVI  r2, LINE
        CALL  fmt_num
        MOV   r2, r1
        LOAD  r3, V_OP(r0)
        LOAD  r3, OPTAB-K_ADD(r3)
        STORE r3, 0(r2)
        INC   r2
        LOAD  r1, V_B(r0)
        CALL  fmt_num
        MOV   r2, r1
        MOVI  r3, '='
        STORE r3, 0(r2)
        INC   r2
        LOAD  r3, V_ERR(r0)
        BNE   r3, r0, bl_err
        LOAD  r1, V_RES(r0)
        CALL  fmt_num
        JMP   bl_ret
bl_err: MOVI  r3, 'E'
        STORE r3, 0(r2)
        MOVI  r3, 'R'
        STORE r3, 1(r2)
        STORE r3, 2(r2)
        STORE r0, 3(r2)
bl_ret: LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; UART
; uart_putc(r2 = byte): wait while busy, then send.  Leaf; clobbers r3-r5
; only (r1, r2 preserved).
; uart_puts(r1 = DMEM string): send string followed by "\r\n".
; =============================================================================
uart_putc:
        MOVI  r5, -256
        MOVI  r4, 1
upc_w:  LOAD  r3, IO_UART_STAT(r5)
        AND   r3, r3, r4
        BNE   r3, r0, upc_w
        STORE r2, IO_UART_TX(r5)
        RET

uart_puts:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
up_lp:  LOAD  r2, 0(r1)
        BEQ   r2, r0, up_end
        CALL  uart_putc
        INC   r1
        JMP   up_lp
up_end: MOVI  r2, 13
        CALL  uart_putc
        MOVI  r2, 10
        CALL  uart_putc
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; History
; copy_str(r1 = src, r2 = dst): copy at most 16 chars + NUL.  Leaf.
; push_history: shift entries down, LINE becomes entry 0.
; =============================================================================
copy_str:
        MOVI  r4, 16
cs_lp:  LOAD  r3, 0(r1)
        BEQ   r4, r0, cs_end
        BEQ   r3, r0, cs_end
        STORE r3, 0(r2)
        INC   r1
        INC   r2
        DEC   r4
        JMP   cs_lp
cs_end: STORE r0, 0(r2)
        RET

push_history:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        MOVI  r1, HIST+2*HLEN
        MOVI  r2, HIST+3*HLEN
        CALL  copy_str
        MOVI  r1, HIST+1*HLEN
        MOVI  r2, HIST+2*HLEN
        CALL  copy_str
        MOVI  r1, HIST
        MOVI  r2, HIST+1*HLEN
        CALL  copy_str
        MOVI  r1, LINE
        MOVI  r2, HIST
        CALL  copy_str
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; Display primitives (text buffer is write-only: always redraw from DMEM)
; putc(r1 = char, r2 = TB address, r3 = colour<<8): r2 advanced, r3 kept.
; fill_spaces(r2 = TB address, r3 = count). Leaf.
; print_str(r1 = DMEM string, r2 = TB address, r3 = colour<<8). Leaf.
; print_num(r1 = value, r2 = TB address, r3 = colour<<8).
; =============================================================================
putc:   OR    r1, r1, r3
        STORE r1, 0(r2)
        INC   r2
        RET

fill_spaces:
        MOVI  r4, ' '
fs_lp:  BEQ   r3, r0, fs_end
        STORE r4, 0(r2)
        INC   r2
        DEC   r3
        JMP   fs_lp
fs_end: RET

print_str:
ps_lp:  LOAD  r4, 0(r1)
        BEQ   r4, r0, ps_end
        OR    r4, r4, r3
        STORE r4, 0(r2)
        INC   r1
        INC   r2
        JMP   ps_lp
ps_end: RET

print_num:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        ADDI  r6, r6, -1
        STORE r2, 0(r6)
        ADDI  r6, r6, -1
        STORE r3, 0(r6)
        MOVI  r2, NUMBUF
        CALL  fmt_num
        LOAD  r3, 0(r6)
        ADDI  r6, r6, 1
        LOAD  r2, 0(r6)
        ADDI  r6, r6, 1
        MOVI  r1, NUMBUF
        CALL  print_str
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; clear_screen: all 320 cells = ' ' (white).
clear_screen:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        LUI   r2, TB >> 8
        LI    r3, 320
        CALL  fill_spaces
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; draw_static: labels that never change.
draw_static:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        LI    r2, TB + 0*16 + 3
        LI    r3, C_YELLOW
        MOVI  r1, 'P'
        CALL  putc
        MOVI  r1, 'G'
        CALL  putc
        MOVI  r1, '-'
        CALL  putc
        MOVI  r1, '1'
        CALL  putc
        MOVI  r1, '6'
        CALL  putc
        INC   r2
        MOVI  r1, 'C'
        CALL  putc
        MOVI  r1, 'A'
        CALL  putc
        MOVI  r1, 'L'
        CALL  putc
        MOVI  r1, 'C'
        CALL  putc
        MOVI  r3, C_WHITE
        LI    r2, TB + 2*16
        MOVI  r1, 'A'
        CALL  putc
        MOVI  r1, ':'
        CALL  putc
        LI    r2, TB + 3*16
        MOVI  r1, 'B'
        CALL  putc
        MOVI  r1, ':'
        CALL  putc
        LI    r2, TB + 4*16
        MOVI  r1, 'O'
        CALL  putc
        MOVI  r1, 'P'
        CALL  putc
        MOVI  r1, ':'
        CALL  putc
        LI    r2, TB + 6*16
        MOVI  r1, '='
        CALL  putc
        LI    r2, TB + 19*16 + 6
        MOVI  r1, 'C'
        CALL  putc
        MOVI  r1, 'Y'
        CALL  putc
        MOVI  r1, 'C'
        CALL  putc
        MOVI  r1, ':'
        CALL  putc
        LI    r2, TB + 9*16
        LI    r3, C_CYAN
        MOVI  r1, 'H'
        CALL  putc
        MOVI  r1, 'I'
        CALL  putc
        MOVI  r1, 'S'
        CALL  putc
        MOVI  r1, 'T'
        CALL  putc
        MOVI  r1, 'O'
        CALL  putc
        MOVI  r1, 'R'
        CALL  putc
        MOVI  r1, 'Y'
        CALL  putc
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; =============================================================================
; redraw: all dynamic fields from the DMEM state.
; =============================================================================
redraw:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        ; ---- A (row 2, col 3)
        LI    r2, TB + 2*16 + 3
        MOVI  r3, 13
        CALL  fill_spaces
        LOAD  r1, V_A(r0)
        LI    r2, TB + 2*16 + 3
        MOVI  r3, C_WHITE
        CALL  print_num
        ; ---- B (row 3, col 3), blank until a digit was typed
        LI    r2, TB + 3*16 + 3
        MOVI  r3, 13
        CALL  fill_spaces
        LOAD  r1, V_HASB(r0)
        BEQ   r1, r0, rd_nob
        LOAD  r1, V_B(r0)
        LI    r2, TB + 3*16 + 3
        MOVI  r3, C_WHITE
        CALL  print_num
rd_nob:
        ; ---- operators (row 4, cols 4,6,8,10), selected one inverse
        LI    r2, TB + 4*16 + 4
        MOVI  r4, K_ADD
rd_op:  LOAD  r1, OPTAB-K_ADD(r4)
        LOAD  r5, V_OP(r0)
        MOVI  r3, C_WHITE
        BNE   r5, r4, rd_opn
        LI    r3, C_INV
rd_opn: OR    r1, r1, r3
        STORE r1, 0(r2)
        ADDI  r2, r2, 2
        INC   r4
        MOVI  r5, K_EQ
        BNE   r4, r5, rd_op
        ; ---- result (row 6, col 2)
        LI    r2, TB + 6*16 + 2
        MOVI  r3, 14
        CALL  fill_spaces
        LOAD  r1, V_STATE(r0)
        MOVI  r2, 2
        BNE   r1, r2, rd_nores
        LI    r2, TB + 6*16 + 2
        LOAD  r1, V_ERR(r0)
        BNE   r1, r0, rd_rerr
        LOAD  r1, V_RES(r0)
        LI    r3, C_GREEN
        CALL  print_num
        JMP   rd_nores
rd_rerr:
        CALL  put_err
rd_nores:
        ; ---- history (rows 10..13)
        LI    r2, TB + 10*16
        MOVI  r3, 4*16
        CALL  fill_spaces
        MOVI  r1, HIST
        LI    r2, TB + 10*16
        MOVI  r3, C_WHITE
        CALL  print_str
        MOVI  r1, HIST+1*HLEN
        LI    r2, TB + 11*16
        CALL  print_str
        MOVI  r1, HIST+2*HLEN
        LI    r2, TB + 12*16
        CALL  print_str
        MOVI  r1, HIST+3*HLEN
        LI    r2, TB + 13*16
        CALL  print_str
        ; ---- status (row 19): OK / ERR and cycle count
        LI    r2, TB + 19*16
        MOVI  r3, 4
        CALL  fill_spaces
        LI    r2, TB + 19*16
        LOAD  r1, V_ERR(r0)
        BNE   r1, r0, rd_serr
        LI    r3, C_GREEN
        MOVI  r1, 'O'
        CALL  putc
        MOVI  r1, 'K'
        CALL  putc
        JMP   rd_cyc
rd_serr:
        CALL  put_err
rd_cyc: LI    r2, TB + 19*16 + 10
        MOVI  r3, 6
        CALL  fill_spaces
        LOAD  r1, V_CYC(r0)
        LI    r2, TB + 19*16 + 10
        MOVI  r3, C_WHITE
        CALL  print_num
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET

; put_err(r2 = TB address): "ERR" in red.
put_err:
        ADDI  r6, r6, -1
        STORE r7, 0(r6)
        LI    r3, C_RED
        MOVI  r1, 'E'
        CALL  putc
        MOVI  r1, 'R'
        CALL  putc
        MOVI  r1, 'R'
        CALL  putc
        LOAD  r7, 0(r6)
        ADDI  r6, r6, 1
        RET
