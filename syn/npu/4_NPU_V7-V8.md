# NPU V7 → V8 面积优化工作笔记

**工艺与目标：** SMIC 130 nm TT，Design Compiler，100 MHz  
**优化对象：** PE Array、Requant Unit  
**设计原则：** 保持 8×8 PE、四组 P Batch PSUM、八路 Requant 的计算并行度；不改变输出数值和模块时序接口；AddrGen 沿用 V7。

---

## 1. 本轮优化结果

| 指标 | V7 | V8 | 变化 |
|---|---:|---:|---:|
| NPU 总 Cell Area | 1,680,890.007 | 1,601,605.897 | **−79,284.110（−4.72%）** |
| PE Array | 739,942.125 | 739,387.911 | −554.214（−0.075%） |
| Requant Unit | 356,345.682 | 278,107.442 | **−78,238.240（−21.96%）** |
| AddrGen | 320,570.955 | 320,375.767 | −195.188 |
| Setup WNS / TNS | 0 / 0 ns | 0 / 0 ns | 保持 100 MHz 综合时序收敛 |
| Critical Path Length | 8.00 ns | 8.87 ns | +0.87 ns |
| Critical Path 逻辑级数 | 34 | 50 | +16 |

本轮绝大部分面积收益来自 **Requant 的舍入数据通路重构**。PE 的显式共享加法器主要改善 RTL 的硬件结构表达，综合面积几乎不变，说明原始动态索引加法写法已能被 DC 有效优化。

> 面积数值采用 DC 报告的 **Library Cell Area**；这里统一保留库面积标度，不作芯片版图面积换算。

---

## 2. PE：将四组 PSUM 的累加明确表示为一套加法器

### 2.1 PE 为什么要保存四组 PSUM？

单个 PE 执行 INT8 乘加：

\[
product=\operatorname{signed}(input)\times\operatorname{signed}(weight)
\]

\[
PSUM_b\leftarrow PSUM_b+\operatorname{sext}_{32}(product)
\]

`product` 是 **16-bit 有符号数**；`PSUM` 为 **32-bit 有符号数**。`b=p_batch_idx`，范围为 0～3。每个 PE 需要同时保有四个 P Batch 的累加状态：

```systemverilog
logic signed [31:0] psum [0:3];
```

64 个 PE 共保留 `64 × 4 × 32 = 8192 bit` PSUM 存储。注意，四组 PSUM **不等于四套加法器**：任一时钟周期，每个 PE 只选择其中一组完成一次累加。

### 2.2 V7 写法与预期硬件

V7 核心更新语句：

```systemverilog
else if (mac_en)
    psum[p_batch_idx] <= psum[p_batch_idx] + product_ext;
```

它的数学含义是“选中一组 PSUM，与当前乘积相加，再写回这一组”。硬件可实现为：

```text
四组 PSUM → 4:1 反馈选择器 → [唯一一个 32-bit 加法器] → 按 Batch 写回
                                      ↑
                            INT8×INT8 乘积符号扩展
```

**加法器是一套，寄存器是四组。** 四组数据可以轮流复用同一套组合加法器；时序上仍每周期处理一次 MAC。

### 2.3 V8 显式共享写法

首先独立形成读选择与加法结果：

```systemverilog
logic signed [31:0] selected_psum;
logic signed [31:0] mac_result;

assign selected_psum = psum[p_batch_idx];
assign mac_result    = selected_psum + product_ext;
```

随后逐组译码写使能：

```systemverilog
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        for (int i = 0; i < 4; i++)
            psum[i] <= 32'sd0;
    end else if (psum_clear) begin
        for (int i = 0; i < 4; i++)
            psum[i] <= 32'sd0;
    end else if (mac_en) begin
        for (int i = 0; i < 4; i++) begin
            if (p_batch_idx == i[1:0])
                psum[i] <= mac_result;
        end
    end
end

assign post_psum = psum[post_p_batch_idx];
```

这里的逻辑连接非常明确：

1. `p_batch_idx` 驱动 **一个 4:1 MUX**，获得 `selected_psum`。
2. `selected_psum + product_ext` 只在 RTL 中形成 **一个共享的 `mac_result`**。
3. `p_batch_idx` 同时译码成四组寄存器的写使能，只更新被选中的一组。
4. `post_p_batch_idx` 独立选择 Postprocess 读取的 PSUM。
5. 优先级保持 **Reset > PSUM Clear > MAC**；INT32 累加仍为补码截位行为。

### 2.4 为什么没有采用 Lazy Clear？

曾考虑把 PSUM 数据寄存器的清零改成 Valid Bit：对每个 PE 的四组 PSUM 分别维护有效标志。新 Tile 开始仅清空 Valid，第一次 MAC 将旧 PSUM 当零处理。

其代价是额外增加：

\[
64\times4=256\ \text{bit Valid}
\]

还需要为累加读口和 Postprocess 读口提供“无效时读零”的选择逻辑。其节省的是数据寄存器的复位/清零电路，**并不减少 8192-bit PSUM 本体**。在本轮设计中保留原有 Reset/Clear 实现，没有将 Lazy Clear 合入 V8。

### 2.5 PE 综合结果与结论

PE Array：`739,942.125 → 739,387.911`，减少 **554.214**，约 **0.075%**。这表明将原写法显式整理为共享累加器，并没有产生可观的面积节省；V7 原表达式本身已相当适合综合。V8 保留写法清晰的单加法器数据通路。

---

## 3. Requant：从 65-bit 绝对值舍入改为 Guard/Sticky 补码舍入

### 3.1 Requant 要解决什么问题？

PE 的 INT8 乘积累加到 INT32 PSUM，但下一层神经网络通常仍希望消费 INT8。缩放不能直接取 PSUM 的低八位，因为需要应用量化倍率，并正确处理舍入与饱和。

本设计的计算关系为：

\[
z=PSUM+Bias
\]

\[
m=z\times M
\]

\[
q=\operatorname{RoundAway}\left(\frac{m}{2^s}\right)
\]

\[
y=\operatorname{Clamp}(q,-128,127)
\]

其中：

- `PSUM` 与 `Bias` 均为 **signed 32-bit**；先符号扩展再相加，得到 **signed 33-bit** `sum_wide`。
- `M=requant_mul` 为 **signed 32-bit**；`33 × 32` 得到 **signed 65-bit** `product_wide`。
- `s=requant_shift` 为 **6-bit**，范围为 0～63；相当于按 `2^s` 缩放。
- `RoundAway` 是**就近取整，恰好半整数时远离零**，例如 `1.5→2`、`−1.5→−2`。
- 最终将结果限制在 INT8 的 `[-128,127]` 范围。

例：`PSUM=1000`、`Bias=0`、`M=3`、`s=5`：

\[
1000\times3/32=93.75\quad\Rightarrow\quad q=94\quad\Rightarrow\quad y=94
\]

### 3.2 V7 原舍入算法：为什么负数要取绝对值？

设 `m` 为 65-bit 乘积，`s>0`。正数舍入到最近整数可写为：

\[
q_+=\left\lfloor\frac{m+2^{s-1}}{2^s}\right\rfloor
\]

因为先加上“半个除数” `2^(s−1)`，再右移，就能实现正数四舍五入。例如 `6/4=1.5`：

\[
(6+2)\mathbin{\texttt{>>>}}2=2
\]

但负数直接加正偏置会出错：

\[
(-6+2)\mathbin{\texttt{>>>}}2=-1
\]

而 `−6/4=−1.5` 按“半整数远离零”必须得到 `−2`。因此 V7 对负数先取绝对值、按照正数规则舍入，再恢复负号：

\[
q_-= -\left\lfloor\frac{|m|+2^{s-1}}{2^s}\right\rfloor
\]

对应 RTL 的关键操作：

```systemverilog
round_offset = 65'sd1 <<< (requant_shift - 6'd1);

if (product_wide >= 0) begin
    scaled_value = (product_wide + round_offset)
                   >>> requant_shift;
end else begin
    abs_product = -product_wide;
    rounded_magnitude = abs_product + round_offset;
    scaled_value = -($signed(rounded_magnitude) >>> requant_shift);
end
```

对于八个 OC Lane，这条路径各复制一份。它包含宽位取负、宽位加法、位移、符号恢复及输出饱和逻辑。

### 3.3 从整数带余除法开始推导新算法

不要先记 Guard/Sticky 公式。我们先将任意整数 `m` 写成：

\[
\boxed{m=k\cdot2^s+r},\qquad 0\le r<2^s
\]

其中：

\[
k=\left\lfloor\frac{m}{2^s}\right\rfloor
\]

`k` 正是 **有符号算术右移** `m >>> s` 的结果，`r` 是右移时丢弃的低 `s` 位表示的余数。这个带余除法对负数也成立。

于是：

\[
\frac{m}{2^s}=k+\frac{r}{2^s}
\]

现在我们只需要问：**向负无穷取整的结果 `k`，是否要再加一？**

#### 正数：余数达到一半就加一

例如 `m=6, s=2`：

\[
6=1\times4+2\quad\Rightarrow\quad6/4=1+2/4=1.5
\]

四舍五入得到 `2`，即 `k+1`。因此正数进位条件为：

\[
\boxed{r\ge2^{s-1}}
\]

#### 负数：余数必须严格超过一半才加一

例如 `m=−6, s=2`：

\[
-6=(-2)\times4+2\quad\Rightarrow\quad-6/4=-2+2/4=-1.5
\]

**算术右移先得到的是 `−2`，不是 `−1`。** 恰好 `−1.5` 时远离零，正确答案本来就是 `−2`，所以不能加一。

再看 `m=−5`：

\[
-5=(-2)\times4+3\quad\Rightarrow\quad-5/4=-2+3/4=-1.25
\]

这个数应该舍入为 `−1`，因此要对 `k=−2` 加一。

所以负数进位条件为：

\[
\boxed{r>2^{s-1}}
\]

正负数条件只差一个等号：

| `m` 的符号 | 在 `k=m>>>s` 基础上加一的条件 |
|---|---|
| `m ≥ 0` | `r ≥ 2^(s−1)` |
| `m < 0` | `r > 2^(s−1)` |

**根本原因：算术右移对负数向负无穷取整；而半整数舍入要求远离零。**

### 3.4 为什么 Guard 能判断“达到一半”？

设 `s=4`，右移四位。余数 `r` 就是被丢弃的低四位：

```text
位权：      8    4    2    1
           ┌────┬────┬────┬────┐
r 的二进制 │ G  │ b2 │ b1 │ b0 │
           └────┴────┴────┴────┘
                被丢弃的四个位
```

半个除数是 `2^(4−1)=8=1000₂`。

- 如果最高位 `G=0`，余数小于 8。
- 如果最高位 `G=1`，余数至少为 8。

因此直接定义：

\[
\boxed{guard=m[s-1]}
\]

就有：

\[
\boxed{r\ge2^{s-1}\iff guard=1}
\]

Guard 是被丢弃部分的**最高位**，而不是被保留部分的最低位。

### 3.5 为什么还需要 Sticky？

负数需要判断**严格大于一半**，因此必须区分：

```text
1000₂ = 8  ：恰好一半
1001₂ = 9  ：超过一半
1010₂ = 10 ：超过一半
1111₂ = 15 ：超过一半
```

观察到：Guard 为 1 时，**其他被丢弃位只要有任意一个 1，余数就严格大于一半**。

因此定义 Sticky：

\[
\boxed{sticky=m[s-2]\lor m[s-3]\lor\cdots\lor m[0]}
\]

这样：

\[
\boxed{r>2^{s-1}\iff guard\land sticky}
\]

当 `s=1` 时，Guard 下面没有其他丢弃位，所以 Sticky 定义为零。

### 3.6 正负两套进位条件怎么变成同一个门电路？

定义符号位：

\[
sign=\begin{cases}0,&m\ge0\\1,&m<0\end{cases}
\]

前面已经得到：

\[
increment=\begin{cases}guard,&sign=0\\guard\land sticky,&sign=1\end{cases}
\]

先写成布尔选择表达式：

\[
increment=(\neg sign\land guard)\lor(sign\land guard\land sticky)
\]

提取 `guard`：

\[
=guard\land[\neg sign\lor(sign\land sticky)]
\]

利用布尔恒等式 `A ∨ (¬A ∧ B) = A ∨ B`，得到：

\[
\boxed{increment=guard\land(\neg sign\lor sticky)}
\]

在 RTL 中就是：

```systemverilog
round_inc = guard_bit && (!product_wide[64] || sticky_bit);
```

它表示的正是：

- **正数：** Guard=1 就进位，包括恰好一半。
- **负数：** Guard=1 且 Sticky=1 才进位，恰好一半不进位。

举例：

| `m` | `s` | `m>>>s` | Guard | Sticky | 加一？ | 舍入结果 |
|---:|---:|---:|---:|---:|---:|---:|
| +5 | 2 | +1 | 0 | 1 | 0 | +1 |
| +6 | 2 | +1 | 1 | 0 | 1 | +2 |
| −5 | 2 | −2 | 1 | 1 | 1 | −1 |
| −6 | 2 | −2 | 1 | 0 | 0 | −2 |

于是最终舍入结果为：

\[
\boxed{q=(m\mathbin{\texttt{>>>}}s)+increment}
\]

`s=0` 时没有丢弃位，不需要舍入，规定 `increment=0`，直接令 `q=m`。

### 3.7 V8 RTL 如何提取 Guard 和 Sticky？

核心代码：

```systemverilog
shifted_base   = product_wide >>> requant_shift;
guard_bit      = 1'b0;
sticky_bit     = 1'b0;
discarded_mask = 65'd0;

if (requant_shift != 0) begin
    guard_bit = product_wide[requant_shift - 6'd1];
    discarded_mask = (65'd1 <<< (requant_shift - 6'd1)) - 65'd1;
    sticky_bit = |(product_wide & discarded_mask);
end

round_inc = guard_bit && (!product_wide[64] || sticky_bit);
```

例如 `shift=4`，则 `guard=product_wide[3]`，`discarded_mask=...0000111₂`，掩码仅保留 `product_wide[2:0]`。对这些位做 OR，就是 Sticky。

动态 Shift 下，掩码位置跟随 `requant_shift` 变化；这不是数学上的额外舍入，而是把 `r>半个除数` 转换成组合门级判断。

### 3.8 为什么 V8 可以把最后的进位限制在 8 bit？

V7 在 65-bit 范围内计算完整的舍入结果，再与 `127`、`−128` 比较。V8 的实现改为**先判断右移后的整数基值 `k` 是否已经处于饱和区，再在合法区对低八位加 `increment`**：

```systemverilog
if (shifted_base >= 65'sd127)
    requant_one = 8'sd127;
else if (shifted_base < -65'sd128)
    requant_one = -8'sd128;
else
    requant_one = $signed(shifted_base[7:0])
                + $signed({7'b0, round_inc});
```

为什么可以先饱和？注意 `increment` 只有 0 或 1。

- 当 `k≥127`：最终 `k+increment≥127`，饱和输出恒为 `127`。
- 当 `k<−128`：因为 `k` 是整数，所以 `k≤−129`，即使加 1 也至多 `−128`；饱和输出恒为 `−128`。
- 当 `−128≤k≤126`：`k+increment` 一定处于 `−128～127`，只需对低八位执行一次小加法。

因此 65-bit 的全幅舍入后加法不必保留到最终 INT8 数据输出；**结果位宽减小，正负两套宽位舍入算术也被统一**。

### 3.9 新旧硬件数据通路对比

```text
V7：
33×32 有符号乘法 → 65-bit Product
  → 正负分支
  → 负数取绝对值 / 65-bit 舍入偏置相加
  → 算术右移
  → 负数恢复符号
  → 65-bit 饱和比较 → INT8

V8：
33×32 有符号乘法 → 65-bit Product
  ├─ 算术右移 → shifted_base ────────────┐
  └─ 符号 + Guard + Sticky → round_inc ─┤
                                       ↓
                        饱和条件判断 + 8-bit 修正 → INT8
```

注意：**65-bit 乘法精度、八路并行、INT8 饱和边界和模块状态机均保留**。本次优化的是乘法之后的舍入数据通路，而非降低乘法精度或通道数。

### 3.10 Requant 综合收益

`u_requant_unit`：

\[
356345.6822-278107.4421=\boxed{78238.2401}
\]

相对 V7 降幅约 **21.96%**。该模块主要是组合逻辑，压缩宽位舍入算术后，综合面积明显下降。

---

## 4. V7 → V8 RTL 修改清单

| RTL 文件 | 实际修改 |
|---|---|
| `npu/compute/pe.sv` | 显式 `selected_psum` + `mac_result`，固定索引译码写回，仍使用原有四组 PSUM 的 Reset/Clear |
| `npu/postprocess/requant_unit.sv` | 删除负数绝对值/宽位偏置/恢复符号方案；实现 Guard/Sticky、算术右移、饱和前判断与 8-bit 结果修正 |
| `npu/control/npu_addr_gen.sv` | 使用 V7 原版，无功能性 RTL 优化 |
| 其他 NPU RTL | 沿用 V7 |

## 5. 本轮综合归纳

1. **PE：** 用显式共享数据通路表达每周期一套 MAC，结构更清晰；面积仅减少约 554，说明改写算术表达式不等于增加共享收益。
2. **Requant：** 从带余除法和补码右移的性质推导出 `increment = guard & (~sign | sticky)`，将负数舍入转换为低位判断，最终减少约 78,238 Library Area。
3. **顶层：** 面积从 `1,680,890.007` 降至 `1,601,605.897`，**一轮再降低 4.72%**；DC 100 MHz Setup WNS/TNS 仍为零。

**本轮核心经验：** 面积优化不在于减少 RTL 行数，而在于识别综合出的宽位运算结构，并利用精确数学等价关系改变硬件数据通路。
