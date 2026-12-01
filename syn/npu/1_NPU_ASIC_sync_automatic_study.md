# NPU ASIC 综合学习笔记｜Design Compiler + SMIC130 + 100 MHz

> 版本：2026-11-18。针对 `NPU_ASIC_DC_SMIC130_100MHz_完整综合工程.zip` 的**实际源码文件**逐一解释，并补充本次讨论的库路径、SRAM Macro、Setup/Hold 和可变除法优化。所有示例的 SRAM 名称为**假设**，非现有 PDK 文件清单。**没有运行 DC，也没有获得实际 NPU 面积或时序报告。**

## 0. 一张图理解全流程

```text
RTL(npu_top.sv等) ─────┐
SMIC标准单元 .db ──────┤
SDC时序约束 ────────────┼──> dc_shell: analyze -> elaborate -> link -> compile_ultra
SRAM Macro .db(未来) ───┘                                │
                                             ├── 门级网表 .v
                                             ├── DC设计数据库 .ddc
                                             ├── 导出的 .sdc
                                             └── QoR/面积/时序/资源报告
```

- ModelSim：依据 TB 执行行为并比较结果；DC：构建硬件电路，选择工艺标准单元并按约束优化。
- 100 MHz = 10 ns 主时钟周期。`create_clock` 是**约束**，不会产生物理振荡器。
- 此项目仅 NPU Block，不包含 CPU、TB 和 DSRAM 行为模型。**原 CPU 工程与 NPU RTL 都不修改**。
- 目录 `syn/npu/` 与 `rtl/npu/` 同属 ZIP 根目录，运行命令的工作目录是 `syn/npu`。

## 1. `search_path` / `target_library` / `link_library`：用一个实际案例记忆

假设 Linux 上有这三份库：

```text
/home/design/pdk/smic13/STD/Synopsys/smic13_tt.db    # 原 CPU 配置中指向的标准单元库
/home/design/pdk/smic13/SRAM/SRAM_256x8_1RW_tt.db    # 假设存在的 SRAM 逻辑/时序库
/home/design/pdk/smic13/SRAM/SRAM_256x8_1RW.lef      # 假设存在的物理抽象文件
```

**第一关：文件在哪？**

```tcl
set_app_var search_path [concat $search_path [list     /home/design/pdk/smic13/STD/Synopsys     /home/design/pdk/smic13/SRAM]]
```

`search_path` 是**目录**列表。将 SRAM 所在目录加入这里，仅表示文件可能被找到；**不表示 SRAM 自动获得实例，也不表示数组自动映射 SRAM**。`search_path` 常用于 DC 寻找 `.db`、用户明确读取的文件及模块引用依赖。

**第二关：RTL 中普通逻辑，用哪些真实单元实现？**

```tcl
set_app_var target_library [list smic13_tt.db]
```

PE 里的加法/乘法最终要实现为库中门和触发器。`target_library` 是标准单元映射的候选库；DC 根据目标时钟、负载、时序模型和面积选择具体单元。**SRAM Macro 通常不应直接放入普通 target_library 让 DC 任意拿来当逻辑门映射。**

**第三关：已有实例究竟是什么？**

```systemverilog
// 假设的 SRAM Macro 名称及引脚，实际必须按供应商手册确认。
SRAM_256x8_1RW u_wbuf_ram (.CLK(clk), .ADDR(addr), .DIN(wdata), .DOUT(rdata), .CEN(cen), .WEN(wen));
```

```tcl
set_app_var link_library [list "*" smic13_tt.db SRAM_256x8_1RW_tt.db]
```

`link_library` 用来解析实例引用：`*` 先查已载入的设计，`.db` 用来解析标准单元和 SRAM Macro 等库单元。宏没有在 link_library 中正确引用时，`link` 可能出现 unresolved reference。注意 `.lef` 不是放进普通 `link_library` 的，它主要给后端物理实现工具。

| 场景 | 需要用到什么 | 为什么 |
|---|---|---|
| DC 提示找不到 `smic13_tt.db` | 检查 `search_path` 和实际文件 | 工具根本找不到库文件 |
| 普通逻辑要映射成 SMIC13 门 | `target_library=smic13_tt.db` | 决定可选标准单元与时序、面积模型 |
| RTL 例化了一个 SRAM，但 `link` 报 unresolved | 正确的 Macro `.db` + `link_library` + 一致的实例名/端口 | 用宏库定义解析该实例 |
| 已经有 SRAM `.db`，RTL 仍然是寄存器阵列 | 设计 SRAM Wrapper / 明确 Macro 映射 | `link_library` 不会凭空把数组替换成 SRAM |
| 后端需要放置 SRAM 的物理块 | SRAM LEF/等效物理数据库 | 布局布线必须知道尺寸、引脚和布线障碍 |

记忆法：**search = 去哪里找；target = 普通逻辑选谁做；link = 已有实例是谁。**

## 2. SRAM：为什么最好在微架构确定前了解工艺 Macro？

### 2.1 当前 NPU 实际代码的存储组织

| Buffer | RTL 存储结构 | 候选物理映射 | 必须关注的访问方式 |
|---|---|---|---|
| IBUF | `2 set × 8 bank × 64 × 32 bit` | 16 个 64×32 存储块 | 8 Bank 并行读，写入选择 set/bank |
| WBUF | `2 set × 8 bank × 256 × 8 bit` | 16 个 256×8 存储块 | 8 Bank 并行读，8-bit bank-write-enable |
| OBUF | `2 bank × 32 × 64 bit` | 2 个 32×64 存储块 | 同周期可能对不同 Bank 分别读写 |
| IBUF 行元数据 | `2×8×65×6 bit` | 小寄存器阵列或特定存储 | 存在组合读索引，直接同步 SRAM 替代不一定可行 |

IBUF 源码中的关键读写语义：

```systemverilog
always_ff @(posedge clk)
    if (wr_en) data_mem[wr_pp][wr_bank][wr_addr] <= wr_data;

always_ff @(posedge clk)
    if (rd_en)
        for (int b=0; b<8; b++)
            rd_data[b] <= data_mem[rd_pp][b][rd_addr[b]];
```

这告诉我们：不能只看“总共有 4KiB”。还必须看**每周期多少个独立访问、读延迟、地址数量、能否同时读写、同地址冲突语义**。

### 2.2 工业界的典型做法

1. 架构阶段把算法需要的并行带宽、Bank 数、深度、字宽、读写端口、Latency 列清楚。
2. 从 Foundry/Memory Compiler/IP 供应商拿到**可用 Macro 清单**，核对是否有满足要求的尺寸、端口和 PVT 版本。若不匹配，先权衡拓扑、时间复用、容量补齐与功耗。
3. 定义**工艺无关的 Memory Wrapper 接口**（读写使能、地址、数据、Valid/Latency）。在 ASIC Wrapper 内显式例化相应 SRAM Macro；在仿真 Wrapper 内用等价行为模型。
4. DC 用 Macro 的 Liberty/.db 链接实例；后端用 LEF/物理抽象和布局时序文件。检查综合网表里真的保留该 SRAM 实例、没有大量展开为 FF。
5. 特别核对同步读、输出寄存器、芯片使能极性、写掩码粒度、Read-First/Write-First/No-Change、同址冲突和 Reset。

**并非所有 DC 流程都只能显式例化 SRAM。** 可以有带特定规则的 Memory Inference / Mapping Flow，但它需要配套的映射工具、规则与 Macro，并且必须匹配 RTL 语义。**对于手头这套只加载 `smic13_tt.db` 的通用 DC 脚本，不能假设已经配置这种流程。**

### 2.3 为什么不一开始直接把所有 Buffer 写死成某型号 SRAM？

这样会影响仿真可移植性和换工艺成本。折中是：**体系结构早期了解可用 Macro，顶层使用统一 Wrapper，ASIC 实现端显式例化具体 Macro。** SRAM 库接口完全确定前，不要猜引脚并写进交付 RTL。

### 2.4 SRAM 需要的交付文件一览

| 文件 | 用途 | 一般谁使用 |
|---|---|---|
| `.lib` / `.db` | SRAM 引脚、功能、时序、功耗、PVT 模型 | DC / STA |
| 仿真 Verilog Model | 功能与时序仿真 | ModelSim 等仿真工具 |
| `.lef` 或等价物理抽象 | 物理尺寸、引脚、布线 blockage | P&R |
| GDSII | Macro 版图数据 | 版图合并与签核 |
| Datasheet/集成指南 | 端口、时序、测试模式、功耗与约束 | RTL / 综合 / 后端 / DFT |

**本工程中并没有收到 SRAM Macro 文件，也没有证据表明 `smic13_tt.db` 包含 SRAM Macro。** 故只能做纯标准单元综合基线。即使综合得到面积，也不能把它当作最终 SRAM ASIC 面积。

## 3. Setup/Hold：Ideal Clock 下仍会发生 Hold 违例

### 3.1 Setup 和 Hold 本质不同

- Setup：数据必须在**下一个采样边沿之前**准备好。时钟周期通常参与预算。
- Hold：数据在**当前采样边沿之后**必须保持一段时间，关注的是最短路径。单纯放宽时钟周期通常不能修复同沿 Hold。

**Ideal Clock** 不意味着数据路径没有延迟，也不意味着接收触发器没有 Hold Time。它只意味着还没有依据真实 CTS 网络计算实际时钟传播/Skew（默认理想模型可能另有显式 latency/uncertainty）。

考虑同一时钟域的两级 FF，零 Skew：

```text
FF_A Clock-to-Q(min)  = 0.05 ns
组合逻辑延迟(min)      = 0.02 ns
FF_B Hold Time        = 0.10 ns
Hold uncertainty      = 0.00 ns

数据最早到达：0.05 + 0.02 = 0.07 ns
保持要求：    0.10 ns
Hold Slack = 0.07 - 0.10 = -0.03 ns  → 已经违例！
```

若额外设置 `-hold 0.10`，简化情形下 Hold Slack 再减少 0.10 ns 变为 -0.13 ns。**不设置 Hold Uncertainty ≠ 禁用 Hold 检查**。

### 3.2 当前 SDC 的使用边界

当前 NPU/CPU 基线均为：10ns、Setup Uncertainty 1ns、I/O Delay 各 1ns。作为**100MHz 初步 Setup/面积探索**可以使用；不能据此签核 Hold 或真实 SoC I/O 时序。

若想对 Hold 留一个初步裕量，可追加：

```tcl
set_clock_uncertainty -setup 1.000 [get_clocks clk]
set_clock_uncertainty -hold  0.100 [get_clocks clk]
```

`0.100 ns` **是演示/暂定预算，不是 SMIC 工艺数据**。原来的 CPU 基线没有它。若本轮目标是和 CPU 严格同条件比较，**先保持原约束不变**，另开一个带 Hold Margin 的实验配置，避免混淆两次实验的可比性。

### 3.3 为什么还要检查 Hold？

```tcl
report_timing -delay_type min -max_paths 20
report_timing -delay_type max -max_paths 20
```

- `min` 关注最短路径（Hold 风险）；`max` 关注最长路径（Setup 风险）。
- 初步 DC 综合通常是 Ideal Clock 和有限线延迟估计，不是最终 CTS/Route 后的时序模型。
- 实际 Hold 关注快角、低温等更易使最短路径变短的条件（具体看 PDK），需要对应工艺角 `.db`，以及 CTS/Route 后传播时钟与寄生。
- 真正的 Hold 修复通常在后端通过插入延迟单元/Buffer、调整时钟树等实现，同时防止 Setup 恶化。
- **没有找到 Hold Violation** 的解释可能是“当前模型与约束下没违例”，绝不是“理想时钟让 Hold 违例不可能存在”。

### 3.4 Reset 不是一句 `set_false_path` 就做完

当前 NPU SDC 写了 `set_false_path -from [get_ports rst_n]`。它是初步同步数据路径的时序例外，**不等于复位的 recovery/removal 检查已经签核**。后续还需明确异步复位释放同步策略、复位树以及复位时序签核。

## 4. 后续 RTL 优化专题：用算法替代变量除法

实际 NPU 的 `npu_addr_gen`/`npu_mem_engine` 有运行时变量除法。例如：

```systemverilog
row = linear_index / run_width;
col = linear_index % run_width;
```

变量除数不是常数，综合可能实现昂贵的组合除法/取模结构。注意：**需要先用报告确认是否真成面积/时序瓶颈，不能凭 RTL 字符断定它一定最慢。**

如果 `linear_index` 是连续扫描的计数器，可以考虑直接维护 `(row,col)`：

```systemverilog
if (advance) begin
    if (col == width_minus_one) begin
        col <= 0;
        row <= row + 1;
    end else begin
        col <= col + 1;
    end
end
```

这是比较器+计数器的潜在替代，但**不能直接替换原 RTL**，除非证明地址跳转、Stall、Tile 切换、重装载、行首边界、握手周期、输出延迟都完全等价。其他可用策略：固定/有限除数专用电路、预计算商余数、增量地址运算、针对 stride/kernel 参数做有限配置优化。

未来优化顺序：`100MHz 标准单元综合 → 找出关键资源/路径 → 数学等价推导 → 新旧 RTL 对照验证 → 定向与 V8 E2E 回归 → 重综合比较面积/WNS/TNS`。

---

# 第二篇：逐文件读懂实际交付工程

下面列出的源代码全部直接取自交付 ZIP，不是凭记忆改写。`rtl/npu` 下 15 个 `.sv` 是 DUT 源码快照，不属于综合流程脚本；它们均由 `filelist.f` 引入。

## 5. `scripts/setup.tcl` — 环境与工艺库

**原始文件：`scripts/setup.tcl`**

```tcl
# Same standard-cell setup as syn/rv32i_cpu/scripts/setup.tcl.
# Override library directory without editing RTL or this file:
#   export SMIC13_LIB_DIR=/home/design/pdk/smic13/STD/Synopsys
if {[info exists ::env(SMIC13_LIB_DIR)] && $::env(SMIC13_LIB_DIR) ne ""} {
    set lib_dir $::env(SMIC13_LIB_DIR)
} else {
    set lib_dir "/home/design/pdk/smic13/STD/Synopsys"
}
set lib_file [file join $lib_dir smic13_tt.db]
if {![file exists $lib_file]} {
    error "Missing SMIC130 Liberty .db: $lib_file (set SMIC13_LIB_DIR)"
}
set_app_var search_path [concat $search_path [list $lib_dir]]
set_app_var target_library [list smic13_tt.db]
set_app_var link_library [concat [list "*"] $target_library]
echo "[format {SMIC13 TT library: %s} $lib_file]"
```

逐句解释：

1. `if {[info exists ::env(SMIC13_LIB_DIR)] && ... ne ""}`：先确认系统环境变量存在且不为空；有则使用用户设置的 PDK 目录，否则使用原 CPU 的默认路径。
2. `set lib_file [file join $lib_dir smic13_tt.db]`：`[ ]` 先执行 Tcl 命令；`file join` 可靠拼接文件路径。
3. `if {![file exists $lib_file]} { error ... }`：库不存在立即失败，不要继续出“假综合结果”。
4. `set_app_var search_path ...`：保留原搜索目录并追加标准单元库所在目录。
5. `set_app_var target_library ...`：标准单元候选库是 TT 的 `.db`。
6. `set_app_var link_library ...`：`*` 查已载入对象，再查标准单元库。日后实例化 SRAM 需追加真实 Macro 库。
7. `echo ...`：日志记录实际选择的库路径。

**常见故障**：库文件存在但 DC 报查找失败→检查 search_path；Macro  unresolved→检查 Macro 名、link_library 与 `.db` cell 定义；无 SRAM 被使用→应检查 Wrapper/映射方案，而不是只调整路径。

## 6. `scripts/filelist.f` — RTL 输入文件与 Include 路径

**原始文件：`scripts/filelist.f`**

```text
+incdir+../../rtl/npu
../../rtl/npu/control/npu_regfile.sv
../../rtl/npu/control/npu_controller.sv
../../rtl/npu/control/npu_addr_gen.sv
../../rtl/npu/memory/input_buffer.sv
../../rtl/npu/memory/weight_buffer.sv
../../rtl/npu/memory/bias_buffer.sv
../../rtl/npu/memory/output_buffer.sv
../../rtl/npu/compute/compute_sequencer.sv
../../rtl/npu/compute/compute_c1.sv
../../rtl/npu/compute/data_distributor.sv
../../rtl/npu/compute/pe.sv
../../rtl/npu/compute/pe_array.sv
../../rtl/npu/postprocess/requant_unit.sv
../../rtl/npu/memory/npu_mem_engine.sv
../../rtl/npu/npu_top.sv
```

- `+incdir+../../rtl/npu`：让 SystemVerilog 前端找到 `` `include "npu_defs.svh" ``；头文件不需要像 module 一样单独 Elaborate。
- 后续 15 条 `.sv` 路径：控制/地址发生器、IBUF/WBUF/Bias/OBUF、Compute/PE、Requant、Memory Engine、最后 `npu_top`。
- 这里**禁止**把 `tb_npu_top.sv`、`tb_dsram_model.sv`、仿真 Driver/Monitor 加进综合文件清单。
- `+incdir+` 是 Verilog 前端选项，不是 SRAM 库搜索路径。注意区分它与 `search_path`。
- 所有相对路径基于执行时工作目录 `syn/npu`，不是 `.f` 文件自己所在的 `scripts/` 子目录。

## 7. `constraints/npu_100m.sdc` — 100MHz 时序模型

**原始文件：`constraints/npu_100m.sdc`**

```tcl
# NPU block-level baseline, consistent with CPU's cpu.sdc (100 MHz).
# Clock = 10 ns; setup uncertainty = 1 ns; IO in/out delays = 1 ns.
# IO assumptions are provisional, NOT a signed-off SoC interface budget.
create_clock -name clk -period 10.000 -waveform {0.000 5.000} [get_ports clk]
set_clock_uncertainty -setup 1.000 [get_clocks clk]

set DATA_INPUTS [remove_from_collection [all_inputs] [get_ports {clk rst_n}]]
set_input_delay -clock clk 1.000 $DATA_INPUTS
set_output_delay -clock clk 1.000 [all_outputs]

# Asynchronous reset is not treated as synchronous functional data input.
# Reset recovery/removal and DFT constraints require a dedicated signoff stage.
set_false_path -from [get_ports rst_n]
```

逐行解释：

1. `create_clock ... -period 10 -waveform {0 5}`：为顶层时钟端口建立 10ns、50% 占空比的时钟约束。不会驱动 RTL 的 `clk`。
2. `set_clock_uncertainty -setup 1`：预留 Setup 不确定性。简化的同沿内部路径预算为 `10 - 1 = 9ns`，但还要扣除 Clock-to-Q、Setup Time 等真实库延迟。
3. `all_inputs`：所有顶层输入；`get_ports {clk rst_n}` 获取时钟和异步复位；`remove_from_collection` 做集合差。`DATA_INPUTS` 是 **DC 对象集合**。
4. `set_input_delay -clock clk 1 $DATA_INPUTS`：假设上游占去 1ns 的输入时序预算；不是 Verilog 的 `#1`。
5. `set_output_delay -clock clk 1 [all_outputs]`：假设下游要求预留 1ns，约束顶层输出路径。
6. `set_false_path -from rst_n`：初步处理复位作为普通数据输入的例外；不等同于 Reset Recovery/Removal Signoff。

注意：这里尚无输入驱动斜率 (`set_input_transition`/`set_driving_cell`)、输出负载 (`set_load`)、完整 Reset、跨域及 IO 时序方案。它是 CPU 可比的**早期基线**。

**是否现在加 `-hold`？** 若目标是“原 CPU 与 NPU 严格相同条件的 100MHz 基线”，先不变更原工程 SDC；Hold Margin 请单独开实验，或明确记录变更，不要混淆结果。见第 3 节。

## 8. `scripts/run_dc.tcl` — Design Compiler 的主执行脚本

**原始文件：`scripts/run_dc.tcl`**

```tcl
# Run only from syn/npu: dc_shell -f ./scripts/run_dc.tcl | tee ./logs/dc_100m.log
# NPU-only; does not modify the RTL or the CPU synthesis flow.
set TOP npu_top
set REPORT_DIR ./reports/100m
set OUTPUT_DIR ./outputs/100m
file mkdir ./reports
file mkdir ./outputs
file mkdir ./logs
file mkdir $REPORT_DIR
file mkdir $OUTPUT_DIR

# Fail explicitly when critical stages fail instead of printing false success.
proc mandatory {title script_body} {
    echo "========== $title =========="
    if {[catch {uplevel 1 $script_body} result]} {
        echo "ERROR at $title: $result"
        exit 1
    }
}
proc optional_report {title script_body} {
    if {[catch {uplevel 1 $script_body} result]} {
        echo "WARNING: report '$title' unavailable: $result"
    }
}

mandatory SETUP {source ./scripts/setup.tcl}
mandatory ANALYZE {analyze -format sverilog -vcs "-f ./scripts/filelist.f"}
mandatory ELABORATE {elaborate $TOP}
mandatory CURRENT_DESIGN {current_design $TOP}
mandatory LINK {link}
mandatory CHECK_DESIGN_PRE {check_design > $REPORT_DIR/check_design_precompile.rpt}
mandatory SOURCE_SDC {source ./constraints/npu_100m.sdc}
mandatory CHECK_TIMING_PRE {check_timing > $REPORT_DIR/check_timing_precompile.rpt}
mandatory COMPILE_ULTRA {compile_ultra}
mandatory CHECK_DESIGN_POST {check_design > $REPORT_DIR/check_design_postcompile.rpt}
mandatory CHECK_TIMING_POST {check_timing > $REPORT_DIR/check_timing_postcompile.rpt}

mandatory REPORT_QOR {report_qor > $REPORT_DIR/qor.rpt}
mandatory REPORT_AREA {report_area -hierarchy > $REPORT_DIR/area.rpt}
mandatory REPORT_TIMING_MAX {
    report_timing -delay_type max -max_paths 30 -nworst 3 -input_pins -nets > $REPORT_DIR/timing_max.rpt
}
mandatory REPORT_CONSTRAINT {
    report_constraint -all_violators > $REPORT_DIR/constraint_violators.rpt
}
mandatory REPORT_REFERENCE {
    report_reference -hierarchy > $REPORT_DIR/reference.rpt
}
optional_report resources {report_resources > $REPORT_DIR/resources.rpt}
optional_report timing_min {
    report_timing -delay_type min -max_paths 20 -input_pins -nets > $REPORT_DIR/timing_min.rpt
}
optional_report timing_summary {
    report_timing -delay_type max -max_paths 5 > $REPORT_DIR/timing_summary.rpt
}
optional_report clocks {report_clock > $REPORT_DIR/clocks.rpt}

mandatory CHANGE_NAMES {change_names -rules verilog -hierarchy}
mandatory WRITE_NETLIST {
    write_file -format verilog -hierarchy -output $OUTPUT_DIR/npu_top_netlist.v
}
mandatory WRITE_DDC {
    write_file -format ddc -hierarchy -output $OUTPUT_DIR/npu_top.ddc
}
mandatory WRITE_SDC {write_sdc $OUTPUT_DIR/npu_top.sdc}

echo "============================================================"
echo "NPU DC 100MHz script finished. Inspect WARNINGS and reports."
echo "Reports: $REPORT_DIR; Outputs: $OUTPUT_DIR"
echo "Memory macro mapping requires separate compatible macro libraries."
echo "============================================================"
exit
```

按代码执行顺序详解：

| 脚本语句 | 发生了什么 | 失败时常见排查 |
|---|---|---|
| `set TOP/REPORT_DIR/OUTPUT_DIR` | 设置顶层及产物位置 | 是否使用 `npu_top` |
| `file mkdir` | 建日志/报告/网表目录 | 工作目录、权限 |
| `proc mandatory ... catch {uplevel 1 ...}` | 封装关键步骤；Tcl 错误立即失败 | DC 某些 Warning 不以 Tcl Error 抛出，仍要看日志 |
| `proc optional_report ...` | 辅助报告失败只记 Warning | 不能把必要报告放成 optional |
| `source setup.tcl` | 配置工艺库 | 库是否存在/正确 |
| `analyze -format sverilog -vcs "-f ..."` | 用 DC Verilog 前端解析源文件 | 语法/宏/Include/不受支持的 SV 结构 |
| `elaborate $TOP` | 展开参数、Generate、实例层级 | 8×8 PE 是否完整、参数类型与位宽 |
| `current_design $TOP` | 指定后续操作的当前设计 | 防止分析错顶层 |
| `link` | 解析模块/库引用 | unresolved、缺 Macro 定义 |
| `check_design` (pre) | 检查综合前结构 | 未连接、多驱动等问题需结合报告 |
| `source npu_100m.sdc` | 导入时钟和 IO 约束 | 缺对象、错端口 |
| `check_timing` (pre) | 检查时序约束完整性 | 无时钟/未约束路径 |
| `compile_ultra` | 逻辑综合、优化和映射 | 资源爆炸、库不匹配、综合性能 |
| `check_design`/`check_timing` (post) | 对综合后设计复查 | 约束和引用完整性 |
| `report_qor` | WNS/TNS/面积等摘要 | 是否存在时序违例 |
| `report_area -hierarchy` | 层级面积 | 哪块 Buffer/PE/AddrGen 贡献最多 |
| `report_timing -delay_type max` | 最差 Setup 路径 | Startpoint、Endpoint、深逻辑、驱动、负载 |
| `report_constraint -all_violators` | 约束违例汇总 | 哪些约束违反 |
| `report_reference -hierarchy` | 实例和引用统计 | Macro 是否真的被引用 |
| `report_resources` | 算术资源摘要（可选） | 除法/乘法逻辑资源 |
| `report_timing -delay_type min` | 初期 Hold 风险分析（可选） | 不能代替 CTS 后 Hold Signoff |
| `report_clock` | 查看导入的时钟 | 时钟是否为 10ns |
| `change_names -rules verilog -hierarchy` | 保证导出网表的名称合法 | 内部信号名可能变化 |
| `write_file -format verilog` | 生成标准单元门级网表 | 供门级仿真/后端使用 |
| `write_file -format ddc` | 保存 Synopsys 设计数据库 | 方便恢复/继续分析 |
| `write_sdc` | 导出当前时序约束 | 供后续流程接力，不等于后端 Signoff SDC |
| `exit` | 正常退出 DC | Shell 后续会核对报告完整性 |

**特别注意**：`report_timing -delay_type min` 只是**生成一份最短路径报告**，不代表当前 `compile_ultra` 已自动做了完整 Hold 修复。

### WNS / TNS 入门

`Slack = Required Time - Arrival Time`（Setup 路径简化）。例如 Required=9.0ns、Arrival=9.3ns → Slack=-0.3ns，表明该路径违例。WNS 是最差路径余量，TNS 汇总负余量。**要同时检查有没有未约束路径**，WNS=0 不等于全设计正确。

## 9. `run_100m.sh` — Shell 自动化入口

**原始文件：`run_100m.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p logs reports/100m outputs/100m
command -v dc_shell >/dev/null 2>&1 || { echo 'ERROR: dc_shell not found in PATH' >&2; exit 127; }
if [[ ! -f "${SMIC13_LIB_DIR:-/home/design/pdk/smic13/STD/Synopsys}/smic13_tt.db" ]]; then
  echo 'ERROR: smic13_tt.db not found. Set SMIC13_LIB_DIR.' >&2
  exit 2
fi
python3 ./tools/preflight.py
set -o pipefail
dc_shell -f ./scripts/run_dc.tcl 2>&1 | tee ./logs/dc_100m.log
python3 ./tools/check_results.py --reports reports/100m --outputs outputs/100m --log logs/dc_100m.log
```

- `#!/usr/bin/env bash`：使用 Bash 执行。
- `set -euo pipefail`：退出码失败即终止（有 Shell 上下文例外）、未定义变量报错、管道中失败也向上传递。
- `cd "$(dirname "$0")"`：先切到脚本所在 `syn/npu`，使所有相对路径正确。
- `mkdir -p ...`：创建结果目录；不会因为目录已存在就失败。
- `command -v dc_shell`：确保终端能找到 DC 可执行文件（**不代表许可证一定正常**）。
- `[[ ! -f ... ]]`：检查标准单元库 `.db` 文件存在；`${VAR:-default}` 表示未设置或空时用默认。
- `python3 ./tools/preflight.py`：源码存在性检查。
- `dc_shell -f ... 2>&1 | tee ...`：执行 DC，同时显示并保存 stdout/stderr 日志；`pipefail` 避免 DC 失败被 `tee` 成功掩盖。
- `python3 ./tools/check_results.py ...`：检查本次产物/日志。

脚本重复写了一次 `set -o pipefail`；因为前面已设置 `set -euo pipefail`，重复语句无必要，但无功能危害。

## 10. `tools/preflight.py` — 开始前检查输入

**原始文件：`tools/preflight.py`**

```python
#!/usr/bin/env python3
"""Static source and filelist preflight; not a substitute for DC elaboration."""
from pathlib import Path
import re,sys
base=Path(__file__).resolve().parents[1]
paths=[]; includes=[]
for line in (base/'scripts/filelist.f').read_text().splitlines():
    line=line.strip()
    if not line or line.startswith('#'): continue
    if line.startswith('+incdir+'):
        includes.append((base/line[len('+incdir+'):]).resolve());continue
    paths.append((base/line).resolve())
failed=False
for p in includes+paths:
    if not p.exists(): print('MISSING:',p);failed=True
for p in paths:
    if p.exists() and 'module' not in p.read_text(): print('SUSPICIOUS:',p);failed=True
root=base/'../../rtl/npu'
top=(root/'npu_top.sv').resolve()
if top.exists() and not re.search(r'\bmodule\s+npu_top\b',top.read_text()):
    print('ERROR: npu_top module missing');failed=True
print(f'RTL source count: {len(paths)}, include directories: {len(includes)}')
print('Top:',top)
print('Static preflight:', 'FAIL' if failed else 'PASS (file presence only)')
sys.exit(1 if failed else 0)
```

逐行要点：

- `Path(__file__).resolve().parents[1]`：无论从哪里运行，定位到 `syn/npu`。
- `read_text().splitlines()`：逐行读取 filelist；`strip()` 去空白；空行和以 `#` 开头的行跳过。
- `startswith('+incdir+')`：拆出 Include 目录；其他行按 RTL 文件路径收集。
- `p.exists()`：确认文件/目录存在；`'module' in p.read_text()` 只做非常粗糙的文本检查。
- `re.search(r'\bmodule\s+npu_top\b',...)`：检查顶层源码中能找到模块声明文字。
- `sys.exit(1 if failed else 0)`：给 Shell 发送成功/失败状态。

**重要局限**：这些检查不等价于编译、Elaborate、Lint。一个只有注释中带 `module` 的文件也可能通过粗糙的文本检查。

## 11. `tools/check_results.py` — 结束后检查产物

**原始文件：`tools/check_results.py`**

```python
#!/usr/bin/env python3
"""Artifact and basic log checks, not a replacement for STA review."""
from pathlib import Path
import argparse,re,sys
ap=argparse.ArgumentParser()
ap.add_argument('--reports',default='reports/100m')
ap.add_argument('--outputs',default='outputs/100m')
ap.add_argument('--log',default='logs/dc_100m.log')
a=ap.parse_args()
reports=Path(a.reports); outputs=Path(a.outputs); log=Path(a.log)
required_reports=['check_design_precompile.rpt','check_timing_precompile.rpt','check_design_postcompile.rpt',
                  'check_timing_postcompile.rpt','qor.rpt','area.rpt','timing_max.rpt',
                  'constraint_violators.rpt','reference.rpt']
required_outputs=['npu_top_netlist.v','npu_top.ddc','npu_top.sdc']
fail=False
for f in [*(reports/n for n in required_reports),*(outputs/n for n in required_outputs),log]:
    good=f.is_file() and f.stat().st_size>0
    print(('OK ' if good else 'MISSING/EMPTY ')+str(f))
    if not good: fail=True
if log.is_file():
    s=log.read_text(errors='replace')
    if 'NPU DC 100MHz script finished' not in s:
        print('ERROR: completion marker absent');fail=True
    msgs=re.findall(r'(?im)^.*\b(?:Error|Warning):.*$',s)
    print('DC log warning/error lines:',len(msgs))
    for m in msgs[:30]:print('  ',m.strip()[:240])
    if re.search(r'(?im)^.*\bError:',s):
        print('ERROR: DC error lines present; review log');fail=True
print('RESULT CHECK:', 'FAIL' if fail else 'ARTIFACTS PRESENT; review timing/QoR manually')
sys.exit(1 if fail else 0)
```

逐行要点：

- `argparse`：读取 `--reports / --outputs / --log` 三个路径参数，支持默认值。
- `required_reports`/`required_outputs`：规定至少应生成哪些报告、综合网表、DDC 和 SDC。
- `f.is_file() and f.stat().st_size>0`：检查文件存在且非空。
- 日志需包含 `NPU DC 100MHz script finished` 完成标志。
- `re.findall(...)`：提取包含 `Error:` / `Warning:` 的日志行，并输出前 30 条。
- `sys.exit`：产物缺失或被识别的错误存在则失败。

**局限**：不会自动分析 WNS/TNS，不能判定 100MHz 时序 PASS；旧报告可能留在目录里，因此最好每次独立输出目录或事前归档，不能只依赖“文件存在”。

## 12. `.gitignore`、`.gitkeep`、`README.md`、`RTL_SHA256SUMS.txt`

**原始文件：`.gitignore`**

```gitignore
/logs/*.log
/reports/100m/*.rpt
/outputs/100m/*.v
/outputs/100m/*.ddc
/outputs/100m/*.sdc
/*.pvl
/*.syn
/*.mr
```

- `.gitignore`：过滤日志、自动生成的 `.rpt/.v/.ddc/.sdc` 等；只影响 Git 未跟踪文件，**不会阻止文件生成，也不会自动取消跟踪已提交文件**。
- `logs/.gitkeep` 等：让 Git 能保留原本空的目录。
- `README.md`：记录依赖、运行方式、报告、实验约束和局限。**它是实验复现的关键资料**。
- `RTL_SHA256SUMS.txt`：记录原 RTL 的 SHA-256；在工程根目录用 `sha256sum -c RTL_SHA256SUMS.txt` 可核对源文件未被改动。若更新 RGB FIFO 修复版 RTL，需重新归档并生成新的哈希清单；不能拿旧快照声称已修复。

## 13. 手动运行一遍，比只会执行一键脚本更重要

```bash
cd NPU_ASIC_DC_SMIC130_100MHz/syn/npu
which dc_shell
ls -lh /home/design/pdk/smic13/STD/Synopsys/smic13_tt.db
python3 tools/preflight.py
dc_shell
```

进入 DC 以后分阶段运行：

```tcl
source ./scripts/setup.tcl
analyze -format sverilog -vcs "-f ./scripts/filelist.f"
elaborate npu_top
current_design npu_top
link
check_design
source ./constraints/npu_100m.sdc
check_timing
compile_ultra
report_qor
report_area -hierarchy
report_timing -delay_type max -max_paths 10
report_timing -delay_type min -max_paths 10
```

先确认 Link/Check Design，再综合，再阅读报告。**不要把完成综合网表写出等同于时序收敛。**

## 14. 后续读报告时逐项回答什么？

1. `qor.rpt`：Setup WNS/TNS 多少？有没有路径未约束？
2. `area.rpt`：AddrGen、PE Array、Requant、各 Buffer 占多少？这里的面积是标准单元库报告面积，非 Die Area。
3. `timing_max.rpt`：最差 Startpoint/Endpoint、组合门深度、扇出与电容是什么？
4. `timing_min.rpt`：有没有明显很短的路径？**注意 TT/Ideal Clock 只是初期参考**。
5. `reference.rpt`：有没有 SRAM Macro 实例？若没有，存储容量是如何展开的？
6. `resources.rpt`：变量除法/模运算是不是主要资源？
7. `check_design` / `check_timing`：设计完整性、约束覆盖情况如何？

## 15. 面试速记

- 三个库变量：**search 找文件，target 选标准单元，link 解析实例。**
- SRAM：**先理解工艺 Macro 能提供的宽深/端口/时序，再设计 Bank 组织；Wrapper 隔离工艺相关实例。**
- Hold：**Ideal Clock 不等于没有 Hold Violation；Hold 看最短数据路径、触发器 Hold 要求以及 Clock Skew/Margin。**
- DC 综合结果：**看面积、Setup、Min 路径、库映射和未约束路径；不能以无 Fatal/有网表代替 QoR 审核。**
- 优化变量除法：**先从地址序列寻找增量算法，再验证所有控制时序等价。**

## 16. 推荐参考材料（一般理论，非本项目运行结果）

- Synopsys Design Compiler User Guide：`https://iccircle.com/static/upload/img20240324171107.pdf`
- Synopsys Timing Constraints and Optimization：`https://iccircle.com/static/upload/img20240131000241.pdf`
- NUS ASIC 教学资料（库变量解释）：`https://cde.nus.edu.sg/ece/wp-content/uploads/sites/3/2024/09/ASIC_1_0.pdf`

---

> 以后增加 SRAM IP 清单、实际 DC 报告、PVT corner 和正式 Hold Margin 时，可以把此笔记继续更新为一个**带实测数据的 NPU ASIC 综合报告**。当前内容明确区分了原工程事实、一般 ASIC 方法和假设示例。

