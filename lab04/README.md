# 实验 04　寄存器组及存储器

[实验报告](report.pdf) · [学期目录](../README.md)

顶层模块为 lab4_top。

用寄存器组与存储器两条路径实现读写，比较输出，并观察数码管反馈。

[设计文件](src/) · [引脚约束](constraints/)

按顶层注释给出的初值补齐了 src/mem1.txt（00 至 0F）和 src/mem2.coe（F0 至 FF）。前者以 lab04 为工作目录，后者供 Vivado 的单端口 Block Memory Generator 初始化。请将 IP 命名为 blk_mem_gen_0，配置为 16 × 8 位、同步读延迟 1 拍，并启用 ena。
