# U2 启动区的 GP01 USB 更新（维护 ABI 1.1）

## 版本与入口

本功能基于 `1cb2923`。422Laptop3 在 Windows 命令行从仓库根目录运行 `host\update_u2.cmd --help`。正常流程需要把 FX3 连接从在用的上位机交给维护程序。`probe` 独占打开唯一的 `04B4:00F1` 接口，确认 EP0 B1 的 GP01 标识，随后通过 VLP1 bulk OUT `02`、IN `86` 核对维护签名、版本、启动槽大小和 U2 实际 JEDEC ID。旧版 `dab6d5d` 的首次接入需要用现有 3 MHz JTAG 流程，在停机窗口加载已签核的维护版 SRAM BIT。维护版固化后，可通过 USB 更新并通过主板电源循环启动下一版。

原理图第 3 页的 `U2 MT25QU256ABA8ESF` 使用 FPGA 配置专用 CCLK、FCS_B 和 DQ[3:0]。第 12 页 FX3 的自身启动 NOR 独立于 U2。维护 RTL 通过 STARTUPE3 驱动 U2，SPI 模式 0，单线发送和接收，SYS 100 MHz 分频得到 SCK 6.25 MHz。DQ0 为输出、DQ1 为输入、DQ2/3 置高。镜像自身使用 SPIx4 配置格式。设计参照 AMD XAPP1280 的配置后 Flash 访问方案。

## 命令与范围

使用现有系统源 ID 1、`READ_REG` 和 `WRITE_REG` 两种命令，保留 VLP1 的 CRC、序列号、应答状态和流帧边界。所有地址均为字节地址，下面各配置字宽 32 位。地址与镜像参数列于 `fpga/rtl/include/register_map.vh` 和维护寄存器 RTL。

| 地址 | 访问 | 定义 |
|---|---|---|
| `A000/A004` | R | 签名 `55325550`、ABI `00010001` |
| `A008/A00C/A010` | R | 状态、JEDEC `20BB19`、可写长度上限 `01680000` |
| `A014/A018` | R/W | 本次目标末地址（不含，64 KiB 对齐）、当前块地址（2 KiB 对齐） |
| `A01C` | W/R | 写 1 探测、2 读、3 擦扇区、4 写块。读取完成计数，每条已接受操作结束加一 |
| `A020/A024` | W/R | 写 `55324152` 开启已授权会话，写 0 解除。`A024` 返回最近 SPI 状态字节 |
| `A060–A07C` | W | 八个大端顺序凭据字。硬件计算 SHA-256 并比对板级摘要 |
| `A800–AFFC` | R/W | 共 512 个小端数据字。编程前必须连续写满，随后每次处理八页 |

状态位从低到高为忙、写会话、启动完成、停机条件。位 `[23:16]` 返回 1 器件不匹配、2 Flash 标志异常、3 停机条件或授权失效、4 忙超时、5 写使能缺失/条件失效、6 控制器状态错误。正在擦写时读取状态，检查完成计数和失败状态后才能推进。寄存器不提供任意 SPI 命令。使用独立四字节指令 `13/12/DC`，每次编程 256 字节，擦除 64 KiB。仅允许对启动槽 `[0,0x01680000)` 的已声明范围执行擦写。上限取自同板前次 360 个扇区的验收布局。旧镜像尾部留在原位。

Windows 凭据用当前操作者 Windows 帐户的 DPAPI 保护，默认位置是 `D:/Project/Test/fx3_u2_credentials/operator.dpapi`。源代码保存其 SHA-256 摘要。每次写入前主机重新验证 17 个控制字和 RTL 停机标志。访问 USB 的维护主机和操作者凭据属于同一个受信现场环境，凭据通过本地 USB 发送。主机发布清单 SHA-256 由操作者从审核通过的独立发布记录取得。

## 现场使用

1. 确认同一块板、写入历史和可恢复文件。`flash-before.bin` 对应首次编程前的全 `FF` 状态。已验收的 `flash-preserved.mcs` 可通过原 3 MHz JTAG 流程恢复桌面版。两者位于 `D:/Project/Test/dab6_flash_20261129_1758/`。操作前保存现场参数，现场停采停输出并释放 FX3。
2. 从正式构建的同一 routed DCP 导出压缩 SPIx4 BIT、MCS 和 BIN。`package_release.py` 接受签核 JSON、导出日志、导出目录和源提交，核对时序/CDC/路由字段、BIT 散列、DCP、压缩设置与各文件的逐字节对应。审核本版 RTL 含同一维护 ABI，记录生成的 `release.json` 的摘要。
3. 首装 SRAM 引导后运行 `probe`，再用 `inspect` 读桌面版启动区的四个 2 KiB 块，覆盖 16 MiB 地址边界两侧。交接窗口内核实每个对照结果。更新操作按完整 MCS/BIN 及其 SHA 载入镜像，末扇区按先前同板记录保留，并对其涉及的原块实际读回。每扇区先擦，再按块上传、按页写入及轮询状态。
4. 最后一次从地址 0 起读完所有目标扇区，逐字节比较，记录准备、传输、擦除、页编程、校验与总耗时。编程完成后以 JTAG 的 `boot_hw_device` 或主板断电重上从 Flash 配置，检查 DONE/EOS、BOOT_STATUS 及 `probe`。下次更新使用本次成功日志所列 `--installed-slot` 和 `--installed-sha256` 代替首次桌面版模型。该模型由已校验目标与之前记录的槽尾组成。

```text
host\update_u2.cmd probe
host\update_u2.cmd inspect --recovery-mcs D:\Project\Test\dab6_flash_20261129_1758\flash-preserved.mcs
python host\u2_update\package_release.py QUALIFICATION_JSON EXPORT_LOG EXPORT_DIR --revision FULL_SOURCE_COMMIT
host\update_u2.cmd update --physical-board BOARD_INVENTORY_LABEL --board-path "PATH_FROM_PROBE" --manifest EXPORT_DIR\release.json --manifest-sha256 REVIEWED_DIGEST --factory-backup D:\Project\Test\dab6_flash_20261129_1758\flash-before.bin --recovery-mcs D:\Project\Test\dab6_flash_20261129_1758\flash-preserved.mcs --log NEW_RUN.jsonl
```

### 复用最近一次完整 Verify

`--physical-board` 填现场资产标识。操作者查过该板的 USB 与 JTAG 写入记录，确认目标区自最近成功 Verify 后未再写入且启动正常时，加 `--unchanged-since-verify`。工具在持有独占 USB 句柄时读取 `%ProgramData%/VaporRadar/U2/` 中本机最近一次写入记录，核对原始日志 SHA-256、资产标识、接口路径、JEDEC ID、起点、扇区对齐长度及含保留尾部的完整目标摘要。原日志必须记录一次通过的全区读回、相同的读回摘要和足额的读回字节数。全部匹配时，`prior_verify` 引用原日志，本次 `verify_source=prior_full_readback`、`programmed_bytes=0`、`verified_bytes=0`。该分支在读 Flash 内容、解锁或发送擦写命令前返回。

写入前先将本机记录置为在写。完整读回比对完成、日志落盘后才登记新的成功记录。中断、记录缺失、摘要不符或现场未确认外部写入历史时，按原流程检查可恢复数据，执行一次实际擦写及全目标读回，成功日志使用 `verify_source=device_full_readback`。交接时核实同板备份及当前槽模型，未知区先重新备份。

## 中断恢复

本方案就地更新一个启动槽。桌面版压缩载荷 17,025,632 字节，32 MiB 芯片容不下两份同等大小镜像。USB 断线时已发出的单次擦除或 2 KiB 操作会结束，主机停止发出后续命令。约 2.68 秒空闲后 RTL 解除写会话。保留日志并保持供电。部分擦写后按现有 JTAG 恢复流程回刷 `flash-preserved.mcs`、全目标校验、自主启动，然后再由签核维护 SRAM 引导重新开始。写入中掉电也走此恢复路径。恢复文件携带物理启动数据；PC 上的参数快照另行读取和恢复。

## 2026-11-29 首装准备记录（北京时间）

实现 `9642589599467d3c5953b19659632c2f97c9ba50`，发布工具版本 `67025a2877d928147e7ef7956400cc720affa8c2`。Vivado 2025.1 从正式源文件构建，283,977 条可布线网络全部完成，0 条路由错误。最终 WNS +0.097 ns、WHS +0.010 ns，CDC 清单 2 项完全匹配，网表结构检查通过，12 项总线偏斜的最小裕量为 7.962 ns。完整 XSim 回归 122/122，主机假设备测试 5/5，公共 Vivado 验证和静态回归通过。

| 本机发布件 | SHA-256 |
|---|---|
| 签核 SRAM BIT | `ecf90632f3735f01d38ffa18c8b0db0ccc0676ab1014894b794d43994eacf64d` |
| 同次 routed.dcp | `92e03af6df52c877526585a49e307e7009f3410defb612389a1cff0bbed20480` |
| 压缩 SPIx4 BIT | `19bcfe752d768f2c91ecd1ea5ffc96da9899e4d2a903443200b8eec1621b9b3e` |
| 可传输的 BIN 载荷 | `5ff6028d73e27702fe6645d64565aad288f4060c59bbd75539c064341d753f25` |
| MCS | `99a280371062b1186b6def33c0390d0cc718bcd95602b405c8730114c77b5e94` |
| `release.json` | `52e3aea59f20b9fe765027ab438e7beb1b58668d3834db374ba63f6cb25f36ba` |

产物位于 `D:/Project/Test/fx3_u2_20261129b/` 的 `full_build/` 和 `compressed/`。MCS 解码与 BIN、压缩 BIT 载荷逐字节一致。BIN 长 17,614,572 字节。按已验收桌面版启动内容计算，目标为 `[0,0x010D0000)`，共 269 个 64 KiB 扇区，末扇区保留 14,612 字节，完整目标摘要为 `ed51cd044ae75a25e92549e375e9dc9a6fa2fad312f199173019fa61583d689d`。此摘要来自离线拼接，供实板读回比对。

21:36:23 原控制端记录正常退出。21:45:22–25 通过独占 FX3 句柄只读复核系统 ID `0x00010101` 并保存 190 个参数。全局 `0x0004=1`、DAC2 `0x3104=1`，WMS2 计数 `207266→207466`，DAC2 `1036322984→1037325626`，AI8 `8752→8760`。板上采集和输出仍活动，读完已释放句柄。首装待原控制端完成停采、停输出和交接。现有整镜像实测基线为同板 JTAG 的 360 扇区擦除、编程及一次 Verify 共 29 分 53 秒。USB 的实际擦写、全区读回、自启动及下次 USB 更新能力待实测。

## 2026-11-30 维护 SRAM 首装实测（北京时间）

10:37:56–58 在 422Laptop3 独占打开 GP01，系统 ID 为 `0x00010101`。17 项控制均为零，间隔约两秒的 10 项计数均为零，已保存 190 个参数字。原应用读取维护入口 `0xA000` 返回协议状态 5。

同一 `04A4E093` 器件、实测 TCK 3,000,000 Hz。依次用上表的签核原生 BIT、同一 DCP 的较短压缩 BIT 各作一次 SRAM 引导。每次下载前 `CONFIG_STATUS=0x109079FC`，首个错误均为 `[Labtools 27-3165] End of startup status: LOW`，随后间隔一秒两次均读到 `0x1080190C`。每次均通过 `boot_hw_device` 从既有 U2 重配置恢复应用。U2 擦除 0 个扇区、写入 0 字节。本次 USB 全区读回和耗时仍待首装成功后实测。

同次 3 MHz 单器件 BYPASS 校准符合一位延迟，首尾 IDCODE 相同；8 MiB 已知数据共 512 个块，8 个块读回不匹配。这个读数确认当前端到端 JTAG 传输有误，具体物理故障点待定位。下一步请现场重插板端 JTAG 或换用已知良好短线，再以同一长回环检查链路。

10:45:55 独立读回原 Flash 应用 `CONFIG_STATUS=0x109079FC`、DONE/EOS=1、`BOOT_STATUS=0x00000001`。10:48:34–36 最终 FX3 系统 ID 为 `0x00010101`，17 项控制为零、10 项计数均稳定为零，150+40 个现场参数与本次交接快照逐字一致，JTAG 和 FX3 句柄已释放。原始日志位于 422Laptop3 的 `D:/Project/Test/fx3_u2_20261129b/board/firstinstall-20261130/`，交接和恢复快照在其上一级目录。

## 2026-11-30 首次通过 FX3 完整更新 U2（北京时间）

现场重插原线后，桌面 `dab6d5d` 在打开目标后读回 3 MHz，首次 SRAM 下载 7/7 项通过，耗时 148.2 秒。随后同频加载上表签核的压缩维护 BIT，DONE/EOS 均为 1，系统 ID 为 `0x00010101`。维护 ABI `0x00010001`、JEDEC `20 BB 19` 均匹配，四个 2 KiB 对照块含 16 MiB 边界两侧，均与恢复文件相同。

17:10:40 启动 USB 首装。目标 `[0,0x010D0000)` 共 269 个扇区，实际编程和读回各 17,629,184 字节，末扇区保留 14,612 字节。全区逐字节通过，实读 SHA-256 为 `ed51cd044ae75a25e92549e375e9dc9a6fa2fad312f199173019fa61583d689d`。准备 1.43 秒、上传 3.07 秒、擦除 31.15 秒、编程 52.25 秒、完整读回校验 33.86 秒、端到端 121.87 秒。既有 3 MHz JTAG 的 29 分 53 秒测自 360 扇区桌面镜像，两次目标长度不同。

在 PowerShell 中，向 `.cmd` 转交包含 `&` 的设备路径时首次调用被拆成多段，在参数解析时退出。实板成功入口为直接调用 `python host/u2_update/update.py update`，逐个传入同一组参数。只读 `probe` 和 `inspect` 也可使用 `.cmd`。

17:13:38 通过 `boot_hw_device` 从 U2 重配置，读回 `CONFIG_STATUS=0x109079FC`、`BOOT_STATUS=0x00000001`。随后系统 ID、维护 ABI 和 JEDEC 均通过。将唯一不同的参数 AI8 扫描模式 `0x6668` 从启动默认值 1 恢复为 0。17:14:29 复核 190/190 个参数与首装前一致，17 项控制及 10 项计数保持为零。已通知现场执行主电源冷启动。现场 JSONL 和已验证的槽备份位于 `D:/Project/Test/fx3_u2_20261129b/board/reseat1704-20261130/`。

## 2026-11-30 主电源断电后的维护镜像冷启动验收

现场确认主板已断电再上电，具体上电时分未报告。北京时间 17:23:49，422Laptop3 首次经 JTAG 读到 `IDCODE=04A4E093`、`CONFIG_STATUS=0x109079FC`，DONE 引脚和 EOS 均为 1。`BOOT_STATUS=0x00000001`，启动记录 0 有效，回退位和 CRC 错误位均为 0。结合首装时的完整目标区读回，本次物理冷启动通过。

17:24:09–11，FX3 独占读取系统 ID `0x00010101` 和断电前快照的全部 190 个参数字。维护探测返回 ABI `0x00010001` 和 U2 JEDEC `20 BB 19`。冷启动首读与断电前有 189/190 个参数字相同，唯一差异为 AI8 扫描模式 `0x6668`，断电前为 0，冷启动为 1。

在全局和 AI8 使能均为 0 时将 `0x6668` 写回 0。17:24:27 再次读回，190/190 个参数字逐项相同，17 项控制均为零，10 项计数间隔两秒均保持为零。JTAG 与 FX3 句柄已释放，上位机可重连。原始证据位于 422Laptop3 的 `D:/Project/Test/fx3_u2_20261129b/board/cold-u2-20261130/`，包括 `cold.log`、`initial.json`、`probe.txt` 和 `final.json`。


### USB backend discovery

host/u2_update/gp01.py automatically supports enabled FX3 interfaces using WinUSB ({F8F79424-22D5-4531-AEAE-8EBE7CE62A3D}) or Cypress cyusb3.sys ({AE18AA60-7F6A-11D4-97DD-00010229B959}) without switching drivers.
