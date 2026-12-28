##=====================================================================
##  Lab6 上板验收 —— Nexys A7-100T 引脚约束
##  对应顶层模块 lab6_top.v（PS/2 键盘 ASCII 码显示）
##
##  端口对照：
##    clk_100m   -> 100MHz 板载时钟（数码管扫描）
##    cpu_resetn -> 红色复位按钮（低有效）
##    ps2_clk    -> PS/2 键盘时钟   <-- 本实验新加
##    ps2_data   -> PS/2 键盘数据   <-- 本实验新加
##    LED[15:0]  -> 键码 / 按下 / Shift / Ctrl / FIFO 状态
##    An[7:0]    -> 数码管位选（低有效）
##    F[7:0]     -> 数码管段选 {dp,g,f,e,d,c,b,a}（低有效）
##
##  LED / An / F 的引脚编号沿用前几个实验的约束文件
##  （板子是同一块，引脚不会变），只改了注释、加了 PS/2 两行、改了末尾的时钟约束。
##
##  注意：本实验顶层没有 SW 端口，所以不约束 SW —— 约束一个顶层不存在的
##        端口，get_ports 会返回空，Vivado 报 CRITICAL WARNING。
##        （顺带记一下前几个实验的坑：SW[8] / SW[9] 在 bank 34，
##          该 bank 供电 1.8V，必须写 LVCMOS18 而不是 LVCMOS33。）
##=====================================================================

##----------------------------- 时钟 -----------------------------
set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { clk_100m }]; #IO_L12P_T1_MRCC_35 Sch=clk100mhz
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_100m }];

##--------------------------- 复位按钮 ---------------------------
set_property -dict { PACKAGE_PIN C12   IOSTANDARD LVCMOS33 } [get_ports { cpu_resetn }]; #IO_L3P_T0_DQS_AD1P_15 Sch=cpu_resetn

##------------------------- PS/2 键盘接口 -------------------------
## 引脚来自讲义 6.2.3 图 6-8：键盘的时钟端（PS2_CLK）与数据端（PS2_DAT）
## 分别和 FPGA 的 F4 与 B2 引脚相连。讲义说这两行在缺省的 XDC 约束文件
## 里有，只要把 USB HID (PS/2) 那部分的注释取消即可。
##
## 后面那截 IO_Lxx 注释是引脚在芯片里的位置，抄自实现之后
##   lab6.runs/impl_1/lab6_top_io_placed.rpt
## 的实测结果（两个脚都在 bank 35，都是 LVCMOS33）。
set_property -dict { PACKAGE_PIN F4    IOSTANDARD LVCMOS33 } [get_ports { ps2_clk  }]; #IO_L13P_T2_MRCC_35      Sch=ps2_clk
set_property -dict { PACKAGE_PIN B2    IOSTANDARD LVCMOS33 } [get_ports { ps2_data }]; #IO_L10N_T1_AD15N_35    Sch=ps2_data

##----------------------------- LED ------------------------------
set_property -dict { PACKAGE_PIN H17   IOSTANDARD LVCMOS33 } [get_ports { LED[0]  }]; #IO_L18P_T2_A24_15 Sch=led[0]
set_property -dict { PACKAGE_PIN K15   IOSTANDARD LVCMOS33 } [get_ports { LED[1]  }]; #IO_L24P_T3_RS1_15 Sch=led[1]
set_property -dict { PACKAGE_PIN J13   IOSTANDARD LVCMOS33 } [get_ports { LED[2]  }]; #IO_L17N_T2_A25_15 Sch=led[2]
set_property -dict { PACKAGE_PIN N14   IOSTANDARD LVCMOS33 } [get_ports { LED[3]  }]; #IO_L8P_T1_D11_14 Sch=led[3]
set_property -dict { PACKAGE_PIN R18   IOSTANDARD LVCMOS33 } [get_ports { LED[4]  }]; #IO_L7P_T1_D09_14 Sch=led[4]
set_property -dict { PACKAGE_PIN V17   IOSTANDARD LVCMOS33 } [get_ports { LED[5]  }]; #IO_L18N_T2_A11_D27_14 Sch=led[5]
set_property -dict { PACKAGE_PIN U17   IOSTANDARD LVCMOS33 } [get_ports { LED[6]  }]; #IO_L17P_T2_A14_D30_14 Sch=led[6]
set_property -dict { PACKAGE_PIN U16   IOSTANDARD LVCMOS33 } [get_ports { LED[7]  }]; #IO_L18P_T2_A12_D28_14 Sch=led[7]
set_property -dict { PACKAGE_PIN V16   IOSTANDARD LVCMOS33 } [get_ports { LED[8]  }]; #IO_L16N_T2_A15_D31_14 Sch=led[8]
set_property -dict { PACKAGE_PIN T15   IOSTANDARD LVCMOS33 } [get_ports { LED[9]  }]; #IO_L14N_T2_SRCC_14 Sch=led[9]
set_property -dict { PACKAGE_PIN U14   IOSTANDARD LVCMOS33 } [get_ports { LED[10] }]; #IO_L22P_T3_A05_D21_14 Sch=led[10]
set_property -dict { PACKAGE_PIN T16   IOSTANDARD LVCMOS33 } [get_ports { LED[11] }]; #IO_L15N_T2_DQS_DOUT_CSO_B_14 Sch=led[11]
set_property -dict { PACKAGE_PIN V15   IOSTANDARD LVCMOS33 } [get_ports { LED[12] }]; #IO_L16P_T2_CSI_B_14 Sch=led[12]
set_property -dict { PACKAGE_PIN V14   IOSTANDARD LVCMOS33 } [get_ports { LED[13] }]; #IO_L22N_T3_A04_D20_14 Sch=led[13]
set_property -dict { PACKAGE_PIN V12   IOSTANDARD LVCMOS33 } [get_ports { LED[14] }]; #IO_L20N_T3_A07_D23_14 Sch=led[14]
set_property -dict { PACKAGE_PIN V11   IOSTANDARD LVCMOS33 } [get_ports { LED[15] }]; #IO_L21N_T3_DQS_A06_D22_14 Sch=led[15]

##-------------------------- 七段数码管 --------------------------
## 段选 F = {dp, g, f, e, d, c, b, a}，共阳极所以低有效
set_property -dict { PACKAGE_PIN T10   IOSTANDARD LVCMOS33 } [get_ports { F[0] }]; #IO_L24N_T3_A00_D16_14 Sch=ca
set_property -dict { PACKAGE_PIN R10   IOSTANDARD LVCMOS33 } [get_ports { F[1] }]; #IO_25_14 Sch=cb
set_property -dict { PACKAGE_PIN K16   IOSTANDARD LVCMOS33 } [get_ports { F[2] }]; #IO_25_15 Sch=cc
set_property -dict { PACKAGE_PIN K13   IOSTANDARD LVCMOS33 } [get_ports { F[3] }]; #IO_L17P_T2_A26_15 Sch=cd
set_property -dict { PACKAGE_PIN P15   IOSTANDARD LVCMOS33 } [get_ports { F[4] }]; #IO_L13P_T2_MRCC_14 Sch=ce
set_property -dict { PACKAGE_PIN T11   IOSTANDARD LVCMOS33 } [get_ports { F[5] }]; #IO_L19P_T3_A10_D26_14 Sch=cf
set_property -dict { PACKAGE_PIN L18   IOSTANDARD LVCMOS33 } [get_ports { F[6] }]; #IO_L4P_T0_D04_14 Sch=cg
set_property -dict { PACKAGE_PIN H15   IOSTANDARD LVCMOS33 } [get_ports { F[7] }]; #IO_L19N_T3_A21_VREF_15 Sch=dp

## 位选 An[0] = 最右边一位
set_property -dict { PACKAGE_PIN J17   IOSTANDARD LVCMOS33 } [get_ports { An[0] }]; #IO_L23P_T3_FOE_B_15 Sch=an[0]
set_property -dict { PACKAGE_PIN J18   IOSTANDARD LVCMOS33 } [get_ports { An[1] }]; #IO_L23N_T3_FWE_B_15 Sch=an[1]
set_property -dict { PACKAGE_PIN T9    IOSTANDARD LVCMOS33 } [get_ports { An[2] }]; #IO_L24P_T3_A01_D17_14 Sch=an[2]
set_property -dict { PACKAGE_PIN J14   IOSTANDARD LVCMOS33 } [get_ports { An[3] }]; #IO_L19P_T3_A22_15 Sch=an[3]
set_property -dict { PACKAGE_PIN P14   IOSTANDARD LVCMOS33 } [get_ports { An[4] }]; #IO_L8N_T1_D12_14 Sch=an[4]
set_property -dict { PACKAGE_PIN T14   IOSTANDARD LVCMOS33 } [get_ports { An[5] }]; #IO_L14P_T2_SRCC_14 Sch=an[5]
set_property -dict { PACKAGE_PIN K2    IOSTANDARD LVCMOS33 } [get_ports { An[6] }]; #IO_L23P_T3_35 Sch=an[6]
set_property -dict { PACKAGE_PIN U13   IOSTANDARD LVCMOS33 } [get_ports { An[7] }]; #IO_L23N_T3_A02_D18_14 Sch=an[7]

##------------------------- 异步输入 -----------------------------
## PS/2 的两根线来自键盘（板载 PIC24 转出来的），和 100MHz 完全无关，
## 设计内部是把它们当普通信号，用三级触发器同步之后再采样的
## （ps2_keyboard 里的 ps2_clk_sync），所以不参与时序分析。
set_false_path -from [get_ports { ps2_clk ps2_data }]

## cpu_resetn 是人工按的复位按钮，直接接到触发器的同步复位端。
## 它不是时钟，也没有确定的到达时间，同样不参与时序分析。
set_false_path -from [get_ports cpu_resetn]

##----------------------- 配置电压（固定写法）------------------------
## 注意是 CONFIG_VOLTAGE（有 T），写成 CONFIG_VOLUME 会报
##   CRITICAL WARNING: [Netlist 29-177] Cannot set property 'CONFIG_VOLUME'
set_property CFGBVS VCCO         [current_design]
set_property CONFIG_VOLTAGE 3.3  [current_design]

##------------------------- 本实验不需要的 --------------------------
## 实验五里那两句给按钮慢时钟建时钟的约束，本实验**不需要**：
##      create_clock -name clk_mem -period 1000.000 [get_pins u_clkbuf/O]
##      set_clock_groups -asynchronous ...
## 本设计只有一个时钟域（100MHz），ps2_clk 不当时钟用，
## 所以实现之后 get_clocks 应该只列出 sys_clk_pin 一条。
