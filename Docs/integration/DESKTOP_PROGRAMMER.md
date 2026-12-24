# 桌面一键烧录

桌面双击`FPGA_Program.cmd`，先给板卡上电并连接JTAG，断开VaporView设备连接。终端显示固定版本和 SHA256，结束后保留窗口。校验 BIT 文件时按已读字节显示百分比。Vivado 启动、JTAG 连接及关闭 JTAG 会话时显示动态进度条和阶段用时。BIT 传输按相同 BIT、Vivado 路径、JTAG 线缆和实际 JTAG 时钟的近期成功传输耗时中位数显示估算进度。估算进度上限为 95%，由 Vivado 确认传输完成后显示 100%。没有匹配记录时，传输显示动态进度条。板卡核验按已通过的寄存器检查项计数。

仅将BIT加载到FPGA SRAM，掉电需重新加载，不写Flash、不主动开启任何波形或发送仪表命令。Vivado 在打开目标前将 JTAG 时钟设为 3 MHz，打开后将实际读回值 `JTAG_TCK_HZ` 写入日志。只有读回 3000000 Hz 才继续。核对JTAG序列号13620207920cf6、xcku11p和IDCODE04A4E093后才能烧录；最后核验EOS、DONE及配置错误标志。十分钟超时会终止本次Vivado进程树；不停止其他Vivado实例。互斥文件锁阻止重复双击并发烧录。

程序与当前版本清单位于`D:/Project/FPGA_Programmer`。`versions/<SHA256>/`保留BIT及资格记录，`current.json`原子更新，`previous.json`保留上次指向。每次运行记录在`logs/<时间>/`，包含session.log、Vivado日志和result.json，失败时把该目录交给维护者排查。

维护者每次交付新BIT必须执行`fpga/scripts/desktop_programmer/publish.py --qualification <资格JSON> --desktop <实际桌面路径> --version <版本描述>`，随后执行`D:/Project/FPGA_Programmer/program.py --check`。资格文件必须包含pass、bit、bit_sha256、wns_ns、whs_ns、route_errors、cdc_inventory_match、cdc_structure_pass、bus_skew_checks、bus_skew_min_slack_ns；均须来自本次已完成的构建和CDC复核。工具不会自动选择最新修改时间的BIT，失败构建不能替换当前版本。脚本依赖已安装Vivado及发布时所用Python运行时路径；软件迁移后重新发布入口。

发布、`--check` 和实际加载前均校验资格。时序裕量必须是有限非负数，路由错误必须为整数 0，bus skew 检查数必须是正整数。若报告提供 TNS/THS，必须为 0；若提供 WPWS、ADC/DAC 余量或测距启动、测距链路、GPIF 会话、USB 启动仿真结论，也必须逐项通过。`hardware_tested=false` 表示尚待上板验收，允许首次加载。

加载只使用版本目录中归档的 `qualification.json`，不依赖原始构建目录。目录名、清单、归档资格和 BIT 内容的 SHA256 必须一致。重新发布已存在版本时复核归档资格；发布相同 BIT 时保留原有 `previous.json`。离线回归：`python -B fpga/tests/test_desktop_programmer.py`，仅使用临时目录和模拟 BIT。

2026-11-17离线程序测试：`D:/Project/Test/programmer_test_20261117_a/results.json`的8项检查通过，覆盖隔离目录发布、包校验、BIT篡改拒绝、并发锁拒绝、模拟成功/失败、缺少成功标记拒绝、失败资格拒绝且当前指向不变。模拟使用独立假Vivado程序，无硬件访问；实机结果以交付时`logs/`下记录为准。

首次交付实机验证：桌面CMD实际执行返回0，已加载`2026-11-17_SDFM_UART启停_时序修复`，BIT SHA256为`056b675633c570cf1af78d7c4740243b7a0ebaed4afc12ad93c4ade009e1f445`。阶段进度、每10秒运行提示、完成检查与日志均已执行；证据目录`D:/Project/FPGA_Programmer/logs/20261117_195854_941068`。烧录完成后关闭JTAG会话，USB未连接，未发送任何SDFM启停或ADC/DAC控制命令。
