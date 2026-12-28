#=====================================================================
#  demo.S : 实验九上板演示程序
#
#  开关约定（见 lab9_top.v）：
#    SW[7:0]  = n（0~255）
#    SW[9:8]  = 功能  00 累加和  01 fib(n)  10 闰年  11 素数
#    SW[10]   = 1 单步模式
#
#  程序流程：
#    读 MMIO 0xF0000000 得到 {SW[15:0]}
#    取出 n 和 mode
#    按 mode 跳到四个功能之一
#    结果写到 MMIO 0xF0000004，再写 0xF0000008 表示完成
#    最后停在 halt 自循环
#
#  汇编： python rvasm.py demo.S --lst
#=====================================================================
    .text

start:
    lui  x6, 0xF0000          # x6 = 0xF0000000（MMIO 基地址）
    lw   x5, 0(x6)            # x5 = {16'b0, SW[15:0]}
    andi x7, x5, 0xFF         # x7 = n
    srli x8, x5, 8
    andi x8, x8, 3            # x8 = mode = SW[9:8]

    beq  x8, x0, do_sum
    addi x9, x0, 1
    beq  x8, x9, do_fib
    addi x9, x0, 2
    beq  x8, x9, do_leap
    j    do_prime

#---------------------------------------------------------------------
# mode 00：累加和 sum = 1 + 2 + ... + n
#---------------------------------------------------------------------
do_sum:
    addi x10, x0, 0           # sum = 0
    addi x12, x0, 1           # i = 1
sum_loop:
    bgt  x12, x7, out         # i > n -> 结束
    add  x10, x10, x12
    addi x12, x12, 1
    j    sum_loop

#---------------------------------------------------------------------
# mode 01：斐波那契 fib(n)，fib(0)=0, fib(1)=1
#   循环不变量：x10 = fib(i-1)，x11 = fib(i)
#---------------------------------------------------------------------
do_fib:
    addi x10, x0, 0           # a = 0
    addi x11, x0, 1           # b = 1
    beq  x7, x0, out          # n == 0 -> 结果就是 a = 0
    addi x12, x0, 1           # i = 1
fib_loop:
    bge  x12, x7, fib_done    # i >= n -> 结束
    add  x13, x10, x11        # c = a + b
    addi x10, x11, 0          # a = b
    addi x11, x13, 0          # b = c
    addi x12, x12, 1
    j    fib_loop
fib_done:
    addi x10, x11, 0          # 结果 = fib(n)
    j    out

#---------------------------------------------------------------------
# mode 10：闰年判断，年份 year = 2000 + n
#   闰年条件：(year % 4 == 0 && year % 100 != 0) || year % 400 == 0
#   没有除法指令，用重复减法求余
#---------------------------------------------------------------------
do_leap:
    addi x7, x7, 2000         # year = 2000 + n
    andi x12, x7, 3
    bne  x12, x0, not_leap    # year % 4 != 0 -> 平年

    addi x13, x0, 100
    add  x14, x7, x0          # rem = year
leap_100:
    blt  x14, x13, leap_100_done
    sub  x14, x14, x13
    j    leap_100
leap_100_done:
    bne  x14, x0, is_leap     # 能被 4 整除、不能被 100 整除 -> 闰年

    addi x13, x0, 400
    add  x14, x7, x0
leap_400:
    blt  x14, x13, leap_400_done
    sub  x14, x14, x13
    j    leap_400
leap_400_done:
    beq  x14, x0, is_leap     # 能被 400 整除 -> 闰年
not_leap:
    addi x10, x0, 0
    j    out
is_leap:
    addi x10, x0, 1
    j    out

#---------------------------------------------------------------------
# mode 11：素数判断
#   没有乘法，用 i*i 的增量公式：
#     (i+1)^2 = i^2 + (2i+1)
#   x13 = i^2，x15 = 2i+1，每轮 x13 += x15; x15 += 2
#   余数同样用重复减法
#---------------------------------------------------------------------
do_prime:
    addi x10, x0, 0           # 默认结果 = 0（不是素数）
    addi x9, x0, 2
    blt  x7, x9, out          # n < 2 -> 不是素数

    addi x12, x0, 2           # i = 2
    addi x13, x0, 4           # i*i = 4
    addi x15, x0, 5           # 2i+1 = 5
prime_loop:
    bgt  x13, x7, prime_yes   # i*i > n -> 没有因子，是素数
    add  x14, x7, x0          # rem = n
prime_div:
    blt  x14, x12, prime_next
    sub  x14, x14, x12
    j    prime_div
prime_next:
    beq  x14, x0, out         # rem == 0 -> 能整除，不是素数
    addi x12, x12, 1          # i++
    add  x13, x13, x15        # i*i += 2i+1
    addi x15, x15, 2          # 2i+1 += 2
    j    prime_loop
prime_yes:
    addi x10, x0, 1
    j    out

#---------------------------------------------------------------------
# 输出结果并停机
#---------------------------------------------------------------------
out:
    sw   x10, 4(x6)           # 0xF0000004 <- result
    addi x11, x0, 1
    sw   x11, 8(x6)           # 0xF0000008 <- done
halt:
    jal  x0, halt             # 原地循环
