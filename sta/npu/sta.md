# NPU PrimeTime / PrimePower：环境、脚本与分析流程

## 1. 本目录是做什么的

`sta/npu/` 是 **NPU 综合后的静态时序分析（STA）与功耗分析环境**。它不重新综合 RTL，不修改 `rtl/npu` 的功能实现，而是读取 `syn/npu` 由 Design Compiler（DC）生成的**标准单元门级网表**和**时序约束**，结合 SMIC130 标准单元库，完成两类分析：

1. **PrimeTime STA**：检查 Setup、Hold、时钟、未约束路径及约束违例，定位时序路径。
2. **PrimePower 功耗分析**：计算标准单元的 Internal Power（内部动态功耗）、Switching Power（网络开关功耗）及 Leakage Power（漏电功耗），并按模块层级统计；后续可导入 ModelSim/Questa 的 SAIF 活动文件，分析实际 NPU 工作负载。

整个工程的关系是：

```text
Riscv-Boot-NPU-nandFlash/
├── rtl/npu/                         RTL 设计源代码
├── tb/                              功能验证、仿真激励
├── sim/                             仿真环境/活动文件（可按项目实际安排）
├── syn/npu/                         DC 综合工程
│   └── outputs/100m/
│       ├── npu_top_netlist.v         综合后的门级网表
│       ├── npu_top.sdc               DC 导出的时序约束
│       └── npu_top.ddc               DC 设计数据库（本 PT 脚本不读取）
└── sta/npu/                         本目录：PT / PrimePower
    ├── scripts/
    │   ├── setup_pt.tcl              环境、库、路径统一配置
    │   ├── run_pt.tcl                STA 主流程
    │   └── run_pt_power.tcl          功耗分析主流程
    ├── reports/                      脚本自动创建；保存分析报告
    ├── work/                         脚本自动创建；预留工作目录
    ├── run_pt.log                    运行 STA 时由 tee 生成
    ├── run_pt_power.log              运行 Power 时由 tee 生成
    └── sta.md                        本说明文档
```

注意：`sta/npu` 与 `syn/npu` **不是同一个目录**，它们分别位于项目根目录的 `sta` 和 `syn` 下。这是脚本正确解析文件路径的前提。

---

## 2. 分析的输入、输出和整体流程

### 2.1 需要哪些输入

| 输入 | 实际路径/来源 | 作用 |
|---|---|---|
| 门级网表 | `syn/npu/outputs/100m/npu_top_netlist.v` | 说明 DC 最终映射成哪些标准单元、它们如何连接 |
| 时序约束 | `syn/npu/outputs/100m/npu_top.sdc` | 定义时钟、输入/输出延迟及其他时序要求 |
| 工艺库 | `/home/design/pdk/smic13/STD/Synopsys/smic13_tt.db` | 各标准单元在 TT 工艺角下的延迟、电容、功耗等模型 |
| SAIF（可选） | ModelSim/Questa 从工作负载产生 | 每个信号翻转的统计活动，用于更有代表性的动态功耗估算 |

这套脚本当前对应 **NPU V8、SMIC130 TT、100 MHz 综合产物**。运行前先确认 `syn/npu/outputs/100m/` 中放的是准备分析的那一版网表。

### 2.2 STA 的先后关系

```text
setup_pt.tcl
    ↓  定位项目根目录、网表、SDC、工艺库
read_verilog
    ↓  读取综合后的门级连接关系
current_design / link_design
    ↓  指定 NPU 顶层，把各标准单元关联到 .db 库模型
read_sdc
    ↓  加载时钟、I/O 延迟和其他约束
check_timing / report_clock
    ↓  检查时序分析的约束条件
update_timing
    ↓  传播路径延迟并计算到达时间/要求时间
report_timing / report_constraint
    ↓
reports/*.rpt
```

### 2.3 功耗分析的先后关系

```text
setup_pt.tcl
    ↓
启用 PrimePower + averaged 功耗模式
    ↓
read_verilog → link_design → read_sdc → update_timing
    ↓
读取 SAIF（若有）/ 使用工具的默认或推断活动（若没有）
    ↓
update_power
    ↓
report_power（整体）+ report_power -hierarchy（分模块）
    ↓
reports/power_*.rpt
```

STA 和 Power 共用门级网表、工艺库及 SDC；**区别在于功耗分析还需要信号翻转活动**，否则只能估算，而不能反映具体卷积任务的活动率。

---

## 3. `scripts/setup_pt.tcl`：整个 PT 环境的基础

这是两个主脚本都会先执行的公共配置文件。它把所有路径集中配置，避免在 STA 脚本、Power 脚本里重复写绝对路径。

### 3.1 确认分析顶层

```tcl
set TOP npu_top
```

`TOP` 是综合后设计的顶层模块名称。后面的 `current_design $TOP` 和 `link_design $TOP` 都会引用它；必须与综合网表中的顶层一致。

### 3.2 从脚本位置定位工程目录

```tcl
set SCRIPT_DIR [file dirname [file normalize [info script]]]
set STA_DIR [file dirname $SCRIPT_DIR]
set PROJECT_ROOT [file dirname [file dirname $STA_DIR]]
set SYN_DIR [file join $PROJECT_ROOT syn npu]
```

逐句理解：

- `[info script]`：当前执行的 Tcl 文件路径。这里是 `setup_pt.tcl`。
- `[file normalize ...]`：转换为规范的绝对路径。
- `[file dirname ...]`：取上一级目录。
- `SCRIPT_DIR`：`.../sta/npu/scripts`。
- `STA_DIR`：`.../sta/npu`。
- `PROJECT_ROOT`：`.../Riscv-Boot-NPU-nandFlash`。从 `sta/npu` 连续向上两级，才是项目根目录。
- `[file join ...]`：按目录层级拼接路径，得到 `.../syn/npu`。

这也是为什么现在可以**在 `sta/npu/scripts` 直接执行**，而不需要先 `cd syn/npu`：路径不靠 shell 的当前工作目录推测，而是从 `setup_pt.tcl` 的位置算出来的。

### 3.3 定义报告目录、网表和约束文件

```tcl
set REPORT_DIR [file join $STA_DIR reports]
set WORK_DIR [file join $STA_DIR work]
set NETLIST [file join $SYN_DIR outputs 100m npu_top_netlist.v]
set SDC [file join $SYN_DIR outputs 100m npu_top.sdc]
```

- `REPORT_DIR`：报告输出到 `sta/npu/reports/`。
- `WORK_DIR`：建立 `sta/npu/work/`，作为后续扩展用的工作目录；当前脚本不主动向这里写分析结果。
- `NETLIST`：指向 DC 写出的标准单元网表。
- `SDC`：指向 DC 导出的时序约束，因此与综合阶段使用的约束保持一致。

### 3.4 指定 SMIC130 标准单元库

```tcl
if {[info exists ::env(SMIC13_LIB_DIR)] && $::env(SMIC13_LIB_DIR) ne ""} {
    set LIB_DIR $::env(SMIC13_LIB_DIR)
} else {
    set LIB_DIR "/home/design/pdk/smic13/STD/Synopsys"
}
set LIB [file join $LIB_DIR smic13_tt.db]
```

这里先检查 Linux 环境变量 `SMIC13_LIB_DIR` 是否存在且非空：如果用户指定了库目录，使用环境变量；否则使用当前服务器的默认路径。这样将来更换服务器，不必手改多份脚本。

接着检查必需文件：

```tcl
foreach path [list $NETLIST $SDC $LIB] {
    if {![file exists $path]} {error "Required file not found: $path"}
}
file mkdir $REPORT_DIR
file mkdir $WORK_DIR
```

`foreach` 逐一核对网表、SDC 和 `.db` 是否存在。任何一个缺失，直接报错并中止；避免没有正确加载输入却生成不可信报告。`file mkdir` 自动创建报告与工作目录。

最后设置 PT 的查找路径：

```tcl
set_app_var search_path [concat $search_path [list $SYN_DIR $LIB_DIR]]
set_app_var link_path [list "*" $LIB]
```

- `search_path`：工具寻找源文件和库文件时可使用的目录列表；`concat` 保留原设置并追加新的目录。
- `link_path`：综合网表中看到一个 `DFF`、`AND` 或其他标准单元实例时，应当去哪里找该单元的功能、时序、功耗模型。`*` 表示先考虑当前设计环境中已加载的对象，随后查 `smic13_tt.db`。

脚本结尾用多条 `puts` 打印顶层、网表、SDC、库和报告目录。第一次运行先看这些路径是否符合真实项目结构。

---

## 4. `scripts/run_pt.tcl`：静态时序分析

### 4.1 加载公共设置

```tcl
source [file join [file dirname [file normalize [info script]]] setup_pt.tcl]
```

`source` 相当于执行另一份 Tcl 文件。这里先运行上一节介绍的 `setup_pt.tcl`，创建 `$TOP`、`$NETLIST`、`$SDC` 等变量，并配置标准单元库。

### 4.2 读取网表与连接库模型

```tcl
read_verilog $NETLIST
current_design $TOP
link_design $TOP
```

- `read_verilog`：将 DC 生成的门级网表读入 PT。这里不是重新读原始 RTL，也不做综合。
- `current_design`：指定之后执行的报告命令应围绕哪个设计顶层工作。
- `link_design`：把门级网表中的标准单元实例和 `.db` 里的标准单元定义匹配起来。

例如网表中例化了 `DFF...`，PT 必须在 SMIC130 库中找到这个单元的 Clock-to-Q、Setup/Hold、功耗模型，才可以进行有意义的分析。如果 `link_design` 提示无法解析单元，需要首先排查库、单元名及黑盒实例。

### 4.3 加载 SDC

```tcl
read_sdc $SDC
```

SDC（Synopsys Design Constraints）告诉工具怎样判断“及时到达”：时钟周期是多少、输入信号由外部何时送达、输出应当何时稳定，以及特殊的路径约束等。

100 MHz 对应 10 ns 周期，但 **只写时钟周期并不等于所有输入输出路径都已约束**。`check_timing.rpt` 的作用就是帮助发现相关问题。

### 4.4 检查时序约束与时钟

```tcl
redirect -file [file join $REPORT_DIR check_timing.rpt] {check_timing -verbose}
redirect -file [file join $REPORT_DIR clocks.rpt] {report_clock}
```

`redirect -file` 把命令输出写入指定的 `.rpt` 文件。

- `check_timing -verbose`：查看缺失时钟、未约束端点、时序关系等问题。
- `report_clock`：列出 PT 识别到的时钟，检查名字、周期和波形是否与 SDC 一致。

### 4.5 更新时序图

```tcl
update_timing
```

PT 根据网表、标准单元库和 SDC，沿时序路径传播数据到达时间（Arrival Time）、要求时间（Required Time），计算 Slack。报告前显式调用 `update_timing`，让工具完成当前设计的时序更新。

### 4.6 分别报告 Setup 与 Hold

```tcl
redirect -file [file join $REPORT_DIR timing_setup.rpt] {
    report_timing -delay_type max -max_paths 30 -path_type full
}
redirect -file [file join $REPORT_DIR timing_hold.rpt] {
    report_timing -delay_type min -max_paths 30 -path_type full
}
```

- `-delay_type max`：分析最大延迟路径，主要检查 **Setup**。数据太慢可能赶不上捕获时钟沿。
- `-delay_type min`：分析最小延迟路径，主要检查 **Hold**。数据太快也可能在捕获沿附近改变。
- `-max_paths 30`：最多输出 30 条路径，方便定位关键路径。
- `-path_type full`：打印较完整的路径细节，如起点、终点、时钟、路径延迟与 Slack。

Setup 例子：周期 10 ns，若路径有效可用时间约 9 ns，数据实际用 8 ns，则剩余 Slack 约 +1 ns；若实际需要 10 ns，则可能出现负 Slack。具体还需考虑库 Setup、时钟延迟、不确定度及其他约束。

### 4.7 约束违例与退出

```tcl
redirect -file [file join $REPORT_DIR constraint_violators.rpt] {
    report_constraint -all_violators
}
puts "NPU STA reports: $REPORT_DIR"
exit
```

`report_constraint -all_violators` 汇总被检查的时序/设计约束违例；`puts` 在日志打印输出目录，`exit` 结束 PT 进程。

#### STA 应当优先看哪些报告？

| 报告 | 看什么 |
|---|---|
| `check_timing.rpt` | 有没有未约束端点、缺失时钟等；**先看这个** |
| `clocks.rpt` | 100 MHz 时钟是否被正确创建 |
| `timing_setup.rpt` | Setup 最差路径与 Slack；关注起点/终点和逻辑深度 |
| `timing_hold.rpt` | Hold 最差路径与 Slack |
| `constraint_violators.rpt` | 约束违例的汇总 |

---

## 5. `scripts/run_pt_power.tcl`：PrimePower 功耗分析

### 5.1 开启功耗分析模块

```tcl
source [file join [file dirname [file normalize [info script]]] setup_pt.tcl]
set_app_var power_enable_analysis true
set_app_var power_analysis_mode averaged
```

第一句仍然读取统一路径和工艺库配置。

- `power_enable_analysis true`：启用 PT 的 PrimePower 功耗分析功能。你已经在服务器上执行成功，并看到 `Checked out license 'PrimePower'`，说明许可证可用。
- `power_analysis_mode averaged`：选择平均功耗分析方式，计算一段活动统计对应的平均功耗，而不是逐时刻画功耗波形。

### 5.2 读取设计和时序约束

```tcl
read_verilog $NETLIST
current_design $TOP
link_design $TOP
read_sdc $SDC
redirect -file [file join $REPORT_DIR check_timing_power.rpt] {check_timing -verbose}
update_timing
```

为什么功耗分析也要读取 SDC 并更新 Timing？因为标准单元的内部功耗等与输入转换时间、输出负载、工作条件及切换活动有关；网表、库和约束共同提供分析所需的电路环境。

`check_timing_power.rpt` 是功耗脚本加载网表/约束后的时序检查，并不等同于功耗报告。

### 5.3 输入活动信息：SAIF 是什么？

数字功耗的主要动态部分依赖信号切换：

\[
P_{switching}\approx\alpha C V^2 f
\]

其中 \(\alpha\) 是信号切换活动率，\(C\) 为电容，\(V\) 为电压，\(f\) 为频率。电路只有面积和连接关系，工具无法知道运行卷积时各信号实际变化了多少次。

**SAIF（Switching Activity Interchange Format）** 记录信号在一段仿真期间处于不同逻辑状态的时间和翻转统计，可用于让功耗估算更贴近实际工作负载。

本脚本通过两个可选环境变量接收 SAIF：

```bash
export NPU_SAIF=/absolute/path/to/npu.saif
export NPU_SAIF_INSTANCE=tb_npu_top/dut
```

第二个值只是**示例层级**，真正使用时应填你生成 SAIF 时的仿真层级；不能直接当成你项目的真实 TB 顶层。

Tcl 代码是：

```tcl
if {[info exists ::env(NPU_SAIF)] && $::env(NPU_SAIF) ne ""} {
    set ACTIVITY [file normalize $::env(NPU_SAIF)]
    if {![file exists $ACTIVITY]} {error "SAIF not found: $ACTIVITY"}
    if {![info exists ::env(NPU_SAIF_INSTANCE)] || $::env(NPU_SAIF_INSTANCE) eq ""} {
        error "NPU_SAIF_INSTANCE required when NPU_SAIF is set"
    }
    puts "Reading SAIF: $ACTIVITY for $::env(NPU_SAIF_INSTANCE)"
    read_saif -input $ACTIVITY -instance_name $::env(NPU_SAIF_INSTANCE)
} else {
    puts "WARNING: no NPU_SAIF provided; this is a default-activity power estimate."
}
```

其行为是：

1. 如果 `NPU_SAIF` 没设置：跳过活动文件，使用工具推断/默认活动进行基线估算。
2. 如果设置了 `NPU_SAIF`：先检查文件存在，再检查 `NPU_SAIF_INSTANCE` 已设置。
3. `read_saif` 将 SAIF 的活动统计映射到 PT 当前网表中的实例与信号。层级必须正确，否则可能出现活动标注不完整。

实际工作负载功耗分析时，建议分别导出 **Idle、Load、Compute、Postprocess** 等阶段的 SAIF，再在相同库、网表和约束下分别运行，以比较各阶段功耗。

### 5.4 计算并输出功耗

```tcl
update_power
redirect -file [file join $REPORT_DIR power_summary.rpt] {report_power}
redirect -file [file join $REPORT_DIR power_hierarchy.rpt] {report_power -hierarchy}
puts "NPU power reports: $REPORT_DIR"
exit
```

- `update_power`：根据功耗库、负载、切换活动等数据更新功耗计算。
- `report_power`：输出顶层功耗汇总。
- `report_power -hierarchy`：按照层级输出功耗，便于比较 PE Array、Requant Unit、AddrGen、Buffer 和 Controller 的功耗贡献。

#### 功耗报告主要指标

| 指标 | 物理来源 | 优化时如何理解 |
|---|---|---|
| `Cell Internal Power` | 标准单元内部节点充放电及短路相关动态功耗 | 输入持续翻转，即使输出不变，也可能产生内部功耗 |
| `Net Switching Power` | 网线/负载电容反复充放电 | 信号翻转率、负载、扇出影响明显 |
| `Cell Leakage Power` | 晶体管静态漏电 | 即使无功能活动仍可能存在 |
| `Total Power` | 上述功耗分量合计 | 比较不同 RTL 版本的总功耗 |

在 V8 功耗基线里，重点看 `power_hierarchy.rpt` 中 PE、Requant、AddrGen 各自占比，再决定 V9 是否需要 Operand Isolation、Clock Gating 或减少无效 Buffer 访问。

---

## 6. 实际怎么运行：与 CPU 的 `sta/rv32i_cpu` 习惯保持一致

在项目里进入 `sta/npu/scripts`：

```bash
cd /你的实际项目路径/Riscv-Boot-NPU-nandFlash/sta/npu/scripts
```

**运行静态时序分析：**

```bash
pt_shell -f run_pt.tcl 2>&1 | tee ../run_pt.log
```

**运行功耗基线（暂不导入 SAIF）：**

```bash
pt_shell -f run_pt_power.tcl 2>&1 | tee ../run_pt_power.log
```

命令拆解：

- `pt_shell`：启动 Synopsys PrimeTime。
- `-f run_pt.tcl`：让 PT 执行指定 Tcl 脚本。
- `2>&1`：将标准错误输出合并进标准输出；Warning 和 Error 不会只留在终端。
- `| tee ../run_pt.log`：既在终端显示完整运行过程，也将输出写到上一层 `sta/npu/` 的日志文件。

**有 SAIF 时：**

```bash
export NPU_SAIF=/实际绝对路径/npu_activity.saif
export NPU_SAIF_INSTANCE=实际仿真层级
pt_shell -f run_pt_power.tcl 2>&1 | tee ../run_pt_power.log
```

结束后检查：

```text
sta/npu/
├── run_pt.log
├── run_pt_power.log
└── reports/
    ├── check_timing.rpt
    ├── clocks.rpt
    ├── timing_setup.rpt
    ├── timing_hold.rpt
    ├── constraint_violators.rpt
    ├── check_timing_power.rpt
    ├── power_summary.rpt
    └── power_hierarchy.rpt
```

若要保存不同版本/不同活动阶段的结果，运行后将报告和日志分别复制到 `reports/v8_baseline/`、`reports/v9/` 或阶段子目录，避免下次运行覆盖同名文件。

---

## 7. 遇到报错应该从哪里查

| 现象 | 原因及排查位置 |
|---|---|
| `Required file not found` | `setup_pt.tcl` 找不到网表、SDC 或 `.db`；先看项目结构和报错打印的完整路径 |
| `link_design` 出现 unresolved reference | 网表使用的单元在 `link_path` 中解析不到；核对 `smic13_tt.db`、设计顶层以及内存抽象/黑盒 |
| `check_timing` 提示 endpoints not constrained | 可能有输入/输出或时钟路径缺少合适的 SDC 约束；根据端点类型进一步分析 |
| Setup / Hold Slack 为负 | 在对应 `timing_setup.rpt` / `timing_hold.rpt` 看 Startpoint、Endpoint、时钟和门级延迟 |
| `Power analysis is disabled (PWR-001)` | 功耗功能未启用；功耗脚本已通过 `set_app_var power_enable_analysis true` 开启 |
| `PrimePower` 许可报错 | 确认 PT 是否能够获取相关许可证；当前服务器已有成功 checkout 的记录 |
| SAIF 找不到 | `NPU_SAIF` 路径不对或文件不存在 |
| SAIF 导入后覆盖率很低 | 核对 `NPU_SAIF_INSTANCE` 与仿真 DUT 实例层级、SAIF 信号名和综合网表匹配程度 |
| 只有功耗估算但没有真实卷积活动 | 尚未提供 SAIF；先生成真实工作负载活动文件，再运行功耗脚本 |

## 8. 本环境和 DC、后续物理实现的关系

本工程属于 **Post-Synthesis / Pre-Layout** 分析。DC 已将 RTL 映射成 SMIC130 标准单元；PrimeTime 利用网表和库独立检查时序，PrimePower利用网表、库及活动信息估算功耗。当前脚本没有导入布局布线后 SPEF，因而反映的是布局前分析环境。

在之后的 ASIC 流程里，如果有了布局布线及寄生参数，可继续扩展 PT/PrimePower 脚本使用新的网表、寄生参数及更准确的活动数据。但这不是本目录当前脚本正在执行的流程。
