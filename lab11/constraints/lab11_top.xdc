##=====================================================================
##  Lab11 上板约束 —— Nexys A7-100T
##  对应顶层模块 lab11_top.v：PS/2 键盘输入 + VGA 字符显示
##
##  端口分配：
##    clk_100m   -> E3   100MHz 板载时钟
##    cpu_resetn -> C12  红色复位按钮（低有效）
##    ps2_clk    -> F4   PS/2 时钟
##    ps2_data   -> B2   PS/2 数据
##    vga_r/g/b  -> VGA 接口 4+4+4 位
##    vga_hs/vs  -> 行/场同步
##
##  引脚编号与 Digilent 官方 Nexys A7-100T 默认 XDC 一致，PS/2 部分
##  与实验六相同，VGA 部分与实验七相同。
##=====================================================================

##----------------------------- 时钟 -----------------------------
set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { clk_100m }]; #IO_L12P_T1_MRCC_35 Sch=clk100mhz
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_100m }];

##--------------------------- 复位按钮 ---------------------------
set_property -dict { PACKAGE_PIN C12   IOSTANDARD LVCMOS33 } [get_ports { cpu_resetn }]; #IO_L3P_T0_DQS_AD1P_15 Sch=cpu_resetn

##------------------------- PS/2 键盘接口 -------------------------
set_property -dict { PACKAGE_PIN F4    IOSTANDARD LVCMOS33 } [get_ports { ps2_clk  }]; #IO_L13P_T2_MRCC_35      Sch=ps2_clk
set_property -dict { PACKAGE_PIN B2    IOSTANDARD LVCMOS33 } [get_ports { ps2_data }]; #IO_L10N_T1_AD15N_35    Sch=ps2_data

##---------------------------- VGA 红 ----------------------------
set_property -dict { PACKAGE_PIN A3    IOSTANDARD LVCMOS33 } [get_ports { vga_r[0] }]; #Sch=vga_r[0]
set_property -dict { PACKAGE_PIN B4    IOSTANDARD LVCMOS33 } [get_ports { vga_r[1] }]; #Sch=vga_r[1]
set_property -dict { PACKAGE_PIN C5    IOSTANDARD LVCMOS33 } [get_ports { vga_r[2] }]; #Sch=vga_r[2]
set_property -dict { PACKAGE_PIN A4    IOSTANDARD LVCMOS33 } [get_ports { vga_r[3] }]; #Sch=vga_r[3]

##---------------------------- VGA 绿 ----------------------------
set_property -dict { PACKAGE_PIN C6    IOSTANDARD LVCMOS33 } [get_ports { vga_g[0] }]; #Sch=vga_g[0]
set_property -dict { PACKAGE_PIN A5    IOSTANDARD LVCMOS33 } [get_ports { vga_g[1] }]; #Sch=vga_g[1]
set_property -dict { PACKAGE_PIN B6    IOSTANDARD LVCMOS33 } [get_ports { vga_g[2] }]; #Sch=vga_g[2]
set_property -dict { PACKAGE_PIN A6    IOSTANDARD LVCMOS33 } [get_ports { vga_g[3] }]; #Sch=vga_g[3]

##---------------------------- VGA 蓝 ----------------------------
set_property -dict { PACKAGE_PIN B7    IOSTANDARD LVCMOS33 } [get_ports { vga_b[0] }]; #Sch=vga_b[0]
set_property -dict { PACKAGE_PIN C7    IOSTANDARD LVCMOS33 } [get_ports { vga_b[1] }]; #Sch=vga_b[1]
set_property -dict { PACKAGE_PIN D7    IOSTANDARD LVCMOS33 } [get_ports { vga_b[2] }]; #Sch=vga_b[2]
set_property -dict { PACKAGE_PIN D8    IOSTANDARD LVCMOS33 } [get_ports { vga_b[3] }]; #Sch=vga_b[3]

##-------------------------- VGA 同步信号 -------------------------
set_property -dict { PACKAGE_PIN B11   IOSTANDARD LVCMOS33 } [get_ports { vga_hs   }]; #Sch=vga_hs
set_property -dict { PACKAGE_PIN B12   IOSTANDARD LVCMOS33 } [get_ports { vga_vs   }]; #Sch=vga_vs

##------------------ 25MHz 像素时钟（100MHz 四分频）----------------
##  clk_div25 的分频触发器通过 BUFG 进全局时钟网络；
##  100MHz 与 pclk 是同源同步关系，用 create_generated_clock 约束。
create_generated_clock -name pclk -source [get_ports clk_100m] \
    -divide_by 4 [get_pins u_clk25/u_bufg/O]

##------------------------- 异步端口 ----------------------------
## PS/2 的两根线来自键盘（PIC24 转换），与 100MHz 无关，
## 模块内部先同步再采样，因此不需要跨时钟域时序分析。
set_false_path -from [get_ports { ps2_clk ps2_data }]

## 复位按钮是人工按键，没有确定的到达时间。
set_false_path -from [get_ports cpu_resetn]

##----------------------- 配置电压固定写法 ------------------------
set_property CFGBVS VCCO         [current_design]
set_property CONFIG_VOLTAGE 3.3  [current_design]
