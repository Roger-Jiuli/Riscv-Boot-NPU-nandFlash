# Postprocess（PP）架构说明与 Requant 数学定义

## 1. 本模块负责什么

卷积计算完成后，PE Array 中保存的是每个输出空间位置、每个输出通道的 INT32 累加值（PSUM）。它们还不是最终写回 DSRAM 的 INT8 输出。

`requant_unit` 将一个 P_TILE 中的 PSUM 逐个取出，加入对应 OC 的 Bias，按软件配置的定点缩放参数做 Requant，舍入并饱和到 INT8，然后将 8 个 OC 字节打包成一个 64-bit OBUF entry。

每个周期处理：

- 一个空间位置 P；
- 8 个输出通道 lane（OC0..OC7）；
- 8 路同时执行相同的算术流程；
- 最后产生一个 64-bit OBUF 写入。

它不执行 MAC，也不从 DSRAM 读取 PSUM。MAC 已经在 Compute 阶段完成，PSUM 存放在 PE 内部的寄存器中。Bias 已由 Memory Engine 提前加载到 Bias Buffer。

## 2. 为什么 Postprocess 自己扫描 P

P_TILE 是一个空间区域，最大含 32 个位置。Compute 阶段使用 8 个 P lane 并行工作；每个 PE 为对应 P lane 保存 4 个 PSUM batch，因此一个 P_TILE 最多分成 4 组：

| Flattened P index | PE row / lane | PSUM batch |
|---:|---:|---:|
| P0..P7 | 0..7 | 0 |
| P8..P15 | 0..7 | 1 |
| P16..P23 | 0..7 | 2 |
| P24..P31 | 0..7 | 3 |

Postprocess 不需要 Controller 每次告诉它“处理下一个 P”。Controller 只启动一次，`requant_unit` 自己从 P0 扫描到最后一个有效 P。

`p_count = current_p_tile_h * current_p_tile_w` 是这个 P_TILE 实际包含的空间位置数。例如高为 4、宽为 5，则 `p_count = 20`，只处理 P0 到 P19。合法范围为 1 到 32。

## 3. `post_p_idx` 如何定位 PSUM

`post_p_idx` 是把二维 P_TILE 展平成一维之后的索引。它同时用于 OBUF 地址。

- `post_p_batch_idx = post_p_idx >> 3`：整数除以 8，选择 PE 内部的哪一组 PSUM 寄存器。
- `post_p_lane = post_p_idx[2:0]`：取索引低 3 bit，选择 8 个 PE row 中的哪一个。

例如 `post_p_idx = 19`：

- `19 >> 3 = 2`，所以选择 PSUM batch 2；
- `19[2:0] = 3`，所以选择 PE row/lane 3。

PE Array 随后并行输出该 P 的 8 个 OC PSUM：

`post_psum[0] = PE[row 3][OC0].psum[2]`，一直到 `post_psum[7] = PE[row 3][OC7].psum[2]`。

因此，`post_psum[0:7]` 不是 8 个不同 P，而是**同一个 P 的 8 个输出通道**。

## 4. Bias 如何对应 OC

Bias Buffer 保存当前 OC_TILE 的 8 个 INT32 Bias。Bias 按输出通道排列，而不是按空间位置排列。

在处理任意 P 时，Bias 都是相同的当前 OC_TILE Bias：

- `post_psum[oc]` 对应当前 P、该 OC lane 的卷积累加结果；
- `bias_data[oc]` 对应同一个 OC lane 的偏置；
- `oc_valid_mask[oc]` 指明这个 lane 是否映射到真实的全局输出通道。

最后一个 OC_TILE 可能不足 8 个通道。例如 Cout=13 时，第二个 OC_TILE 只包含 OC8..OC12，lane5..lane7 无效。这些无效 lane 在 Requant 输出中明确置零。

## 5. 数学公式逐步解释

图中的定义为：

\[
x = PSUM + Bias
\]

\[
m = x \times REQUANT\_MUL
\]

\[
q = Round\left(\frac{m}{2^{REQUANT\_SHIFT}}\right)
\]

\[
output = saturate(q,-128,127)
\]

### 5.1 第一步：Bias Add

`PSUM` 是卷积对输入通道、卷积核位置等所有贡献进行累加后的值。`Bias` 是训练模型为该输出通道提供的偏置。

两者相加：

`x = PSUM + Bias`

例如 PSUM=100，Bias=5，则 x=105。

PSUM 和 Bias 都是 signed INT32。为了不让加法在 32 bit 内发生回绕，RTL 将二者先符号扩展到 33 bit，再相加。

### 5.2 第二步：乘以 Requant Multiplier

卷积累加值通常比 INT8 大得多。模型量化时需要把它缩放回目标输出范围。

`m = x * REQUANT_MUL`

`REQUANT_MUL` 是软件写入的 signed INT32 参数。它是定点缩放比例的整数部分，不是浮点数。

例如 `REQUANT_MUL=3`，则 m=3x。

乘法结果保留在宽位宽中，不能先截成 INT32，否则大数会提前回绕，导致最终 INT8 错误。

### 5.3 第三步：除以 2 的幂并舍入

`REQUANT_SHIFT` 指定右移位数，也就是除以 `2^REQUANT_SHIFT`。

例如 shift=2：

`m / 2^2 = m / 4`

如果 x=105、mul=3、shift=2：

- m = 105 × 3 = 315；
- 315 / 4 = 78.75；
- 最近整数为 79；
- q = 79。

RTL 不使用浮点运算，而使用整数加法和移位实现相同的定点规则。

本设计采用 **round-to-nearest，正好在半整数时远离零**：

| 精确值 | 舍入结果 |
|---:|---:|
| +6.25 | +6 |
| +6.50 | +7 |
| +6.75 | +7 |
| -6.25 | -6 |
| -6.50 | -7 |
| -6.75 | -7 |

对于正数，先加 `2^(shift-1)` 再算术右移。对于负数，先取绝对值、加相同偏移量、右移，最后恢复负号。这样正负数的舍入行为对称。

当 shift=0 时，不需要除法，也不需要舍入偏移，q=m。

### 5.4 第四步：饱和到 INT8

signed INT8 只能表示 -128 到 +127。

如果 q 大于 127，输出 127；如果 q 小于 -128，输出 -128；否则直接输出 q。

这叫 saturation（饱和），不是截断或回绕。

例如：

- q=200 → output=127；
- q=-150 → output=-128；
- q=79 → output=79。

当前架构没有定义 OUTPUT_ZERO_POINT，所以这里不额外加输出零点，使用对称量化，zero point 为 0。

## 6. 为什么要用 `requant_one()` function

每个 OC lane 都执行完全相同的数学流程，但使用各自的 PSUM 和 Bias。

`requant_one(psum, bias, mul, shift)` 将一条 lane 的 Bias Add、乘法、舍入、移位和饱和封装在一起。主循环只需要：

- 如果 lane 有效，调用 `requant_one()`；
- 如果 lane 无效，直接写 `8'sd0`。

function 中的临时变量是每次调用独立的自动局部变量，不会被 8 路循环共享。这让代码结构更容易阅读，也避免共享临时变量带来的歧义。

## 7. OBUF 写入布局

每个有效 P 产生一个 64-bit entry：

| OBUF 字节 | 内容 |
|---|---|
| byte 0 | OC0 INT8 |
| byte 1 | OC1 INT8 |
| byte 2 | OC2 INT8 |
| byte 3 | OC3 INT8 |
| byte 4 | OC4 INT8 |
| byte 5 | OC5 INT8 |
| byte 6 | OC6 INT8 |
| byte 7 | OC7 INT8 |

因此 `obuf_wdata[31:0]` 是 OC0..OC3，`obuf_wdata[63:32]` 是 OC4..OC7。

`obuf_waddr = post_p_idx`。P0 写地址 0，P1 写地址 1，以此类推。P_TILE 最大 32 个位置，所以 OBUF 每个 bank 有 32 个 entry 足够保存一个 P_TILE。

即使最后一个 OC_TILE 不满 8 lane，OBUF entry 仍然固定 64 bit；无效 OC byte 写零。之后 Output Store 使用 `wstrb` 防止这些无效 byte 被真正写入 DSRAM。

## 8. `postprocess_done` 为什么必须和最后一次 OBUF 写同拍

`postprocess_done` 不能仅仅表示“计数器已经到最后一个 P”。它必须表示最后一个 P 的数据正在被提交到 OBUF。

最后一个 P 的那个周期应同时满足：

- `state_q == PP_RUN`
- `obuf_we == 1`
- `obuf_waddr == p_count - 1`
- `obuf_wdata` 是最后一个 P 的 8 个量化结果
- `postprocess_done == 1`

在该周期结束的时钟沿，OBUF 接收最后一条 64-bit entry，Controller 观察到 done 并离开 `MAIN_POSTPROCESS`。这样 Controller 才能安全地将这个 OBUF bank 标记为 READY，交给 Store Worker。

## 9. Start 握手为什么不会正常重复启动

Controller 的 `postprocess_start` 是：

`postprocess_start = (main_state_q == MAIN_POSTPROCESS)`

这是一个 held-level 请求，不是单拍 pulse。

正常情况下：

1. Controller 进入 `MAIN_POSTPROCESS`，start 拉高。
2. Requant Unit 在 `PP_IDLE` 接受请求并进入 `PP_RUN`。
3. `PP_RUN` 期间即使 start 仍然为高，也不会重新接受请求，因为只有 `PP_IDLE` 才检查 start。
4. 最后一个 P 的写入周期，`postprocess_done` 拉高。
5. 在该周期结束的时钟沿，Requant Unit 返回 `PP_IDLE`，Controller 同时离开 `MAIN_POSTPROCESS`。
6. 时钟沿之后 start 随 Controller 状态变低，因此下一周期不会因同一个请求重新启动。

这个结论依赖 Controller 的状态转换时序；不应为了“看起来更安全”就擅自把 start 改成 pulse。

## 10. Freeze 与实现约束

- P_TILE 最大 32 个空间位置。
- 每周期处理一个 P 和 8 个 OC。
- PSUM 在 PE Array 中保存；Postprocess 只读，不清除 PSUM。
- Bias Buffer 在当前 OC_TILE 的 Postprocess 期间提供 8 路并行 Bias。
- invalid OC 输出 0。
- OBUF 为 Ping/Pong，每个 bank 32 × 64 bit。
- OBUF 写地址为当前 flattened P index。
- 最后一笔 OBUF 写与 `postprocess_done` 同拍。
- `postprocess_start` 保持 held-level 协议。
- 合法 P_TILE 必须满足 `1 <= p_count <= 32`。
- 当前公式没有输出 zero point，使用 zero point=0 的对称量化。

## 11. 示例：从 PSUM 到 INT8

给定：

- PSUM = 100
- Bias = 5
- REQUANT_MUL = 3
- REQUANT_SHIFT = 2

计算：

1. `x = 100 + 5 = 105`
2. `m = 105 × 3 = 315`
3. `m / 2^2 = 315 / 4 = 78.75`
4. Round → `q = 79`
5. 79 位于 [-128,127] 内，因此 output = 79。

软件 Golden 和 RTL 对相同输入应得到相同 INT8 结果。
