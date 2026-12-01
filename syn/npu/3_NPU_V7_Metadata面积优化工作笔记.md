# NPU V7｜IBUF Metadata 面积优化工作笔记

**工程：** INT8 NPU RTL，SMIC 130 nm，Design Compiler 100 MHz 综合  
**阶段：** V6 → V7  
**本次改动：** IBUF Row-Base Metadata 从逐行累计表改为 8-Group Boundary 表；Load 继续紧凑写入，Compute 利用周期与组内插值恢复地址。  
**综合结论：** Top Cell Area 从 **1,923,295.350643** 降至 **1,680,890.007239**，减少 **242,405.343404（12.60%）**；WNS/TNS 均保持 **0.00 ns**。

---

## 1. 本轮为何要优化 Metadata

V6 已经完成 100 MHz 的 DC Setup 收敛，但面积报告显示，`u_input_buffer` 在数据 SRAM 采用抽象存储边界的情况下，仍然消耗 **318,420.0190** 的标准单元面积，其中组合逻辑 **129,531.4316**，非组合逻辑 **188,888.5874**。原因主要在原本的 Row-Base Metadata 不是 SRAM Macro，而是由寄存器和动态读写选择网络综合出来的。

原设计保存：

```systemverilog
logic [5:0] row_base [0:1][0:7][0:64];
```

共有 `2 × 8 × 65 × 6 = 6,240 bit`。各维含义如下：

- **2**：Ping/Pong 两套 Input Buffer，分别对应不同 Tile 的输入数据；
- **8**：八个独立的 IBUF Bank；
- **65**：Input Union 的 Row Index 0～64，不是 P Tile 行数，也不是 Bank 内 Entry 地址；
- **6 bit**：各 Bank 在当前 Input Union Row 开始前已经写入的 *64-bit 逻辑 Entry* 数量。

这一设计避免了 Compute 端重新统计历史数据位置，但代价是：每个 Bank 都为最多 65 个 Input Union Row 保存一份累计计数，即使某些 Bank 在不少 Row 中没有写入，仍会保留重复数值。并且 Compute 端需要以动态 Row Index 从 65 项中读出 6-bit Base。

优化目标不是减少 Metadata 写入次数或省软件时间，而是减少**实际综合后必须实现的存储单元和读 MUX**，同时不损失 8 Lane 并行读取和 C0 吞吐率。

## 2. 原始 Load 与 Compute 地址机制

### 2.1 三个容易混淆的坐标

- **P Tile Row/Column：** 输出 P 在当前 Tile 内的位置，记为 `oh, ow`。
- **Input Union Row/Column：** 当前卷积实际需要访问的输入位置，记为 `ih, iw`：

  `ih = oh × stride_h + kh`，`iw = ow × stride_w + kw`。

- **Bank Entry Address：** 某个输入位置存入指定 IBUF Bank 后，在该 Bank 内的逻辑 Entry 编号；最终 64-bit Entry 由两个 32-bit 物理地址表示。

Input Union 的最大几何范围由 `U_h=(P_h−1)S_h+K_h`、`U_w=(P_w−1)S_w+K_w` 决定。由于输出 P Tile 最多 32 个位置，仍可能出现 65 行 Input Union：例如 32×1 输出 Tile、3×3 Kernel、Stride H=2，有 `U_h=65`。因此不能因为 P Tile 最大只有 32P 就直接把 Metadata 行数改成 32。

### 2.2 Bank 映射与紧凑写入

V6 的输入 Bank 映射规律为：

\[
B(ih,iw)=\left(\left\lfloor\frac{ih}{S_h}\right\rfloor P_w +\left\lfloor\frac{iw}{S_w}\right\rfloor\right)\bmod 8.
\]

**Bank ID** 由坐标映射生成，而 **Bank 内 Entry Address** 由该 Bank 已写入的 Entry Count 给出。Load 每完成一个 64-bit 输入逻辑 Entry（由两个 32-bit Half 组成）后，才将相应 Bank 的 `ibuf_bank_count_q[b]` 加一。Native、RGB888、Padding 的写入过程都继续使用这一规则。

在每条 Input Union Row 开始的 `RD_INPUT_ROW_PREP`，V6 会将当时八个 Bank Count 复制到 `row_base[pp][b][ih]`。因此原来的 Row Base 对应**进入该行前已写入多少 Entry**，而不是该行有多少 P。

Compute 对某个 Lane，先确定 `ih, iw, bank`，根据当前行的 `row_base` 与行内 Offset 生成：

\[
BankEntryAddr = RowBase(pp,bank,ih)+OffsetInRow.
\]

这是本次优化要保持不变的实际数据布局和最终地址含义。

### 2.3 同一个 P Batch 的八条 Lane 与 Bank

`P_PARALLEL=8`，Lane 是八条并行的输出 P 地址请求通道，不是八个 Bank 的固定别名。对同一个 `p_batch`，八条有效 Lane 共享 Kernel 的 `kh/kw`，并有连续的输出 P 序号 `p=8×batch+lane`。代入 Bank 映射可得：

\[
B(lane)=(lane+\lfloor kh/S_h\rfloor P_w+\lfloor kw/S_w\rfloor)\bmod8.
\]

因此有效 Lane 的 Bank ID 为 0～7 的一个循环置换，算法保证同一个 P Batch 的有效 Lane 之间不会发生 IBUF Bank 争用。RTL 中按 Bank 数组写入 Metadata 查询的 `for` 循环虽具有“后一次赋值覆盖前一次”的语言语义，但**本轮没有依赖这种覆盖来实现 Bank 仲裁**。

## 3. 讨论过的替代方案与实际取舍

最初考虑过只保留“有数据的 Input Union Row”，并额外保存 Row ID。这个方案能消除重复 Row Base，但 Row ID 需要附加编码和查找硬件；若使用 Bitmap，还需要从 Row 计算前缀有效行数量及动态索引。我们关心的是静态分配的硬件容量，而不是某个 Case 实际写了多少个 bit，因此不能拿某次短 Tile 的有效条目数去和只按当前 Tile 截取的原表比较。

之后考虑直接由几何参数实时统计某 Bank 在此前写入多少 Entry。这样理论上可以完全取消 Metadata，但 Compute 的八 Bank 并行路径需要行分布生成、若干比较器、加法树和周期累计，容易重新拉长 C0 关键路径，也可能使组合切换功耗上升。

再考虑保存一个周期内各 Group 的**单行写入量**。它减少存储，但每次查询还需要前缀求和；若再保存 Group 起始 Base，反而有两份相关数据，增加寄存器和选择逻辑。

最终确定：**只保存一个周期的八个 Group Boundary 累计计数 `G1..G8`**。利用原来 Load 已有的 Bank Count 在 Group 边界拍快照；Compute 按 Group 查累计值，Stride H=2 时用相邻边界的平均值恢复组内第二行；跨周期利用 `G8` 恢复累计偏移。既不保存 Row ID，也不另存 Entry/Row 表或周期增量表。

## 4. 为什么八个 Group 足够

定义 Input Union Row Group：

\[
q=\left\lfloor ih/S_h\right\rfloor.
\]

当 `stride_h=1`，一组对应一行 Input Union；当 `stride_h=2`，一组通常对应相邻两行。这个 Group **不是输出 P Tile Row**。

对于同一个 Group，行方向的 Bank 起始偏移为：

\[
StartBank(q)=(qP_w)\bmod8.
\]

把 Group 序号增加 8：

\[
StartBank(q+8)=((q+8)P_w)\bmod8=StartBank(q).
\]

这是模 8 运算的严格结果，不依赖 P Tile 的宽高是否相等。Kernel H/W 为 1 或 3、Stride H/W 为 1 或 2，不会改变这个**八 Group 必重复**的上界（有些 P Width 会出现更短周期，但统一用八组可以避免可变周期译码）。

关键是：**重复的是“这一组向每个 Bank 写入多少 Entry”的模式，而不是累计 Row Base 值本身。** 第二轮周期的累计值必须在第一轮周期的 Base 上加上完整周期增量。

### 4.1 八个累计边界的定义

对 PP 的某个 Bank，定义 `G_j` 为第 `j` 组开始之前已经写入的逻辑 Entry 数。由 Load 开始时计数清零：

\[
G_0=0.
\]

只保存 `G1～G8`，对应槽位 0～7：

| 存储槽位 | 保存内容 | 用途 |
|---:|---|---|
| 0 | G1 | 第 1 组起点 |
| 1 | G2 | 第 2 组起点 |
| 2 | G3 | 第 3 组起点 |
| 3 | G4 | 第 4 组起点 |
| 4 | G5 | 第 5 组起点 |
| 5 | G6 | 第 6 组起点 |
| 6 | G7 | 第 7 组起点 |
| 7 | G8 | 第 8 组起点；**完整八组周期的增量** |

IBUF 中新数组：

```systemverilog
logic [4:0] group_boundary [0:NUM_SETS-1][0:NUM_BANKS-1][0:META_GROUPS-1];
```

总容量为 `2 × 8 × 8 × 5 = 640 bit`，相比 6,240 bit 减少 5,600 bit，即 **89.74% 的 Metadata 原始存储位数**。`G8` 已经同时承担周期增量的功能，不再单独存一张表。

### 4.2 为什么 5 bit 足够

固件配置范围按设计约束限定：`K_h,K_w∈{1,3}`，`S_h,S_w∈{1,2}`，正整数 Tile `P_h×P_w≤32`。在这些配置下，对所有行列按现有 Bank 映射分配逻辑 Entry，最大单 Bank 占用为 **27 Entry**，可以使用 5 bit 编码累计计数（0～31）。这一结论来自独立枚举模型，不应擅自扩展到未来更大的 Kernel/Stride 或超过 32P 的 Tile。

## 5. Load 侧：不重做地址计算，只改变快照时机

Load 现有 `ibuf_bank_count_q[0:7]` 继续负责 Bank 内的紧凑写入地址；Native、RGB888、Padding、两 Half 写入、行递推均保持原样。

V6 在**每条** Input Union Row 的 `RD_INPUT_ROW_PREP` 写 Meta。V7 改为只在一个新 Group 开始前，把当时的 Bank Count 存入 `G_j`：

- `S_h=1`：在 Input Union Row 1～8 的行前沿写入 G1～G8；
- `S_h=2`：在 Input Union Row 2、4、6、8、10、12、14、16 的行前沿写入 G1～G8；
- `Row 0` 不存，G0 恒为 0；
- 超过第八组不覆盖已保存的边界项。

对应关键控制逻辑（来自 V7 RTL）：

```systemverilog
ibuf_meta_wslot = ((load_stride_h_q == 8'd2)
                    ? input_row_q[4:1] : input_row_q[3:0]) - 4'd1;

if ((rd_state_q == RD_INPUT_ROW_PREP)
    && (input_row_q < load_union_h_q[15:0])
    && (input_row_q != 16'd0)
    && (((load_stride_h_q == 8'd2) && !input_row_q[0]
          && (input_row_q <= 16'd16))
        || ((load_stride_h_q == 8'd1)
            && (input_row_q <= 16'd8)))) begin
    ibuf_meta_we = 1'b1;
end
```

`ibuf_meta_wbase[b]` 直接来自 `ibuf_bank_count_q[b][4:0]`。Group Metadata 写入不插入到正常数据地址路径里，不要求在行内每拍重算八组分配数量；写槽位译码和写使能仍是需要在 DC 验证的组合控制，但没有新增 Load 的逻辑 Entry 计算器。

## 6. Compute 侧：组内插值 + 跨周期累积

### 6.1 从坐标得到 Group、Period 和 Second-Row

对当前 Lane 的 Input Union Row：

\[
ih=ohS_h+kh.
\]

由于 Stride H 仅为 1 或 2：

\[
q=\lfloor ih/S_h\rfloor=oh+\lfloor kh/S_h\rfloor.
\]

V6 C0_0 已有 `c_q_h`，因此 V7 **复用**这一 Group 编号，不需要引入新的除法。

将 `q` 拆成：

\[
period=q\gg3,\qquad phase=q[2:0].
\]

`stride_h=2` 时，组内第二行由 `kh` 的奇偶性确定：

```systemverilog
meta_rsecond[bank] = (run_stride_h == 8'd2) && req_kh_idx[0];
```

这里用的是 Input Union Row 对组内行位置的映射；`req_kh_idx[0]` 只用于 `stride_h=2` 情况。

### 6.2 在 Input Buffer 内恢复组内 Phase Base

对于周期内 Group `u`：

\[
A=G_u,\quad B=G_{u+1},\quad T=G_8.
\]

其中 G0 为零；`G1..G8` 分别映射到数组 `0..7`。

- 一组的**第一行**：其 Row Base 相对当前周期起点的值就是 `A`。
- `stride_h=2` 的**第二行**：两行按相同 Bank 模式写入，故 `G_{u+1}−G_u` 是两行总写入数；第二行开始时的值为：

\[
A+\frac{B-A}{2}=\frac{A+B}{2}.
\]

所以 IBUF 直接输出：

\[
PhaseBase=\begin{cases}(A+B)/2,&stride_h=2\text{ 且为组内第二行}\\A,&其他.\end{cases}
\]

关键 SystemVerilog：

```systemverilog
current_boundary = (meta_rgroup[b] == 0)
                 ? 5'd0
                 : group_boundary[meta_rpp][b][meta_rgroup[b]-3'd1];
following_boundary = group_boundary[meta_rpp][b][meta_rgroup[b]];
midpoint_sum = {1'b0,current_boundary} + {1'b0,following_boundary};
meta_phase_base[b] = meta_rsecond[b]
                   ? midpoint_sum[5:1] : current_boundary;
meta_period_base[b] = group_boundary[meta_rpp][b][3'd7];
```

这里加法先扩展至 6 bit，避免平均前 5-bit 加法截断。**IBUF 负责相邻边界选择和平均值，AddrGen 不重复这套逻辑。**

### 6.3 跨周期恢复最终 Bank Row Base

周期内 Group 分布每八组重复，但累计 Entry 会继续增长。因此：

\[
RowBase=period\cdot G_8+PhaseBase.
\]

最终 Bank 逻辑 Entry 地址仍为：

\[
BankEntryAddr=RowBase+OffsetInRow.
\]

`period` 对当前设计最多在 0～4 之间，V7 使用明确的 `case` 映射为 0、G8、2G8、3G8、4G8 的移位与小位宽相加，不要求通用乘法器。执行恢复时，每个物理 Bank 只计算一份 `meta_bank_base[b]`，再由各 Lane 依据 Bank ID 取得该结果。

## 7. C0_0 / C0_1 的工作分配

原 V6 最差路径经过 Input Buffer 动态 Metadata Row Base 读取，再进入 `c0_ibuf_raddr`。因此新设计不能把两次相邻读、平均、跨周期乘加和 Row Offset 全部堆在 C0_1。

**C0_0（组合计算 → 寄存）：**

1. 保持原有的 P 坐标、Kernel 偏移、Bank 和行内 Offset 计算。
2. 复用已有 `c_q_h` 产生 `meta_rgroup` 和 `meta_period_next`；通过 `kh` 奇偶性产生 `meta_rsecond`。
3. 从 IBUF 取得组合输出的 `meta_phase_base`（相邻边界与平均已在 IBUF 内完成）和 `meta_period_base`。
4. 在被接受的 Compute 请求沿上，注册每个 Bank 的 `phase_base`、`period_base`、`period_idx`，同时保存原有 Bank/Offset/Valid Token。

**C0_1（寄存 → 最终地址寄存）：**

1. 根据 `period_idx` 与 `period_base` 计算完整周期贡献。
2. 加上 `phase_base` 得到恢复后的 Bank Row Base。
3. 加原有行内 `c0_s0_offset`，执行 IBUF Entry Depth 检查，寄存最终 IBUF 地址。
4. 保持 WBUF 请求及 C1/C2/C3 Token 对齐关系，不增加流水级。

**短 Tile 的 X 处理：** 如果 Tile 高度不足以走完第八个 Group，则 G8 可能尚未写入。在 `period_idx=0` 时，V7 C0_0 显式把注册的 `period_base` 置零，避免四态 RTL 仿真里 `0 × X` 仍变为 X。合法情况下若需要跨周期，Group 8 边界必然已经走过。

**Ping/Pong：** 两套 Group Metadata 跟随各自 IBUF Set 独立保存。Load 更新当前 PP 的边界值，Compute 查询对应已准备好的 PP；现有 Controller 所有权和 `input_load_done` 交接机制保留。没有新增一张全局共享的 Metadata 表。

## 8. RTL 改动范围

这轮只触及四个 RTL 文件：

| 文件 | 删除/替换 | 保留的关键内容 |
|---|---|---|
| `memory/input_buffer.sv` | 删除 `row_base[2][8][65]`，新增 `group_boundary[2][8][8]`，提供 Phase Base / Period Base | 数据 Bank 读写、物理地址和 `rd_valid` |
| `memory/npu_mem_engine.sv` | `ibuf_meta_wih` → `ibuf_meta_wslot`，逐行写 → Group 边界写 | Bank Count、写入 FSM、Native/RGB888/Padding |
| `control/npu_addr_gen.sv` | `meta_rih/meta_rbase` → Group/Second/Period，C0_0 寄存 Phase 与 Period，C0_1 恢复地址 | Bank Mapping、Lane 计算、Row Offset、C0 对齐 |
| `npu_top.sv` | 迁移 Metadata 端口连线 | 其他模块连线、Controller/PE/Postprocess |

没有因为 Metadata 优化再修改 PE 的 MAC、PSUM，或修改 Kernel 数据流；也没有同时改变 IBUF 数据 SRAM Blackbox 的深度，避免把面积变化归因混在一起。

## 9. 验证记录与边界

### 9.1 参数全覆盖的独立软件模型

按 `K_h,K_w∈{1,3}`、`S_h,S_w∈{1,2}`、正整数 `P_h×P_w≤32` 枚举：

- Kernel/Stride 组合：2×2×2×2 = **16** 组；
- 满足 32P 约束的不同 P Tile 形状：**119** 种；
- 总计：**1,904** 组配置。

已执行的独立模型对照结果：

| 检查 | 结果 |
|---|---:|
| 合法配置 | 1,904 组 |
| 按 Bank/Row 对照 V6 累计 Row Base 与 V7 恢复值 | 172,160 次 |
| 模拟 Load→Compute Bank/Entry 地址的一致性检查 | 140,992 次 |
| 单 Bank 最大逻辑 Entry | 27 |
| Input Union 最大高度 | 65 |
| 参考模型结果 | PASS |

这些结果确认给定配置与写入模型下，数学恢复关系以及 Bank/Entry 地址没有差异；不应将它们写成完整的 ModelSim E2E 通过记录。

### 9.2 原有 TB 和 V7 专项 TB

本轮另外准备了 V7 专项 IBUF Group Metadata TB，并修订原 NPU Verification Suite 中旧的 Metadata 直接层级引用，以及 E2E 检查器由逐行 Meta Write 改为 Group Boundary Write。原有 E2E 的卷积期望结果和测试 Case 调度应继续保留。

**截至这份笔记使用的已提供资料：** 软件模型与静态结构检查有执行记录；完整 ModelSim/Questa E2E 的最终 PASS 日志没有随本次 DC 三份报告一起提供。因此这里只记录已经有证据的结果。最终功能验收还应确认完整 E2E、Padding、RGB888、Bank/地址边界以及 Ping/Pong 并发回归通过。

## 10. V6 → V7 的真实 DC 综合结果

**工艺与口径：** Synopsys Design Compiler `O-2018.06-SP1`；`smic13_tt.db`；顶层 `npu_top`；10 ns 时钟约束；使用与 V6 相同口径的 Area/QoR/Max-Timing 报告。以下为标准单元综合面积，非版图面积；数据阵列仍采用工程已有抽象边界。报告内 `Number of macros/black boxes=0`，不能据此将结果理解为实际 SRAM Macro 物理面积。

### 10.1 顶层综合对比

| 指标 | V6 | V7 | 变化 |
|---|---:|---:|---:|
| Total Cell Area | 1,923,295.350643 | **1,680,890.007239** | **−242,405.343404（−12.60%）** |
| Combinational Area | 1,325,861.968258 | 1,250,163.325301 | −75,698.642957（−5.71%） |
| Noncombinational Area | 597,433.382385 | 430,726.681938 | −166,706.700447（−27.90%） |
| Number of cells | 140,039 | 129,822 | −10,217（−7.30%） |
| Sequential cells（Area 报告口径） | 17,720 | 12,160 | −5,560 |
| WNS | 0.00 ns | **0.00 ns** | 保持 |
| TNS | 0.00 ns | **0.00 ns** | 保持 |
| Setup violating paths | 0 | **0** | 保持 |
| Levels of Logic（QoR） | 52 | **34** | −18 |
| QoR Critical Path Length | 8.89 ns | **8.00 ns** | −0.89 ns |

`Noncombinational Area` 的大幅下降符合本次删除大量 Metadata 寄存器的方向；但这不能直接等同于“恰好减少了 5,600 个 FF”，因为综合重构会同时改变相关控制与选择网络，并且统计口径包含其他时序单元。

### 10.2 重点模块面积

| 模块 | V6 Area | V7 Area | V7−V6 | 分析 |
|---|---:|---:|---:|---|
| `u_input_buffer` | 318,420.0190 | **47,107.0342** | **−271,312.9848** | 直接受益于 Group Metadata 缩减和读 MUX 缩小 |
| `u_npu_addr_gen` | 290,243.9937 | **320,570.9546** | **+30,326.9609** | 付出的 Phase/Period 恢复逻辑、寄存和选择代价 |
| `u_npu_mem_engine` | 86,386.9145 | 85,955.6734 | −431.2411 | 主要只调整行边界写 Meta 逻辑 |
| `u_pe_array` | 741,260.0065 | 739,942.1251 | −1,317.8814 | 无主动架构改动，属于综合重映射的小幅差别 |
| `u_requant_unit` | 约 356,368 | 356,345.6822 | 基本持平 | 本轮没有优化该模块 |

`u_input_buffer` 面积下降 **85.21%**，同时 `u_npu_addr_gen` 增加 **10.45%**。前者减少的绝对面积远大于后者增加值：这是本轮“用计算换存储”在真实标准单元映射后**净收益成立**的核心证据。

### 10.3 时序与关键路径去向

V6 最差路径集中在 `u_npu_addr_gen/meta_rih_reg` 到 `c0_ibuf_raddr_reg` 的 Metadata 相关查询路径，说明 65-Row 查表和最终地址计算处于时序压力位置。

V7 `timing_max(2).rpt` 的首条路径变为：

```text
Startpoint: u_npu_controller/current_oc_base_reg[11]
Endpoint:   mem_araddr[31]
Path Group: clk
Data arrival time: 8.00 ns
Slack (MET): 0.00 ns
```

同时，后续报告也出现 `u_compute_sequencer/ibuf_pp_q_reg` → `u_npu_addr_gen/c0_s0_offset_reg[4][28]` 的路径，Data Arrival **8.87 ns**，同样 `slack (MET) 0.00 ns`。因此不能只凭首条输出路径就说“C0 内部已经没有时序压力”，但至少本次 **没有重新引入 Setup 违例**。

还要注意，这份 QoR 报告记录 `Max Cap Violations: 1`、`Max Trans Violations: 0`。这不是 Setup 路径违例，但不能在后续实现中忽略；需要定位具体 Net 并考虑 Buffer/Fanout/物理实现影响。

此处 `WNS=0` 表示**报告的约束恰好满足**，不是拥有充足裕量；建议下一次复核时也保留路径类型、输入/输出延时和 Clock Uncertainty 的上下文。

## 11. 本轮真正学到的设计取舍

1. **先确定信息是否真的需要逐项存储。** V6 存的是按 Bank、按 Input Union Row 的累计值；写入模式由 Tile 几何参数和 Bank Mapping 决定，历史计数存在可利用的周期结构。
2. **用 Load 原本就维护的状态取快照。** `ibuf_bank_count_q` 已经产生所需累计计数；没有必要为了优化 Meta 又在 Load 侧复制一套坐标统计计算器。
3. **只保存一个周期的边界值，而非周期内每行写入量。** `G1..G8` 同时携带周期内 Row Base 和 G8 周期总增量，避免冗余两张表。
4. **把特定恢复运算封装在数据持有者内。** IBUF 做相邻边界读取和组内平均，AddrGen 做跨周期累计与最终地址，接口只传真正需要的 Phase/Period Base。
5. **计算逻辑要按流水级摆放。** 把 Metadata 的组合查表与平均放在 C0_0、跨周期与最终 Offset 放在 C0_1，保持原流水级数和 Token 对齐；时序是否真的受益由 DC 结果说话。
6. **面积优化看顶层净变化，而非只看位数。** Metadata 从 6,240→640 bit 是约 89.74% 的理论存储位数减少，但真实 Input Buffer Area 减少 85.21%，AddrGen Area 增加 10.45%，最后顶层 Area 减少 12.60%。这三种数字回答的是不同问题。

## 12. 本轮结论与后续检查

V7 的 8-Group Boundary Metadata 是这次优化中最有价值的架构改变：**保留原 IBUF 数据布局和 Load Bank Count，通过少量 Group 边界寄存器替代大面积逐行 Metadata 表，并在 Compute 恢复原始 Bank Entry Address**。

**DC 结果已经验证面积净收益：** Top Area −12.60%，IBUF 模块 Area −85.21%；100 MHz Setup WNS/TNS 均为 0.00 ns，0 条违例路径。代价是 AddrGen Area 增加约 3.03 万，说明地址恢复运算确实有代价，但远小于移除旧 Metadata 的节省。

下一步不应继续盲目压缩 Metadata，而应做三项确认：

- 真实 ModelSim/Questa E2E 回归：不仅比较独立地址公式，还要走真实 Memory Engine、Compute C0、Padding/RGB888/PP 并发；
- 检查 V7 的 C0 内部前几条最差路径、Max Cap 违反源和 100 MHz 裕量；
- 以 V7 为新面积基线，后续再独立考虑 Requant 与 PE/PSUM 的面积优化，避免同一次迭代混淆变化来源。
