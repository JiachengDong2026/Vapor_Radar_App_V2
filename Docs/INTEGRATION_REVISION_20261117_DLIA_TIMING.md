# DLIA 参考与混频流水时序修订 — 2026-11-17

合并基线为 `9c57d39`。该基线完成整机综合和布局布线，但最终 setup WNS=-0.111ns、TNS=-25.579ns、322个失败端点；hold WHS=+0.006ns。最差路径由 `u_dila0/ref_phase_reg[6]` 经插值参考计算进入混频 DSP，单周期串接参考和乘法运算。失败证据保留在外部 `D:/Project/Test/merged_full_20261117_a`，该构建没有生成BIT。

在 `dila_core` 的组合参考发生器与 `dila_mixer` 之间加入一级寄存器，四路Q1.17参考、signed32样本和194位采集tag一起推进。内部处理延迟增加1个100MHz时钟（10ns），参考插值、乘法、舍入、饱和、原始采集时间戳、通道ID及寄存器映射不变，原输入吞吐保持。

`dila_mixer` 增加内部 `busy` 输出，覆盖乘积级及输出有效级。配置生效、连续模式边界和PPS收尾的流水空闲判定纳入新增寄存器及混频busy；clear/soft reset通过原local reset清除新增有效位。板级端口和主机协议没有新增字段。

回归扩展 `tb_dila_filter_precision`：逐位核对两种输入率的IQ与完整tag，断言参考/混频每一级在途时不能宣称排空，并在各级通过真实CONTROL清除事务。`tb_dila_numeric`同时检查混频busy。PPS顶层、配置切换、停止排空及系数上传沿用现有专项回归。

完整routed失败清单中309个端点属于两路混频器，其余13个端点采用不改变外部行为的逻辑等价修订：

- 配置crossbar先寄存原始slave错误码，再在RESPONSE阶段根据已寄存error位进行成功归零/未知错误15映射，响应周期不变。回归覆盖全部16种错误码、成功时残留错误码、取消、超时及连续事务。
- 流仲裁grant寄存器只保留表示0…N-1所需位宽；组合选择仍保留-1哨兵。帧锁定、背压和轮询/优先级算法不变；测试覆盖N=1/8/10和两种调度模式。
- BMP390合法ODR范围0…17内，`(5000 << odr) / 1000`严格等价于`5 << odr`，用后者消除运行期常量除法网络，超时阈值不变。

## 离线回归

- 静态基线及diff空白检查通过。BMP390全部18种合法ODR的旧/新超时算式逐项等价。
- DLIA专项8项通过：`D:/Project/Test/setup_pipeline_regression_20261117_a/results.json`，含243000个滤波逐位向量、复位/清除、系数上传、SOS精度和PPS顶层。
- 最终生产RTL全量回归115个不同testbench完成验证。`setup_full_regression_20261117_a`原始运行112项通过、3项失败，原因均为旧capability预期0x3B与已合入AI8参数功能0x3F不一致。修正`command_expected.hex`的能力字及对应CRC、`top_responses.hex`的能力字后，`setup_golden_retest_20261117_a`和`setup_top_retest_20261117_a`复测通过。初始失败日志保留；汇总为`D:/Project/Test/setup_resolved_regression_20261117.json`，不是一次全绿运行。
- 先行控制专项发现`tb_sensor_cfg_error_codes`仍将AI8参数邮箱视为不存在，已按既有接口更新disabled命令BUSY和地址shadow可读预期，最终全量和独立复测均通过；AI8生产RTL未因此修改。
- 长时`tb_vapor_sensor_integration`通过：807帧、CRC全正确、七路计数20/12/99/5/15/422/3，共享RS485推进和6003452个stall周期检查通过。
- 公共入口`fpga/vivado_check.tcl`在`setup_common_20261117_a`完成编译/展开后停在launch_simulation，已停止该进程并保留日志。相同公共仿真经独立回归`setup_common_sim_20261117_a`通过；原公共综合/报告部分通过外部wrapper执行，`setup_common_20261117_b/console.log`包含`PREDEV_COMMON_V12_VIVADO_CHECK_DONE`。未将卡住的入口记为成功。

## 整机实现与可追溯性

Vivado 2025.1 build6140274，目标`xcku11p-ffva1156-2-i`。全新构建`D:/Project/Test/setup_fixed_full_20261117_a`完成综合、布局和布线；综合0 Error/0 Critical Warning，综合优化摘要770 Warning。原hold修复脚本只接受GPIF→SYS方向，本次出现已存在的反向SYS→GPIF Gray同步路径，因范围检查拒绝而退出；保留该目录原`build_result.json`的pass=false，不能把这次包装器运行称为一次通过。

核对`gpif_transport_buffers`、`transport_async_fifo`、`async_fifo_wrap`的实际时钟和连接后，两个构建脚本同步支持USB FIFO/占用计数的两个方向。仍须逐路径核对唯一寄存器源、第一/第二级ASYNC_REG、直接连接、正确时钟方向、第二级setup已满足且无例外；按Fast/Slow的min/max四角求合法物理布线窗口，并恢复全角分析。未新增时序例外或放宽时钟、IO、uncertainty、bus-skew约束。

从**同一次全新构建**的`full_build/pre_hold_repair.dcp`继续，输出`D:/Project/Test/setup_fixed_closure_20261117_a`。检查点SHA256为`5368e05446b08dcbe5ad13321c2f87efd6c413d73033724dfa0453b4134784b8`。续跑前`verify-synthesis`验证105项综合输入及synth.dcp哈希一致；原source_inputs全部比较仅两个hold修复脚本变化，RTL和所有约束未变，记录于原构建`continuation_provenance.json`。不是历史版本检查点复用。

续跑验证12个端点并逐条重布线，重新执行完整路由、四角setup/hold、DRC、check_timing、pulse-width和ADC/DAC pad检查，源输入129项未变，生成BIT后返回`ROUTED_TIMING_CLOSURE_PASS`、进程退出码0。

- Routed WNS **+0.280ns** / TNS0 / setup失败端点0；WHS **+0.010ns** / THS0 / hold失败端点0；WPWS+4.458ns，无脉宽失败。
- 276765条可布线网络全部完成，路由错误0。
- DAC pad最小裕量7.006ns，AD4630 pad最小裕量3.139ns，均PASS。
- check_timing必查项均为0，仅保留既有转发时钟`FPGA_GPIF_PCLK`的no_output_delay条目。
- 最终DRC为4871条Warning，无Error/Critical Warning；包括DSP流水建议4860条、IO buffering10条、no routable loads1条，不宣称零告警。
- 最终资源：133611 LUT、97991 FF、107 RAMB36、1554 DSP。
- BIT：`D:/Project/Test/setup_fixed_closure_20261117_a/vapor_lidar_top.bit`。
- BIT SHA256：`11500d41cb140699398aedce07a31003f9bc8e044b309ddb5b65d809bf0c9bb8`，已独立计算核对。

CDC端点清单与基线完全匹配2/2：CDC-10 Critical1、CDC-3 Info1。routed结构检查返回`FORMAL_CDC_NETLIST_REVIEW_PASS memory_entries=0 reset_entries=1`，12项bus-skew全部MET，最小裕量8.490ns。证据位于续跑目录`cdc_review/`。最终汇总为`validation_result.json`；BIT生成及CDC复核后再次核对129项构建输入，均未改变。

离线修复阶段用户已断电，未执行硬件操作。下述上板验证是在用户随后重新授权后执行。

## 上板验证（2026-11-17，无波形输出）

证据目录为`D:/Project/Test/setup_board_20261117_a`。加载前独立核对上述BIT的SHA256完全一致，JTAG目标序列号`13620207920cf6`、器件`xcku11p`、IDCODE`04A4E093`均符合预期。仅加载SRAM；`console.log`记录`FPGA_JTAG_SRAM_PROGRAM_PASS`，EOS、内部DONE、DONE引脚均为1，CRC、IDCODE、安全和包格式错误均为0。

- USB GP01诊断、17项寄存器读取通过；两路WMS API=`0x50505301`、两路SOS API=`0x534F5301`。原始报文与请求保存在`interfaces/`。
- 两路WMS在禁用状态下完成模式1/0写入、回读及原值恢复，未启动输出。
- 两路DLIA分别完成2～8阶、1MHz输入率、1kHz截止频率的14组系数上传。每组30个系数逐字回读一致，commit后检查active order/profile、generation递增、active rate/cutoff。全部通过；结束后均恢复原截止频率的内置4阶配置。
- AI8参数邮箱通过FC03读取CH5 PV（仪表地址`0x0604`），完成计数推进且状态=`0x20000`，返回原码293。此项仅证明读事务成功，未检查该通道仪表报警，未验收温控闭环；未写设定温度或发送FC10。
- 接口及功能脚本分别校验46和674个VLP帧，合计720帧CRC正确，未出现协议/超时错误。结束时回读系统、两路WMS/DAC/ADC/DLIA、AI8和电机CONTROL均为0，USB句柄已释放。功能明细与原始报文位于`functional/`。

本次通过范围为无波形输出的配置与通信检查。未写Flash，未执行PPS→DAC→ADC联动、DLIA实物信号数值精度、长期采集稳定性或温控闭环验收。新BIT保留在FPGA SRAM，掉电后需重新加载。
