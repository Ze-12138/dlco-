# 数字逻辑与计算机组成实验

吴东泽 · 2026 年秋季学期 · Nexys A7-100T

本仓库按实验编号整理设计源码、测试与 XDC 约束。每份报告可由下表直接打开。

| 实验 | 主题 | 顶层模块 | 报告 |
| --- | --- | --- | --- |
| [lab01](lab01/) | 选择器与编码器 | lab01 / exp1 / exp2 | [PDF](lab01/report.pdf) |
| [lab02](lab02/) | 带逻辑运算的简单 ALU | alu_top | [PDF](lab02/report.pdf) |
| [lab03](lab03/) | 多功能数字电子钟 | clock_top / timer_top | [PDF](lab03/report.pdf) |
| [lab04](lab04/) | 寄存器组及存储器 | lab4_top | [PDF](lab04/report.pdf) |
| [lab05](lab05/) | 移位寄存器及桶形移位器 | lab5_top | [PDF](lab05/report.pdf) |
| [lab06](lab06/) | 状态机及键盘输入 | lab6_top | [PDF](lab06/report.pdf) |
| [lab07](lab07/) | VGA 接口控制器 | lab7_top | [PDF](lab07/report.pdf) |
| [lab08](lab08/) | CPU 数据通路 | lab8_top | [PDF](lab08/report.pdf) |
| [lab09](lab09/) | RV32I 单周期 CPU | lab9_top | [PDF](lab09/report.pdf) |
| [lab10](lab10/) | RV32I 五级流水线 CPU | lab10_top | [PDF](lab10/report.pdf) |
| [lab11](lab11/) | 字符输入界面 | lab11_top | [PDF](lab11/report.pdf) |
| [lab12](lab12/) | 基于 RV32IM 的多媒体计算机系统 | hoshi_top / lab12_top / street_top | [PDF](lab12/report.pdf) |

## 使用说明

每次只选择一个实验目录建立工程，按对应引脚约束设置顶层。实验之间有同名模块。部分测试依赖外部 IP 或初始化文件，具体差异见各实验说明。早期源码的中文注释统一为 UTF-8。

[实验十二的处理器定向仿真](lab12/README.md#处理器仿真)可独立运行。该测试观察流水线转发优先级、加载暂停、多周期乘法和分支冲刷。

课程讲义、临时编译目录、厂商生成的专有 IP 实现和原始音视频不在公开仓库中。

Lab 04、05、09、10、11 的上板顶层使用 Xilinx BUFG，Lab 04、07 还需要分别配置各自的 Block Memory Generator。使用第三方仿真器时需准备相应的器件库或行为模型。
