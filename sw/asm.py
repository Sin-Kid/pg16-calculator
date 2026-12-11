#!/usr/bin/env python3
"""PG-16 two-pass assembler (see docs/SPEC.md, sections 3 and 4).

Usage:
    python3 sw/asm.py prog.s -o prog.hex [-l prog.lst] [--pad 1024]

Source syntax
-------------
* One statement per line; ``;`` starts a comment (outside quotes).
* ``label:`` defines a label (several labels may precede one statement, and a
  statement may follow the label on the same line).  Labels are case
  sensitive; mnemonics, directives and register names are not.
* Registers ``r0``..``r7`` (aliases: ``sp`` = r6, ``lr`` = r7).
* Immediates / expressions: decimal ``42``, hex ``0x2A``, binary ``0b101``,
  character ``'A'`` (escapes ``\\n \\r \\t \\0 \\\\ \\' \\"``), symbols, and
  the operators ``+ - * / % << >> & | ^ ~`` with parentheses.
* Directives:
    ``.org addr``            set location counter (gaps are filled with 0x0000 = NOP;
                             moving backwards is an error)
    ``.word v[, v...]``      emit literal words (labels allowed)
    ``.equ NAME, value``     define a constant (may also be written ``.equ NAME value``)
    ``.string "text"``       one character per word, zero-terminated

  NOTE: PG-16 is a Harvard machine.  ``.word``/``.string`` data is placed in
  IMEM, and LOAD only reads the data space (DMEM/MMIO), so a program can *not*
  read such data at run time.  Programs must build strings in DMEM with
  LI/MOVI + STORE.  ``.string``/``.word`` exist for future use (e.g. a later
  core with an IMEM read port) and for hand-placed constants/padding.

Operands
--------
* R-type:   ``ADD rd, rs1, rs2`` (also SUB AND OR XOR SLL SRL SLT)
* ADDI:     ``ADDI rd, rs1, imm6``                      imm6 in -32..31
* LOAD/STORE: ``LOAD rd, imm6(rs1)`` / ``STORE rd, imm6(rs1)``
              (``(rs1)`` means offset 0; the 3-operand form ``LOAD rd, rs1, imm6`` is also accepted)
* BEQ/BNE:  ``BEQ rd, rs1, target`` -- target is an *absolute* IMEM address
            (normally a label); the encoded offset is target-(PC+1), -32..31
* JALR:     ``JALR rd, rs1, imm6`` (imm6 may be omitted: 0)
* MOVI:     ``MOVI rd, imm9``                            imm9 in -256..255
* LUI/LLI:  ``LUI rd, imm8``                             imm8 in 0..255 (-128..-1 accepted, masked)
* JMP/JAL:  ``JMP target`` -- absolute target, offset target-(PC+1) in -2048..2047
* HALT

Pseudo-instructions (SPEC section 4)
------------------------------------
``NOP`` -> ADD r0,r0,r0 ; ``MOV rd, rs`` -> ADD rd,rs,r0 ; ``RET`` -> JALR r0,r7,0 ;
``CALL label`` -> JAL label ; ``INC rd`` -> ADDI rd,rd,1 ; ``DEC rd`` -> ADDI rd,rd,-1 ;
``LI rd, imm16`` (-32768..65535) -> MOVI if the value, read as a signed 16-bit
number, lies in -256..255, otherwise LUI rd,hi8 ; LLI rd,lo8.  If the value of
an LI operand is not known in pass 1 (forward reference) the two-word form is
always used so that addresses stay stable.
"""

import argparse
import os
import re
import sys

IMEM_WORDS = 1024

R_FUNCT = {"ADD": 0, "SUB": 1, "AND": 2, "OR": 3, "XOR": 4, "SLL": 5, "SRL": 6, "SLT": 7}
OPC = {"ADDI": 0x1, "LOAD": 0x2, "STORE": 0x3, "BEQ": 0x4, "BNE": 0x5, "JALR": 0x6,
       "MOVI": 0x7, "LUI": 0x8, "LLI": 0x9, "JMP": 0xA, "JAL": 0xB, "HALT": 0xF}
PSEUDO = {"NOP", "LI", "MOV", "RET", "CALL", "INC", "DEC"}
MNEMONICS = set(R_FUNCT) | set(OPC) | PSEUDO

REGS = {"r%d" % i: i for i in range(8)}
REGS.update({"sp": 6, "lr": 7})

IDENT_RE = re.compile(r"^[A-Za-z_.][A-Za-z0-9_.]*$")


class AsmError(Exception):
    """Assembly error with source location."""

    def __init__(self, msg, file=None, line=None):
        super().__init__(msg)
        self.msg = msg
        self.file = file
        self.line = line

    def __str__(self):
        if self.file is not None and self.line is not None:
            return "%s:%d: error: %s" % (self.file, self.line, self.msg)
        return "error: %s" % self.msg


class UndefinedSymbol(AsmError):
    def __init__(self, name):
        super().__init__("undefined symbol '%s'" % name)
        self.name = name


# ---------------------------------------------------------------------------
# Expression evaluation
# ---------------------------------------------------------------------------

_TOK_RE = re.compile(r"""\s*(?:
    (?P<num>0[xX][0-9a-fA-F_]+|0[bB][01_]+|[0-9][0-9_]*)
  | (?P<chr>'(?:\\.|[^\\'])')
  | (?P<id>[A-Za-z_.][A-Za-z0-9_.]*)
  | (?P<op><<|>>|[-+*/%&|^~()])
)""", re.VERBOSE)

_ESCAPES = {"n": 10, "r": 13, "t": 9, "0": 0, "\\": 92, "'": 39, '"': 34}


def _char_value(lit):
    body = lit[1:-1]
    if body.startswith("\\"):
        if body[1] not in _ESCAPES:
            raise AsmError("unknown escape sequence '%s'" % body)
        return _ESCAPES[body[1]]
    return ord(body)


def tokenize(expr):
    pos, toks = 0, []
    expr = expr.rstrip()
    while pos < len(expr):
        m = _TOK_RE.match(expr, pos)
        if not m or m.end() == pos:
            raise AsmError("bad expression syntax near '%s'" % expr[pos:].strip())
        pos = m.end()
        kind = m.lastgroup
        text = m.group(kind)
        if kind == "num":
            toks.append(("num", int(text.replace("_", ""), 0)))
        elif kind == "chr":
            toks.append(("num", _char_value(text)))
        else:
            toks.append((kind, text))
    return toks


class _ExprParser:
    # precedence climbing, lowest first
    LEVELS = [["|"], ["^"], ["&"], ["<<", ">>"], ["+", "-"], ["*", "/", "%"]]

    def __init__(self, toks, lookup):
        self.toks, self.i, self.lookup = toks, 0, lookup

    def peek(self):
        return self.toks[self.i] if self.i < len(self.toks) else (None, None)

    def take(self):
        t = self.peek()
        self.i += 1
        return t

    def parse(self):
        if not self.toks:
            raise AsmError("missing expression")
        v = self.level(0)
        if self.i != len(self.toks):
            raise AsmError("unexpected '%s' in expression" % self.peek()[1])
        return v

    def level(self, n):
        if n == len(self.LEVELS):
            return self.unary()
        v = self.level(n + 1)
        while True:
            kind, text = self.peek()
            if kind == "op" and text in self.LEVELS[n]:
                self.take()
                r = self.level(n + 1)
                if text == "|": v |= r
                elif text == "^": v ^= r
                elif text == "&": v &= r
                elif text == "<<": v <<= r
                elif text == ">>": v >>= r
                elif text == "+": v += r
                elif text == "-": v -= r
                elif text == "*": v *= r
                else:
                    if r == 0:
                        raise AsmError("division by zero in expression")
                    q = abs(v) // abs(r)
                    q = q if (v >= 0) == (r >= 0) else -q
                    v = q if text == "/" else v - q * r
            else:
                return v

    def unary(self):
        kind, text = self.peek()
        if kind == "op" and text in "-+~":
            self.take()
            v = self.unary()
            return -v if text == "-" else (~v if text == "~" else v)
        return self.primary()

    def primary(self):
        kind, text = self.take()
        if kind == "num":
            return text
        if kind == "id":
            if text.lower() in REGS:
                raise AsmError("register '%s' used where a value was expected" % text)
            return self.lookup(text)
        if kind == "op" and text == "(":
            v = self.level(0)
            k2, t2 = self.take()
            if t2 != ")":
                raise AsmError("missing ')' in expression")
            return v
        raise AsmError("unexpected %s in expression" % ("end" if kind is None else "'%s'" % text))


def eval_expr(expr, lookup):
    return _ExprParser(tokenize(expr), lookup).parse()


# ---------------------------------------------------------------------------
# Line parsing helpers
# ---------------------------------------------------------------------------

def strip_comment(line):
    out, q = [], None
    i = 0
    while i < len(line):
        c = line[i]
        if q:
            out.append(c)
            if c == "\\" and i + 1 < len(line):
                out.append(line[i + 1])
                i += 1
            elif c == q:
                q = None
        else:
            if c == ";":
                break
            if c in "'\"":
                q = c
            out.append(c)
        i += 1
    return "".join(out).strip()


def split_operands(s):
    """Split on commas that are outside quotes and parentheses."""
    s = s.strip()
    if not s:
        return []
    parts, cur, depth, q = [], [], 0, None
    i = 0
    while i < len(s):
        c = s[i]
        if q:
            cur.append(c)
            if c == "\\" and i + 1 < len(s):
                cur.append(s[i + 1])
                i += 1
            elif c == q:
                q = None
        elif c in "'\"":
            q = c
            cur.append(c)
        elif c == "(":
            depth += 1
            cur.append(c)
        elif c == ")":
            depth -= 1
            cur.append(c)
        elif c == "," and depth == 0:
            parts.append("".join(cur).strip())
            cur = []
        else:
            cur.append(c)
        i += 1
    parts.append("".join(cur).strip())
    if any(p == "" for p in parts):
        raise AsmError("empty operand in '%s'" % s)
    return parts


def parse_string_literal(s):
    s = s.strip()
    if len(s) < 2 or s[0] != '"' or s[-1] != '"':
        raise AsmError('expected a double-quoted string, got %s' % s)
    body, out, i = s[1:-1], [], 0
    while i < len(body):
        c = body[i]
        if c == "\\":
            if i + 1 >= len(body) or body[i + 1] not in _ESCAPES:
                raise AsmError("bad escape in string %s" % s)
            out.append(_ESCAPES[body[i + 1]])
            i += 2
        else:
            if c == '"':
                raise AsmError("unescaped '\"' inside string %s" % s)
            out.append(ord(c))
            i += 1
    return out


def parse_reg(s):
    r = REGS.get(s.strip().lower())
    if r is None:
        raise AsmError("expected register r0..r7, got '%s'" % s.strip())
    return r


def parse_mem_operand(s):
    """'imm(rs1)' -> (imm_expr, rs1)."""
    s = s.strip()
    if not s.endswith(")"):
        raise AsmError("expected memory operand 'imm(rs1)', got '%s'" % s)
    depth = 0
    for i in range(len(s) - 1, -1, -1):
        if s[i] == ")":
            depth += 1
        elif s[i] == "(":
            depth -= 1
            if depth == 0:
                break
    else:
        raise AsmError("unbalanced parentheses in '%s'" % s)
    inner = s[i + 1:-1].strip()
    if inner.lower() not in REGS:
        raise AsmError("expected base register in memory operand '%s'" % s)
    prefix = s[:i].strip()
    return (prefix if prefix else "0"), REGS[inner.lower()]


def check_range(val, lo, hi, what):
    if not lo <= val <= hi:
        raise AsmError("%s %d (0x%X) out of range %d..%d" % (what, val, val & 0xFFFF, lo, hi))
    return val


# ---------------------------------------------------------------------------
# Encoders
# ---------------------------------------------------------------------------

def enc_r(funct, rd, rs1, rs2):
    return (rd << 9) | (rs1 << 6) | (rs2 << 3) | funct


def enc_i(op, rd, rs1, imm6):
    return (op << 12) | (rd << 9) | (rs1 << 6) | (imm6 & 0x3F)


def enc_m(op, rd, imm9):
    return (op << 12) | (rd << 9) | (imm9 & 0x1FF)


def enc_j(op, imm12):
    return (op << 12) | (imm12 & 0xFFF)


def to_signed16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


# ---------------------------------------------------------------------------
# Assembler
# ---------------------------------------------------------------------------

class Statement:
    __slots__ = ("file", "line", "src", "addr", "kind", "name", "ops", "size", "words")

    def __init__(self, file, line, src, addr, kind, name, ops, size):
        self.file, self.line, self.src, self.addr = file, line, src, addr
        self.kind, self.name, self.ops, self.size = kind, name, ops, size
        self.words = []


class Result:
    def __init__(self, words, statements, symbols, lines):
        self.words = words            # dict addr -> word
        self.statements = statements
        self.symbols = symbols
        self.lines = lines            # source lines (for listing)

    @property
    def size(self):
        return (max(self.words) + 1) if self.words else 0

    def word_list(self, pad=0):
        n = max(self.size, pad)
        return [self.words.get(a, 0) for a in range(n)]

    def hex_text(self, pad=0):
        return "".join("%04x\n" % w for w in self.word_list(pad))

    def listing(self):
        out = ["ADDR  CODE   LINE  SOURCE"]
        stmts = {(s.file, s.line): s for s in self.statements}
        for file, lineno, text in self.lines:
            st = stmts.get((file, lineno))
            if st is None or not st.words:
                out.append("            %5d  %s" % (lineno, text))
                continue
            for k, w in enumerate(st.words):
                if k == 0:
                    out.append("%04X  %04X  %5d  %s" % (st.addr, w, lineno, text))
                else:
                    out.append("%04X  %04X" % (st.addr + k, w))
        out.append("")
        out.append("SYMBOLS")
        for name in sorted(self.symbols, key=lambda n: (self.symbols[n], n)):
            out.append("  %-24s 0x%04X  %d" % (name, self.symbols[name] & 0xFFFF, self.symbols[name]))
        out.append("")
        out.append("Program size: %d words" % self.size)
        return "\n".join(out) + "\n"


class Assembler:
    def __init__(self, imem_words=IMEM_WORDS):
        self.imem_words = imem_words

    # -- symbol handling ---------------------------------------------------
    def _lookup(self, name):
        if name in self.labels:
            return self.labels[name]
        if name in self.equ_vals:
            return self.equ_vals[name]
        if name in self.equ_exprs:
            if name in self._resolving:
                raise AsmError("circular .equ definition of '%s'" % name)
            self._resolving.add(name)
            try:
                v = eval_expr(self.equ_exprs[name][0], self._lookup)
            finally:
                self._resolving.discard(name)
            self.equ_vals[name] = v
            return v
        raise UndefinedSymbol(name)

    def _define(self, name, kind):
        if not IDENT_RE.match(name):
            raise AsmError("invalid symbol name '%s'" % name)
        if name.lower() in REGS:
            raise AsmError("'%s' is a register name and cannot be a symbol" % name)
        if name.upper() in MNEMONICS:
            raise AsmError("'%s' is a mnemonic and cannot be a symbol" % name)
        if name in self.labels or name in self.equ_exprs:
            raise AsmError("symbol '%s' defined twice" % name)

    def value(self, expr):
        return eval_expr(expr, self._lookup)

    # -- main entry --------------------------------------------------------
    def assemble(self, source, filename="<input>"):
        self.labels, self.equ_exprs, self.equ_vals = {}, {}, {}
        self._resolving = set()
        errors, statements, lines = [], [], []
        addr = 0

        # ---------------- pass 1: parse, size, assign labels -------------
        for lineno, raw in enumerate(source.splitlines(), 1):
            text = raw.rstrip("\n").rstrip()
            lines.append((filename, lineno, text.expandtabs(8)))
            try:
                body = strip_comment(text)
                # labels
                while True:
                    m = re.match(r"^([A-Za-z_.][A-Za-z0-9_.]*)\s*:(.*)$", body)
                    if not m:
                        break
                    name = m.group(1)
                    self._define(name, "label")
                    self.labels[name] = addr
                    body = m.group(2).strip()
                if not body:
                    continue
                parts = body.split(None, 1)
                name = parts[0]
                rest = parts[1] if len(parts) > 1 else ""
                uname = name.upper()
                if name.startswith("."):
                    d = name.lower()
                    if d == ".org":
                        new = self.value(rest)
                        if new < addr:
                            raise AsmError(".org 0x%X moves location counter backwards (currently 0x%X)" % (new, addr))
                        check_range(new, 0, 0xFFFF, ".org address")
                        addr = new
                    elif d == ".equ":
                        ops = split_operands(rest)
                        if len(ops) == 1 and len(ops[0].split(None, 1)) == 2:
                            ops = ops[0].split(None, 1)
                        if len(ops) != 2:
                            raise AsmError(".equ expects NAME, value")
                        self._define(ops[0], "equ")
                        self.equ_exprs[ops[0]] = (ops[1], lineno)
                    elif d == ".word":
                        ops = split_operands(rest)
                        if not ops:
                            raise AsmError(".word expects at least one value")
                        statements.append(Statement(filename, lineno, text, addr, "word", d, ops, len(ops)))
                        addr += len(ops)
                    elif d == ".string":
                        chars = parse_string_literal(rest)
                        st = Statement(filename, lineno, text, addr, "string", d, chars, len(chars) + 1)
                        statements.append(st)
                        addr += st.size
                    else:
                        raise AsmError("unknown directive '%s'" % name)
                    continue
                if uname not in MNEMONICS:
                    raise AsmError("unknown instruction '%s'" % name)
                ops = split_operands(rest)
                size = 1
                if uname == "LI":
                    size = 2
                    if len(ops) == 2:
                        try:
                            v = self.value(ops[1])
                            if -256 <= to_signed16(v) <= 255 and -32768 <= v <= 0xFFFF:
                                size = 1
                        except UndefinedSymbol:
                            size = 2   # forward reference: always LUI+LLI
                        except AsmError:
                            size = 2   # reported in pass 2
                statements.append(Statement(filename, lineno, text, addr, "insn", uname, ops, size))
                addr += size
            except AsmError as e:
                e.file, e.line = filename, lineno
                errors.append(e)

        # ---------------- pass 2: encode --------------------------------
        words = {}
        for st in statements:
            try:
                if st.kind == "word":
                    st.words = [self._word_value(op) for op in st.ops]
                elif st.kind == "string":
                    st.words = list(st.ops) + [0]
                else:
                    st.words = self._encode(st)
                    if len(st.words) != st.size:
                        raise AsmError("internal error: size mismatch")
                for k, w in enumerate(st.words):
                    a = st.addr + k
                    if a in words:
                        raise AsmError("address 0x%04X assigned twice" % a)
                    words[a] = w & 0xFFFF
            except AsmError as e:
                e.file, e.line = st.file, st.line
                errors.append(e)

        # unused-but-invalid .equ expressions are reported too
        for name, (expr, lineno) in self.equ_exprs.items():
            try:
                self._lookup(name)
            except AsmError as e:
                e.file, e.line = filename, lineno
                errors.append(e)

        if words and max(words) >= self.imem_words:
            errors.append(AsmError("program does not fit in IMEM: highest address 0x%04X, IMEM has %d words"
                                   % (max(words), self.imem_words), filename, statements[-1].line))
        if errors:
            errors.sort(key=lambda e: (e.line or 0))
            raise AsmErrors(errors)
        symbols = dict(self.labels)
        symbols.update(self.equ_vals)
        return Result(words, statements, symbols, lines)

    def _word_value(self, expr):
        v = self.value(expr)
        check_range(v, -32768, 0xFFFF, ".word value")
        return v & 0xFFFF

    def _nops(self, st, n, desc):
        if len(st.ops) != n:
            raise AsmError("%s expects %d operand%s (%s), got %d"
                           % (st.name, n, "" if n == 1 else "s", desc, len(st.ops)))

    def _target_offset(self, st, expr, lo, hi, what):
        target = self.value(expr)
        off = target - (st.addr + 1)
        if not lo <= off <= hi:
            raise AsmError("%s target '%s' (0x%04X) out of range: offset %d from PC+1=0x%04X not in %d..%d"
                           % (what, expr, target & 0xFFFF, off, st.addr + 1, lo, hi))
        return off

    def _encode(self, st):
        n, ops = st.name, st.ops
        if n in R_FUNCT:
            self._nops(st, 3, "rd, rs1, rs2")
            return [enc_r(R_FUNCT[n], parse_reg(ops[0]), parse_reg(ops[1]), parse_reg(ops[2]))]
        if n == "ADDI":
            self._nops(st, 3, "rd, rs1, imm6")
            imm = check_range(self.value(ops[2]), -32, 31, "ADDI immediate")
            return [enc_i(1, parse_reg(ops[0]), parse_reg(ops[1]), imm)]
        if n in ("LOAD", "STORE"):
            if len(ops) == 3:
                rd, rs1, imm_e = parse_reg(ops[0]), parse_reg(ops[1]), ops[2]
            else:
                self._nops(st, 2, "rd, imm6(rs1)")
                rd = parse_reg(ops[0])
                imm_e, rs1 = parse_mem_operand(ops[1])
            imm = check_range(self.value(imm_e), -32, 31, "%s offset" % n)
            return [enc_i(OPC[n], rd, rs1, imm)]
        if n in ("BEQ", "BNE"):
            self._nops(st, 3, "rd, rs1, target")
            off = self._target_offset(st, ops[2], -32, 31, n)
            return [enc_i(OPC[n], parse_reg(ops[0]), parse_reg(ops[1]), off)]
        if n == "JALR":
            if len(ops) != 2:
                self._nops(st, 3, "rd, rs1[, imm6]")
            ops = ops + ["0"] if len(ops) == 2 else ops
            imm = check_range(self.value(ops[2]), -32, 31, "JALR immediate")
            return [enc_i(6, parse_reg(ops[0]), parse_reg(ops[1]), imm)]
        if n == "MOVI":
            self._nops(st, 2, "rd, imm9")
            imm = check_range(self.value(ops[1]), -256, 255, "MOVI immediate")
            return [enc_m(7, parse_reg(ops[0]), imm)]
        if n in ("LUI", "LLI"):
            self._nops(st, 2, "rd, imm8")
            imm = check_range(self.value(ops[1]), -128, 255, "%s immediate" % n)
            return [enc_m(OPC[n], parse_reg(ops[0]), imm & 0xFF)]
        if n in ("JMP", "JAL", "CALL"):
            self._nops(st, 1, "target")
            off = self._target_offset(st, ops[0], -2048, 2047, n)
            return [enc_j(0xB if n in ("JAL", "CALL") else 0xA, off)]
        if n == "HALT":
            self._nops(st, 0, "none")
            return [0xF000]
        if n == "NOP":
            self._nops(st, 0, "none")
            return [0x0000]
        if n == "RET":
            self._nops(st, 0, "none")
            return [enc_i(6, 0, 7, 0)]
        if n == "MOV":
            self._nops(st, 2, "rd, rs")
            return [enc_r(0, parse_reg(ops[0]), parse_reg(ops[1]), 0)]
        if n in ("INC", "DEC"):
            self._nops(st, 1, "rd")
            r = parse_reg(ops[0])
            return [enc_i(1, r, r, 1 if n == "INC" else -1)]
        if n == "LI":
            self._nops(st, 2, "rd, imm16")
            rd = parse_reg(ops[0])
            v = check_range(self.value(ops[1]), -32768, 0xFFFF, "LI immediate")
            if st.size == 1:
                return [enc_m(7, rd, to_signed16(v))]
            v &= 0xFFFF
            return [enc_m(8, rd, v >> 8), enc_m(9, rd, v & 0xFF)]
        raise AsmError("unknown instruction '%s'" % n)


class AsmErrors(Exception):
    def __init__(self, errors):
        super().__init__("\n".join(str(e) for e in errors))
        self.errors = errors


def assemble(source, filename="<input>", imem_words=IMEM_WORDS):
    """Assemble source text; returns Result. Raises AsmErrors."""
    return Assembler(imem_words).assemble(source, filename)


def assemble_file(path, imem_words=IMEM_WORDS):
    with open(path) as f:
        return assemble(f.read(), path, imem_words)


def main(argv=None):
    ap = argparse.ArgumentParser(description="PG-16 assembler")
    ap.add_argument("source")
    ap.add_argument("-o", "--output", help="output Verilog hex file (default: <source>.hex)")
    ap.add_argument("-l", "--listing", help="write listing file")
    ap.add_argument("--pad", type=int, default=0, help="pad hex file with 0000 to N words (e.g. 1024)")
    ap.add_argument("--imem-size", type=int, default=IMEM_WORDS, help="IMEM size in words (default 1024)")
    args = ap.parse_args(argv)
    try:
        res = assemble_file(args.source, args.imem_size)
    except AsmErrors as e:
        for err in e.errors:
            print(err, file=sys.stderr)
        print("%d error(s)" % len(e.errors), file=sys.stderr)
        return 1
    except OSError as e:
        print("error: %s" % e, file=sys.stderr)
        return 1
    out = args.output or os.path.splitext(args.source)[0] + ".hex"
    with open(out, "w") as f:
        f.write(res.hex_text(args.pad))
    if args.listing:
        with open(args.listing, "w") as f:
            f.write(res.listing())
    print("%s: %d words (%.1f%% of %d-word IMEM) -> %s"
          % (args.source, res.size, 100.0 * res.size / args.imem_size, args.imem_size, out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
