# 实验 07　VGA 接口控制器

[实验报告](report.pdf) · [学期目录](../README.md)

顶层模块为 lab7_top。

显示控制器产生扫描时序，图像通过 blk_mem_gen_0 读取。ip 目录保留工程 IP 配置和初始化位数据，已将 327,680 个 12 位 MIF 数据字按原地址顺序转换为 frame.coe。重新生成 IP 时选择 ip/frame.coe。

[设计文件](src/) · [引脚约束](constraints/)
