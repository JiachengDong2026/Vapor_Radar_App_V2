# SDFM300厂家UART启停补充 — 2026-11-17

来源为用户在本会话提供的厂家指令：停止`5A 0A 02 00 00 F3`，开始`5A 0A 02 02 00 F1`。原始DOCX未列出这两条UART指令；厂家未提供应答格式。本次不把IIC的使能寄存器套用于UART。

`sdfm300_uart`新增显式设备命令发送，复用公共UART发送器，保持原CONTROL的本地接收语义。新增寄存器`0x6560/64/68/FC`、忙时配置保护以及完整停止位后的发送完成计数。接口与接线详见[SDFM300规范](SDFM300.md)。设备RX必须连接CON21-2；本次未改硬件管脚或电平约束。

上位机需要检查`0x65FC=0x53444601`后调用新接口；现有已上板BIT不含本次修改。不会因原上位机打开接收、复位或启动采集而隐式发送开始。未定义的设备应答、停止效果、激光关闭状态不作成功推断。

## 验证结果

- `check_baseline.py`返回`BASELINE_STATIC_CHECK_PASS`，`git diff --check`通过。
- Vivado2025.1仿真共11个不同testbench最终通过。首轮`sdfm_commands_20261117_a`为9/10通过；`tb_sensor_cfg_error_codes`仍把lane5的`0xFC`视为不存在。已更新新增能力地址的成功读/只读写预期并加入命令范围与状态只读测试，`sdfm_commands_cfg_20261117_a`复测通过。保留原失败证据，不记为一次全绿运行。
- `sdfm_commands_extra_20261117_a`通过加强后的`tb_sdfm300_commands`及sensor-bank能力检查。命令测试由独立串口针脚采样器核对七档波特率下两条完整6字节指令、起止位、最后停止位完成后才计数、busy拒绝重复请求/改波特率/软复位、非法值/部分字节写、接收禁用与FIFO清除不中断TX、系统复位中断与恢复、并发距离RX及无隐式TX。
- 其他通过项包括原SDFM300 UART/解析器/接收波特率、HC2A/AI8/SDFM300并发、共享sensor bank、整机顶层和公共behavioral仿真。
- `sdfm_commands_synth_20261117_a`完成SDFM300模块OOC综合并返回`SDFM300_COMMAND_SYNTH_PASS`，进程退出0；综合摘要65 Warning、0 Critical Warning、0 Error。资源1398 LUT、869 FF、0 BRAM、0 DSP。100MHz综合后内部路径WNS+6.762ns、WHS+0.035ns；这是未布局布线的模块估计，外部IO未加整机约束，不能替代整机时序签核或板级CDC验收。
- 公共检查沿用此前仿真启动器卡住后的独立执行方式：本轮`tb_predev_common`由正式runner通过，外部wrapper读取该日志并执行`vivado_check.tcl`的公共综合/timing/CDC/check_timing/utilization步骤，`sdfm_commands_common_20261117_a/console.log`返回`PREDEV_COMMON_V12_VIVADO_CHECK_DONE`，退出0。本轮未重新运行原入口的`launch_simulation`流程，不宣称原入口一次通过。

上述目录均位于`D:/Project/Test/`；汇总为`sdfm_commands_validation_20261117.json`。本轮未重新进行整机综合/布局布线、生成新BIT、烧录、写Flash或发送实物启停命令。当前板上BIT仍是此前setup修复版本，不包含新命令接口；需重新整机构建和加载后才能调用。此修订不包含实物启停验证。

## 后续整机构建与桌面发布

用户随后要求生成并烧录新BIT，以及持续维护桌面一键烧录入口。全新构建`D:/Project/Test/sdfm_commands_full_20261117_a`返回`FULL_SYSTEM_BUILD_PASS`、退出0、changed_inputs为空。综合0 Error/0 Critical Warning；布线后12条同步路径经过范围检查与定点hold修复，最终setup WNS+0.154ns、TNS0，hold WHS+0.010ns、THS0，路由错误0。DAC与AD4630离线管脚检查最小裕量分别7.065ns和4.656ns；这些检查不代表ADC/DAC实物可用。

CDC端点与基线精确匹配2/2，结构复核`FORMAL_CDC_NETLIST_REVIEW_PASS memory_entries=0 reset_entries=1`；12项bus-skew全部通过，最小裕量7.923ns。132项构建输入最终再次核对一致。资格记录位于构建根目录`qualification_result.json`。

BIT：`full_build/vapor_lidar_top.bit`；SHA256：`056b675633c570cf1af78d7c4740243b7a0ebaed4afc12ad93c4ade009e1f445`。桌面入口`C:/Users/semyw/Desktop/FPGA_Program.cmd`已发布此版本，运行程序位于`D:/Project/FPGA_Programmer`；交付机制见[桌面烧录说明](../DESKTOP_PROGRAMMER.md)。用户要求ADC/DAC实物测试暂缓，不作为其他功能交付阻碍；未授权通过本轮烧录自动开始测距或输出波形。

随后通过桌面同一CMD入口实际烧录，返回0，`FPGA_JTAG_SRAM_PROGRAM_PASS`。JTAG序列号/器件/IDCODE匹配，EOS、内部DONE和DONE引脚均为1，CRC/IDCODE/security/bad-packet错误均为0。实际使用的是发布目录中已核对哈希的BIT。日志：`D:/Project/FPGA_Programmer/logs/20261117_195854_941068`，含session.log、vivado.log及result.json。仅写SRAM，没有写Flash或执行实物启停；当时未检测到FX3 USB，未复测USB寄存器通信。ADC/DAC实物测试按用户要求暂缓。
