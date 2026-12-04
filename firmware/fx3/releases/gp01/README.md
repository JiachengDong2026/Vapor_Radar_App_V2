# FX3 GP01 固件下载与使用

| 用途 | 下载文件 | 大小 |
| --- | --- | ---: |
| USB Boot 调试，用 Cypress Control Center 加载到 FX3 RAM | [vapor_fx3.img](vapor_fx3.img) | 93,724 字节 |
| 用 SP20B 烧录 ST M24M01-DF EEPROM | [vapor_fx3_gp01_128k.bin](vapor_fx3_gp01_128k.bin) | 131,072 字节 |

两个文件包含同一版 GP01 固件。BIN 的前 93,724 字节与 IMG 逐字节相同，其余 37,348 字节填充为 `FF`。在 GitHub 文件页点击 **Download raw file** 下载。可在下载目录用 PowerShell 执行 `Get-FileHash .\vapor_fx3.img, .\vapor_fx3_gp01_128k.bin -Algorithm SHA256 | Format-List Path,Hash`，与 [SHA256SUMS](SHA256SUMS) 核对。

## USB Boot 加载到 RAM

1. Windows 主机准备 Cypress FX3 SDK 的 USB Control Center 和配套 USB 驱动。板卡断电设置为 USB Boot（PMODE = Z11），连接 USB 后上电。先让配套 FPGA BIT 运行并释放 FX3 复位，等 Control Center 显示 FX3 BootLoader。
2. 选中 BootLoader，使用 **Program → FX3 → RAM** 打开 `vapor_fx3.img`。下载后等待设备重新枚举，应用的 VID:PID 为 `04B4:00F1`。RAM 中的固件断电即失。
3. 核对版本可发 Vendor/Device 控制读请求，方向 IN，请求码 `0xB1`，`wValue = wIndex = 0`，长度 32 字节。返回的前 8 字节应为 `47 50 30 31 AC 10 00 00`，对应 GP01 和 GPIF 配置 `0x10AC`。切换到采集上位机前先释放 Control Center 占用的 USB 设备。

2026-09-18 的 USB Boot 实测完成 PING 往返，连续收到的 154 帧 CRC 全部通过。此处的 IMG 来自该次上板调试目录，并与 2026-09-23 正式重建的 IMG 逐字节一致。[固件来源记录](../../SOURCE_PROVENANCE.json) · [协议与端点](../../../../Docs/protocol/FPGA_HOST_PROTOCOL_V1.0.md)

## SP20B 烧录 128 KiB EEPROM

1. 本板使用 ST M24M01-DF 的 SO8 封装。按适配座的 1 脚标记放置芯片，在 FlyPRO II 选择 **ST → M24M01-DF [SO8-150]**，容量应为 **1 Mbit**。
2. 加载 `vapor_fx3_gp01_128k.bin`，格式选 Binary，文件与缓冲区起始地址均为 0。核对加载字节数为 131,072，FlyPRO 文件校验和为 `011B EBCDh`。
3. 选中 **A: EEPROM**，启用引脚接触检测，执行一次 **编程 + 校验**。以日志中的“编程完成”和“校验成功”为准。2026-12-03 用此文件烧录一颗 M24M01-DF，整片校验通过，计数为 PASS 1、FAIL 0。
4. 装回板卡时断电，按板卡原理图配置 I²C EEPROM 启动。上电并等待 FPGA 释放 FX3 复位后，可用上面的 USB 标识及 B1 请求确认 GP01 已启动。[历史断电启动与采集记录](../../../../Docs/MERGE_MANIFEST_20261004.md)

固件供本项目采用 Cypress FX3 的板卡使用。Copyright Cypress Semiconductor Corporation, 2010-2011. [Cypress 软件许可](../../LICENSE-CYPRESS.txt) · [依赖与重建步骤](../../README.md)
