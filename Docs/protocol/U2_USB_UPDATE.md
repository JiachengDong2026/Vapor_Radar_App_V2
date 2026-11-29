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
