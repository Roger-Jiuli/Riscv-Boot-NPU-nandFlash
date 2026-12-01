# NPU 单模块 ASIC 综合 · 100 MHz 基线（Synopsys DC / SMIC 130nm）

## 目标与边界

- **顶层**：`npu_top`。
- **频率**：100 MHz，时钟周期 10 ns。
- **工艺库**：`smic13_tt.db`。
- **工具**：Synopsys Design Compiler。

## 目录

```text
NPU_ASIC_DC_SMIC130_100MHz/
├── rtl/npu/                   # 原版 NPU RTL 快照（保持原样）
└── syn/npu/
    ├── README.md              # 本文
    ├── run_100m.sh            # 一键执行 + preflight + 结果文件检查
    ├── scripts/
    │   ├── setup.tcl          # SMIC13 TT .db 配置
    │   ├── filelist.f         # 15 个 NPU .sv 与 npu_defs.svh include 路径
    │   └── run_dc.tcl         # DC analyze 至 netlist 的完整流程
    ├── constraints/
    │   └── npu_100m.sdc       # 100 MHz 初版 Block 约束
    ├── tools/
    │   ├── preflight.py       # 源码存在性检查
    │   └── check_results.py   # 报告/Netlist/DDC/SDC 检查
    ├── logs/                  # DC transcript
    ├── reports/100m/          # QoR、Area、Timing、Reference、Resources 等
    └── outputs/100m/          # 综合后的 Verilog、DDC、SDC
```

## 运行

将整个目录解压到 Linux 工作目录，保持 `syn/npu` 与 `rtl/npu` 的相对位置：

```bash
cd NPU_ASIC_DC_SMIC130_100MHz/syn/npu
# 只有标准路径改变时才需要设置：
export SMIC13_LIB_DIR=/home/design/pdk/smic13/STD/Synopsys
./run_100m.sh
```

或者不用 shell 包装，直接照 CPU 的方式：

```bash
cd NPU_ASIC_DC_SMIC130_100MHz/syn/npu
mkdir -p logs
# 需自行查看 DC 的退出状态与日志
set -o pipefail
dc_shell -f ./scripts/run_dc.tcl 2>&1 | tee ./logs/dc_100m.log
```

**务必从 `syn/npu` 目录执行**，因为 filelist、RTL、约束路径均以它作为相对基准。

## SDC 与 CPU 100M 对齐

| 参数                | 设置                                 |
| ----------------- | ---------------------------------- |
| Clock             | `clk`，10.000 ns，50% duty           |
| Setup uncertainty | 1.000 ns                           |
| Input delay       | 1.000 ns（排除 clk 与 rst_n）           |
| Output delay      | 1.000 ns                           |
| Reset             | `rst_n` 为异步复位，初版屏蔽从复位端口发出的普通数据时序路径 |

上述 Input/Output Delay 与 CPU 旧约束相同，用于**探索性对比**；不代表真实的 SoC 接口预算。暂未建立 I/O 驱动模型、输出负载、时钟树、Hold/Recovery/Removal、DFT、OCV、工艺角等签核约束。该 SDC 不可当作 signoff SDC。

## 运行后怎么读报告

| 路径                                         | 用途                               |
| ------------------------------------------ | -------------------------------- |
| `reports/100m/check_design_precompile.rpt` | Elaborate/Link 后设计结构检查           |
| `reports/100m/check_timing_precompile.rpt` | 编译前时序约束检查                        |
| `reports/100m/qor.rpt`                     | WNS、TNS、面积等综合摘要                  |
| `reports/100m/area.rpt`                    | 层级面积，重点看 PE、AddrGen、Memory       |
| `reports/100m/timing_max.rpt`              | 最差 Setup 路径（30 条）                |
| `reports/100m/timing_min.rpt`              | 探索性 Min Delay 路径（非 Hold signoff） |
| `reports/100m/constraint_violators.rpt`    | 约束违例                             |
| `reports/100m/reference.rpt`               | 实例/单元类型统计                        |
| `reports/100m/resources.rpt`               | DC 可提供时的算术资源报告                   |
| `outputs/100m/npu_top_netlist.v`           | 门级网表                             |
| `outputs/100m/npu_top.ddc`                 | DC 数据库                           |
| `outputs/100m/npu_top.sdc`                 | 导出的约束                            |

**关键审查：**

1. `analyze/elaborate/link` 是否确实成功，是否存在 unresolved references / latch / multiple drivers。
2. `check_timing` 是否有真实未约束数据路径；Reset 例外不能视为全部路径都受约束。
3. `qor.rpt` 中 WNS、TNS；**若 WNS < 0，100 MHz 目标就没有在该模型/约束下满足**。
4. `area.rpt` 中 PE Array、`npu_addr_gen`、Requant 与 Buffer 比例；查看 `resources.rpt` 是否存在变量除法器大面积实现。
5. **SRAM 映射：** 本包只有 `smic13_tt.db` 标准单元库，没有 SRAM Macro .db、LEF 或显式 Macro Wrapper。IBUF/WBUF/OBUF 可能综合为寄存器+MUX；当前输出是纯 Standard Cell 探索基线，**不能把它当成使用 SRAM Macro 后的最终面积**。
6. 该 RTL 快照取自用户提供的 `rtl.zip`；近期 RGB FIFO 问题如在你的正式 RTL 中已修复，应将同版 RTL 同时用于仿真/综合并重新生成校验记录，避免不同版本结果混淆。

## 工具和版本说明

本地未安装 Design Compiler、SMIC 工艺库，也没有运行物理实现。因此这里不提供任何伪造的 Area / WNS / TNS / SRAM 映射结论。报告目录空置是正常的，执行后由 DC 生成。

## 预检

```bash
python3 tools/preflight.py
# 综合后：
python3 tools/check_results.py --reports reports/100m --outputs outputs/100m --log logs/dc_100m.log
```

`preflight.py` 只检查源码、文件列表和顶层模块存在性，**不能替代 Elaborate/Lint**。`check_results.py` 只检测产物和粗略日志，不会把报告存在当作已满足时序。
