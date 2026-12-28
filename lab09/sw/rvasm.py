#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
rvasm.py : 给实验九单周期 CPU 用的极简 RV32I 汇编器

为什么自己写：
    课程在线测试用的官方 riscv-tests 已经编译好 hex（cpu_batch.zip 里），
    不需要本地工具链；但上板演示程序（累加/斐波那契/闰年/素数）要自己写，
    装 riscv-gcc 太重，这里用一个 Python 脚本把少量汇编直接编码成 hex。

用法：
    python rvasm.py demo.S                 # 生成 demo.hex（同目录）
    python rvasm.py demo.S -o demo.hex     # 指定输出
    python rvasm.py demo.S --lst           # 同时打印地址/机器码/源码

支持的指令：
    R: add sub sll slt sltu xor srl sra or and
    I: addi slti sltiu xori ori andi slli srli srai
       lb lh lw lbu lhu jalr
    S: sb sh sw
    B: beq bne blt bge bltu bgeu
    U: lui auipc
    J: jal
伪指令：
    nop li mv not neg seqz snez sltz sgtz
    j jr ret
    beqz bnez blez bgez bltz bgtz
    bgt ble bgtu bleu
"""

import argparse
import re
import sys

# ----------------------------------------------------------------------
# 寄存器名 -> 编号
# ----------------------------------------------------------------------
REGS = {
    "zero": 0, "ra": 1, "sp": 2, "gp": 3, "tp": 4,
    "t0": 5, "t1": 6, "t2": 7,
    "s0": 8, "fp": 8, "s1": 9,
    "a0": 10, "a1": 11, "a2": 12, "a3": 13,
    "a4": 14, "a5": 15, "a6": 16, "a7": 17,
    "s2": 18, "s3": 19, "s4": 20, "s5": 21,
    "s6": 22, "s7": 23, "s8": 24, "s9": 25,
    "s10": 26, "s11": 27,
    "t3": 28, "t4": 29, "t5": 30, "t6": 31,
}
for _i in range(32):
    REGS["x%d" % _i] = _i

# R 型操作：助记符 -> (funct7, funct3)
R_TYPE = {
    "add":  (0x00, 0),
    "sub":  (0x20, 0),
    "sll":  (0x00, 1),
    "slt":  (0x00, 2),
    "sltu": (0x00, 3),
    "xor":  (0x00, 4),
    "srl":  (0x00, 5),
    "sra":  (0x20, 5),
    "or":   (0x00, 6),
    "and":  (0x00, 7),
}

# I 型算术/逻辑：助记符 -> funct3
I_TYPE = {
    "addi": 0,
    "slti": 2,
    "sltiu": 3,
    "xori": 4,
    "ori":  6,
    "andi": 7,
}

# 移位立即数
SHIFT_TYPE = {
    "slli": (0x00, 1),
    "srli": (0x00, 5),
    "srai": (0x20, 5),
}

# 访存
LOAD_TYPE = {"lb": 0, "lh": 1, "lw": 2, "lbu": 4, "lhu": 5}
STORE_TYPE = {"sb": 0, "sh": 1, "sw": 2}
BRANCH_TYPE = {"beq": 0, "bne": 1, "blt": 4, "bge": 5, "bltu": 6, "bgeu": 7}

OPC_OP      = 0b0110011   # 0x33
OPC_OP_IMM  = 0b0010011   # 0x13
OPC_LOAD    = 0b0000011   # 0x03
OPC_STORE   = 0b0100011   # 0x23
OPC_BRANCH  = 0b1100011   # 0x63
OPC_LUI     = 0b0110111   # 0x37
OPC_AUIPC   = 0b0010111   # 0x17
OPC_JAL     = 0b1101111   # 0x6F
OPC_JALR    = 0b1100111   # 0x67


class AsmError(Exception):
    pass


def reg(name):
    key = name.strip().lower()
    if key not in REGS:
        raise AsmError("未知寄存器: %s" % name)
    return REGS[key]


def parse_int(text):
    """解析十进制 / 十六进制 / 负数字面量。"""
    text = text.strip().replace("_", "")
    try:
        return int(text, 0)
    except ValueError:
        raise AsmError("无法解析立即数: %s" % text)


def check_signed(value, bits, what="立即数"):
    lo = -(1 << (bits - 1))
    hi = (1 << (bits - 1)) - 1
    if not (lo <= value <= hi):
        raise AsmError("%s 超出 %d 位有符号范围: %d" % (what, bits, value))


# ----------------------------------------------------------------------
# 机器码编码
# ----------------------------------------------------------------------
def enc_r(funct7, rs2, rs1, funct3, rd, opcode=OPC_OP):
    return ((funct7 & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | \
           ((rs1 & 0x1F) << 15) | ((funct3 & 0x7) << 12) | \
           ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_i(imm, rs1, funct3, rd, opcode=OPC_OP_IMM):
    check_signed(imm, 12)
    return ((imm & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | \
           ((funct3 & 0x7) << 12) | ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_s(imm, rs2, rs1, funct3, opcode=OPC_STORE):
    check_signed(imm, 12)
    imm &= 0xFFF
    return (((imm >> 5) & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | \
           ((rs1 & 0x1F) << 15) | ((funct3 & 0x7) << 12) | \
           ((imm & 0x1F) << 7) | (opcode & 0x7F)


def enc_b(offset, rs2, rs1, funct3, opcode=OPC_BRANCH):
    check_signed(offset, 13)
    if offset & 1:
        raise AsmError("分支偏移必须是偶数: %d" % offset)
    imm = offset & 0x1FFF
    return (((imm >> 12) & 0x1) << 31) | (((imm >> 5) & 0x3F) << 25) | \
           ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | \
           ((funct3 & 0x7) << 12) | (((imm >> 1) & 0xF) << 8) | \
           (((imm >> 11) & 0x1) << 7) | (opcode & 0x7F)


def enc_u(imm20, rd, opcode=OPC_LUI):
    if not (0 <= imm20 <= 0xFFFFF):
        raise AsmError("U 型立即数必须在 0..0xFFFFF: %s" % hex(imm20))
    return ((imm20 & 0xFFFFF) << 12) | ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_j(offset, rd, opcode=OPC_JAL):
    check_signed(offset, 21)
    if offset & 1:
        raise AsmError("跳转偏移必须是偶数: %d" % offset)
    imm = offset & 0x1FFFFF
    return (((imm >> 20) & 0x1) << 31) | (((imm >> 1) & 0x3FF) << 21) | \
           (((imm >> 11) & 0x1) << 20) | (((imm >> 12) & 0xFF) << 12) | \
           ((rd & 0x1F) << 7) | (opcode & 0x7F)


# ----------------------------------------------------------------------
# li 展开（和 RISC-V 习惯一致）
# ----------------------------------------------------------------------
def li_parts(imm):
    """返回 li 的展开形式。

    单条时:   [('addi', 0, imm)]            -> addi rd, x0, imm
    两条时:   [('lui', hi), ('addi', None, lo)]
              None 表示 rs1 用 rd 本身     -> lui rd, hi; addi rd, rd, lo
    """
    imm &= 0xFFFFFFFF
    signed = imm if imm < 0x80000000 else imm - 0x100000000
    if -2048 <= signed <= 2047:
        return [("addi", 0, signed)]
    hi = ((imm + 0x800) >> 12) & 0xFFFFF
    lo = imm & 0xFFF
    if lo >= 0x800:
        lo -= 0x1000
    return [("lui", hi), ("addi", None, lo)]


def li_size(imm):
    return 4 * len(li_parts(imm))


# ----------------------------------------------------------------------
# 解析一行
# ----------------------------------------------------------------------
LABEL_RE = re.compile(r"^\s*([A-Za-z_.$][\w.$]*)\s*:\s*")


def split_operands(text):
    text = text.strip()
    if not text:
        return []
    # 先按逗号切；没有逗号时按空白切（兼容 "addi t1 zero 100" 写法）
    if "," in text:
        return [x.strip() for x in text.split(",") if x.strip()]
    return [x for x in re.split(r"\s+", text) if x]


def parse_mem_operand(text):
    """解析 4(x6) 形式，返回 (offset, base)。"""
    m = re.match(r"^\s*(-?(?:0[xX][0-9a-fA-F]+|\d+))\s*\(\s*([A-Za-z0-9_]+)\s*\)\s*$", text)
    if not m:
        raise AsmError("无法解析访存操作数: %s" % text)
    return parse_int(m.group(1)), reg(m.group(2))


# ----------------------------------------------------------------------
# 第一遍：算地址、收集标签
# ----------------------------------------------------------------------
def pass1(lines):
    labels = {}
    records = []
    pc = 0

    for lineno, raw in enumerate(lines, 1):
        line = raw.split("#")[0]
        line = line.split("//")[0].strip()
        if not line:
            continue

        # 标签（允许一行多个标签）
        while True:
            m = LABEL_RE.match(line)
            if not m:
                break
            name = m.group(1)
            if name in labels:
                raise AsmError("第 %d 行：标签重复定义 %s" % (lineno, name))
            labels[name] = pc
            line = line[m.end():].strip()
        if not line:
            continue

        # 伪指令 / 指令
        if line.startswith("."):
            parts = line.split(None, 1)
            directive = parts[0].lower()
            if directive in (".text", ".data", ".globl", ".global", ".align"):
                continue
            if directive == ".word":
                if len(parts) < 2:
                    raise AsmError("第 %d 行：.word 缺少参数" % lineno)
                records.append((pc, ".word", [parts[1].strip()], raw.strip(), lineno))
                pc += 4
                continue
            raise AsmError("第 %d 行：不支持伪指令 %s" % (lineno, directive))

        parts = line.split(None, 1)
        mnemonic = parts[0].lower()
        ops = split_operands(parts[1]) if len(parts) > 1 else []

        size = 4
        if mnemonic == "li":
            if len(ops) != 2:
                raise AsmError("第 %d 行：li 需要 2 个操作数" % lineno)
            size = li_size(parse_int(ops[1]))
        records.append((pc, mnemonic, ops, raw.strip(), lineno))
        pc += size

    return labels, records


# ----------------------------------------------------------------------
# 第二遍：编码
# ----------------------------------------------------------------------
def resolve_label_or_imm(text, labels, pc):
    if text in labels:
        return labels[text] - pc
    return parse_int(text)


def encode_one(pc, mnemonic, ops, labels, lineno):
    """返回这条源码对应的 1~2 个 32 位机器码。"""
    try:
        # ---------------- R 型 ----------------
        if mnemonic in R_TYPE:
            if len(ops) != 3:
                raise AsmError("%s 需要 3 个操作数" % mnemonic)
            f7, f3 = R_TYPE[mnemonic]
            rd, rs1, rs2 = reg(ops[0]), reg(ops[1]), reg(ops[2])
            return [enc_r(f7, rs2, rs1, f3, rd)]

        # ---------------- I 型算术 ----------------
        if mnemonic in I_TYPE:
            if len(ops) != 3:
                raise AsmError("%s 需要 3 个操作数" % mnemonic)
            rd, rs1, imm = reg(ops[0]), reg(ops[1]), parse_int(ops[2])
            return [enc_i(imm, rs1, I_TYPE[mnemonic], rd)]

        # ---------------- 移位立即数 ----------------
        if mnemonic in SHIFT_TYPE:
            if len(ops) != 3:
                raise AsmError("%s 需要 3 个操作数" % mnemonic)
            f7, f3 = SHIFT_TYPE[mnemonic]
            rd, rs1, shamt = reg(ops[0]), reg(ops[1]), parse_int(ops[2])
            if not (0 <= shamt <= 31):
                raise AsmError("移位量必须在 0..31")
            imm = (f7 << 5) | shamt
            return [enc_i(imm, rs1, f3, rd)]

        # ---------------- load ----------------
        if mnemonic in LOAD_TYPE:
            if len(ops) != 2:
                raise AsmError("%s 需要 2 个操作数" % mnemonic)
            rd = reg(ops[0])
            off, base = parse_mem_operand(ops[1])
            return [enc_i(off, base, LOAD_TYPE[mnemonic], rd, OPC_LOAD)]

        # ---------------- store ----------------
        if mnemonic in STORE_TYPE:
            if len(ops) != 2:
                raise AsmError("%s 需要 2 个操作数" % mnemonic)
            rs2 = reg(ops[0])
            off, base = parse_mem_operand(ops[1])
            return [enc_s(off, rs2, base, STORE_TYPE[mnemonic])]

        # ---------------- 分支 ----------------
        if mnemonic in BRANCH_TYPE:
            if len(ops) != 3:
                raise AsmError("%s 需要 3 个操作数" % mnemonic)
            rs1, rs2 = reg(ops[0]), reg(ops[1])
            off = resolve_label_or_imm(ops[2], labels, pc)
            return [enc_b(off, rs2, rs1, BRANCH_TYPE[mnemonic])]

        # ---------------- lui / auipc ----------------
        if mnemonic in ("lui", "auipc"):
            if len(ops) != 2:
                raise AsmError("%s 需要 2 个操作数" % mnemonic)
            rd = reg(ops[0])
            imm = parse_int(ops[1])
            opc = OPC_LUI if mnemonic == "lui" else OPC_AUIPC
            return [enc_u(imm, rd, opc)]

        # ---------------- jal ----------------
        if mnemonic == "jal":
            if len(ops) == 1:
                rd, target = 1, ops[0]
            elif len(ops) == 2:
                rd, target = reg(ops[0]), ops[1]
            else:
                raise AsmError("jal 需要 1 或 2 个操作数")
            off = resolve_label_or_imm(target, labels, pc)
            return [enc_j(off, rd)]

        # ---------------- jalr ----------------
        if mnemonic == "jalr":
            # 形式一：jalr rd, rs1, imm
            # 形式二：jalr rd, imm(rs1)
            if len(ops) == 3:
                rd, rs1, imm = reg(ops[0]), reg(ops[1]), parse_int(ops[2])
            elif len(ops) == 2:
                rd = reg(ops[0])
                imm, rs1 = parse_mem_operand(ops[1])
            elif len(ops) == 1:
                rd, rs1, imm = 1, reg(ops[0]), 0
            else:
                raise AsmError("jalr 操作数个数不对")
            return [enc_i(imm, rs1, 0, rd, OPC_JALR)]

        # ---------------- 伪指令 ----------------
        if mnemonic == "nop":
            return [enc_i(0, 0, 0, 0)]

        if mnemonic == "li":
            rd, imm = reg(ops[0]), parse_int(ops[1])
            parts = li_parts(imm)
            out = []
            for p in parts:
                if p[0] == "lui":
                    out.append(enc_u(p[1], rd))
                else:
                    rs1 = rd if p[1] is None else p[1]
                    out.append(enc_i(p[2], rs1, 0, rd))
            return out

        if mnemonic == "mv":
            rd, rs = reg(ops[0]), reg(ops[1])
            return [enc_i(0, rs, 0, rd)]

        if mnemonic == "not":
            rd, rs = reg(ops[0]), reg(ops[1])
            return [enc_i(-1, rs, 4, rd)]

        if mnemonic == "neg":
            rd, rs = reg(ops[0]), reg(ops[1])
            return [enc_r(0x20, rs, 0, 0, rd)]

        if mnemonic == "seqz":
            rd, rs = reg(ops[0]), reg(ops[1])
            return [enc_i(1, rs, 3, rd)]

        if mnemonic == "snez":
            rd, rs = reg(ops[0]), reg(ops[1])
            return [enc_r(0, rs, 0, 3, rd)]

        if mnemonic == "sltz":
            rd, rs = reg(ops[0]), reg(ops[1])
            return [enc_r(0, 0, rs, 2, rd)]

        if mnemonic == "sgtz":
            rd, rs = reg(ops[0]), reg(ops[1])
            return [enc_r(0, rs, 0, 2, rd)]

        if mnemonic == "j":
            off = resolve_label_or_imm(ops[0], labels, pc)
            return [enc_j(off, 0)]

        if mnemonic == "jr":
            rs = reg(ops[0])
            return [enc_i(0, rs, 0, 0, OPC_JALR)]

        if mnemonic == "ret":
            return [enc_i(0, 1, 0, 0, OPC_JALR)]

        # ---- 单寄存器比较分支 ----
        zero_branch = {
            "beqz": ("beq", 0), "bnez": ("bne", 0),
            "bltz": ("blt", 0), "bgez": ("bge", 0),
            "blez": ("bge", 1), "bgtz": ("blt", 1),
        }
        if mnemonic in zero_branch:
            base, swap = zero_branch[mnemonic]
            rs, target = reg(ops[0]), ops[1]
            off = resolve_label_or_imm(target, labels, pc)
            if swap:
                return [enc_b(off, rs, 0, BRANCH_TYPE[base])]
            return [enc_b(off, 0, rs, BRANCH_TYPE[base])]

        # ---- 双寄存器比较分支 ----
        two_reg_branch = {
            "bgt":  ("blt", True),
            "ble":  ("bge", True),
            "bgtu": ("bltu", True),
            "bleu": ("bgeu", True),
        }
        if mnemonic in two_reg_branch:
            base, swap = two_reg_branch[mnemonic]
            rs, rt, target = reg(ops[0]), reg(ops[1]), ops[2]
            off = resolve_label_or_imm(target, labels, pc)
            if swap:
                return [enc_b(off, rs, rt, BRANCH_TYPE[base])]
            return [enc_b(off, rt, rs, BRANCH_TYPE[base])]

        raise AsmError("不支持的指令: %s" % mnemonic)

    except AsmError as e:
        raise AsmError("第 %d 行 (%s): %s" % (lineno, mnemonic, e))


def assemble(path):
    with open(path, "r", encoding="utf-8") as f:
        lines = f.readlines()

    labels, records = pass1(lines)
    words = []
    listing = []

    for pc, mnemonic, ops, src, lineno in records:
        if mnemonic == ".word":
            val = parse_int(ops[0]) & 0xFFFFFFFF
            encs = [val]
        else:
            encs = encode_one(pc, mnemonic, ops, labels, lineno)

        for k, w in enumerate(encs):
            words.append(w & 0xFFFFFFFF)
            listing.append((pc + 4 * k, w, src if k == 0 else ""))

    return words, listing, labels


# ----------------------------------------------------------------------
# main
# ----------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description="极简 RV32I 汇编器")
    ap.add_argument("source", help="汇编源文件 (.S)")
    ap.add_argument("-o", "--output", help="输出 hex 文件")
    ap.add_argument("--lst", action="store_true", help="打印列表")
    args = ap.parse_args()

    try:
        words, listing, labels = assemble(args.source)
    except AsmError as e:
        print("错误: %s" % e, file=sys.stderr)
        return 1

    out = args.output
    if not out:
        out = re.sub(r"\.(S|s|asm)$", "", args.source) + ".hex"

    with open(out, "w", encoding="ascii") as f:
        f.write("@00000000\n")
        for w in words:
            f.write("%08X\n" % w)

    if args.lst:
        print("地址      机器码    源码")
        print("--------  ---------  ------------------------------")
        for pc, w, src in listing:
            print("%08X  %08X  %s" % (pc, w, src))
        print("\n标签:")
        for name, addr in sorted(labels.items(), key=lambda kv: kv[1]):
            print("  %-12s = 0x%08X" % (name, addr))

    print("生成 %s : %d 条指令（%d 字节）" % (out, len(words), 4 * len(words)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
