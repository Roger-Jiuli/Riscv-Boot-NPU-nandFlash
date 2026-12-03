---
title: NPU Power Optimization Engineering Worklog
project: RISC-V + INT8 NPU
baseline: V8
optimized: V9-P2
tools: Design Compiler, PrimeTime, PrimePower
library: SMIC13 smic13_tt
---

# NPU 功耗分析与优化工作日志

> 本文按本次工程实际推进顺序记录：先建立功耗基础知识，再准备 PrimePower Tcl，运行 V8 得到基线报告；根据报告逐层定位 PE Array 热点；再修改 RTL，加入 Operand Isolation 和 PSUM Bank Clock Gating；随后重新仿真生成同一工作负载的 VCD，进行 DC 综合，检查门控结构；再编写 PrimeTime 专项 STA Tcl，建立门控时钟并检查 Setup/Hold；最后运行 PrimePower，分析 V9.2 报告并与 V8 对比。
>
> 本文区分三类内容：**实际运行结果**、**脚本中执行的操作**、**原理解释**。没有原始记录支持的命令或数值不冒充实际结果。

## 工程对象与输入条件

| 项目 | 本次工程内容 |
|---|---|
| 设计顶层 | `npu_top` |
| PE 阵列 | 8 × 8，共 64 个 PE |
| 每个 PE 的 PSUM Bank | 4 个 |
| 每个 PSUM Bank 宽度 | 32 bit |
| PSUM Bank 总数 | 64 × 4 = 256 |
| PSUM 寄存器总位数 | 256 × 32 = 8192 bit |
| 工艺库 | SMIC 130 nm，`smic13_tt.db` |
| PrimeTime 版本 | O-2018.06-SP1 for Linux |
| 电源电压 | 1.20 V |
| 时钟周期 | 10 ns，即 100 MHz |
| 顶层 | `npu_top` |
| V8 门级网表 | `syn/npu/outputs/100m/npu_top_netlist.v` |
| SDC | `syn/npu/outputs/100m/npu_top.sdc` |
| VCD DUT 层级 | `tb_npu_top/dut` |
| V8 报告包 | `V7_42_detail.zip` |
| V9.2 报告包 | `V7_42_detail_v9_2.zip` |
| V9.2 DC 报告 | `100m_v9_2.zip` |
| V9.2 STA 报告 | `v9p2_sta.zip` |

---

# 第一部分：功耗基础知识

## 1. 数字电路的功耗组成

数字电路总功耗通常分成动态功耗和静态漏电功耗：

\[
P_{total}=P_{dynamic}+P_{leakage}
\]

动态功耗由标准单元内部功耗和网络切换功耗构成：

\[
P_{dynamic}=P_{internal}+P_{switching}
\]

PrimePower 报告中对应的主要项目如下：

| 报告项目 | 中文名称 | 发生位置 | 主要来源 |
|---|---|---|---|
| Cell Internal Power | 单元内部功耗 | 标准单元内部 | 单元内部晶体管和内部节点活动 |
| Net Switching Power | 网络切换功耗 | Cell 之间的 Net | 网络负载电容充放电 |
| Cell Leakage Power | 单元漏电功耗 | 标准单元内部 | 晶体管静态漏电 |
| Total Power | 总功耗 | 整个设计或指定层级 | 上述功耗分项汇总 |

### 1.1 单元内部功耗

标准单元不是一个没有物理代价的逻辑符号。一个 DFF、MUX、AND 或乘法器映射出来的逻辑网络，内部都由晶体管构成。晶体管导通状态变化、内部节点充放电以及短路电流都会产生功耗。

以 DFF 为例：

```text
             +----------------+
D ---------->|                |--------> Q
CLK -------->|      DFF       |
             +----------------+
```

假设某个周期内：

```text
D = 0
Q = 0
```

并且 D、Q 都没有变化。只要 CLK 仍然不断翻转，DFF 内部时钟控制晶体管网络仍会发生电气活动，因此仍然会消耗内部功耗。

这里要区分两件事：

- **数据状态没有变化**：D 和 Q 的逻辑值没有变化。
- **单元内部没有活动**：内部晶体管和内部节点完全没有电气活动。

前者不代表后者。DFF 的时钟引脚持续接收时钟，内部时钟控制网络就仍然会消耗功耗。

这就是时钟门控能够降低功耗的原因之一：当某组寄存器不需要工作时，停止时钟到达该组寄存器，可以减少寄存器时钟引脚相关的内部功耗。

### 1.2 网络切换功耗

Net 是综合后门级网表中的网络连接。它连接标准单元的输出 Pin 和下游标准单元的输入 Pin。

```text
             +----------+
 A ---------->|          |
 B ---------->|   AND    |------ Y ------+----> Cell B input
             +----------+               |
                                        +----> Cell C input
                                        |
                                        +----> Cell D input
```

AND 单元内部晶体管节点的活动属于 Cell Internal Power。

AND 输出 Y 连接到下游多个 Pin，这些连接及其负载电容构成 Net。Y 从 0 变成 1 时，网络负载电容充电；从 1 变成 0 时，网络负载电容放电。这部分功耗属于 Net Switching Power。

因此，网络切换功耗不是“组合逻辑功耗”的另一个名字。组合逻辑单元本身有 Internal Power，它输出的网络也可能产生 Switching Power。

### 1.3 动态功耗的近似关系

常见动态功耗关系：

\[
P_{switching}\approx\alpha C V^2 f
\]

| 符号 | 含义 | 对功耗的影响 |
|---|---|---|
| \(\alpha\) | 活动因子 / 翻转活动 | 翻转越频繁，动态功耗通常越高 |
| \(C\) | 负载电容 | 负载越大，充放电能量越高 |
| \(V\) | 电源电压 | 动态功耗近似与电压平方成正比 |
| \(f\) | 工作频率 | 单位时间内切换次数越多，功耗通常越高 |

由此可以得到几类 RTL 和架构层面的优化方向：

1. 减少无效翻转，例如 Operand Isolation。
2. 减少无效时钟活动，例如 Clock Gating。
3. 减少总线负载、扇出和不必要的数据搬运。
4. 在性能允许时降低频率。
5. 在工艺、电压域和时序允许时降低电压。
6. 用存储宏替代大量触发器实现的存储阵列，降低面积和存储相关功耗。

本次实际实施的重点是前两项：减少无效组合逻辑活动，以及停止不需要更新的 PSUM Bank 时钟。

## 2. 时钟网络为什么会成为功耗大户

时钟网络有几个特点：

- 大量触发器都连接时钟。
- 时钟正常工作时持续翻转。
- 时钟需要驱动大量 Clock Pin。
- 时钟树中通常还有 Buffer / Inverter。
- 数据通路即使暂时没有有效计算，时钟仍可能持续到达寄存器。

因此，时钟网络功耗可能远高于某个单独组合逻辑模块。分析功耗不能一开始就认定乘法器最耗电，而应先看总报告和层级报告，再确定热点。

## 3. Clock Enable、Operand Isolation 和 Clock Gating 的区别

| 方法 | 作用对象 | 无效周期的行为 | 主要减少的功耗 |
|---|---|---|---|
| Clock Enable | 寄存器 D 输入更新条件 | DFF 保持原值，但时钟仍翻转 | 避免无效数据写入，不会停止 DFF 时钟内部活动 |
| Operand Isolation | 组合逻辑输入 | 无效计算时将输入固定 | 减少组合逻辑内部和部分网络翻转 |
| Clock Gating | 时钟路径 | 无效周期阻止时钟脉冲通过 | 减少时钟网络和寄存器时钟相关内部功耗 |

Clock Enable 常见写法：

```verilog
always_ff @(posedge clk) begin
    if (enable)
        q <= d;
end
```

当 `enable=0` 时，Q 保持不变，但 CLK 仍然到达 DFF。

Clock Gating 则在时钟路径上控制是否把时钟脉冲传递给目标寄存器组。

Operand Isolation 不会停止 DFF 的时钟；Clock Gating 也不会自动让乘法器输入保持不变。两种方法针对不同功耗来源，可以组合使用。

---

# 第二部分：V8 Baseline 功耗分析

## 4. PrimePower 分析环境与输入文件

PrimePower 在综合后的门级网表上进行功耗分析，需要结合标准单元库、时序约束和仿真活动文件。

| 输入文件 | 本次工程文件 | 作用 |
|---|---|---|
| 门级网表 | `npu_top_netlist.v` | 描述综合后的标准单元和连接关系 |
| 标准单元库 | `smic13_tt.db` | 提供 Cell 的功能、时序和功耗模型 |
| 时序约束 | `npu_top.sdc` | 提供时钟、输入输出延迟等约束 |
| 活动文件 | `v8_V7_42_rtl.vcd` | 提供 RTL 仿真中信号翻转活动 |
| 环境 Tcl | `setup_pt.tcl` | 统一设置项目路径、网表、SDC、库和报告目录 |
| 功耗 Tcl | `run_pt_power_vcd_detailed.tcl` | 读取活动、计算功耗并生成详细报告 |

### 4.1 `setup_pt.tcl` 的作用

本次脚本通过下面的语句读取环境配置：

```tcl
source [file join [file dirname [file normalize [info script]]] setup_pt.tcl]
```

这条命令可以拆开理解：

- `info script`：取得当前正在执行的 Tcl 脚本路径。
- `file normalize`：把路径整理成标准化路径。
- `file dirname`：取脚本所在目录。
- `file join`：把目录和 `setup_pt.tcl` 文件名组合起来。
- `source`：执行这个环境脚本。

`setup_pt.tcl` 负责设置：

```tcl
set TOP npu_top
set SCRIPT_DIR ...
set STA_DIR ...
set PROJECT_ROOT ...
set SYN_DIR ...
set REPORT_DIR ...
set WORK_DIR ...
set NETLIST ...
set SDC ...
set LIB ...
```

并配置：

```tcl
set_app_var search_path ...
set_app_var link_path ...
```

其中 `search_path` 用于设置工具查找设计文件和库文件的路径；`link_path` 告诉工具链接设计时需要使用哪些库。

这样做的好处是，主功耗脚本不需要重复写一堆绝对路径，路径也可以相对脚本位置解析，减少从不同工作目录运行时找不到文件的问题。

## 5. V8 详细功耗 Tcl 的编写

本次使用的脚本：

```text
sta/npu/scripts/run_pt_power_vcd_detailed.tcl
```

脚本的主要步骤如下。

### 5.1 启用 PrimePower

```tcl
set_app_var power_enable_analysis true
set_app_var power_analysis_mode averaged
```

第一句打开 PrimePower 功耗分析功能。第二句选择平均功耗分析模式，工具根据一段仿真活动计算平均功耗。

### 5.2 从环境变量读取 VCD

```tcl
if {![info exists ::env(NPU_VCD)] || $::env(NPU_VCD) eq ""} {
    error "Set environment variable NPU_VCD to an existing RTL VCD path"
}

set ACTIVITY [file normalize $::env(NPU_VCD)]
if {![file exists $ACTIVITY]} {
    error "VCD file not found: $ACTIVITY"
}

set tag [file rootname [file tail $ACTIVITY]]
```

这里使用 `NPU_VCD` 环境变量传入 VCD 路径。

- `info exists`：判断环境变量是否存在。
- `eq ""`：判断路径是否为空。
- `error`：条件不满足时终止脚本，避免读错文件后继续算功耗。
- `file normalize`：规范化路径。
- `file exists`：检查文件确实存在。
- `file tail`：取文件名。
- `file rootname`：去掉扩展名，作为报告文件名前缀。

这样脚本就不需要把 VCD 文件名硬编码在 Tcl 里面。

### 5.3 读取门级网表、SDC 和活动文件

```tcl
read_verilog $NETLIST
current_design $TOP
link_design $TOP
read_sdc $SDC

redirect -file [file join $REPORT_DIR ${tag}_units.rpt] {
    report_units
}

redirect -file [file join $REPORT_DIR ${tag}_check_timing.rpt] {
    check_timing -verbose
}

update_timing

read_vcd -rtl -strip_path tb_npu_top/dut $ACTIVITY
```

| 命令 | 作用 |
|---|---|
| `read_verilog` | 读取综合后的门级网表 |
| `current_design` | 指定当前顶层设计 |
| `link_design` | 将网表中的单元实例与标准单元库模型关联 |
| `read_sdc` | 读取时钟和 IO 时序约束 |
| `report_units` | 输出当前分析环境中的时间、电压、电容等单位 |
| `check_timing -verbose` | 检查时序约束完整性 |
| `update_timing` | 根据网表和约束更新时序信息 |
| `read_vcd` | 读取仿真活动并映射到当前设计 |

`-strip_path tb_npu_top/dut` 用于去掉 VCD 中 Testbench 和 DUT 的层级前缀。

仿真 VCD 中的信号可能位于：

```text
tb_npu_top/dut/u_pe_array/...
```

综合网表顶层则是：

```text
npu_top/u_pe_array/...
```

去掉 `tb_npu_top/dut` 后，工具才有机会把 RTL 仿真对象与综合网表对象对应起来。

### 5.4 为什么功耗分析需要 SDC

功耗分析不仅需要逻辑连接和活动信息，还需要工作条件。时钟周期、输入输出约束、转换时间和负载等会影响单元功耗估算。

因此，脚本读取网表之后还要读取 SDC，并执行 `update_timing`，让功耗计算建立在明确的时序环境上。

### 5.5 更新功耗并生成报告

```tcl
redirect -file [file join $REPORT_DIR ${tag}_activity.rpt] {
    report_switching_activity
}

update_power

redirect -file [file join $REPORT_DIR ${tag}_power_summary.rpt] {
    report_power
}

redirect -file [file join $REPORT_DIR ${tag}_power_hierarchy.rpt] {
    report_power -hierarchy
}
```

`redirect -file` 把花括号中的报告命令输出写到指定文件。

例如：

```tcl
redirect -file power_summary.rpt {report_power}
```

表示执行 `report_power`，但不把整份报告只打印在终端，而是写入 `power_summary.rpt`。

`update_power` 才是执行功耗更新计算的步骤。后面的 `report_power` 是读取已计算的功耗结果并生成报告。

### 5.6 详细报告命令

```tcl
redirect -file [file join $REPORT_DIR ${tag}_power_hierarchy_levels3.rpt] {
    report_power -hierarchy -levels 3
}

redirect -file [file join $REPORT_DIR ${tag}_cell_dynamic_top100.rpt] {
    report_power -cell_power -sort_by dynamic_power -nworst 100
}

redirect -file [file join $REPORT_DIR ${tag}_cell_internal_top100.rpt] {
    report_power -cell_power -sort_by cell_internal_power -nworst 100
}

redirect -file [file join $REPORT_DIR ${tag}_cell_leakage_top100.rpt] {
    report_power -cell_power -sort_by cell_leakage_power -nworst 100
}

redirect -file [file join $REPORT_DIR ${tag}_net_switching_top100.rpt] {
    report_power -net_power -sort_by net_switching_power -nworst 100
}
```

这几条命令分别按不同维度排序：

- `dynamic_power`：动态功耗。
- `cell_internal_power`：单元内部功耗。
- `cell_leakage_power`：漏电功耗。
- `net_switching_power`：网络切换功耗。
- `-nworst 100`：输出排名靠前的 100 项。

PE 专项报告：

```tcl
current_instance u_pe_array

redirect -file [file join $REPORT_DIR ${tag}_pe_cell_dynamic_top100.rpt] {
    report_power -cell_power -sort_by dynamic_power -nworst 100
}

redirect -file [file join $REPORT_DIR ${tag}_pe_cell_internal_top100.rpt] {
    report_power -cell_power -sort_by cell_internal_power -nworst 100
}

redirect -file [file join $REPORT_DIR ${tag}_pe_net_switching_top100.rpt] {
    report_power -net_power -sort_by net_switching_power -nworst 100
}

current_instance /
```

`current_instance u_pe_array` 将报告查询范围切换到 PE Array。后面的报告只针对 PE Array 内部对象，不会重新计算整个设计的功耗。

`current_instance /` 用于回到顶层。当前 PT 版本在该命令处曾出现 DES-004 诊断，但日志同时显示当前实例已回到 `npu_top` 顶层，且报告文件已经生成。这个诊断需要结合报告文件检查，不能把它误判为电路功能错误。

## 6. 运行 V8 PrimePower

本次实际运行命令：

```bash
cd /home/design/projects/Riscv-Boot-NPU-nandFlash/sta/npu/scripts

export NPU_VCD=/home/design/projects/Riscv-Boot-NPU-nandFlash/sta/npu/activity/v8_V7_42_rtl.vcd

pt_shell -f run_pt_power_vcd_detailed.tcl 2>&1 | tee ../run_pt_power_vcd_V7_42_detailed.log
```

命令含义：

| 命令部分 | 作用 |
|---|---|
| `cd` | 进入功耗脚本目录 |
| `export NPU_VCD=...` | 设置本次分析的 VCD 文件 |
| `pt_shell` | 启动 PrimeTime |
| `-f xxx.tcl` | 执行指定 Tcl 脚本 |
| `2>&1` | 将标准错误合并到标准输出 |
| `tee xxx.log` | 终端显示运行过程，同时保存日志 |

本次使用的 VCD 文件名：

```text
v8_V7_42_rtl.vcd
```

脚本按 VCD 文件名生成报告 tag，因此报告文件以：

```text
v8_V7_42_rtl_
```

开头。

## 7. V8 生成的 13 份报告

V8 报告包 `V7_42_detail.zip` 包含 13 份报告：

| 报告文件 | 生成命令 | 主要用途 |
|---|---|---|
| `*_units.rpt` | `report_units` | 确认报告物理单位 |
| `*_check_timing.rpt` | `check_timing -verbose` | 检查时序约束状态 |
| `*_activity.rpt` | `report_switching_activity` | 检查活动标注来源和覆盖 |
| `*_power_summary.rpt` | `report_power` | 查看顶层功耗构成 |
| `*_power_hierarchy.rpt` | `report_power -hierarchy` | 按模块层级查看功耗 |
| `*_power_hierarchy_levels3.rpt` | `report_power -hierarchy -levels 3` | 快速查看前几级层级 |
| `*_cell_dynamic_top100.rpt` | `report_power -cell_power ... dynamic_power` | 找动态功耗较高的 Cell / 层级 |
| `*_cell_internal_top100.rpt` | `report_power -cell_power ... cell_internal_power` | 找内部功耗较高的 Cell / 层级 |
| `*_cell_leakage_top100.rpt` | `report_power -cell_power ... cell_leakage_power` | 找漏电较高的 Cell / 层级 |
| `*_net_switching_top100.rpt` | `report_power -net_power ... net_switching_power` | 找网络切换功耗较高的 Net |
| `*_pe_cell_dynamic_top100.rpt` | PE 范围内动态功耗排序 | 比较 PE 实例动态功耗 |
| `*_pe_cell_internal_top100.rpt` | PE 范围内内部功耗排序 | 比较 PE 实例内部功耗 |
| `*_pe_net_switching_top100.rpt` | PE 范围内 Net 功耗排序 | 定位 PE 内高切换网络 |

报告的阅读顺序不是按文件名随意浏览，而是：

```text
units
  |
  v
Power Summary
  |
  v
Power Hierarchy
  |
  v
Cell Dynamic / Cell Internal / Cell Leakage
  |
  v
Net Switching
  |
  v
PE 专项 Cell / Net 报告
  |
  v
Activity 标注情况
  |
  v
根据数据确定 RTL 优化目标
```

## 8. V8 Power Summary：先看总功耗构成

报告文件：

```text
v8_V7_42_rtl_power_summary.rpt
```

报告中的实际数据：

| Power Group | Internal Power | Switching Power | Leakage Power | Total Power | 占比 |
|---|---:|---:|---:|---:|---:|
| `clock_network` | 29.2 mW | 0 | 0 | 29.2 mW | 86.45% |
| `register` | 0.2722 mW | 0.2100 mW | 0.01420 mW | 0.4964 mW | 1.47% |
| `combinational` | 1.397 mW | 2.644 mW | 0.04057 mW | 4.081 mW | 12.08% |
| `sequential` | 0 | 0 | 0 | 0 | 0 |
| `memory` | 0 | 0 | 0 | 0 | 0 |
| `io_pad` | 0 | 0 | 0 | 0 | 0 |
| `black_box` | 0 | 0 | 0 | 0 | 0 |

报告底部的功耗汇总：

| 项目 | 功耗 | 占比 |
|---|---:|---:|
| Net Switching Power | 2.854 mW | 8.45% |
| Cell Internal Power | 30.9 mW | 91.39% |
| Cell Leakage Power | 0.05477 mW | 0.16% |
| **Total Power** | **33.8 mW** | **100%** |

### 8.1 先从 Clock Network 看出主要方向

Clock Network Power 为 29.2 mW，占总功耗 86.45%。

\[
\frac{29.2}{33.8}\times100\%\approx86.4\%
\]

这说明 V8 的总功耗主要集中在时钟网络分组。NPU 中有大量 PE 和 PSUM 寄存器，时钟持续驱动这些寄存器，即使部分寄存器没有有效数据更新，也仍可能存在时钟相关内部功耗。

这一结果把后续分析方向指向了时钟网络和寄存器活动，但此时还不能直接决定给哪个寄存器组加门控，需要继续看层级报告。

### 8.2 再看组合逻辑功耗

Combinational Power 为 4.081 mW，其中：

- Internal Power：1.397 mW；
- Switching Power：2.644 mW；
- Leakage Power：0.04057 mW。

组合逻辑的 Switching Power 高于 Internal Power，说明网络切换也有较明显贡献。后续需要通过 Net Switching 报告继续定位。

### 8.3 总体结论

V8 总功耗为 33.8 mW，Cell Internal Power 占 91.39%，Net Switching Power 占 8.45%，Leakage Power 只有 0.16%。

第一轮得到两个方向：

1. Clock Network 是最显著的功耗来源。
2. 组合逻辑网络切换也需要继续定位。

下一步查看 `power_hierarchy.rpt`，把总功耗分解到模块。

## 9. V8 Power Hierarchy：从顶层定位模块热点

报告文件：

```text
v8_V7_42_rtl_power_hierarchy.rpt
```

这份报告按层级列出各模块的 Internal、Switching、Leakage 和 Total Power。它回答的是：顶层功耗主要由哪些模块贡献。

V8 的主要层级数据：

| 模块 | Internal Power | Switching Power | Leakage Power | Total Power | 占 NPU |
|---|---:|---:|---:|---:|---:|
| `u_pe_array` | 20.7 mW | 1.206 mW | 0.02320 mW | 21.9 mW | 64.9% |
| `u_npu_mem_engine` | 1.936 mW | 0.3751 mW | 0.002730 mW | 2.313 mW | 6.85% |
| `u_npu_addr_gen` | 1.806 mW | 0.4011 mW | 0.01294 mW | 2.220 mW | 6.57% |
| `u_npu_controller` | 1.866 mW | 0.003777 mW | 0.001876 mW | 1.872 mW | 5.54% |
| `u_input_buffer` | 1.570 mW | 0.07123 mW | 0.001551 mW | 1.643 mW | 4.86% |
| `u_npu_regfile` | 1.172 mW | 0.001013 mW | 0.0008061 mW | 1.174 mW | 3.47% |
| `u_requant_unit` | 0.1993 mW | 0.6621 mW | 0.009913 mW | 0.8713 mW | 2.58% |
| `u_bias_buffer` | 0.6131 mW | 0.00004456 mW | 0.0003985 mW | 0.6135 mW | 1.82% |
| `u_data_distributor` | 0.4815 mW | 0.09416 mW | 0.0003722 mW | 0.5760 mW | 1.71% |
| `u_compute_sequencer` | 0.3831 mW | 0.01612 mW | 0.0008219 mW | 0.4000 mW | 1.18% |
| `u_compute_c1` | 0.1150 mW | 0.001389 mW | 0.00007966 mW | 0.1164 mW | 0.34% |
| `u_weight_buffer` | 0.01134 mW | 0.02099 mW | 0.00004504 mW | 0.03237 mW | 0.10% |
| `u_output_buffer` | 0.007711 mW | 0.001219 mW | 0.00003281 mW | 0.008962 mW | 0.03% |

### 9.1 PE Array 是第一热点

PE Array 总功耗 21.9 mW，占 NPU 总功耗约 64.9%。

\[
\frac{21.9}{33.8}\times100\%\approx64.8\%
\]

PE 内部功耗为 20.7 mW：

\[
\frac{20.7}{21.9}\times100\%\approx94.5\%
\]

也就是说，PE Array 的功耗主要来自 Cell Internal Power，而不是 Net Switching Power。

这一步将分析对象明确定位到 `u_pe_array`。下一步需要确认 PE 阵列中的功耗来自哪些 PE 实例，以及内部功耗和网络切换分别是什么情况。

### 9.2 其他模块的特征

`u_npu_mem_engine` 为 2.313 mW，Internal Power 1.936 mW，Switching Power 0.3751 mW，内部活动和网络切换均有贡献。

`u_npu_addr_gen` 为 2.220 mW，Switching Power 0.4011 mW。地址生成中的索引、计数器和地址总线可以作为后续网络切换分析对象。

`u_requant_unit` 为 0.8713 mW，其中 Switching Power 0.6621 mW，高于 Internal Power 0.1993 mW。它的功耗构成与 PE Array 不同，不能用 PE 的优化方法直接代替对它的分析。

### 9.3 这一轮的结论

PE Array 是 V8 最明确的模块级热点，功耗 21.9 mW，占总功耗约 64.9%。因此继续查看 Cell 报告和 PE 专项报告，进一步定位 PE 内部功耗。

## 10. V8 Cell 报告：确认内部功耗主要集中在哪些层级

Cell 报告分为 Dynamic、Internal 和 Leakage 三种排序。

需要注意，报告开头出现的 `u_pe_array`、`u_npu_mem_engine` 等名称带有 `h` 属性，代表层级对象，不是单个 NAND、DFF 或 MUX 标准单元。它们的功耗是该层级下对象的汇总。

### 10.1 Cell Dynamic Top100

报告：

```text
v8_V7_42_rtl_cell_dynamic_top100.rpt
```

前几名：

| 排名 | 对象 | Internal Power | Switching Power | Total Power | 占 NPU |
|---:|---|---:|---:|---:|---:|
| 1 | `u_pe_array` | 20.7 mW | 1.206 mW | 21.9 mW | 64.95% |
| 2 | `u_npu_mem_engine` | 1.936 mW | 0.3751 mW | 2.313 mW | 6.85% |
| 3 | `u_npu_addr_gen` | 1.806 mW | 0.4011 mW | 2.220 mW | 6.57% |
| 4 | `u_npu_controller` | 1.866 mW | 0.003777 mW | 1.872 mW | 5.54% |
| 5 | `u_input_buffer` | 1.570 mW | 0.07123 mW | 1.643 mW | 4.86% |
| 6 | `u_npu_regfile` | 1.172 mW | 0.001013 mW | 1.174 mW | 3.47% |
| 7 | `u_requant_unit` | 0.1993 mW | 0.6621 mW | 0.8713 mW | 2.58% |

这份报告从动态功耗排序再次确认 PE Array 是第一热点。

### 10.2 Cell Internal Top100

报告：

```text
v8_V7_42_rtl_cell_internal_top100.rpt
```

前几名：

| 排名 | 对象 | Internal Power |
|---:|---|---:|
| 1 | `u_pe_array` | 20.7 mW |
| 2 | `u_npu_mem_engine` | 1.936 mW |
| 3 | `u_npu_controller` | 1.866 mW |
| 4 | `u_npu_addr_gen` | 1.806 mW |
| 5 | `u_input_buffer` | 1.570 mW |
| 6 | `u_npu_regfile` | 1.172 mW |

PE Array 的 Internal Power 明显高于其他层级对象，和 Hierarchy 报告中的结论一致。

### 10.3 Cell Leakage Top100

V8 总 Leakage Power 为 0.05477 mW，占总功耗 0.16%。PE Array Leakage 为 0.02320 mW。

本次主要问题不是漏电，而是动态功耗，尤其是 PE 和时钟网络。因此后续优化不以漏电为重点。

## 11. V8 Net Switching 报告：定位高切换网络

报告：

```text
v8_V7_42_rtl_net_switching_top100.rpt
```

字段含义：

| 字段 | 含义 |
|---|---|
| `Net` | 综合网表中的网络名称 |
| `Vdd` | 电源电压 |
| `Net Load` | 网络总负载电容 |
| `Static Prob.` | 信号为逻辑 1 的静态概率 |
| `Toggle Rate` | 单位时间内的翻转活动 |
| `Switching Power` | 该网络的切换功耗 |
| `Attrs` | 活动信息来源属性 |

报告中的属性标记：

| 标记 | 含义 |
|---|---|
| `a` | 活动文件标注的切换活动/功耗信息 |
| `p` | 工具传播得到的切换活动信息 |
| `d` | 使用默认切换活动 |
| `u` | 网络活动未初始化 |
| `m` | 网络由多个 Pin 驱动 |
| `b` | Primary Input 边界网络 |

报告注明 Toggle Rate 的时间单位为 1 ns。

V8 顶层 Net Top100 前几项：

| Net | Net Load | Static Probability | Toggle Rate / ns | Switching Power | Attrs |
|---|---:|---:|---:|---:|---|
| `wbuf_we` | 0.066 pF | 0.272 | 0.0544 | 2.573 μW | a |
| `seq_req_kw_idx[1]` | 0.167 pF | 0.750 | 0.0181 | 2.174 μW | a |
| `seq_req_kw_quot[0]` | 0.133 pF | 0.091 | 0.0181 | 1.743 μW | a |

`wbuf_we` 的 Toggle Rate 为 0.0544/ns，是这几项中最高的，Switching Power 为 2.573 μW。它可以作为数据搬运/控制信号中高切换网络的候选对象。

Net Top100 的目的不是看到一个名字就直接改 RTL，而是先记录 Net，再从综合网表追踪驱动 Pin 和负载 Pin，最后确认对应的 RTL 信号及功能。

## 12. V8 PE 专项报告：进一步定位到阵列实例和内部网络

### 12.1 PE Cell Dynamic Top100

报告：

```text
v8_V7_42_rtl_pe_cell_dynamic_top100.rpt
```

排名靠前的 PE：

| PE 实例 | Internal Power | Switching Power | Total Power | 占 PE Array |
|---|---:|---:|---:|---:|
| `g_pe_row_3__g_pe_col_2__u_pe` | 328.4 μW | 20.98 μW | 349.7 μW | 1.60% |
| `g_pe_row_6__g_pe_col_2__u_pe` | 328.1 μW | 20.94 μW | 349.4 μW | 1.60% |
| `g_pe_row_0__g_pe_col_2__u_pe` | 327.8 μW | 20.94 μW | 349.1 μW | 1.59% |
| `g_pe_row_5__g_pe_col_2__u_pe` | 327.3 μW | 20.67 μW | 348.4 μW | 1.59% |
| `g_pe_row_7__g_pe_col_2__u_pe` | 327.3 μW | 20.51 μW | 348.2 μW | 1.59% |

这些 PE 的功耗非常接近，单个 PE 总功耗约为 0.35 mW。说明热点不是某一个孤立 PE，而是分布在整个阵列的多个 PE 实例中。

### 12.2 PE Cell Internal Top100

PE Internal Top100 的前几名与 Dynamic Top100 基本相同。排名第一的 PE 实例 Internal Power 为 328.4 μW。

这和 PE Array 整体 Internal Power 占比约 94.5% 的结果一致。后续应该从 PE 的乘加数据通路和 PSUM 寄存器两个方面分析。

### 12.3 PE Net Switching Top100

V8 PE Net Top100 前几项：

| Net | Net Load | Static Probability | Toggle Rate / ns | Switching Power |
|---|---:|---:|---:|---:|
| `n7` | 1.262 pF | 0.973 | 0.0030 | 2.686 μW |
| `n12` | 0.846 pF | 0.973 | 0.0030 | 1.801 μW |
| `n1078` | 0.846 pF | 0.973 | 0.0030 | 1.801 μW |
| `n350` | 1.657 pF | 0.008 | 0.0015 | 1.794 μW |
| `n3` | 1.266 pF | 0.008 | 0.0015 | 1.371 μW |

`n7` 的负载电容为 1.262 pF，Toggle Rate 为 0.0030/ns，Switching Power 为 2.686 μW。

`n350` 的负载电容更大，为 1.657 pF，但 Toggle Rate 只有 0.0015/ns，因此 Switching Power 为 1.794 μW，反而更低。

所以看 Net 报告时必须同时看负载电容和翻转率，不能只看某一个字段。

## 13. V8 活动标注报告与映射问题

报告：

```text
v8_V7_42_rtl_activity.rpt
```

这份报告不是功耗排行榜，而是统计 PrimeTime 中的网络活动来自哪里：VCD 文件、默认活动、传播活动、推导活动，或者仍未标注。

V8 的 Net 活动统计：

| 项目 | 数量 | 占比 |
|---|---:|---:|
| Net 总数 | 135,757 | 100% |
| From Activity File | 4,089 | 3.01% |
| Default | 22 | 0.02% |
| Propagated | 0 | 0% |
| Implied | 1,970 | 1.45% |
| Not Annotated | 129,676 | 95.52% |

Sequential：

| 项目 | 数量 | 占比 |
|---|---:|---:|
| Sequential 总数 | 12,596 | 100% |
| From Activity File | 1,816 | 14.42% |
| Implied | 9 | 0.07% |
| Not Annotated | 10,771 | 85.51% |

Combinational：

| 项目 | 数量 | 占比 |
|---|---:|---:|
| Combinational 总数 | 123,072 | 100% |
| From Activity File | 2,184 | 1.77% |
| Default | 22 | 0.02% |
| Implied | 1,961 | 1.59% |
| Not Annotated | 118,905 | 96.61% |

这说明 V8 的 RTL VCD 直接标注比例较低。DC 综合后会发生逻辑优化、信号改名、常量传播、逻辑合并、总线裁剪和层级变化，RTL VCD 中的名字不一定与综合网表名字一一相同。

`read_vcd -rtl` 会尝试利用 RTL 到综合网表的映射关系，但这并不保证所有综合网表对象都能直接从 RTL VCD 找到活动。

因此，V8 的报告可以用来观察当前分析条件下的功耗分布和热点，但必须把低活动映射率作为分析限制记录下来。

## 14. V8 功耗分析得出的优化目标

经过 Summary、Hierarchy、Cell、Net 和 PE 专项报告，最终得到以下结论：

1. V8 总功耗为 33.8 mW。
2. Clock Network Power 为 29.2 mW，占总功耗 86.45%。
3. PE Array 总功耗为 21.9 mW，占总功耗约 64.9%。
4. PE Array Internal Power 为 20.7 mW，占 PE 自身总功耗约 94.5%。
5. PE Dynamic Top100 中多个 PE 实例功耗接近，热点分布在整个阵列。
6. PE Net Top100 存在高负载、高翻转网络，但整体 PE 功耗的主要分量仍是 Internal Power。
7. V8 VCD 直接标注率只有 3.01%，因此功耗数值需要保留活动映射限制。

据此，本次优化目标确定为 PE Array。优化拆成两个不同问题：

- 乘法器和加法器在无效计算周期仍可能因为输入变化而翻转。
- PSUM Bank 不需要更新时，DFF 时钟仍可能持续翻转。

第一个问题用 Operand Isolation 处理；第二个问题用 PSUM Bank Clock Gating 处理。

---

# 第三部分：RTL 功耗优化

## 15. V9-P1：Operand Isolation 操作数隔离

### 15.1 原有 PE MAC 数据通路

PE 的 MAC 数据通路可以简化为：

```text
Activation ----+
               |
               v
            Multiplier
               |
Weight --------+
               |
               v
             Adder <----- PSUM
               |
               v
          PSUM Register
```

MAC 运算：

\[
PSUM_{new}=Activation\times Weight+PSUM_{old}
\]

当 `mac_en=0` 时，当前周期没有有效 MAC 运算。但如果 Activation 和 Weight 仍然变化，这些变化仍可能进入乘法器，导致乘法器内部组合节点翻转。

即使最终结果没有被写入 PSUM，乘法器和加法器的组合逻辑仍可能消耗动态功耗。

### 15.2 隔离 Activation 和 Weight

V9-P1 增加隔离信号：

```verilog
assign act_iso = mac_en ? act_data : '0;
assign wgt_iso = mac_en ? wgt_data : '0;
```

当 `mac_en=1`：

```text
act_iso = act_data
wgt_iso = wgt_data
```

有效计算时，原始 Activation 和 Weight 正常进入乘法器。

当 `mac_en=0`：

```text
act_iso = 0
wgt_iso = 0
```

无效计算时，输入固定为 0，上游数据变化不会继续传到乘法器输入端。

### 15.3 隔离 `selected_psum`

只隔离 Activation 和 Weight 还不够。Adder 的另一个输入来自 PSUM Bank 选择逻辑。如果 `selected_psum` 在无效 MAC 周期仍随 Bank 选择或 PSUM 内容变化，Adder 仍然可能产生无效翻转。

因此进一步增加：

```verilog
assign selected_psum =
    (mac_en && !psum_clear)
        ? psum[p_batch_idx]
        : 32'sd0;
```

这段代码的含义：

- `mac_en=1` 且 `psum_clear=0`：选择当前 Bank 的 PSUM。
- `mac_en=0`：Adder 的 PSUM 输入固定为 0。
- `psum_clear=1`：Adder 的 PSUM 输入也固定为 0，避免清零阶段把旧 PSUM 送入加法器。

需要区分：`selected_psum=0` 本身并不执行 PSUM 清零。真正的清零动作仍由 PSUM 寄存器的清零控制完成。

### 15.4 Operand Isolation 预期解决的问题

| 隔离对象 | 原有无效活动 | 修改后的目标 |
|---|---|---|
| Activation | 无效周期仍可能变化 | 无效周期固定为 0 |
| Weight | 无效周期仍可能变化 | 无效周期固定为 0 |
| selected_psum | Bank 选择或 PSUM 内容变化可能传入 Adder | 无效周期固定为 0 |
| Multiplier | 可能因输入变化产生内部翻转 | 减少无效输入活动 |
| Adder | 可能因乘积或 PSUM 输入变化产生内部翻转 | 减少无效输入活动 |

Operand Isolation 主要减少组合逻辑活动，不会停止 PSUM DFF 的时钟。

## 16. V9-P2：PSUM Bank Clock Gating

### 16.1 门控规模

本项目 PE 阵列为 8 × 8：

\[
8\times8=64\ PE
\]

每个 PE 有 4 个 PSUM Bank：

\[
64\times4=256\ Bank
\]

每个 Bank 宽 32 bit：

\[
256\times32=8192\ bit
\]

所以本次设计预期有 256 组 Bank 级门控时钟结构，覆盖 8192 bit PSUM 寄存器。

### 16.2 每个 Bank 的时钟使能

门控使能的核心条件是：

```verilog
psum_clear || (mac_en && (p_batch_idx == bank[1:0]))
```

含义：

- `psum_clear=1`：清零操作需要写入 PSUM，因此允许对应 Bank 接收时钟。
- `mac_en=1` 且当前 `p_batch_idx` 命中这个 Bank：当前 Bank 需要累加，允许时钟通过。
- 其他情况：这个 Bank 不需要更新，门控时钟关闭。

清零优先级必须保持。不能为了省功耗而阻止真正需要执行的 PSUM Clear。

### 16.3 低电平透明 Latch 门控

本次手写门控模块的核心代码：

```verilog
always_latch begin
    if (!clk_in)
        enable_latched = enable;
end

assign clk_out = clk_in & enable_latched;
```

逐阶段理解：

**CLK 低电平时**

```text
clk_in = 0
```

Latch 透明，`enable_latched` 可以跟随 `enable` 更新。

此时：

```text
clk_out = 0 & enable_latched = 0
```

所以门控输出保持低电平。

**CLK 进入高电平时**

Latch 关闭，`enable_latched` 保持住低电平阶段最后锁存的值。

如果锁存值为 1：

```text
clk_out = 1 & 1 = 1
```

当前时钟脉冲通过。

如果锁存值为 0：

```text
clk_out = 1 & 0 = 0
```

当前时钟脉冲被阻断。

关键在于高电平期间 `enable_latched` 不再变化，避免 `enable` 在时钟高电平中途变化时直接产生门控输出毛刺。

### 16.4 门控与 PSUM 更新逻辑

门控时钟只决定当前 Bank 是否收到时钟。PSUM 的 D 输入仍保留原有功能：

- Reset 时复位；
- `psum_clear` 时清零；
- 当前 Bank 命中有效 MAC 时写入累加结果；
- 其他情况下保持原值。

因此必须同时核对门控使能和寄存器更新条件，不能只改时钟而破坏原有清零和累加优先级。

### 16.5 手写门控与工艺库 ICG

ASIC 工程中通常优先使用工艺库提供的 ICG（Integrated Clock Gating，集成时钟门控）单元，并让综合和 STA 工具识别其专用时序弧。

本次 RTL 手写的是 Latch + AND 结构。DC 综合后观察到 256 个 `LATNHDLX` 和 256 个 `AND2HDMX`，因此本次应准确描述为分立 Latch + AND 门控结构，而不是一个集成 ICG 标准单元。

---

# 第四部分：重新仿真、DC 综合与门控结构检查

## 17. 使用相同工作负载生成 V9.2 VCD

功耗版本对比必须尽量使用相同工作负载。否则即使 RTL 没有变化，输入数据、运行阶段或仿真时间不同，也可能导致活动率和功耗不同。

本次 V9.2 重新运行了同一组 V7_42 测试工作负载，并生成 RTL VCD。VCD 文件在操作时仍使用了原来的文件名：

```text
v8_V7_42_rtl.vcd
```

这是当时没有改文件名造成的命名现象，不代表 V9.2 读取了旧 V8 网表。PrimePower 使用的是 V9.2 DC 综合后的网表和对应的 RTL 活动文件。

比较 V8 和 V9.2 时，核心是保持相同测试场景、相同仿真阶段和相同分析条件，而不是要求文件名必须不同。

## 18. DC 综合后的检查

RTL 修改后，需要重新进行 DC 综合。综合的作用是把 RTL 转换为标准单元级门网表，并根据工艺库映射逻辑。

对本次门控优化，DC 阶段主要检查：

1. RTL 中的 Latch + AND 门控结构是否被保留。
2. 是否生成预期数量的门控结构。
3. 门控输出是否连接 PSUM DFF 的 CK。
4. PSUM DFF 的 D、复位 RN 等原有连接是否保留。
5. 综合后的普通 Setup/Hold 和设计规则是否存在问题。

### 18.1 DC 报告中关注的文件

V9.2 综合报告包 `100m_v9_2.zip` 包含：

| 报告 | 用途 |
|---|---|
| `area.rpt` | 单元数量、面积和层级面积 |
| `qor.rpt` | 综合质量、时序、单元数量、面积和设计规则汇总 |
| `clocks.rpt` | 当前时钟定义 |
| `check_timing_precompile.rpt` | 综合前时序约束检查 |
| `check_timing_postcompile.rpt` | 综合后时序约束检查 |
| `check_design_precompile.rpt` | 综合前设计检查 |
| `check_design_postcompile.rpt` | 综合后设计检查 |
| `timing_max.rpt` | 最大延迟路径 |
| `timing_min.rpt` | 最小延迟路径 |
| `timing_summary.rpt` | 时序汇总 |
| `constraint_violators.rpt` | 约束违例 |
| `resources.rpt` | 资源共享和实现信息 |

### 18.2 V9.2 DC QoR 数据

`qor.rpt` 中的主要数据：

| 项目 | 结果 |
|---|---:|
| Clock Period | 10.00 ns |
| Critical Path Length | 8.00 ns |
| Critical Path Slack | 0.00 ns |
| Total Negative Slack | 0 |
| Violating Paths | 0 |
| Worst Hold Violation | 0 |
| Hold Violating Paths | 0 |
| Leaf Cell Count | 107,398 |
| Sequential Cell Count | 12,130 |
| Combinational Cell Count | 95,268 |
| Buf/Inv Cell Count | 10,344 |
| Total Cell Area | 1,506,486.638769 |

`clocks.rpt` 中仍然显示主时钟：

```text
Clock   Period   Waveform   Sources
clk     10.00    {0 5}      {clk}
```

这份报告展示的是主时钟定义。不能因为此处只看到 `clk`，就断言门控结构没有保留。门控结构需要继续从综合网表和 PrimeTime 时钟传播报告中确认。

### 18.3 DC 综合后实际门控单元数量

本次 V9-P2 DC 网表检查得到：

| 标准单元 / 对象 | 数量 | 作用 |
|---|---:|---|
| `LATNHDLX` | 256 | 锁存门控使能 |
| `AND2HDMX` | 256 | 原始时钟与锁存使能相与 |
| PSUM DFF | 8,192 | 保存 256 个 Bank 的 32 bit PSUM |

数量与设计规模吻合：

\[
64\ PE\times4\ Bank=256\ 门控组
\]

每组 32 bit：

\[
256\times32=8192\ PSUM\ DFF
\]

这证明 DC 后存在预期数量的门控逻辑和 PSUM 寄存器。但单纯数到 256 个 Latch 和 256 个 AND 还不够，还要检查网表连接：

```text
clk --------------------------+
                              |
enable --> LATNHDLX            |
              |               |
              +----> AND2HDMX <+
                       |
                       v
                 psum_bank_clk
                       |
                       v
                  PSUM DFF.CK
```

需要核对：

- 原始 `clk` 接到门控 Latch 的时钟控制端；
- enable 接到 Latch 的数据端；
- Latch 输出接到 AND 输入；
- 原始 `clk` 接到 AND 另一个输入；
- AND 输出接到对应 `psum_bank_clk`；
- `psum_bank_clk` 接到对应 PSUM DFF 的 CK；
- PSUM DFF 的 D 输入仍然连接原有数据路径；
- PSUM DFF 的 RN 仍然连接 `rst_n`。

DC 结构检查证明综合保留了门控逻辑，但不能替代 PrimeTime 的时序检查。

---

# 第五部分：PrimeTime 门控时钟 STA 检查

## 19. V9-P2 STA 检查的目标

门控时钟引入后，PrimeTime 需要知道门控输出与原始时钟之间的关系，并检查门控使能相对于时钟的时序要求。

本次 STA 检查分成四件事：

1. 统计 PT 识别到的所有时序单元。
2. 从网表中识别 8192 个 PSUM DFF、256 个门控 Latch 和 256 条门控时钟网络。
3. 为每个门控时钟输出建立 Generated Clock。
4. 检查普通 Setup/Hold、Clock Gating Setup/Hold 和其他设计约束。

## 20. STA Tcl 的输入和基础读取

本次最终脚本：

```text
run_pt_v9p2_sta_fixed2.tcl
```

基础部分：

```tcl
set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR setup_pt.tcl]

set REPORT_DIR [file join $STA_DIR reports v9p2_sta]
file mkdir $REPORT_DIR

read_verilog $NETLIST
current_design $TOP
link_design $TOP
read_sdc $SDC
update_timing
```

这段代码沿用已有的 `setup_pt.tcl`，读取 V9-P2 的 DC 网表和 100 MHz SDC，建立时序分析环境。

`file mkdir` 创建报告目录，避免输出路径不存在。

## 21. 统计 PrimeTime 识别到的时序单元

```tcl
set all_seq_cells [all_registers -cells]
set all_ff_cells [all_registers -edge_triggered -cells]
set all_latch_cells [all_registers -level_sensitive -cells]

set all_ff_d_pins [all_registers -edge_triggered -data_pins]
set all_ff_ck_pins [all_registers -edge_triggered -clock_pins]
set all_latch_d_pins [all_registers -level_sensitive -data_pins]
```

这些命令从 PT 当前设计中获取时序对象：

- `all_registers -cells`：全部识别到的时序单元。
- `-edge_triggered -cells`：边沿触发器。
- `-level_sensitive -cells`：电平敏感锁存器。
- `-data_pins`：数据端 Pin。
- `-clock_pins`：时钟端 Pin。

最终统计：

| 类型 | 数量 |
|---|---:|
| Sequential Cells | 12,130 |
| Edge-triggered FF | 11,874 |
| Level-sensitive Latch | 256 |
| FF data pins | 12,006 |
| FF clock pins | 11,874 |
| Latch data pins | 256 |

这里要区分 Cell 数量、Pin 数量和时序检查数量，它们不是同一个概念。

## 22. 从网表中识别 PSUM 和门控对象

最终脚本从实际综合网表名称中查找对象：

```tcl
set psum_ff_cells [get_cells -hierarchical -quiet *psum_reg_*]
set psum_d_pins [get_pins -hierarchical -quiet *psum_reg_*/D]
set psum_ck_pins [get_pins -hierarchical -quiet *psum_reg_*/CK]

set gate_latch_cells [get_cells -hierarchical -quiet *u_clock_gate_enable_latched_reg*]
set gate_latch_d_pins [get_pins -hierarchical -quiet *enable_latched_reg/D]

set psum_clock_nets [get_nets -hierarchical -quiet *psum_bank_clk*]
set psum_clock_net_pins [get_pins -of_objects $psum_clock_nets]
set psum_clock_driver_pins [filter_collection $psum_clock_net_pins "direction == out"]
```

这里的 `get_cells`、`get_pins` 和 `get_nets` 是 PT 的对象查询命令：

- `get_cells` 找标准单元实例。
- `get_pins` 找实例 Pin。
- `get_nets` 找网络。
- `-hierarchical` 表示向层级内部查找。
- `-quiet` 表示匹配不到时减少提示信息。
- `filter_collection` 对查询到的对象集合继续筛选。

实际识别结果：

| 对象 | 数量 |
|---|---:|
| PSUM FF cells | 8,192 |
| PSUM D pins | 8,192 |
| PSUM CK pins | 8,192 |
| Clock-gating latch cells | 256 |
| Clock-gating latch D pins | 256 |
| `psum_bank_clk` nets | 256 |
| `psum_bank_clk` driver pins | 256 |

脚本还对数量设置了保护条件：

```tcl
if {[sizeof_collection $psum_ff_cells] != 8192} {
    error "Expected 8192 PSUM FF cells..."
}

if {[sizeof_collection $gate_latch_cells] != 256} {
    error "Expected 256 clock-gating latches..."
}

if {[sizeof_collection $psum_clock_nets] != 256} {
    error "Expected 256 psum_bank_clk nets..."
}
```

这样如果网表层级或命名发生变化，查询结果不符合预期，脚本就会停止，而不是继续对错误对象生成看似正常的报告。

## 23. 为 256 个门控时钟输出建立 Generated Clock

原始时钟是：

```text
clk
```

门控输出是：

```text
psum_bank_clk[...]
```

门控输出并不是一个独立时钟，它是原始 `clk` 经过门控逻辑得到的派生时钟。

STA 必须知道二者之间的关系，才能把时钟传播到 PSUM DFF 的 CK。

脚本先取得主时钟：

```tcl
set master_clk [get_clocks -quiet clk]
```

再逐个遍历 256 个门控时钟驱动 Pin：

```tcl
set gclk_index 0

foreach_in_collection drv $psum_clock_driver_pins {
    set gclk_name [format "v9p2_psum_gclk_%03d" $gclk_index]

    create_generated_clock -name $gclk_name \
        -source [get_ports clk] \
        -divide_by 1 \
        $drv

    incr gclk_index
}
```

逐句理解：

- `foreach_in_collection`：遍历 PT 返回的对象集合。
- `drv`：当前遍历到的门控时钟驱动 Pin。
- `format`：生成带编号的时钟名。
- `create_generated_clock`：建立派生时钟。
- `-source [get_ports clk]`：指定派生时钟来源于顶层输入时钟 `clk`。
- `-divide_by 1`：派生时钟与主时钟保持 1:1 周期关系。
- `$drv`：把生成的时钟对象建立在当前门控输出驱动 Pin 上。
- `incr`：时钟编号加一。

最终建立：

```text
v9p2_psum_gclk_000
v9p2_psum_gclk_001
...
v9p2_psum_gclk_255
```

合计 256 个 Generated Clock。

这里显式创建派生时钟，是为了让 PT 明确掌握每个 PSUM Bank 门控输出的时钟关系，而不是仅凭原始时钟 `clk` 推测所有下游时钟端点都已覆盖。

## 24. 为什么需要专门检查 Clock Gating Setup/Hold

普通 Setup/Hold 检查数据路径：

```text
FF.Q
  |
  v
组合逻辑
  |
  v
FF.D
```

Clock Gating 还存在使能控制路径：

```text
                 CLK
                  |
                  v
              Clock Gate
                  ^
                  |
                Enable
```

Enable 必须在门控单元规定的时序窗口内保持稳定。

### 24.1 Clock Gating Setup

Setup 检查使能是否太晚到达。

如果 Enable 在门控单元要求的稳定时间之后才到达，门控逻辑可能来不及正确决定当前时钟脉冲是否通过。

潜在风险包括：

- 门控输出出现不完整时钟脉冲；
- 下游 DFF 收到异常边沿；
- PSUM 寄存器出现错误更新；
- 偶发性功能错误，RTL 普通功能仿真不一定容易覆盖。

### 24.2 Clock Gating Hold

Hold 检查使能是否在时钟边沿之后过早变化。

如果 Enable 在门控单元规定的保持窗口内变化，门控单元也可能对当前时钟脉冲作出错误响应。

Setup 和 Hold 不能互相替代：

| 检查 | 关注点 | 典型风险 |
|---|---|---|
| Clock Gating Setup | Enable 不能太晚到达 | 当前门控决策无法及时稳定 |
| Clock Gating Hold | Enable 不能过早离开稳定状态 | 当前时钟边沿附近使能变化 |

## 25. STA Tcl 输出的报告

最终脚本输出：

| 文件 | 检查内容 |
|---|---|
| `01_sequential_inventory.rpt` | 全部 FF、Latch 和 Pin 数量 |
| `02_v9p2_structure.rpt` | PSUM FF、门控 Latch、门控时钟网络数量 |
| `03_clock_assignment.rpt` | 主时钟和 256 个派生时钟 |
| `04_check_timing.rpt` | 时序约束完整性 |
| `05_analysis_coverage.rpt` | Setup、Hold、Clock Gating 等检查覆盖 |
| `06_setup_violations.rpt` | 设计约束违例 |
| `07_setup_worst_paths.rpt` | 普通最大延迟路径 |
| `08_hold_worst_paths.rpt` | 普通最小延迟路径 |
| `09_gate_latch_setup.rpt` | 门控 Latch D 端最大延迟路径 |
| `10_gate_latch_hold.rpt` | 门控 Latch D 端最小延迟路径 |
| `11_psum_setup.rpt` | PSUM D 端最大延迟路径 |
| `12_psum_hold.rpt` | PSUM D 端最小延迟路径 |
| `13_clocks.rpt` | 时钟对象报告 |

## 26. STA Tcl 调试过程中的实际问题

### 26.1 `get_clocks -of_objects` 不支持

曾经使用：

```tcl
get_clocks -quiet -of_objects $ck
```

当前 PrimeTime O-2018.06-SP1 报错：

```text
Error: unknown option '-of_objects' (CMD-010)
```

因此，不能把其他版本文档中的参数直接搬到当前 PT 版本。

最终脚本不再依赖这条不兼容的查询命令，而是通过 `report_clock`、时钟对象清单、网表连接和 `report_analysis_coverage` 检查时钟建立及覆盖情况。

### 26.2 `gate_latch_d_pins` 未定义

曾经运行：

```tcl
report_timing -to $gate_latch_d_pins ...
```

出现：

```text
Error: can't read "gate_latch_d_pins": no such variable
```

原因是变量在执行报告时没有成功建立。

最终脚本先获取 Latch Cell，再获取其 D Pin，并在执行报告前检查集合数量。

### 26.3 Tcl 过程作用域问题

早期脚本使用 `write_report` 过程封装 `redirect`。过程内部如果直接访问外部变量，可能因为 Tcl 过程作用域而无法读取调用者作用域中的对象集合。

最终脚本采用：

```tcl
proc write_report {path body} {
    uplevel 1 [list redirect -file $path $body]
}
```

`uplevel 1` 让报告命令在调用者的作用域执行，因此可以访问已经建立的 `gate_latch_d_pins`、`psum_d_pins` 等集合。

这是脚本执行环境的问题，不是门控逻辑本身的时序违例。

### 26.4 `report_timing` 没有列出路径

最终报告中的若干 `report_timing` 文件显示：

```text
No paths with slack less than 0.00.
```

这表示该报告筛选条件下没有输出负 Slack 路径。它本身不是完整覆盖证明。

是否执行了检查、检查了多少端点、通过多少端点，需要看 `report_analysis_coverage`。

## 27. V9.2 PrimeTime STA 实际结果

`v9p2_sta.zip` 中的 `05_analysis_coverage.rpt` 是本次门控 STA 的关键结果。

| Type of Check | Total | Met | Violated | Untested |
|---|---:|---:|---:|---:|
| setup | 12,262 | 12,262（100%） | 0 | 0 |
| hold | 12,262 | 12,262（100%） | 0 | 0 |
| recovery | 11,232 | 0 | 0 | 11,232（100%） |
| removal | 11,232 | 0 | 0 | 11,232（100%） |
| min_pulse_width | 35,236 | 24,004（68%） | 0 | 11,232（32%） |
| clock_gating_setup | 256 | 256（100%） | 0 | 0 |
| clock_gating_hold | 256 | 256（100%） | 0 | 0 |
| out_setup | 170 | 169（99%） | 0 | 1（1%） |
| out_hold | 170 | 169（99%） | 0 | 1（1%） |
| **All Checks** | **83,076** | **49,378（59%）** | **0** | **33,698（41%）** |

### 27.1 门控时钟检查结论

Clock Gating Setup：

```text
Total = 256
Met = 256
Violated = 0
Untested = 0
```

Clock Gating Hold：

```text
Total = 256
Met = 256
Violated = 0
Untested = 0
```

这证明 256 个门控 Setup 检查和 256 个门控 Hold 检查全部执行并通过。

### 27.2 普通 Setup/Hold 结论

普通 Setup：

```text
Total = 12262
Met = 12262
Violated = 0
Untested = 0
```

普通 Hold：

```text
Total = 12262
Met = 12262
Violated = 0
Untested = 0
```

因此，普通 Setup/Hold 检查覆盖为 12,262/12,262，均通过。

### 27.3 尚未覆盖的时序检查

Recovery 和 Removal 均为 11,232 项未测试。

Min Pulse Width 总计 35,236 项，其中 24,004 项通过，11,232 项未测试。

所以本次不能写成所有 STA 检查全部通过。准确结论是：普通 Setup/Hold 和 Clock Gating Setup/Hold 均完整覆盖并通过，但 Recovery/Removal 未测试，Min Pulse Width 仍有 32% 未测试。

### 27.4 设计约束违例

`06_setup_violations.rpt` 中有一项 Max Capacitance：

| Pin | Required Capacitance | Actual Capacitance | Slack |
|---|---:|---:|---:|
| `u_npu_controller/U9/Z` | 0.09 | 0.10 | 0.00（显示精度下标记 Violated） |

该项属于最大电容约束违例，不是 Clock Gating Setup/Hold 违例。

### 27.5 STA 结论

本次 PrimeTime 已确认：

- 识别到 12,130 个时序单元；
- 识别到 11,874 个边沿触发器和 256 个 Latch；
- 识别到 8,192 个 PSUM DFF；
- 识别到 256 个门控 Latch；
- 建立了 256 个 PSUM Generated Clock；
- 普通 Setup/Hold 为 12,262/12,262 通过；
- Clock Gating Setup/Hold 均为 256/256 通过。

尚未完成的项目：

- Recovery/Removal 未测试；
- Min Pulse Width 有 11,232 项未测试；
- 有 1 项 Max Capacitance 违例。

这比只看 `check_timing succeeded` 更完整，因为它给出了检查覆盖数量、通过数量和未测试数量。

---

# 第六部分：V9.2 PrimePower 分析与 V8 对比

## 28. 使用 V9.2 网表和同一工作负载运行 PrimePower

V9.2 功耗分析沿用 V8 的 PrimePower Tcl 流程，输入改为 V9.2 综合后的门级网表和对应 VCD 活动。

关键原则：

- V8 使用 V8 网表、V8 VCD。
- V9.2 使用 V9.2 网表、同一 V7_42 工作负载重新仿真得到的 VCD。
- 使用同一工艺库。
- 使用同一 SDC 和电压、时钟条件。
- 报告生成流程保持一致。

V9.2 报告包仍使用：

```text
v8_V7_42_rtl_*.rpt
```

作为文件前缀，这是因为当时 VCD 文件名没有修改。不能仅根据前缀判断网表版本，应结合报告生成日期、输入网表和压缩包目录判断。

## 29. V9.2 Power Summary

V9.2 报告生成时间为 2026-12-01。

实际数据：

| Power Group | Internal Power | Switching Power | Leakage Power | Total Power | 占比 |
|---|---:|---:|---:|---:|---:|
| `clock_network` | 11.6 mW | 0.760 mW | 0.00006601 mW | 12.3 mW | 77.13% |
| `register` | 0.4172 mW | 0.09969 mW | 0.01428 mW | 0.5312 mW | 3.32% |
| `combinational` | 1.035 mW | 2.050 mW | 0.03909 mW | 3.124 mW | 19.55% |
| `sequential` | 0 | 0 | 0 | 0 | 0 |
| `memory` | 0 | 0 | 0 | 0 | 0 |
| `io_pad` | 0 | 0 | 0 | 0 | 0 |
| `black_box` | 0 | 0 | 0 | 0 | 0 |

整体功耗：

| 项目 | 功耗 | 占比 |
|---|---:|---:|
| Net Switching Power | 2.910 mW | 18.20% |
| Cell Internal Power | 13.0 mW | 81.46% |
| Cell Leakage Power | 0.05343 mW | 0.33% |
| **Total Power** | **16.0 mW** | **100%** |

### 29.1 Clock Network Power

V9.2 Clock Network Power 为 12.3 mW，报告的精确分项为：

- Internal Power：11.6 mW；
- Switching Power：0.760 mW；
- Leakage Power：0.00006601 mW。

V8 为 29.2 mW，V9.2 下降到约 12.36 mW。时钟网络功耗下降与 PSUM Bank Clock Gating 的设计目标一致。

### 29.2 Combinational Power

V9.2 Combinational Power 为 3.124 mW：

- Internal Power：1.035 mW；
- Switching Power：2.050 mW；
- Leakage Power：0.03909 mW。

相比 V8 的 4.081 mW，组合逻辑功耗下降。

这与 Operand Isolation 的目标一致：无效 MAC 周期减少组合逻辑输入活动。

### 29.3 Net Switching Power

V9.2 Net Switching Power 为 2.910 mW，比 V8 的 2.854 mW 略高。

这说明本次优化并不是所有功耗分项都下降。Cell Internal Power 明显下降，而 Net Switching Power 小幅增加。必须把这两个结果同时记录，不能只挑下降的项目汇报。

## 30. V9.2 Power Hierarchy

V9.2 主要层级功耗：

| 模块 | Internal Power | Switching Power | Leakage Power | Total Power | 占 NPU |
|---|---:|---:|---:|---:|---:|
| `u_pe_array` | 3.032 mW | 1.503 mW | 0.02190 mW | 4.558 mW | 28.5% |
| `u_npu_mem_engine` | 1.941 mW | 0.3749 mW | 0.002756 mW | 2.319 mW | 14.5% |
| `u_npu_addr_gen` | 1.826 mW | 0.3602 mW | 0.01294 mW | 2.200 mW | 13.8% |
| `u_npu_controller` | 1.781 mW | 0.003693 mW | 0.001822 mW | 1.787 mW | 11.2% |
| `u_input_buffer` | 1.567 mW | 0.05685 mW | 0.001558 mW | 1.626 mW | 10.2% |
| `u_npu_regfile` | 1.176 mW | 0.001021 mW | 0.0008074 mW | 1.178 mW | 7.4% |
| `u_requant_unit` | 0.1710 mW | 0.5376 mW | 0.009927 mW | 0.7185 mW | 4.5% |
| `u_bias_buffer` | 0.6194 mW | 0.00004241 mW | 0.0003961 mW | 0.6198 mW | 3.9% |
| `u_data_distributor` | 0.3860 mW | 0.02933 mW | 0.0003511 mW | 0.4157 mW | 2.6% |
| `u_compute_sequencer` | 0.3855 mW | 0.01885 mW | 0.0008195 mW | 0.4052 mW | 2.5% |
| `u_compute_c1` | 0.1149 mW | 0.001370 mW | 0.00007966 mW | 0.1164 mW | 0.7% |
| `u_weight_buffer` | 0.01132 mW | 0.02095 mW | 0.00004504 mW | 0.03232 mW | 0.2% |
| `u_output_buffer` | 0.007696 mW | 0.001316 mW | 0.00003256 mW | 0.009044 mW | 0.06% |

### 30.1 PE Array 功耗下降

V9.2 PE Array 为 4.558 mW，V8 为 21.9 mW。

\[
\Delta P_{PE}=21.9-4.558=17.342mW
\]

\[
Reduction_{PE}=\frac{17.342}{21.9}\times100\%\approx79.2\%
\]

PE Array 功耗下降约 79.2%。

V9.2 PE Array 内部功耗构成：

| 项目 | 功耗 |
|---|---:|
| Internal Power | 3.032 mW |
| Switching Power | 1.503 mW |
| Leakage Power | 0.02190 mW |
| Total Power | 4.558 mW |

Internal Power 占 PE 总功耗约 66.5%，Switching Power 占约 33.0%。

V8 的 PE Internal Power 占比约 94.5%。V9.2 的 Internal Power 占比下降，说明本轮优化主要压低了 PE 内部功耗。

但 PE Switching Power 从 1.206 mW 上升到 1.503 mW。后续如果继续优化 PE，应针对网络切换活动进一步分析，不能认为所有 PE 功耗分项都已下降。

### 30.2 其他模块相对占比上升

例如 `u_input_buffer`：

- V8：1.643 mW，占 4.86%；
- V9.2：1.626 mW，占 10.2%。

它的绝对功耗略有下降，但占比上升，是因为 NPU 总功耗的分母变小。

`u_npu_mem_engine` 从 2.313 mW 变为 2.319 mW，绝对值基本不变，占比则从 6.85% 上升到 14.5%。

所以版本对比必须同时看绝对功耗和占比。

## 31. V9.2 Cell 报告

### 31.1 Cell Dynamic Top100

| 排名 | 对象 | Internal Power | Switching Power | Total Power | 占 NPU |
|---:|---|---:|---:|---:|---:|
| 1 | `u_pe_array` | 3.032 mW | 1.503 mW | 4.558 mW | 28.51% |
| 2 | `u_npu_mem_engine` | 1.941 mW | 0.3749 mW | 2.319 mW | 14.51% |
| 3 | `u_npu_addr_gen` | 1.826 mW | 0.3602 mW | 2.200 mW | 13.76% |
| 4 | `u_npu_controller` | 1.781 mW | 0.003693 mW | 1.787 mW | 11.18% |
| 5 | `u_input_buffer` | 1.567 mW | 0.05685 mW | 1.626 mW | 10.17% |
| 6 | `u_npu_regfile` | 1.176 mW | 0.001021 mW | 1.178 mW | 7.37% |
| 7 | `u_requant_unit` | 0.1710 mW | 0.5376 mW | 0.7185 mW | 4.50% |

PE Array 仍然是最大动态功耗模块，但已经从 21.9 mW 降至 4.558 mW。

### 31.2 Cell Internal Top100

V9.2 内部功耗排名靠前的对象：

| 排名 | 对象 | Internal Power |
|---:|---|---:|
| 1 | `u_pe_array` | 3.032 mW |
| 2 | `u_npu_mem_engine` | 1.941 mW |
| 3 | `u_npu_addr_gen` | 1.826 mW |
| 4 | `u_npu_controller` | 1.781 mW |
| 5 | `u_input_buffer` | 1.567 mW |
| 6 | `u_npu_regfile` | 1.176 mW |
| 7 | `u_bias_buffer` | 0.6194 mW |
| 8 | `u_data_distributor` | 0.3860 mW |
| 9 | `u_compute_sequencer` | 0.3855 mW |
| 10 | `u_requant_unit` | 0.1710 mW |

优化后 PE Internal Power 大幅下降，其他模块的内部功耗开始变得更值得关注。

### 31.3 Cell Leakage Top100

V9.2 总 Leakage Power 为 0.05343 mW，占总功耗约 0.33%。相比 V8 的 0.05477 mW，绝对值变化很小。

本轮总功耗下降主要不是由漏电功耗变化带来，而是由动态功耗下降带来。

## 32. V9.2 PE 专项报告

### 32.1 PE Cell Dynamic Top100

V9.2 排名靠前的 PE：

| PE 实例 | Internal Power | Switching Power | Total Power | 占 PE Array |
|---|---:|---:|---:|---:|
| `g_pe_row_6__g_pe_col_5__u_pe` | 52.15 μW | 25.07 μW | 77.56 μW | 1.73% |
| `g_pe_row_5__g_pe_col_5__u_pe` | 51.35 μW | 24.79 μW | 76.49 μW | 1.70% |
| `g_pe_row_6__g_pe_col_2__u_pe` | 51.34 μW | 24.71 μW | 76.38 μW | 1.70% |
| `g_pe_row_5__g_pe_col_2__u_pe` | 51.11 μW | 24.77 μW | 76.22 μW | 1.70% |
| `g_pe_row_6__g_pe_col_0__u_pe` | 51.13 μW | 24.46 μW | 75.92 μW | 1.69% |
| `g_pe_row_1__g_pe_col_5__u_pe` | 50.92 μW | 24.49 μW | 75.74 μW | 1.69% |

V8 最高功耗 PE 为 349.7 μW，V9.2 最高功耗 PE 为 77.56 μW。两组最高排名的实例坐标不同，因此这是最高值对比，不是同一 PE 坐标的一一配对。

### 32.2 PE Net Switching Top100

V9.2 PE Net Top100 前几项：

| Net | Net Load | Static Probability | Toggle Rate / ns | Switching Power |
|---|---:|---:|---:|---:|
| `n11` | 1.262 pF | 0.971 | 0.0032 | 2.913 μW |
| `n21` | 0.846 pF | 0.971 | 0.0032 | 1.954 μW |
| `n1225` | 0.846 pF | 0.971 | 0.0032 | 1.954 μW |
| `n9` | 1.630 pF | 0.008 | 0.0016 | 1.936 μW |
| `n1209` | 0.841 pF | 0.008 | 0.0016 | 0.9984 μW |
| `n3` | 1.144 pF | 0.010 | 0.0008 | 0.6709 μW |
| `n15` | 1.132 pF | 0.010 | 0.0008 | 0.6637 μW |
| `n6` | 1.140 pF | 0.008 | 0.0007 | 0.6011 μW |

`n11` 的 Net Load 为 1.262 pF，Toggle Rate 为 0.0032/ns，Switching Power 为 2.913 μW。

`n9` 的负载电容更大，为 1.630 pF，但翻转率只有 0.0016/ns，因此 Switching Power 为 1.936 μW，低于 `n11`。

V8 和 V9.2 的综合网表 Net 名称不一定相同，不能只凭 `n7` 和 `n11` 这样的名称判断是同一逻辑网络。需要从驱动 Pin、负载 Pin 和逻辑连接进行追踪。

## 33. V8 原始活动标注结果与 V9 阶段的问题排查

这一部分的关键不是简单比较两个版本的标注率，而是记录一次活动标注统计问题的排查过程：**V8 原始基线报告是修正 TCL 之前的 before 结果；进入 V9 阶段后，为了调查 V8 报告中大量 Net 被统计为 `Not Annotated` 的原因，检查并发现当时的 PrimeTime TCL 脚本处理存在问题。修正脚本后重新生成了 after 报告，才确认大量 Net 实际上可以通过 PrimeTime 的活动传播获得活动信息。**

用于确认修正后活动传播结果的报告为：

```text
v8_V7_42_rtl_activity_after.rpt
```

注意：该文件名沿用了 VCD 文件 `v8_V7_42_rtl.vcd` 的前缀，不能因为文件名前缀是 `v8` 就把它当成 V8 原始基线报告。该 after 报告的 Design 为 `npu_top`，Net 总数为 120,204；它是后续排查过程中修正 TCL 后重新生成的报告。V8 原始基线报告则是此前生成的 `v8_V7_42_rtl_activity.rpt`。

### 33.1 V8 原始基线：修正 TCL 之前的 before 结果

V8 原始基线报告生成时，活动分析 TCL 尚未按后续排查确认的正确方式处理活动传播。因此，报告没有记录 `Propagated` 活动，大量 Net 被归入 `Not Annotated`。

V8 原始基线报告中的 Net 统计如下：

| 活动来源 | 数量 | 占 Net 总数比例 |
|---|---:|---:|
| From Activity File | 4,089 | 3.01% |
| Default | 22 | 0.02% |
| Propagated | 0 | 0.00% |
| Implied | 1,970 | 1.45% |
| Not Annotated | 129,676 | 95.52% |
| **Total** | **135,757** | **100%** |

这组数据是 V8 当时实际生成的原始报告结果，应当保留为 before 基线。但需要注意：当时报告中 `Propagated = 0`、`Not Annotated = 129,676`，反映的是当时 TCL 处理流程下的统计结果，不能据此直接断言这些 Net 在设计中确实没有可传播的活动信息。

### 33.2 V9 阶段：发现并排查 TCL 活动传播处理问题

在 V9 阶段进一步探索活动标注问题时，回头检查了 V8 报告中大量 `Not Annotated` 的原因。排查发现，问题出在当时使用的 PrimeTime TCL 脚本处理方式不正确，活动传播没有按预期体现在最终统计结果中。

因此，后续工作不是简单地把 V8 的 `Not Annotated` 数量与 V9 的数字进行对比，而是先修正 TCL，再重新运行活动分析，并生成单独的 after 报告：

```text
v8_V7_42_rtl_activity_after.rpt
```

这一步的意义是验证此前的 `Not Annotated` 是否真的代表没有活动信息。修正 TCL 并重新分析后，报告显示原先大量未标注的 Net 实际上被 PrimeTime 传播获得了活动信息，统计类别从原先的 `Not Annotated` 转为 `Propagated`。

### 33.3 修正 TCL 后的 after 报告统计

以 `v8_V7_42_rtl_activity_after.rpt` 为准。报告日期为 2026-12-02，工具为 PrimeTime O-2018.06-SP1。

**Nets：**

| 活动来源 | 数量 | 占 Net 总数比例 |
|---|---:|---:|
| From Activity File | 4,093 | 3.41% |
| From SSA | 0 | 0.00% |
| From SSA Force Annotated | 0 | 0.00% |
| From SSA Force Implied | 0 | 0.00% |
| From SCA | 0 | 0.00% |
| From Clock | 0 | 0.00% |
| Default | 20 | 0.02% |
| Propagated | 114,103 | 94.92% |
| Implied | 1,988 | 1.65% |
| Not Annotated | 0 | 0.00% |
| **Total** | **120,204** | **100%** |

**Sequential：**

| 活动来源 | 数量 | 占 Sequential 总数比例 |
|---|---:|---:|
| From Activity File | 1,817 | 14.98% |
| Propagated | 10,309 | 84.98% |
| Implied | 5 | 0.04% |
| Not Annotated | 0 | 0.00% |
| **Total** | **12,131** | **100%** |

**Combinational：**

| 活动来源 | 数量 | 占 Combinational 总数比例 |
|---|---:|---:|
| From Activity File | 2,187 | 2.03% |
| Default | 20 | 0.02% |
| Propagated | 103,794 | 96.12% |
| Implied | 1,983 | 1.84% |
| Not Annotated | 0 | 0.00% |
| **Total** | **107,984** | **100%** |

报告中的 `Primary Input` 为 89 个，全部来自 Activity File 标注；`Memory` 和 `Clock Gate` 分类均为 0。以上分类是 PrimeTime 的活动来源统计，不等同于“VCD 直接标注率”。

### 33.4 这次排查得到的结论

最重要的结论是：**V8 原始报告中大量显示为 `Not Annotated` 的 Net，并不意味着这些 Net 实际上都没有活动信息；在 V9 阶段发现并修正 TCL 处理问题、重新生成 after 报告后，其中 114,103 个 Net 被统计为 `Propagated`，占 after 报告 Net 总数的 94.92%。**

after 报告的活动来源可以这样理解：

1. `From Activity File`：4,093 个 Net 的活动直接来自 VCD/活动文件，占 3.41%。
2. `Propagated`：114,103 个 Net 的活动由 PrimeTime 活动传播得到，占 94.92%。
3. `Implied`：1,988 个 Net，占 1.65%。
4. `Default`：20 个 Net，占 0.02%。
5. `Not Annotated`：0 个。

因此，不能把 V8 原始报告中的 `Not Annotated` 直接解释为设计本身缺少活动信息。正确的工程叙述应当是：V8 报告暴露出活动标注统计异常；V9 阶段为调查该问题检查了 TCL，发现脚本处理存在问题；修正 TCL 后重新生成 after 报告，确认大量 Net 的活动可以通过 PrimeTime propagation 获得。

PrimePower 运行日志中另外记录了：

```text
Total number of nets = 120204
Number of annotated nets = 4093 (3.41%)
Total number of leaf cells = 107364
Number of fully annotated leaf cells = 58 (0.05%)

Total number of synthesis invariant points = 12220
Annotated synthesis invariant points = 1906
Annotation ratio = 15.60%
```

这里的 3.41%、0.05% 和 15.60% 是不同统计口径：

- 3.41%：VCD 直接标注到 Net 的比例。
- 0.05%：完全标注的 Leaf Cell 比例。
- 15.60%：Synthesis invariant points 的标注比例。

不能把这些数值混成一个统一的“VCD 覆盖率”。尤其不能仅凭 `Number of annotated nets = 4093 (3.41%)` 就判断其余 Net 都没有活动信息；after 报告已经明确显示，其中绝大部分属于 `Propagated`。

### 33.5 V8 原始报告与修正 TCL 后 after 报告对比

下面保留两份报告各自的实际统计，用来说明问题是如何被发现和澄清的。两份报告对应的 Net 总数不同，不能将其理解为同一份网表上只改变了统计标签的严格逐项对照；这里的重点是活动传播处理前后的统计现象，以及 V9 阶段修正 TCL 后得到的 after 结果。

| 指标 | V8 原始基线报告 | 修正 TCL 后 after 报告 |
|---|---:|---:|
| Net 总数 | 135,757 | 120,204 |
| Net From Activity File | 4,089（3.01%） | 4,093（3.41%） |
| Net Default | 22（0.02%） | 20（0.02%） |
| Net Propagated | 0（0%） | 114,103（94.92%） |
| Net Implied | 1,970（1.45%） | 1,988（1.65%） |
| Net Not Annotated | 129,676（95.52%） | 0（0%） |
| Sequential From Activity File | 1,816（14.42%） | 1,817（14.98%） |
| Sequential Propagated | 0（0%） | 10,309（84.98%） |
| Sequential Not Annotated | 10,771（85.51%） | 0（0%） |
| Combinational From Activity File | 2,184（1.77%） | 2,187（2.03%） |
| Combinational Propagated | 0（0%） | 103,794（96.12%） |
| Combinational Not Annotated | 118,905（96.61%） | 0（0%） |

这组数据应按工程排查过程来解读，而不是简单地说 V9 相比 V8 把标注率提高了：V8 原始基线报告是在旧 TCL 处理方式下生成的，未记录 Propagated 活动；V9 阶段排查发现 TCL 存在问题，修正后生成的 after 报告显示，Net 层面有 94.92% 的活动由 PrimeTime propagation 得到，`Not Annotated` 降为 0。

### 33.6 活动文件直接标注与 PrimeTime 活动传播的区别

RTL 与综合网表结构不同。综合过程中可能发生信号改名、逻辑合并、常量传播、总线位宽裁剪、寄存器重构和层级变化。因此，RTL VCD 中的信号名不一定与综合网表对象一一对应。

`read_vcd -rtl` 负责尝试利用 RTL 到综合网表的映射关系，把 VCD 中的活动信息标注到综合网表对象；后续 switching activity propagation 则会进一步把已知活动传播到其他网络。两者不是同一个步骤：

- `From Activity File` 表示活动直接来自 VCD/活动文件。
- `Propagated` 表示活动由 PrimeTime 根据已知活动和逻辑关系传播得到。
- `Implied` 表示工具根据逻辑或其他已知条件推导出的活动。
- `Default` 表示采用默认活动假设。
- `Not Annotated` 表示该对象仍没有活动标注。

因此，after 报告是本次排查中确认活动传播结果的依据。它证明报告统计的 120,204 个 Net 中，`Not Annotated` 数量为 0；但这并不等于每个 Leaf Cell 都被 VCD 直接完整标注，也不意味着所有活动都来自直接仿真数据。报告中的活动来源分类仍需分别解释。

### 33.7 工业流程中常见的处理方式

实际工程通常会根据功耗分析阶段选择活动来源：

1. RTL SAIF/VCD：适合架构阶段和早期功耗估算。
2. 门级仿真 SAIF/VCD：适合综合网表级活动分析，信号结构更接近门级网表。
3. 综合映射信息：尽量保留 RTL 到综合网表的映射关系，改善活动标注。
4. 分阶段活动文件：将 Idle、Load、Compute、Postprocess 等工作阶段分开统计。
5. 关键模块活动核查：对高功耗模块和关键控制信号重点检查映射情况。

本次报告中的 VCD 直接标注比例仍然较低，但 after 报告显示，大量 Net 的活动由 PrimeTime propagation 获得。因此，功耗结果应结合直接标注、传播标注、Implied 和 Default 等不同活动来源理解，不能仅凭直接标注比例评价活动信息是否完整；同时也不能将该结果描述成完整活动覆盖的 Signoff Power。

---

# 第七部分：结果对比与优化总结

## 34. V8 与 V9.2 总功耗对比

| 指标 | V8 | V9.2 | 变化 | 变化比例 |
|---|---:|---:|---:|---:|
| Total Power | 33.8 mW | 16.0 mW | -17.8 mW | -52.7% |
| Clock Network Power | 29.2 mW | 12.36 mW | -16.84 mW | -57.7% |
| Combinational Power | 4.081 mW | 3.124 mW | -0.957 mW | -23.5% |
| PE Array Power | 21.9 mW | 4.558 mW | -17.342 mW | -79.2% |
| Cell Internal Power | 30.9 mW | 13.0 mW | -17.9 mW | -57.9% |
| Net Switching Power | 2.854 mW | 2.910 mW | +0.056 mW | +2.0% |
| Cell Leakage Power | 0.05477 mW | 0.05343 mW | -0.00134 mW | -2.4% |

总功耗下降：

\[
\frac{33.8-16.0}{33.8}\times100\%\approx52.7\%
\]

### 34.1 Clock Network Power 下降

\[
\frac{29.2-12.36}{29.2}\times100\%\approx57.7\%
\]

Clock Network Power 下降约 57.7%，绝对下降约 16.84 mW。这与 PSUM Bank Clock Gating 的设计目标一致。

### 34.2 PE Array Power 下降

\[
\frac{21.9-4.558}{21.9}\times100\%\approx79.2\%
\]

PE Array 功耗下降约 79.2%，是本次最明显的模块级改善。

### 34.3 Combinational Power 下降

\[
\frac{4.081-3.124}{4.081}\times100\%\approx23.5\%
\]

组合逻辑功耗下降约 23.5%，与 Operand Isolation 的设计目标一致。

### 34.4 Net Switching Power 小幅上升

\[
\frac{2.910-2.854}{2.854}\times100\%\approx2.0\%
\]

Net Switching Power 增加约 2.0%。因此本次优化不能描述为所有功耗分项都下降。准确结论是：Cell Internal Power 和总功耗显著下降，Net Switching Power 小幅增加。

## 35. 本次实际使用的功耗优化方法

| 优化方法 | 本次位置 | 主要目标 | 本次结果表现 |
|---|---|---|---|
| Operand Isolation | PE Activation、Weight 输入 | 减少无效 MAC 输入翻转 | Combinational Power 下降 |
| PSUM Isolation | `selected_psum` | 减少无效 Adder 输入翻转 | PE 内部活动下降 |
| PSUM Bank Clock Gating | 256 个 PSUM Bank | 不需要更新时停止时钟 | Clock Network Power 下降 |
| 同一工作负载 VCD 对比 | V8/V9.2 | 保持活动条件可比 | 支持版本间功耗对比 |

需要注意，V9.2 同时包含 Operand Isolation 和 PSUM Bank Clock Gating。没有对 V9-P1、V9-P2 分别进行完全相同条件下的独立功耗报告，就不能精确拆分每一种技术各自贡献多少 mW。

## 36. 其他常见功耗优化方法

| 方法 | 主要优化对象 | 核心思路 | 常见注意事项 |
|---|---|---|---|
| Clock Gating | 时钟网络、寄存器内部功耗 | 不需要更新时停止时钟 | 必须检查门控时钟识别和 Setup/Hold |
| Operand Isolation | 组合逻辑内部功耗和部分 Net Switching | 无效计算时隔离输入 | 不能改变有效计算结果 |
| Clock Enable | 寄存器数据更新 | 无效周期保持原值 | 时钟仍然翻转，不等同 Clock Gating |
| 减少位宽 | 寄存器和组合逻辑 | 去掉不必要的位数 | 必须证明数值范围和精度允许 |
| 资源复用 | 计算单元面积和功耗 | 多个操作共享硬件 | 可能增加 MUX、控制和时序压力 |
| 减少数据搬运 | Buffer、总线和互连 | 避免重复读写、无效搬运 | 需要结合数据流和存储层级分析 |
| 降低翻转率 | Net Switching、Cell Internal | 减少无效数据变化 | 需要活动报告证明确实降低 |
| 降低频率 | 动态功耗 | 减少单位时间切换次数 | 可能降低吞吐率 |
| 降低电压 | 动态功耗 | 动态功耗近似与电压平方相关 | 需要电压域和时序支持 |
| SRAM Macro | 存储面积和功耗 | 用专用存储宏代替大量 FF | 需要真实 Macro 库和功耗模型 |
| Power Gating | 待机漏电 | 关闭暂时不用模块的电源 | 需要隔离、状态保持/恢复和电源控制 |

---

# 第八部分：本次工作按时间顺序回顾

## 37. 实际工作流程

```text
功耗基础知识
    |
    v
建立 PrimePower 环境
    |
    v
编写 run_pt_power_vcd_detailed.tcl
    |
    v
准备 V8 网表、SDC、工艺库和 V8 VCD
    |
    v
运行 V8 PrimePower
    |
    v
得到 13 份功耗报告
    |
    v
Power Summary：Total 33.8 mW
    |
    v
发现 Clock Network 29.2 mW
    |
    v
Power Hierarchy：PE Array 21.9 mW
    |
    v
Cell Dynamic / Internal / Leakage
    |
    v
Net Switching Top100
    |
    v
PE 专项 Cell / Net 报告
    |
    v
检查 VCD 活动标注
    |
    v
确定 PE 是优先优化对象
    |
    v
V9-P1：Operand Isolation
    |
    v
隔离 Activation、Weight 和 selected_psum
    |
    v
V9-P2：PSUM Bank Clock Gating
    |
    v
同一 V7_42 工作负载重新仿真生成 V9.2 VCD
    |
    v
DC 综合
    |
    v
检查 256 个 Latch + 256 个 AND
    |
    v
核对 8192 个 PSUM DFF CK 连接
    |
    v
编写 PrimeTime 门控 STA Tcl
    |
    v
建立 256 个 PSUM Generated Clock
    |
    v
检查普通 Setup/Hold
    |
    v
检查 Clock Gating Setup/Hold
    |
    v
检查 Recovery/Removal、Min Pulse Width、Max Cap
    |
    v
运行 V9.2 PrimePower
    |
    v
分析 V9.2 的 Summary / Hierarchy / Cell / Net / PE / Activity
    |
    v
与 V8 对比并整理优化结果
```

## 38. 最终结果

| 项目 | V8 | V9.2 |
|---|---:|---:|
| NPU Total Power | 33.8 mW | 16.0 mW |
| Clock Network Power | 29.2 mW | 12.36 mW |
| Combinational Power | 4.081 mW | 3.124 mW |
| PE Array Power | 21.9 mW | 4.558 mW |
| Cell Internal Power | 30.9 mW | 13.0 mW |
| Net Switching Power | 2.854 mW | 2.910 mW |
| Cell Leakage Power | 0.05477 mW | 0.05343 mW |

最终优化版本：**V9-P2**。

本次采用的主要优化手法：

1. Operand Isolation：隔离 Activation 和 Weight。
2. PSUM Isolation：隔离 `selected_psum`。
3. PSUM Bank Clock Gating：对 256 个 PSUM Bank 分别门控时钟。

最终 PrimePower 结果：

\[
P_{V8}=33.8mW
\]

\[
P_{V9.2}=16.0mW
\]

\[
Power\ Reduction\approx52.7\%
\]

本次 PrimeTime 门控检查结果：

- 普通 Setup：12,262/12,262 通过。
- 普通 Hold：12,262/12,262 通过。
- Clock Gating Setup：256/256 通过。
- Clock Gating Hold：256/256 通过。
- Recovery/Removal：未测试。
- Min Pulse Width：32% 未测试。
- Max Capacitance：1 项违例。

本次功耗结果属于当前综合网表、工艺库、SDC 和 VCD 活动条件下的分析结果。VCD 直接标注率仍然较低，且 SRAM 抽象模型不代表真实 SRAM Macro 的完整功耗。后续进入真实 SRAM Macro、CTS、寄生参数提取和物理实现阶段后，需要在对应条件下重新进行功耗与时序分析。
