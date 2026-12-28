#=====================================================================
#  diag.S : lab10 pipeline directed tests (run with tb_diag.v)
#
#  Covers:
#    1. WB->ID bypass (producer 3 instructions before consumer)
#    2. the manual's special bug: addi in WB + lw in MEM + sw in EX
#       (WB result must be captured into ID/EX during the load-use stall)
#    3. load-use hazard on a branch operand (stall -> re-execute branch)
#    4. load-use hazard on store data
#=====================================================================
    .text

    # ---- 1. WB -> ID forwarding (3 instructions apart) ----
    addi t1, zero, 100        # @00
    nop                       # @04
    nop                       # @08
    addi t3, t1, 0            # @0C  expect t3 = 100

    # ---- 2. manual's special case ----
    lui  a0, 0x00008          # @10  a0 = 0x8000
    addi a0, a0, 0x20         # @14  a0 = 0x8020
    addi t0, zero, 0x123      # @18  t0 = 0x123
    sw   t0, 0(a0)            # @1C  mem[0x8020] = 0x123
    addi a1, a0, 16           # @20  a1 = 0x8030   (1)
    lw   t1, 0(a0)            # @24  t1 = 0x123    (2)
    sw   t1, 0(a1)            # @28  mem[0x8030] = 0x123 (3)

    # ---- 3. load-use on branch operand ----
    lw   t2, 0(a0)            # @2C  t2 = 0x123
    beq  t2, t0, br_ok        # @30  must be taken
    j    fail                 # @34
br_ok:

    # ---- 4. load-use on store data ----
    lw   t2, 0(a0)            # @38  t2 = 0x123
    sw   t2, 4(a1)            # @3C  mem[0x8034] = 0x123
    addi a0, zero, 0          # @40  success marker: a0 = 0
    j    done                 # @44
fail:
    addi a0, zero, 1          # a0 = 1
done:
    j    done
