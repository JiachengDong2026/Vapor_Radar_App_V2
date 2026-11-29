# AI-8288 扫描固件验收记录 · 2026-11-28

## 版本及接口

422Laptop3 (`LAPTOP-422-03`) 的固件 `origin/HEAD` 指向 `main`。本轮从 `0ed60bd34a21bfab251bc32b48af91ea40903ac3` 开始，在 `Winter-And-You-Gone/ai8-scan-board-verification` 交付。为保留该机程序发布目录中 `dab6d5d` 版本的参数邮箱，将位于基线之后的 `45380ab`、`dab6d5d` 快进整合。扫描修改 `1fd025e`，`7662ec4` 修正 Vivado 对含空格工作树路径的文件列表解析。最终实现输入版本 `11864af624d715af4ed367877942878e6a77ea0e` 同时覆盖 USB FIFO 双向 Gray 同步器的保持修复。原主工作树保留。

上位机依据为 VaporView `5c24158b0deb0c35a0e534396ee982caa45997c5` 的 `docs/fpga_pending_firmware_adaptation.md`。与此次 fetch 后 `origin/main` 的文件 blob 相同 (`a9faa1e42e1adec2135d168f9a0b23268fabd8ff`)。宇电 AI-8 系列手册第 7 节（印刷页 38–44）给出 RS485 通讯、PV/SP 等地址、合并状态字的奇偶通道位置及写入限制。FPGA 的扫描周期和缓存接口定义见[扫描接口修订](AI8_SCAN_CONTRACT_20261114.md)，参数事务地址范围及独立读回规则见[参数邮箱](AI8_PARAMETERS_20261116.md)。

## 验收结果

| 项目 | 结果与证据 |
|---|---|
| 静态检查和公共模块 | `check_baseline.py` 输出 `BASELINE_STATIC_CHECK_PASS`。Vivado 2025.1 build 6140274，公共 behavioral 仿真、综合和报告入口输出 `PREDEV_COMMON_V12_VIVADO_CHECK_DONE`。 |
| 全量回归 | `alltests/results.json` 中 119/119 项 XSim PASS。最终加强的 `tb_ai8_scan` 在 `window/` 独立重跑 PASS。 |
| 复位、能力、主机写回 | XSim `tb_ai8_scan` 在首次配置写入前读取 `0x6668=1`、`0x6604=0`、`0x66FC=0x0F`。在显式单通道模式执行 AI8 软复位后再读 `1`，随后禁用态写 `1` 并读回。 |
| 默认扫描、周期、缓存 | `tb_ai8_scan` 跳过 `0x6668` 写入，2 MHz 逻辑时钟、`0x662C=1 ms`，连续两轮 CH1–CH8。检查实际 FC03 地址、schema3 通道号、CH1 完成间隔 2000–2010 拍。第二轮 CH4 注入超时，检查缓存及后续推进。经 `0x6698` 逐路选取 `0x66A0..0x66B4`，与同一条记录中的质量、PV/SP、SV/OP、状态和 64 位时间戳比对。 |
| 扫描交错命令 | XSim `tb_ai8_parameters` 验证 CH5 参数读写、独立读回、不匹配、互斥、超时及取消。`tb_ai8_parameter_uart` 验证 UART/Modbus。`tb_ai8_scan` 在扫完 CH8 的间隙定向设 CH7、独立读回后检查下一路为 CH1。 |
| 单通道 | `tb_ai8_scan` 验证显式单通道下 `0x661C=8` 后首个 SP 地址为 7。旧板验收要求使用未声明 Ai8Scan 的镜像及上位机实际命令记录，待取得相应设备。 |
| 现场 | 只读 JTAG 清点得到唯一电缆 `13620207920cf6`、唯一器件 `xcku11p_0`、IDCODE `04A4E093`。Vivado 目标 `xcku11p-ffva1156-2-i`。Windows 看到了 Xilinx USB Cable，但 GP01 FX3 `04B4:00F1` 的 WinUSB 接口枚举为 0。PCB 修订、当前 SRAM 镜像、输出及 AI-8 型号、接线和实测温度待核实。 |

## 现场续验

按现场负责人更正的顺序，在 422Laptop3 接好数据 USB，先经 JTAG 将签核 BIT 加载至 SRAM。确认 DONE/EOS 后枚举 FX3 并独占接口，先读 `0x6668`，然后读取能力、扫描配置、可读设温、输出及采集状态。首轮跳过主机模式写入，留存多轮 schema3 原帧，按通道、计数及完成时间戳与寄存器窗口配对。选安全的已接通道做可恢复的设温和参数页读写，核对独立读回并恢复所有暂改项。另测 AI8 软复位和主机写 `1` 后读回。SRAM 重配与实际断电启动分别记录。上表及原始枚举日志记录的是早期只读清点。

外部原始证据位于 `D:/Project/Test/ai8_boot_20261128/`。`inventory.log`、`usb-before.json`、`fx3-before.txt` 记录现场枚举，`window/` 包含最终缓存窗口及交错设温测试，`common3/` 保存公共报告。历史发布目录中旧 BIT 的哈希不能用作本次实现或实板的标识。

## 整机签核与 BIT

- `build4/build_result.json` 记录 `FULL_SYSTEM_BUILD_PASS`、退出码 0、构建期间输入变动 0 项。最终 282705/282705 条网线全部布通，routing errors 0。WNS +0.019 ns，TNS 0，WHS +0.010 ns，THS 0。DAC 管脚最小裕量 7.283 ns，AD4630 管脚最小裕量 3.585 ns。
- CDC 端点与项目基线精确匹配 2/2，含既有 CDC-10 Critical 复位路径和一条 CDC-3 Info。最终布线网表复核输出 `FORMAL_CDC_NETLIST_REVIEW_PASS memory_entries=0 reset_entries=1`。12 项 bus-skew 检查最小裕量 +7.991 ns。
- BIT 位于 `D:/Project/Test/ai8_boot_20261128/build4/full_build/vapor_lidar_top.bit`，SHA-256 为 `bb7a14bbfad71ea7f0ead787b9cee27ae04a30966186969814b26ca684034882`。首次实现 `build3` 在反向 FIFO 保持路径处停止，原始失败报告留存。修订脚本按 TX/RX 的源、目的时钟校验两个方向的 Gray 指针及同步级，本轮 `build4` 从源码重新综合、布局、布线并通过原有门槛。

## 现场续验结果（2026-11-28 北京时间 23:51–23:56）

**实板阻塞在 FPGA 配置启动阶段。** 负责人已连接 FX3 数据线。422Laptop3 上两次向目标 SRAM 下载签核 BIT，Vivado 两次均报 `Labtools 27-3165 End of startup status: LOW`。

| 核对项 | 实测及证据 |
|---|---|
| 交付标识 | 远端交付分支测前为 `04e369b1`。复算 build4 BIT 的 SHA-256 与上节一致。`source_inputs.json` 的 134 项输入逐项与 `11864af6` 对比均匹配（允许 Git 文本行尾转换）。原产物直接使用，基线静态检查再次通过。 |
| JTAG | Vivado 2025.1，电缆 `13620207920cf6`，单器件 `xcku11p_0`，IDCODE `04A4E093`。默认 6 MHz 下载报 EOS LOW。随后硬件读回 `CONFIG_STATUS=0x10801904`。3 MHz 重试后读回 `0x1080190C`，`BOOT_STATUS=0x00000000`。两次状态均为 EOS=0、内部 DONE=0、DONE pin=0、INIT_B pin=1、CRC/IDCODE/security/bad-packet 错误位均为 0。两次读数间 DCI_MATCH 由 0 变为 1。 |
| USB | 3 MHz 下载结束后 Windows 在场 USB 设备中可见 Xilinx JTAG 和 CH340，未出现 `04B4:00F1`。GP01 WinUSB 接口 GUID `{F8F79424-22D5-4531-AEAE-8EBE7CE62A3D}` 的 enabled 枚举为空。系统留有两条 FX3 历史记录，均为 `IsPresent=False`、驱动 `WinUSB/oem48.inf`。当前无法发起 GP01 控制传输或 VLP1 数据交换。 |
| 恢复镜像与退出状态 | 桌面发布指针指向 `2026-11-26_PPS_AI8参数_dab6d5d`，本次复算恢复 BIT 的 SHA-256 为 `870364e37d6a4471570289e3a8518edd88a4af6f26da1b33833b5afb61c6adbb`。同机既有 `D:/Project/FPGA_Programmer/logs/20261128_234816_675123/session.log` 显示该 BIT 在本次操作前也报 EOS LOW。23:56:08 下载进程退出，JTAG 已释放，最后目标配置未完成，无已确认运行的 SRAM 镜像。整个续验仅向 SRAM 尝试下载，Flash 和 FX3 EEPROM 均未写入。 |

实板首次模式读数、能力及采集/输出寄存器、原设温、连续八路帧、通道缓存/时间戳、整轮周期、显式模式写回、软复位及交错命令均未取得。没有发出主机测量、设温、输出或参数写命令，无法确认各路传感器的接线或温度。本次只识别到上述一台 JTAG 目标，旧板兼容性仍待具备相应设备时验证。

现场下一步是在负载安全时给 FPGA 主板完整断电再上电，确认主供电及配置跳线与曾成功的设置一致，随后重试同一 BIT 并读 DONE/EOS。原始证据位于 `D:/Project/Test/ai8_boot_20261128/board_2350/`，含 `hashes.json`、`source_check.json`、`program.log`、`retry3m.log`、`usb-post-retry.json`、`driver.json` 及 `fx3-after.txt`。

## 主板断电重启后的同板对照（2026-11-29 北京时间）

负责人确认主板已完整断电再上电。两次测试均使用 422Laptop3、同一条 JTAG 电缆 `13620207920cf6`、同一器件 `xcku11p_0 / 04A4E093` 和 6 MHz 时钟。两份 BIT 在各自下载前均重新校验了上文的 SHA-256。

| 测试顺序 | FPGA 实测结果 | FX3 实测结果 |
|---|---|---|
| 上电后首次读回，随后下载 build4 | 首次 `CONFIG_STATUS=0x1080190C`。下载返回 `Labtools 27-3165`，结束后仍为 `0x1080190C`。 | 下载前 Windows 在场 USB 列表中无 `04B4:00F1`，下载后 GP01 enabled 接口数为 0。 |
| 同板下载恢复 BIT `dab6d5d` | 下载前、后均为 `0x1080190C`，返回同一 EOS LOW。该 BIT 在 11 月 28 日 13:24 启动的现场会话中七项配置检查全部通过，日志为 `D:/Project/FPGA_Programmer/logs/20261128_132405_349046/session.log`。 | 下载后 GP01 enabled 接口数仍为 0。 |

两份镜像均读回 EOS、内部 DONE、DONE 引脚为 0，启动状态机停在 `000`。INIT_B 内部及引脚为 1，CRC、IDCODE、security、bad packet 错误位均为 0，`BOOT_STATUS=0x00000000`。两次下载之间，经 JTAG 读得 SYSMON 温度 33.9 °C、VCCINT 0.847 V、VCCBRAM 0.847 V、VCCAUX 1.796 V。这些是一次采样值，下载期间的瞬态仍未知。

当前可将阻塞定位到两个镜像共用的配置过程。最小现场排查动作是检查并重新插牢**板端 JTAG 下载接头**，确认插接方向、接地及针座接触后，再用恢复 BIT 检查 DONE/EOS。若条件允许，可使用另一条已知正常的下载线做单变量对照。现有数据不足以指定故障元件。

最后一次尝试的是恢复 BIT。00:09:54 Vivado 完成关闭目标并退出，最后读回仍为 EOS/DONE=0。没有取得可确认的运行镜像或 GP01 句柄。此次无主机设温、参数、采集或输出写入，未写 Flash 或 FX3 EEPROM。`0x6668` 首读、八路 schema3 连续轮次、各通道缓存及时间戳、整轮周期和实物设温仍待配置成功后测量。

原始证据位于 `D:/Project/Test/ai8_boot_20261128/board_postcycle_20261129_000507/`。`postcycle.log` 和 `recovery.log` 含两次下载前后完整配置状态，`diag.log` 含 SYSMON 读数，`fx3-after.txt`、`fx3-after-recovery.txt`、`usb-final.json` 保存 USB 枚举。

## 2026-11-29 最终实板验收

**签核 build4 的复位默认扫描、连续八路遍历、schema3 缓存与时间戳通过。现场仪表通信可靠性仍未通过。** 本节更新前述 EOS LOW 后的现场状态，时间均为北京时间。

### 镜像、JTAG 与数据链路

- 桌面恢复镜像在 `20261129_001703_487925` 仍报 EOS LOW，后续 `20261129_003851_366293` 的同一恢复镜像通过七项配置检查。接手后只读 JTAG 得 `CONFIG_STATUS=0x109079FC`，FX3 `04B4:00F1` 已启用，GP01 控制及 bulk 寄存器命令应答正常。恢复镜像首读 `0x6668=0`、`0x66FC=0x0F`。
- 核对 build4 SHA-256 `bb7a14bbfad71ea7f0ead787b9cee27ae04a30966186969814b26ca684034882` 后，经电缆 `13620207920cf6` 下载至 `xcku11p_0` 的 SRAM。EOS、内部 DONE、DONE 引脚均为 1，CRC、IDCODE、安全及坏包错误位均为 0。FX3 重新枚举后，首条主机寄存器命令读 `0x6668=1`，第二条读 `0x66FC=0x0F`，随后读 `0x6604=0`。首组扫描直接写 enable。
- XSDB 独占扫描链进行 BYPASS 移位。链上只有 `04A4E093`，IR 长 6，全 1 选择 BYPASS。6 MHz 和 3 MHz 均以 32 位标记验证 Capture-DR 初值为 0、响应延迟恰为一拍。每档分别比较 **524,288 位，误码均为 0**，包含交替位、连续相同位及伪随机位流。初版 33 位探针返回字节补齐数据，改用整字节移位并校验尾部，探针填充未计入误码。结束后读回 IDCODE `04A4E093`，恢复原始 6 MHz 并释放扫描链。诊断只选用 BYPASS 和 IDCODE。此结果覆盖测量时段的串行移位路径。早期 EOS LOW 的原因仍未知，CON13 VREF、供电轨和负载瞬态均未实测。

### 八路计数与整轮周期

站号 1，19200/8N1，超时 200 ms，最多重试一次。表中每格是完整仪表快照成功数 / 通信失败数。各轮中的通道顺序均为 CH1→CH8，包括失败通道。时间来自帧内 100 MHz 硬件时间戳。

| `0x662C` 目标整轮周期 | CH1 | CH2 | CH3 | CH4 | CH5 | CH6 | CH7 | CH8 | 总成功/失败 | 相邻 CH1 完成间隔 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1000 ms，5 轮 | 3/2 | 3/2 | 1/4 | 2/3 | 1/4 | 1/4 | 2/3 | 3/2 | 16/24 | 1400.736、3389.923、3147.116、2597.559 ms |
| 6000 ms，4 轮 | 4/0 | 3/1 | 3/1 | 3/1 | 4/0 | 4/0 | 4/0 | 3/1 | 28/4 | 5999.863、6002.207、5999.863 ms |

1 秒配置的 24 次失败含 21 次超时和 3 次 UART 错误，6 秒配置的 4 次含 3 次超时和 1 次 UART 错误。帧 `device_status=1` 表示在线成功，`2` 和 `10` 分别编码离线、transport 1（超时）和 5（UART）。两次保存的 USB 流含 752 和 926 个完整 VLP1 帧，CRC 错误和失帧字节均为 0，AI8 FIFO drop 均为 0。轮询取得完整快照需要七次 FC03，超时及重试占用轮内时间。1 秒目标在本次四个间隔均超期。6 秒设置三次接近目标，标记为各路事务完成时刻，当前没有 CH1 开始沿测量。

两组分别停测后，逐路读取 `0x6698` 所选的 `0x66A0..0x66BC`，共 **16/16 个窗口**与对应末帧的质量、PV/SP、SV/OP、host/control/alarm、64 位时间戳及本轮组成功/失败计数一致。72 条记录的 schema、顺序和本路成功计数均核对通过。

### 仪表读数、设温与退出状态

- 八路实读设温依次为 20、20、26、23、30、25、20、20 °C。成功快照中 CH3 为 25.0 °C，CH5 为 23.8–23.9 °C，两路输入错误位均清零。CH1、2、4、6、7、8 成功通信时显示 PV 原码 9110 且输入错误位置位，这六路温度无效。可确认仪表报告输入错误或超量程，实物探头有无及接线仍需现场核对。各路均出现过 host 全局报警位。
- 扫描中通过参数邮箱 FC03 读取 CH5 的 SP 字地址 `0x0004`，得原码 300。邮箱写入同一原值，随后独立读回 300。定向设温接口对 CH5 提交同一原值，确认计数 0→1，请求和仪表读回均为 300，再次通过邮箱独立读回 300。该组原帧顺序为 CH1…CH8、CH1…CH3。覆盖原值写回及扫描衔接，实际温控响应和更改设温后的动态过程待测。
- 显式单通道读回模式 0、通道 8，捕获 3 条 schema2。AI8 局部复位后模式=1、enable=0，禁用态显式写模式 1 并读回 1。缺少未声明 Ai8Scan 的旧板实物组合，旧板主机兼容流程仍待验证。
- 最终 SRAM 为本次签核 build4。AI8 关闭，周期恢复 1000 ms，通道及缓存选择恢复 1，定向通道恢复 0，设温影子恢复 250，参数地址和值恢复 0。全局控制以及已抽读的两路 WMS、DAC、ADC、DLIA 控制地址均为 0。诊断计数、最近参数结果及 sticky 状态保留测量痕迹。USB 句柄及 JTAG 目标已释放，Flash 和 FX3 EEPROM 未写入。

**仍需现场定位仪表通信失败。** 在相同接线下以逻辑分析仪同时抓取 RS485 收发方向控制和收/发数据，保留一次失败 FC03 前后的帧与间隔，再与当次通道、超时或 UART 错误对应。两组结果显示失败率随工况变化，现有帧不能区分从站迟答、线路问题或收发时序问题，尚无足以指定 RTL 修改的证据。

原始证据目录为 `D:/Project/Test/ai8_boot_20261128/bypass_20261129_0026/`。镜像和首读见 `build4.log`、`build4-first.json`，BYPASS 见 `bypass_aligned.tcl`、`bypass_aligned.console`。两组原帧分别为 `rounds.bin`、`longrounds.bin`，同名 JSON 含各次命令、快照及缓存，`rounds-checked.json` 和 `longrounds-checked.json` 含逐路离线核对。兼容模式、原值写回及最终读回见 `extra.json`、`same-sp.json`、`final-state.json`。

## 2026-11-29 AI8 总线时序诊断

### 诊断前现场读回

422Laptop3 通过电缆 `13620207920cf6` 读到唯一 `xcku11p_0`，IDCODE `04A4E093`，`CONFIG_STATUS=0x109079FC`，EOS、内部 DONE 和引脚 DONE 均为 1。与前次验收使用同一 FX3 实例 `04B4:00F1 / 5&5aad050&0&2`，GP01 和 bulk 寄存器读应答正常。Vivado 枚举到 0 个 ILA，`PROBES.FILE` 为空。签核 build4 的实现产物中也没有 ILA。配置状态和器件 ID 本身不能提供运行 BIT 的 SHA-256。

02:04:33 停机复核时，全局、双 WMS、双 DAC、双 ADC、双 DLIA 和 AI8 的十个 CONTROL 都读为 `1`。随后间隔约 2 秒再次读取，两路 WMS 周期计数各增加 201，两路 DAC 写入计数各增加 1,003,788，两路 ADC 采样计数各增加 2,007,578，AI8 成功计数 `0x6644` 增加 7。以上读数表明该板当时仍在采集和输出。保存的现场记录位于 `D:/Project/Test/ai8_ila_20261129/`，包括 `inventory.log`、`stopped.json`、`idlecheck.json` 及 150 个参数和状态字的 `settings.json`。

原理图第 14 页中 U55（SP3485EN）的低有效 `/RE` 与高有效 `DE` 接同一方向控制线。经 U65 电平转换后，FPGA 方向信号高为发送、低为接收。ILA 的接收探针位于 FPGA 的 RX 同步器后，A/B 差分电压及远端仪表引脚属板外观测点。

现场授权 422Laptop3 接手后，复查发现双 DAC enable 已为 0，两路 ADC 样本及 AI8 计数仍在推进。保存现场参数后，经 FX3 向 SYSTEM 发 `STOP_ACQ`，掩码 `0x000300030003007F`，返回状态 0。两组 WMS、DAC、ADC、DLIA 和七路传感器 enable 均清零，电机 enable=0。随后将全局 `0x0004` 从 1 清零，重复两秒读回确认 WMS 周期、DAC 写入、ADC 采样及 AI8 成功/失败计数均持平。见 `authorized-pre-config.json`、`authorized-stop.json`、`stopped-confirm.json`、`stopped-config.json` 和 `stopped-other-config.json`。停机时两路 DLIA 使用自定义四阶滤波器，两路系数及其他现场参数已保存在快照中。

### 11:43–11:50 诊断镜像签收与实板启动

从 build4 综合检查点加入 14 个被动探针，ILA 采样时钟为 100 MHz，深度 4096，带存储限定。探针包含 TX、同步后的 RX、共用 DE、发送字节完成、RX 起始/有效/帧错、事务完成、低 32 位 tick、重试计数、RX 字节、事务错误、当前通道与事务状态。`capture.tcl` 保存了成功、超时、UART 错误三类完成触发（error=0/1/5，位置 2048）及边沿/事件采样设置。

首版布线的 12 个保持端点未过时序。按项目流程修复后，最终建立裕量 +0.013 ns、保持裕量 +0.010 ns，287,773 条可布线网络全部完成，布线错误 0。同一最终 DCP 生成的 BIT 和 LTX 已逐端口核对。`D:/Project/Test/ai8_ila_20261129/ai8_final.pair.json` 记录 ILA UUID `FD07E2A3D4DE5A2F948AB1C486678AC0`、14 个网络的名称/位宽及产物散列。`ai8_final.bit` SHA-256 为 `2bb2330f761e2d24b6794acaf4f07c8f46d64e885bb3bb113dc600ca202f534a`，`ai8_final.ltx` 为 `69dfc9994a0bea269d33ca794fcdd3c59fcdd5dd3fabc5a0bcdab037df5fcf88`。

| 北京时间 | 实板操作 | 实测结果 |
|---|---|---|
| 11:44 | 422Laptop3 读取 JTAG 和 USB | 电缆 `13620207920cf6`、`xcku11p_0`、IDCODE `04A4E093`。加载前 `CONFIG_STATUS=0x1080190C`，DONE/EOS 均为 0。WinUSB 枚举 `04B4:00F1`。 |
| 11:46 | 向 SRAM 加载合格诊断 BIT | `Labtools 27-3165` 报 EOS LOW。随后 `CONFIG_STATUS=0x1080190C`，INIT_B=1、CRC 错误位=0、DONE/EOS=0。 |
| 11:48–11:50 | 同一目标恢复签核 build4，随后只读核对 | 再次核实签核 SHA-256，再次出现 `27-3165`。最终 `CONFIG_STATUS=0x1080190C`，DONE/EOS=0。FX3 EP0 返回 `GP01`，读取 FPGA 系统 ID `0x0000` 等待约 4 秒后超时。 |

两份镜像在 FPGA 配置启动阶段出现相同结果。最终无可确认的运行镜像，原参数快照仍保存在本机，当前板上参数和输出无法经寄存器复核。本次加载仅使用 JTAG SRAM，已释放 JTAG、WinUSB。现场最小下一步为检查板端 JTAG 接头和主板供电，并观察配置时 D8（DONE）能否点亮。VREF、电源轨和负载瞬态均未实测。

1 秒与 6 秒两组的 FC03 请求、应答和重试尚无本次 ILA 原始波形，停止位至 DE 释放、首个 RX 边沿、应答完成及超时截止间隔均待测。前次 schema3 记录仍是两种周期的实测依据，现有数据无法定位单笔超时的物理原因。上午原始日志位于 `D:/Project/Test/ai8_ila_20261129/resume_20261129_114346/`，分别见 `inventory.log`、`load.log`、`post.log`、`signed.log`、`final.log`、`final-fx3.json`。

### 12:43–12:46 现场重新插拔后的重试

422Laptop3 在开始时未发现活动的 Vivado、XSDB 或桌面编程进程，已取得桌面编程锁。复核 `ai8_final.bit`、`ai8_final.ltx` 和同次最终 DCP 的 SHA-256，均与配对清单一致。Vivado 在电缆 `13620207920cf6` 上识别唯一 `xcku11p_0`，IDCODE `04A4E093`。下载前 `CONFIG_STATUS=0x1080190C`，DONE/EOS 均为 0。

本次向 SRAM 加载诊断 BIT 一次。12:45 Vivado 首错为 `ERROR: [Labtools 27-3165] End of startup status: LOW`，编程退出码为 **1**。独立重开目标后仍读到 `CONFIG_STATUS=0x1080190C`、DONE=0、EOS=0、INIT_B=1、CRC 错误位=0。FX3 `04B4:00F1` 的 EP0 返回 `GP01`，bulk 读 FPGA 系统 ID `0x0000` 等待约 4 秒后超时。JTAG 和 FX3 句柄已释放。最终无可确认的运行镜像，本次没有写入仪表或采集配置，1 秒与 6 秒 FC03 波形仍待取得。

建议现场先用一条已知正常的 JTAG 线缆在同一板上作单变量对照。若仍出现相同结果，在配置期间同步测量 CON13 pin 2 的 VREF（相对板端 GND）及 DONE 波形。VREF、电源轨和负载瞬态均未实测。原始证据位于 `D:/Project/Test/ai8_ila_20261129/reseat_20261129_124247/`，包括 `hashes.txt`、`pre.log`、`load.log`、`load.exit`、`post.log` 和 `final-fx3.json`。

### 13:36–13:46 被动 ILA 实测与 schema3 对齐

13:31 的本机桌面编程日志记录 `dab6d5d` 恢复镜像 SRAM 下载成功，SHA-256 为 `870364e37d6a4471570289e3a8518edd88a4af6f26da1b33833b5afb61c6adbb`，本机副本在 `D:/Project/FPGA_Programmer/versions/<上述 SHA-256>/vapor_lidar_top.bit`。13:36 核对编程锁、同一目标 `04A4E093`、`CONFIG_STATUS=0x109079FC`、DONE/EOS=1、FX3 bulk 系统 ID `0x00010101`、ILA 数量 0，并保存参数。系统 ID 由多个版本共用，镜像身份依据成功编程记录。17 项全局、采集及输出使能均为 0。13:39 诊断 BIT 完成 SRAM 配置及启动检查，硬件管理器与同次 LTX 匹配一个 14 探针核。

两组均只开启 AI8 扫描，站号 1，19200 8N1，事务超时 200 ms，允许一次重试。轮询间隔 `0x662C` 分别为 1000 和 6000 ms。仪表事务均为 FC03 读；未改设温。每组结束停 AI8，回装前再次读得 17 项使能均为 0。

**如何覆盖 200 ms。** ILA 在 100 MHz 时钟上判定事件，按 OR 条件存储 TX、同步 RX、DE 的任一边沿，或 TX 字节完成、RX 起始、RX 字节有效、RX 帧错、事务完成脉冲及重试最低位的边沿。每个存储样本含同一时钟域的 32 位自由运行 tick，相邻样本按模 $2^{32}$ 展开，每 tick 为 10 ns。触发为事务完成且错误码为 0、1 或 5，位置均为 2048。五个 4096 行窗口 `g1/t1/g6/t6/u6` 的首末 tick 跨度分别为 0.737787、1.545877、5.365909、0.818887、1.268720 s。下列间隔均取 tick 差。以 `t6` 首次请求的 DE 下降沿为 0，第 4 tick 同步 RX 升到空闲高，第 20,000,002 tick 进入重试前静默，中间未见同步 RX 下降沿、RX 起始或有效字节。这一窗口覆盖接收机在 100 MHz 时钟上可见的跳变。A/B 差分电压和亚时钟脉冲在观测范围之外。

按 TX 起始位和 19200 8N1 位中心解出站号、FC03、寄存器与 CRC，再结合通道探针识别请求。五份波形内共 24 个可配对的通道完成事件，逐一匹配 FX3 schema3 通道及完成时间戳，tick 差均为 0。下表的零点是 FPGA DE 下降沿（同时使能接收），首沿取其后同步 RX 的首个下降沿。末字节取 RX 字节有效脉冲，完成取 Modbus 主机 done。

| 设置及样例 | 通道、FC03 地址 | 首个 RX 下降沿 (ms) | 末字节有效 (ms) | 事务完成 (ms) |
|---|---|---:|---:|---:|
| 1000 ms 成功 / 超时，`g1` / `t1` | CH3 `0x0002` | 2.62764 / 无 | 6.55987 / 无 | 8.40886 / 200.00002 |
| 6000 ms 成功 / 超时，`u6` / `t6` | CH4 `0x0681` | 1.63811 / 无 | 5.57034 / 无 | 7.41933 / 200.00002 |
| 6000 ms 成功 / UART 帧错，`g6`、`t6` 中的成功例及 `u6` | CH2 `0x06C0` | 成功 1.27353 或 1.79434 / 错误 2.17794 | 成功 5.20576 或 5.72658 / 错误 6.11018 | 成功 7.05475 或 7.57557 / 错误 7.95917 |

- 成功且应答 CRC 正确的 169 笔事务中，UART 最后一个 `tx_done`（末停止位结束标记）至 DE 释放均为 **1.03 µs**。1000 ms 组 74 笔的首个 RX 下降沿为 0.96103–3.66930 ms，末字节有效 4.89327–7.60154 ms，事务完成 6.74226–9.45053 ms。6000 ms 组 95 笔依次为 0.96101–3.25268、4.89325–7.18491、6.74224–9.03390 ms。
- `t6` 的 CH4 同址首发及重试均在方向切换后 0.04 µs 进入 RX 高电平，此后直到 200.00002 ms 均无 RX 下降沿、起始或字节。首发 DE 释放至重试 DE 拉高 201.84900 ms，两次 DE 拉高相隔 206.01785 ms。重试 DE 释放至最终超时 200.00002 ms，至下一请求 DE 拉高 201.84906 ms。
- `t1` 的 CH3 首发收到 8 字节，前 7 字节 CRC 正确，随后多收 `FF`。首发 DE 释放后 9.13843 ms 同址重试，重试接收窗口无有效起始沿，最终报超时。`u6` 的 CH2 首发无应答，重试收到字节，在 +4.96437 与 +5.45960 ms 各有一次接收帧错脉冲，最终主机错误码 5 对应 schema3 状态 `0x000A`。这些记录区分了无响应和响应畸变两种数字接收端表现。

| `0x662C` | schema3 总数 | 有效 | 超时 `0x02` | CRC `0x04` | UART `0x0A` | 相邻 CH1 完成间隔（样本数） |
|---|---:|---:|---:|---:|---:|---|
| 1000 ms | 626 | 581 | 38 | 2 | 5 | 0.96763394–2.19270994 s（78） |
| 6000 ms | 320 | 310 | 8 | 0 | 2 | 5.79361552–6.20610595 s（39） |

每通道依次读七个地址。完整成功通道自首个 DE 拉高至第七次 done，1000 ms 组实测 91.065–92.888 ms（5 组），6000 ms 组 90.909–95.336 ms（6 组）。据此估算，八路连续成功的总线工作时间约 0.73–0.76 s。两次无应答等待即可额外占去约 0.4 s，足以使一轮超过 1 s。相邻 CH1 完成时间还包含该通道本轮与上轮耗时之差。本次 1 s 和 6 s 两组失败占比分别为 45/626（7.19%）和 10/320（3.13%）。波形定位到 FPGA 数字接收端未看到起始位，以及部分事务出现帧错或额外字节。两个顺序采集窗口无法判定短轮询为何更易出错，也无法区分仪表未发、总线波形异常或接收通路丢失。最小现场补测是同时记录同址成功/失败时板端 RS485 A/B 的差分波形与本次 DE/RX，以 DE 下降沿对齐。此次未复测传感器精度。

原始 `.ila`、`.csv` 和 FX3 记录仅存于测试机 `D:/Project/Test/ai8_ila_20261129/live_20261129_133640/`，对应 `g1-0`、`t1-0`、`g6-0`、`t6-0`、`u6-0`。同目录 `host1.records.json`、`host6.records.json`、解码脚本与 `stats.txt` 可复核配对和统计。
按 CH1 至 CH8 顺序，1000 ms 组的有效/失败计数为 74/5、72/7、71/7、73/5、74/4、73/5、69/9、75/3。6000 ms 组依次为 40/0、37/3、40/0、39/1、39/1、38/2、38/2、39/1。1000 ms 组 `g1` 中 CH3 `0x0002` 的成功事务从 DE 释放到下一请求 DE 拉高为 10.25787 ms，可与 `t1` 同址最终超时的 201.84906 ms 对照。

### 13:46–13:55 签核镜像及停机参数恢复

首次按 13:31 成功日志的同一 Vivado 2025.1 桌面脚本、目标和默认 6 MHz TCK 回装签核 build4，13:47 出现 `Labtools 27-3165`（EOS LOW），退出码 1。独立打开目标读到 `CONFIG_STATUS=0x1080190C`、DONE/EOS=0。FX3 EP0 返回 `GP01`，bulk 系统 ID 读超时。

确认编程锁可用、无现场编程进程后，重新核对 build4 SHA-256 `bb7a14bbfad71ea7f0ead787b9cee27ae04a30966186969814b26ca684034882`。仅将同一编程脚本的 TCK 从 6 MHz 改为 3 MHz，并在打开目标前读回确认。13:53:41 受控 SRAM 恢复完成，七项配置检查通过，退出码 0。独立重开目标读得 `CONFIG_STATUS=0x109079FC`、内部及引脚 DONE=1、EOS=1、ILA 数为 0。FX3 bulk 读得 FPGA 系统 ID `0x00010101`。最终运行镜像为签核 build4。两次结果记录了 TCK 变化，单次成功不足以确定间歇性配置故障的原因。VREF、电源轨与负载瞬态均未测量。

启动与系统 ID 确认后，按此前授权的停机快照恢复参数，包括双路 DLIA 自定义系数。共写回 87 个参数字，六次配置提交均返回 0。重新独立读取的 150 + 40 个字与两份快照逐项相同，`0x662C=1000 ms`。17 项使能均为 0，间隔 2 s 读取的双 WMS、DAC、ADC 及 AI8 相关计数持平。现场最终为停采、停输出状态。已关闭 JTAG/FX3 及复核编程锁可释放，全程仅编程 SRAM。可复核日志与参数读回在上述本机目录的 `recover-3m.log`、`final-3m.log`、`final-fx3.json`、`restore-actions.json`、`restored-counts.json`、`restored-config.json` 和 `restored-other.json`。

## 2026-11-29 现场 CH1–CH6 自动轮询

本次固件源提交 `587426b`，基线为 `f40b0ec`。现场确认使用 CH1–CH6，因此将自动扫描末通道改为 CH6。CH6 完成后按 `0x662C` 补足整轮剩余时间，再从 CH1 开始。每路完整读取七个 FC03 地址，最终错误上报后继续推进。显式 CH7 设温、CH8 参数读取与单通道选取仍按原始通道编号寻址。

`tb_ai8_poll` 在 UART TX 和 DE 引脚解码了 91 个完整 FC03 请求，逐一校验站号、地址、数量、CRC 和停止位。两轮均依次读取 CH1–CH6 的七个地址，第 85–91 笔为第三轮 CH1。`tb_ai8_scan` 在快速事务模型中验证六路 schema3 标签、完成时间戳、缓存及成功/失败计数，注入 CH4 超时后仍推进至 CH5。扫描期间 CH7/8 缓存为空。CH6 结束后的间隙插入了 CH7 设温与 CH8 的 `0x0607` 参数读，两条命令完成后自动查询从 CH1 恢复。

下表按 FPGA 100 MHz 时间戳计算相邻 CH1 **完成**间隔。p50 与 p95 采用最近秩定义，超出 1 s 表示间隔严格大于 100,000,000 tick。八路基线取 `f40b0ec` 的 1000 ms 原始采集，通信分母只取现场使用的 CH1–CH6，周期则保留当时八路调度的实测 CH1 间隔。基线实测及本轮计划的通信条件为 1 号站、19200 8N1、单次超时 200 ms、最多重试一次。

| 固件与自动范围 | CH1 周期样本 | p50 / p95 / max (ms) | >1000 ms | CH1–CH6 有效/总数 | 超时 / CRC / UART |
|---|---:|---|---:|---:|---|
| `f40b0ec` 报告的八路实测 | 78 | 1380.64523 / 1906.62278 / 2192.70994 | 76/78 | 437/470 | 28 / 1 / 4 |
| `587426b` 六路 | 0 | 待实测 | 待实测 | 0 条上报 | 待实测 |

八路基线的 CH1–CH6 有效/失败依次为 74/5、72/7、71/7、73/5、74/4、73/5。此处“有效”指完整仪表通信快照，探头温度有效性须另看输入状态。

### 六路签核与 SRAM 启动结果（截至北京时间 16:14）

基线静态检查、公共 Vivado 检查及全量 119/119 项 XSim 通过。最终已布线设计 WNS/WHS 为 +0.056/+0.010 ns，TNS/THS 均为 0，脉宽裕量 +4.458 ns，项目 DRC、DAC/ADC 引脚时序及 CDC 基线/结构复核通过。输入清单复核无变化。原生 BIT、正式 SPIx4 BIT 均来自同一个 routed.dcp。

| 本机工件 | SHA-256 |
|---|---|
| `build/full_build/routed.dcp` | `8426a92c39ad1e56d0aedf38b0fad22ce603fa9c3eaaaa3950acb8c66a73746f` |
| `build/full_build/vapor_lidar_top.bit` | `a2a4ce59d4e44025f3a74b6879c46022483d4564ff2f7da2fa04562805e7beae` |
| `spi/vapor_lidar_top_spi4.bit`（本次 SRAM 下载） | `0ac71dc232c0d177ce6557167236e1c9902bde12fa3a61122b8b4671053454be` |
| `spi/vapor_lidar_top_spi4.mcs`（仅导出） | `df9dc40e4b859e1ec715a1964eae710c8de6eb30989310b910c88eff259b307f` |

切换前单一 JTAG 器件为 `04A4E093`，`CONFIG_STATUS=0x109079FC`、DONE/EOS=1、M[2:0]=001，FX3 bulk 系统 ID `0x00010101`。17 项控制读回均为 0，间隔 2 s 读取的相关采集和输出计数持平。现场 150+40 个配置字已保存。

| 3 MHz JTAG SRAM 操作 | 首个 Vivado 错误 / 退出码 | 独立重开 JTAG / FX3 |
|---|---|---|
| 16:10 六路 SPIx4 BIT | `Labtools 27-3165`，EOS LOW / 1 | `CONFIG_STATUS=0x1080190C`、DONE/EOS=0、`COR0=0x38163FE5`。FX3 EP0 有响应，bulk 系统 ID 读超时。 |
| 16:13 签核恢复 build4，SHA-256 `bb7a14bbfad71ea7f0ead787b9cee27ae04a30966186969814b26ca684034882` | 同一脚本、目标、线速，`Labtools 27-3165`，EOS LOW / 1 | `CONFIG_STATUS=0x1080190C`、DONE/EOS=0、`COR0=0x38003FE5`。FX3 EP0 有响应，bulk 系统 ID 读超时。 |

解析 BIT 配置包可见，六路原生 BIT 和恢复 build4 的 COR0/COR1 都是 `0x38003FE5/0x00400000`。六路 SPIx4 为 `0x38163FE5/0x00400000`，由项目既有 1.8 V、x4、32 位寻址、10.6 MHz 流程导出，MCS 载荷地址 `0x00000000–0x0167D0EB`。两个不同配置均出现 EOS LOW。现有读回无法定位启动失败的根因，VREF、电源轨和负载瞬态均未测量。

截至本次独立读回，FPGA 用户镜像尚未启动，现场参数快照留存，恢复后的参数及输出状态无法经 bulk 复核。六路实板扫描、Flash 擦写与校验、自主启动及冷启动验收均待执行。编程锁已重新获取后释放，JTAG 和 FX3 句柄已关闭。现场下一步为保持拨码和接线，在停机条件下对主板主电源断电重上并记录 D8/DONE 指示。原始证据仅保存在 422Laptop3 的 `D:/Project/Test/ai8_six_20261129/`，其中 `six-sram.log`、`after-six-fail.log`、`recover-eight.log`、`recover-independent.log`、`recover-eight-fx3.json` 和 `bit-registers.json` 可交叉复核。

### 2026-11-29 16:24 JTAG 重插后的受控复验（北京时间）

现场只确认了 JTAG 重插，主电源是否断电重上及 D8 状态均未知。16:21 首读时，本机未见其他编程或采集进程，编程锁可用，原 190 字参数快照保留。电缆上的唯一目标为 `xcku11p`，IDCODE `04A4E093`。对 SHA-256 `0ac71dc232c0d177ce6557167236e1c9902bde12fa3a61122b8b4671053454be` 的六路 SPIx4 BIT 执行一次 3 MHz JTAG SRAM 下载，16:24:02 Vivado 退出码为 1，首错为 `Labtools 27-3165`（EOS LOW）。

| 独立读回 | CONFIG_STATUS | COR0 | BAD_PACKET_ERROR | DONE / EOS | FX3 |
|---|---|---|---:|---|---|
| 下载前 | `0x1080190C` | `0x38003FE5` | 0 | 0 / 0 | EP0 可读，bulk 系统 ID 无 ACK |
| 下载后重新打开目标 | `0x3080190C` | `0x38163FE5` | 1 | 0 / 0 | EP0 可读，bulk 系统 ID 无 ACK |

下载后 CRC_ERROR、IDCODE_ERROR、SECURITY_ERROR 均为 0。BAD_PACKET_ERROR 是本次新增的配置错误读数，尚不足以定位根因。VREF、电源轨和负载瞬态均未测量。此次六路有效采集 0 轮，未执行 Flash 擦写，运行参数与输出无法通过 bulk 复核。JTAG、FX3 均已关闭，重新获取并释放编程锁成功。下一步请现场保持启动拨码和接线，在停机条件下对主板主电源断电重上，记录 D8/DONE 上电时及随后稳定状态，先检查原 Flash 自主启动结果。原始日志在本机 `D:/Project/Test/ai8_six_20261129/` 的 `reseat-pre.log`、`reseat-six-sram.log`、`reseat-post.log` 以及 `reseat_1620/{pre,post}-fx3.json`。

### 2026-11-29 同条件三次 SRAM 复验

本轮重新计数。422Laptop3 上，唯一目标 `04A4E093` 和电缆与前次相同，编程锁可获取。三次均使用上述 SHA-256 `0ac71dc2…53454be` 的同一六路 SPIx4 BIT、同一下载脚本和 3 MHz TCK。每次下载前及下载结束后均独立打开 JTAG 并通过 FX3 读取系统 ID。现场仅确认 JTAG 重插，主板主电源操作及 D8 状态未知。

| 次数 | 下载后独立读回时间（北京时间） | CONFIG_STATUS 前 → 后 | BAD_PACKET_ERROR 前 → 后 | DONE/EOS 前 → 后 |
|---|---|---|---|---|
| 1/3 | 16:33:30 | `0x3080190C` → `0x1080190C` | 1 → 0 | 0/0 → 0/0 |
| 2/3 | 16:36:28 | `0x1080190C` → `0x1080190C` | 0 → 0 | 0/0 → 0/0 |
| 3/3 | 16:39:27 | `0x1080190C` → `0x1080190C` | 0 → 0 | 0/0 → 0/0 |

三次 Vivado 均报 `Labtools 27-3165`（EOS LOW），退出码均为 1。六次 FX3 检查的 EP0 均有响应，bulk 系统 ID 读取均超时（Windows 错误 121）。本轮启动成功 0/3，六路采集 0 轮，Flash 擦写 0 次。190 字参数快照已保留。JTAG 和 FX3 句柄已释放，结束后重新获取并释放了编程锁。下一步请现场保持启动拨码及接线，在停机条件下对主板断电重上并记录 D8/DONE 是否点亮并稳定，随后先读原 Flash 自主启动状态。原始证据见本机 `D:/Project/Test/ai8_six_20261129/three-0{1,2,3}-{pre,load,post}.log` 及 `three_1629/` 下的逐次独立读回。

### 2026-11-29 17:25 恢复镜像启动与 FX3 枚举

本机 `jtag_eos_20261129_170802/same_bit_3m.log` 记录的下载文件为 `D:/Project/FPGA_Programmer/versions/870364e37d6a4471570289e3a8518edd88a4af6f26da1b33833b5afb61c6adbb/vapor_lidar_top.bit`。实算 SHA-256 与目录名一致，配套 `qualification.json` 对应源提交 `dab6d5d`。成功脚本在打开目标前设置并读回 `TEST_TCK=3000000`，下载结束后立即及 1 秒后分别读得 `0x109079FC`，七项配置检查通过。`loopback.log` 中每档比较 512 个块，共 8 MiB，6 MHz 有 431 个块不匹配，3 MHz 有 0 个块不匹配。

17:23 的桌面任务记录为 `mode=check`。该任务释放编程锁后，独立打开 JTAG，连续四次读回 `IDCODE=04A4E093`、`CONFIG_STATUS=0x109079FC`，内部 DONE、DONE 引脚和 EOS 均为 1。Windows 当前枚举到 Xilinx 下载电缆；WinUSB 启用的 `04B4:00F1` 接口数为 0，系统中两条 FX3 历史设备记录均为 `Unknown`。本次无法取得 bulk 系统 ID、控制状态和实际通道序列。运行镜像身份依据成功日志和文件散列，现场保留该运行状态及已有 190 字参数快照。六路实采 0 轮，Flash 擦写 0 次。需要现场将板侧 FX3 数据 USB 接回 422Laptop3，再核对停机读回。独立读回在本机 `D:/Project/Test/ai8_six_20261129/live1723-independent.log` 和 `live_1723/`。

### 2026-11-29 启动 Flash 固化与六路 SRAM 实板验收

按现场指定，启动 Flash 写入桌面脚本选中的 `dab6d5d`，六路固件 `587426b` 加载到 SRAM。时间为北京时间。

**启动 Flash。** 桌面 BIT 的 SHA-256 为 `870364e37d6a4471570289e3a8518edd88a4af6f26da1b33833b5afb61c6adbb`。原生 BIT 的 SPI_BUSWIDTH 为 1。使用该版同一签核布线检查点，经工程 `export_flash_image.tcl` 生成 SPIx4、32 位寻址、10.6 MHz 的启动文件。原生和 SPIx4 BIT 的 5,894,712 个 FDRI 配置字匹配，数据 SHA-256 均为 `f78d8d1fb13fccadb913907361f437a9a55f5d8964f579901ed153ad2bc6553b`。SPIx4 BIT 的 SHA-256 为 `e146b5f8473fe00f3a6bcf4b060a194b9e76d354b2271ecff4f3db31bd9715c1`。

板上 U2 返回 JEDEC ID `20 BB 19`，与 MT25QU256、1.8 V、32 MiB 相符，启动拨码 M[2:0]=001。用 3 MHz JTAG 加载间接 SPI 编程核后，完整读出 33,554,432 字节，全为 `FF`。原备份 `flash-before.bin` 的 SHA-256 为 `60f2ef0f4cf4249f713191d827fa964e07bd29a692838ca50707b7292e28494c`。启动载荷位于 `0x00000000–0x0167D0EB`，实际擦写和校验范围为 `0x00000000–0x0167FFFF`，共 360 个 64 KiB 扇区。最后一个扇区的 12,052 个尾部字节取自原备份。Vivado 按文件范围执行，18:43 返回 `Program/Verify Operation successful`，退出码为 0。

随后执行 `boot_hw_device` 从 Flash 重新配置。独立重开 JTAG 读得 `CONFIG_STATUS=0x109079FC`、DONE/EOS=1、`BOOT_STATUS=0x00000001`、`COR0=0x38163FE5`，FX3 bulk 系统 ID 为 `0x00010101`。此项完成软件触发的 Flash 启动验证。断电冷启动待现场操作。

**六路 SRAM。** 以 3 MHz 将 `587426b` 的 SPIx4 BIT（SHA-256 `0ac71dc232c0d177ce6557167236e1c9902bde12fa3a61122b8b4671053454be`）加载至 SRAM，七项配置检查通过。首次控制读回为 `0x6668=1`、`0x66FC=15`。站号 1，19200 8N1，每通道七次 FC03 读取，超时 200 ms，最多重试一次，整轮配置 `0x662C=1000 ms`。仅使能 AI8。连续 486 条 schema3 上报严格依次为 CH1–CH6，共 81 轮，80 次 CH6→CH1。六路缓存末次数据、状态、时间戳及计数与上报匹配，CH7/8 缓存全零。

| 实测 | CH1 完成间隔数 | p50 / p95 / max（ms） | 严格超过 1 秒 | 有效 / 分母 | 超时 / CRC / UART |
|---|---:|---|---:|---:|---|
| 八路 `f40b0ec`，通信分母取 CH1–CH6 | 78 | 1380.64523 / 1906.62278 / 2192.70994 | 76/78 | 437/470 | 28 / 1 / 4 |
| 六路 `587426b` | 80 | 1000.49779 / 1618.97312 / 2167.13749 | 43/80 | 464/486 | 18 / 1 / 3 |

六路各通道的完整通信有效/失败数依次为 76/5、78/3、74/7、78/3、78/3、80/1。通信失败率由基线的 33/470（7.02%）降至本次的 22/486（4.53%）。六路遍历和缓存通过，严格 1 秒完成的覆盖率为 37/80。两次现场采集窗口不同，通信有效计数仅评价完整快照交换，温度有效性另取仪表输入状态。

六路采样结束后写回 87 个参数字，六次提交均成功。独立读回的 150+40 个参数字与原快照逐项相同。17 项控制均为 0，间隔 2 秒的相关采集和输出计数相同，已关闭 JTAG、FX3 并验证编程锁可释放。结束时 SRAM 运行六路 `587426b`，启动 Flash 为 `dab6d5d`。原始备份和日志仅保存在 422Laptop3 的 `D:/Project/Test/dab6_flash_20261129_1758/`，可核对 `image-proof.json`、`flash-layout.json`、`program.log`、`boot.log`、`post-boot.log`、`final-fx3.json`、`rounds.bin`、`compare.json`、`restore-actions.json` 和 `final-counts.json`。

### 2026-11-29 主电源断电后的 Flash 冷启动验收

**`dab6d5d` 冷启动通过。** 北京时间 18:58 本机开始复核时，已收到操作者确认：主板主电源已断电再上电，上位机已连接 FPGA。操作者未报告具体上电时刻或 D8 亮灭。上节已记录 U2 启动区与 `dab6d5d` SPIx4 文件的校验和从 Flash 重配置的结果。本次只读打开同一电缆上的唯一目标，期间未重新配置 FPGA。

| 19:00:44 独立 JTAG 读数（3 MHz） | 结果 |
|---|---|
| IDCODE、启动模式 M[2:0] | `04A4E093`、`001` |
| CONFIG_STATUS、DONE 引脚、EOS | `0x109079FC`、1、1 |
| BOOT_STATUS、启动记录 0 | `0x00000001`、有效，未回退，CRC 错误位为 0 |
| COR0、BAD_PACKET_ERROR | `0x38163FE5`、0 |

镜像身份依据已校验的 Flash 主启动区、现场物理断电和本次启动记录。DONE/EOS 表明配置完成。Vivado 关闭目标并正常退出（退出码 0）。

**上位机通信与参数。** 本机枚举到 FX3 `04B4:00F1`，状态 OK。19:01:19 和 19:01:21，VaporView 分别记录 PTB210 和 BMP390 经 FPGA 收到有效数据；19:01:24 记录 AI-8288 CH1 参数页读取成功。上位机正在使用 FX3 的同一对 bulk 端点，本次未开第二个读者，以免取走其回包。现场日志未给出本次系统 ID 数值或可对应到 190 字快照的寄存器值。上一次可核实的 `0x00010101` 来自 18:46 的 Flash 软件重配置后、加载六路 SRAM 前的 bulk 读数。

断电前的两组读回文件与原快照逐字重比，分别为 150/150、40/40 一致。**冷启动后可逐字比较 0/190**。VaporView 日志记录了上位机重新使能 PTB210，现有应用状态已包含上位机操作；这些记录无法还原主机接入前的上电默认值，也无法判定 190 字中哪些已由上位机重新下发。本次保留现场连接及运行状态。本机原始证据在 `D:/Project/Test/dab6_flash_20261129_1758/cold-readback/` 的 `cold.log`、`exit.txt` 和 `host-events.jsonl`。
