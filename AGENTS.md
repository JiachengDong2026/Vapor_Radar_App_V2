# Repository Guidelines

## Project Structure & Module Organization

这是面向 Xilinx XCKU11P-2FFVA1156I 的 Verilog-2001 FPGA 工程。可复用 RTL 位于 `fpga/rtl/common`，全局宏、寄存器和错误码位于 `fpga/rtl/include`。公共仿真模型、BFM 和 checker 位于 `fpga/sim/common`；回归 testbench 与综合 smoke top 位于 `fpga/tests`。`fpga/scripts` 保存静态检查脚本，`fpga/vivado_check.tcl` 是 Vivado 验证入口，报告输出到 `fpga/reports`。需求、接口和开发规范集中在 `Docs/`，修改接口前先查阅对应文档。

## Build, Test, and Development Commands

在仓库根目录执行：

```bash
python fpga/scripts/check_baseline.py
vivado -mode batch -source fpga/vivado_check.tcl
```

前者检查必需文件、冻结 ID/位宽及基础 Verilog 结构，并应输出 `BASELINE_STATIC_CHECK_PASS`。后者运行公共 behavioral simulation、out-of-context synthesis、timing、CDC、`check_timing` 和 utilization 检查；需要已配置好的 Vivado 环境，并在 `fpga/reports` 生成报告。

## Coding Style & Naming Conventions

RTL 使用 Verilog-2001，保持 4 空格缩进和小写下划线模块名，文件名与模块名一致。沿用现有端口命名，如 `s_valid`、`m_ready` 和低有效复位 `rst_n`。公共宏使用全大写下划线（例如 `BULK_DATA_WIDTH`），常量和寄存器地址集中维护在 include 文件中。复用既有 FIFO、CDC、stream 和配置总线模块。仓库未配置统一格式化工具，编辑时遵循相邻代码风格。

## Testing Guidelines

每个新增模块应配套独立 testbench，采用 `tb_<模块名>.v` 命名，优先复用 `fpga/sim/common` 的 BFM、sink 和时钟模型。使用 Vivado behavioral simulation，覆盖正常握手、背压、复位、边界条件及错误路径；公共接口变更须同时更新仿真和综合 smoke test。仓库未规定量化覆盖率门槛。提交前至少运行 `check_baseline.py`，涉及公共 RTL 时再运行完整 Vivado 检查；静态通过不能替代动态验证，未运行的检查应明确说明。

## Commit & Pull Request Guidelines

近期提交采用简短、祈使式英文主题（如 `Add project README`、`Remove generated FPGA reports`），一条提交聚焦一个逻辑变更。PR 应说明影响的 RTL/接口、验证命令及结果，链接相关任务或文档；若涉及波形、时序或资源变化，附上报告路径或关键摘要。不要提交生成的 Vivado 工程、临时文件或大体积报告，除非任务明确要求。

## Documentation and Interface Changes

修改公共 stream、寄存器、数据格式、时序语义或硬件管脚时，必须同步更新 `Docs/` 中的规范、头文件、testbench 和版本记录，确保文档、RTL 与验证环境保持一致。

## Desktop BIT Delivery

用户要求（2026-11-17）：每次交付新的下位机BIT，必须同步更新桌面一键烧录入口所用版本。使用`fpga/scripts/desktop_programmer/publish.py`，将已通过整机时序、路由及CDC复核的BIT和资格JSON发布到`D:/Project/FPGA_Programmer`，桌面入口为`FPGA_Program.cmd`。发布前核对BIT哈希，发布后执行`program.py --check`；未签核或失败构建不得覆盖当前版本。保留历史版本、previous.json及每次烧录日志。默认只加载SRAM，不写Flash；发布或烧录不包含激光/波形启用授权。详见`Docs/integration/DESKTOP_PROGRAMMER.md`。

## 启动 Flash 更新

明确要求固化到启动 Flash 时，本板的 U2（MT25QU256，32 MiB）默认复用同板备份并写入压缩的 SPIx4 启动镜像。桌面一键入口仍用于 SRAM 调试。

1. 更新前核对板卡身份、JEDEC ID `20 BB 19`、启动分区、自上次校验后的写入记录，以及备份和已知可启动恢复镜像的 SHA-256。均吻合时跳过全片读回。首次编程前的全 `FF` 备份用于恢复空白状态，回滚到桌面版 `dab6d5d` 使用已校验的 `flash-preserved.mcs`。局部内容不确定时，先备份待覆盖区域及边界扇区。整片状态未知时重新做全片备份。
2. 从本次交付版本的签核 `routed.dcp` 导出 SPIx4 启动镜像，将 `BITSTREAM.GENERAL.COMPRESS` 显式设为 `TRUE`，沿用已验收的其余启动参数。若 `fpga/scripts/export_flash_image.tcl` 默认值为 `FALSE`，在独立导出副本中覆盖该值。核对 MCS 地址、校验和与 BIN 载荷，记录散列。
3. 用最终写入 Flash 的目标地址、长度和完整目标字节的 SHA-256（含末扇区保留数据）对照同板上次成功 `Verify` 的记录。三项相同、写入历史可追溯且目标区自校验后未被改写时，直接复用结果，跳过本次擦写和校验。中断的烧录或启动异常须重新核实目标区。
4. 内容变化时，本板使用 3 MHz JTAG，仅擦写文件覆盖的 64 KiB 扇区，保留边界扇区中的其余数据。常规流程选择 `Erase`、`Program` 和一次完整目标区 `Verify`。跳过单独的 `Blank Check`。校验通过后，省去额外的芯片 `Checksum`、第二次 `Verify` 和全片读回。校验失败按故障处理。
5. 首次使用压缩镜像或变更启动方式时，记录实际耗时，并验证从 Flash 自主启动和主电源断电冷启动，读回 DONE/EOS 与启动状态。

[备份复用、压缩导出及回滚预演记录](https://github.com/JiachengDong2026/Vapor_Radar_App_V2/blob/928ba09a4fe019607679f7689d51c309653623c0/Docs/protocol/DAB6_FLASH_UPDATE_TIMING_20261129.md)

## Automatic Commit and Push

只要完成任何代码、RTL、脚本、测试或文档改动，默认执行以下收尾流程：

1. 只提交本次改动相关的文件，保留用户已有的无关修改、未跟踪文件和实验产物。
2. 提交前运行本任务适用的静态检查、仿真或构建验证，并在提交说明中记录结果。
3. 使用清晰的非交互式 Git 命令创建提交。
4. 提交完成后自动推送到当前分支对应的 `origin` 远端；如果远端有新提交，先获取并以非破坏方式合并后再推送，不改写已有远端历史。
5. 推送失败时保留本地提交，明确记录失败原因，不重复创建相同提交。
6. 不自动烧录 FPGA、写入 Flash、操作实物设备或发布 BIT；这些操作仍需用户明确授权，并遵守本文件的 BIT 交付规则。
