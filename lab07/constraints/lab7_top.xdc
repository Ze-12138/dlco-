##=====================================================================
##  Lab7 上板验收 —— Nexys A7-100T 引脚约束
##  对应顶层模块 lab7_top.v（VGA 接口控制器显示静态图片）
##
##  端口对照：
##    clk_100m   -> 100MHz 板载时钟（E3）
##    cpu_resetn -> 红色复位按钮（C12，低有效）
##    vga_r[3:0] -> VGA 红色 4 位（电阻网络 -> 模拟电压）
##    vga_g[3:0] -> VGA 绿色 4 位
##    vga_b[3:0] -> VGA 蓝色 4 位
##    vga_hs     -> 行同步（低有效）
##    vga_vs     -> 场同步（低有效）
##
##  VGA 的 14 个引脚照讲义 7.2.1 图 7-4（Nexys A7-100T 的 VGA 连接示意图），
##  和 Digilent 缺省 XDC 里 "VGA Connector" 那一段一致。
##  每个颜色 4 位 + 板上的 4 级电阻网络（4k/2k/1k/510 欧）构成简易 DAC，
##  三种颜色各 16 级，合计 16x16x16 = 4096 色。
##=====================================================================

##----------------------------- 时钟 -----------------------------
set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { clk_100m }]; #IO_L12P_T1_MRCC_35 Sch=clk100mhz
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_100m }];

##--------------------------- 复位按钮 ---------------------------
set_property -dict { PACKAGE_PIN C12   IOSTANDARD LVCMOS33 } [get_ports { cpu_resetn }]; #IO_L3P_T0_DQS_AD1P_15 Sch=cpu_resetn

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
##  clk_div25 里的分频结果是普通触发器的输出，经 BUFG 进全局时钟网络。
##  它和 100MHz 是**同步**的（四分频），所以这里用 create_generated_clock
##  声明成派生时钟，而不是实验五那种 set_clock_groups -asynchronous。
##
##  和实验五一样，这两句**不能**包在 if 判断里：Vivado 的 xdc 解析器
##  不执行 if 分支，只会报一条 CRITICAL WARNING，create_generated_clock
##  根本没跑，pclk 就成了未约束时钟，而工程照样出比特流、不报错。
##  验证办法：实现之后 get_clocks 应该列出 sys_clk_pin 和 pclk 两条。
create_generated_clock -name pclk -source [get_ports clk_100m] \
    -divide_by 4 [get_pins u_clk25/u_bufg/O]

##------------------------- 异步复位 ----------------------------
## cpu_resetn 是人工按的复位按钮，直接接到触发器的同步复位端。
## 它不是时钟，也没有确定的到达时间，不参与时序分析。
set_false_path -from [get_ports cpu_resetn]

##----------------------- 配置电压（固定写法）------------------------
## 注意是 CONFIG_VOLTAGE（有 T），写成 CONFIG_VOLUME 会报
##   CRITICAL WARNING: [Netlist 29-177] Cannot set property 'CONFIG_VOLUME'
set_property CFGBVS VCCO         [current_design]
set_property CONFIG_VOLTAGE 3.3  [current_design]
