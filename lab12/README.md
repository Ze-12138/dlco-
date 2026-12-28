# 实验 12　基于 RV32IM 的多媒体计算机系统

[实验报告](report.pdf) · [学期目录](../README.md)

顶层模块为 hoshi_top / lab12_top / street_top。

星夜花火由三个独立配置组成。桌面负责启动与媒体读取，游戏镜像提供处理器终端与节奏游戏，漫步镜像实现定点投影。

## 处理器仿真

在本目录下使用 Icarus Verilog 运行独立测试。指令直接存放于测试台内，无需外部 ROM。

~~~sh
cd src/game
iverilog -g2012 -o run.vvp rv32ip.v rv32_muldiv.v ../sim/game/tb_pipeline.v
vvp run.vvp
~~~

预期汇总行为 `PIPELINE PASS stores=2 load=1 mul_wait=3 branch=1`。

## 源码索引

- [桌面](src/home/)包含 SDHC、FAT32、媒体控制器与视频解码。
- [游戏](src/game/)包含 RV32IM、DDR2 帧缓存接口和外设控制。
- [漫步](src/walk/)包含视线生成、定点投影与场景渲染。
- [共享配置](src/shared/)、[测试台](src/sim/)及[约束](src/constraints/)按用途分组。
- [固件](firmware/)包含启动程序、链接脚本、终端命令、游戏与硬件自测代码。[视频参考实现](media/codec.py)可与硬件解码器对读。

## 构建范围

三套镜像分别建工程，带 SystemVerilog 文件头说明的 .v 需启用相应语言模式。此处保留公开版源码与报告，未收录厂商生成的 MIG 实现、歌曲及其音序、原视频、完整 ROM 和板卡配置文件。完整构建仍需相应的 IP 与初始化资源。
