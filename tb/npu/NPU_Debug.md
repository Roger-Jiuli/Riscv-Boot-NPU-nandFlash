# NPU Debug 复盘手册｜从 RGB FIFO 死锁到验证平台纠错

> **阅读方式**：先读「30 秒回忆」→「问题 01 完整故事」→「其他 Debug 案例」。两年后不需要记得每个信号名，也能重新建立现场。
>
> **工程背景**：SystemVerilog NPU，8×8 INT8 PE Array，IBUF/WBUF/OBUF、Requant、AXI-like DSRAM 读写接口；ModelSim TB，V1～V8 分层测试和端到端卷积。本文基于当时的 `rtl.zip`、V8.27/28 TB 工程、专项 Patch 与审查记录整理。
>
> **代码边界**：问题 01 是 **RTL 数据路径/状态机 Bug**；其余大部分是 **TB/Checker/编译配置/验证覆盖 Bug**。不要把 TB 错误说成 RTL 错误，也不要把“修改建议”说成“已跑通的补丁”。

---

## 30 秒回忆：这段项目最值得讲的是什么

> **面试速答**：我给 INT8 NPU 写了从基础单元到 E2E 卷积的多层验证。原来的短 RGB Case 能通过，但加入 VGG16 Conv1_1 的 224×224×3 RGB888 场景后，长时间没有完成进度。我没有直接降低负载，而是沿着 NPU 的 Input Read FSM 检查 R Beat、逐字节过滤、RGB FIFO 和 IBUF 写入。发现 RGB Burst 的有效字节边界在收数阶段可能跟随写入 Pixel 进度发生变化，造成误收/漏收，FIFO 行末留 1～2 Byte；FIFO 每次只能弹 3 Byte，而 FSM 只允许 FIFO 为 0 时换行，因此进入无法前进的等待。修正原则是在 AR 握手锁存该 Burst 的有效字节窗口，后续按固定窗口对每个 R Beat 的 4 个 Byte 逐一筛选；保持逐字节过滤不变，同时用可诊断断言和定向用例覆盖尾数、对齐、背压和最后一个 Pixel 的落盘。
>
> 另外我修过 TB 监控在 `negedge` 修改 WREADY 后读取实时信号导致的 **AW/R/W 握手采样竞争**，避免把仿真调度问题误判为 Store 硬件错误；也修正了会造成 false-pass 的弱断言、Ping/Pong 观测点和随机压力覆盖统计。

### 一张总览表

| 编号 | 问题 | 类别 | 最重要的一句话 |
|---|---|---|---|
| 01 | RGB888 输入 FIFO 行末残留，Read FSM 卡住 | **RTL Bug** | 接收字节窗口必须绑定 AR Burst，而非跟随正在写入的 Pixel 变化 |
| 02 | V7.46 Store WDATA/WLAST 错位、127/128 Beat | **TB 采样 Bug** | 总线握手以接收方采样的 `posedge` 为准，不能用后续 `negedge` 的实时 READY 重建历史 |
| 03 | Store AW/R/W 统计和内容核对不一致 | **TB 观测 Bug** | AW/R/W 都应使用同一时钟边沿的握手快照 |
| 04 | V3.25 / V3.27 Ping/Pong 断言测错信号 | **TB 语义 Bug** | OC lane/bank 不是 Ping/Pong set；检查必须直接观测实际 Set |
| 05 | V3.38 只用 Store 次数证明 Bank 使用/重叠 | **TB 覆盖 Bug** | `store_starts > 1` 不能证明跨 Bank，也不能证明并发 |
| 06 | V4.40 仅靠四级最大运行次数/Token 数 | **Checker 强度不足** | 吞吐、顺序、无 Bubble、数据对齐是四个不同命题 |
| 07 | V4.26–35 / V6.24–28 驱动或数据同质化 | **TB 盲区** | `force` 可做单元测试，但不能冒充自动 Sequencer；全相同 PSUM 看不出选错 Lane |
| 08 | V5.12–15 / V8 Stall 统计弱检查 | **TB 断言 Bug** | `>=` 过宽、只见到一次 Stall，不足以证明精确次数或压力档位 |
| 09 | V8.11–13 长回归被固定 Watchdog 中断 | **TB 基础设施 Bug** | 全局 Watchdog 应覆盖全部重复运行，而不只是单次任务预算 |
| 10 | V8.27/28 8 MiB TB 容量宏未默认开启 | **构建配置 Bug** | `compile.do` 的条件分支不等于已经设置环境变量 |
| 11 | V8.27/28 长任务无可见进度 / Golden 过重 | **可观测性与性能** | 打印实际完成 Tile；Golden 计算避免每拍重复算同一 Beat |

---

# 问题 01｜RGB888：最后 1～2 Byte 排不掉，`RD_INPUT_RGB_DATA` 永远结束不了

## 1.1 出现场景：为什么会查到这里

V8.27 是参考 **VGG16 Conv1_1** 的完整卷积压力测试：`224×224` 输出、`Cin=3`、`Cout=64`、`K=3×3`、`stride=1`、`pad=1`、`P_TILE=4×8`，输入为 RGB888。它不是只测几个 Pixel 的小程序，而是连续多 Tile、多行和多次实际 DSRAM Burst 的 E2E 任务。

当时的直观现象：运行很久没有第一条 Store Tile 进度。最初容易怀疑 ModelSim 慢、8 MiB DSRAM 初始化、RGB 输入填充循环或逐 Beat Golden 过重。但分析 RTL 后发现更本质的可能卡点：**输入 Read FSM 根本未能完成当前 RGB 行**。

**记忆锚点**：别被“224×224 很大”“仿真很慢”带偏；先确定仿真是不是还在做有效事务。单纯看电脑运行时间没有信息量。

## 1.2 先画出真实数据流

```text
DSRAM：32-bit RDATA / RVALID / RREADY / RLAST
                  │ 每个 R Beat 4 Byte
                  ▼
        按 AR 对齐偏移筛选有效 Byte
                  │ rgb_byte_use[0:3]
                  ▼
        RGB Byte FIFO / Reservoir
                  │ 每凑够 3 Byte 才能 pop
                  ▼
        {R,G,B} Pixel → 64-bit logical entry
                  │
                  ▼
     IBUF 物理端口分两次写 32-bit
                  │
                  ▼
         当前 Row 完成 → 下一 Row
```

为什么需要 FIFO？RGB888 是 **3 Byte/Pixel**，而 DSRAM R 通道 **4 Byte/Beat**。Pixel 可以跨 Beat：例如一个 Beat 剩下 1 Byte，下一个 Beat 再补 2 Byte 才凑齐一个 Pixel。所以不能把 Beat 边界当作 Pixel 边界。

### 三种“完成”必须分清

| 完成层次 | 对应事件 | 不能误当成 |
|---|---|---|
| DSRAM 数据传输结束 | 接受到 `RVALID && RREADY && RLAST`，置位 `rgb_seen_last_q` | 全部 Pixel 已写入 IBUF |
| 有效字节收齐 | `rgb_payload_accepted_q` 达到预期的 `rgb_payload_bytes` | FIFO 已经排空 |
| RGB→IBUF 流水排空 | FIFO=0，且 `rgb_entry_pending_q=0` | 只凭 `RLAST` 就退出 |

## 1.3 关键 RTL：五重结束条件

文件：`rtl/npu/memory/npu_mem_engine.sv`，`RD_INPUT_RGB_DATA` 分支。

```systemverilog
if (rgb_seen_last_q
    && (rgb_payload_accepted_q >= rgb_payload_bytes)
    && (rgb_fifo_count_q == 0)
    && !rgb_entry_pending_q
    && !rgb_pop_pixel) begin
    if (valid_col_end < input_union_w[15:0])
        rd_state_d = RD_INPUT_PAD_RIGHT;
    else
        rd_state_d = RD_INPUT_NEXT_ROW;
end
```

逐项理解：

1. `rgb_seen_last_q`：最后一个 R Beat **已经握手接受**。
2. `rgb_payload_accepted_q >= rgb_payload_bytes`：已经统计到足够的有效 RGB Byte；这里的 accepted 指 **接收到 FIFO 处理路径**，不是写入 IBUF。
3. `rgb_fifo_count_q == 0`：没有半截 Pixel 留在字节 FIFO。
4. `!rgb_entry_pending_q`：FIFO 虽空，但最后一个 Pixel 可能仍处于两拍 IBUF 写入的 Pending 状态，必须等它写完。
5. `!rgb_pop_pixel`：没有正在弹出新 Pixel；在当前实现里它与 FIFO=0 基本构成额外防御条件。

**这个完成判定的设计目的本身是对的**：读完、字节收齐、流水排空后才能换行。Bug 是产生/维护这些状态的字节边界不稳定，最终使完成条件永远不可能同时成立。

## 1.4 卡死的数学原因：3 Byte 一次消费，尾数不是 0

RTL 的弹出条件：

```systemverilog
if (rd_state_q == RD_INPUT_RGB_DATA
    && !rgb_entry_pending_q
    && rgb_fifo_count_q >= 3) begin
    rgb_pop_pixel     = 1'b1;
    rgb_fifo_next     = rgb_fifo_q >> 24;
    rgb_fifo_count_next = rgb_fifo_count_q - 3;
end
```

因此，**最后一个 R Beat 以后**：

- 假设 FIFO 最终留下 `count=1` 或 `count=2`；
- `count >= 3` 永远为假，因此无法再 pop；
- `RLAST` 已接收，不再有后续 R Beat 补字节；
- FSM 的条件却要求 `count == 0`；
- FSM 卡在 `RD_INPUT_RGB_DATA`，不能到 `RD_INPUT_PAD_RIGHT` / `RD_INPUT_NEXT_ROW`。

```text
RLAST = 1
FIFO_COUNT = 2
PENDING = 0
POP_PIXEL = 0

FIFO_COUNT >= 3 ? NO  → 无法消费
FIFO_COUNT == 0 ? NO  → 无法换行
后续 R Beat ? NO       → 无法补字节
⇒ 永久等待
```

这也解释了为什么**不能**简单把 `rgb_fifo_count_q == 0` 改为 `rgb_fifo_count_q < 3`：这会让 FSM 丢弃未处理的 Byte，隐去边界问题，并可能污染后续输入数据。

## 1.5 根因：Burst 的边界使用了会随 Pixel 进度变化的组合地址

AR 请求应以当前行的第一个有效输入 Pixel 为基准。RTL 计算：

```systemverilog
input_union_col = valid_col_start;

else if ((rd_state_q == RD_INPUT_RGB_DATA)
         && rgb_entry_pending_q) begin
    input_union_col = valid_col_start + rgb_entry_pixel_q;
end

rgb_logical_addr   = input_rgb_addr;
rgb_aligned_addr   = {rgb_logical_addr[31:2], 2'b00};
rgb_head_skip      = rgb_logical_addr[1:0];
rgb_payload_bytes  = $unsigned(valid_col_count) * 3;
```

`rgb_head_skip` 代表**Burst 的起始非对齐偏移**，应该由**发出 AR 时那个行起点地址**决定。但是，RGB 数据阶段用 `rgb_entry_pixel_q` 改写 `input_union_col`，于是基于地址生成器得到的 `rgb_head_skip` 可能随处理进度变化。

RDATA 逐字节筛选却直接使用**实时组合**的 `rgb_head_skip`：

```systemverilog
for (rgb_i = 0; rgb_i < 4; rgb_i = rgb_i + 1) begin
    rgb_abs_index = rgb_raw_byte_index_q + rgb_i;
    rgb_byte_use[rgb_i] =
        (rgb_abs_index >= $unsigned(rgb_head_skip))
        && (rgb_abs_index <
            ($unsigned(rgb_head_skip) + rgb_payload_bytes));
end
```

注意两个完全不同的“变化”：

- **必须变化的**：`rgb_raw_byte_index_q` 每接收一个 R Beat 加 4；循环里的 `rgb_i=0..3`；`rgb_byte_use[rgb_i]` 每 Byte 重新判断。
- **不该变化的**：**同一个已发出的 AR Burst** 的首字节偏移 `rgb_head_skip`，以及其有效 Payload 长度。

**关键点：锁存的是“本次 Burst 的筛选参数”，绝对不是把 `rgb_byte_use` 四个结果锁死成一样。** 这是当时讨论里很容易讲错的地方。

### 用绝对索引重建正确过滤

假设 AR 对齐后，第一个有效 RGB Byte 位于 Byte 1，Payload 长度 6 Byte：

```text
ARADDR: 0x1000（4 Byte 对齐）
首个有效 Byte: 0x1001
head_skip: 1
payload_bytes: 6
有效绝对索引区间: [1, 7)

Beat 0 absolute index: 0 1 2 3
use:                   0 1 1 1
Beat 1 absolute index: 4 5 6 7
use:                   1 1 1 0
有效 Byte 总数 = 6 = 2 × 3
```

如果第二个 Beat 处理时 `head_skip` 漂移，过滤窗口便与原 AR 不一致。Byte 数可能多收或漏收，甚至恰好达到 `>= payload_bytes` 但尾部仍有 1～2 Byte，导致上一节的死锁。

> **有助于讲清先后关系的细节**：第一个 Pending Pixel 的 `rgb_entry_pixel_q` 通常是 0，未必引起偏移变化；要有效覆盖这个问题，关键是让较长 Burst 的后续 R Beat 与 **第二个及之后 Pixel 的 Pending 阶段**相遇。不能武断说“任何两 Pixel Burst 一定复现”。

## 1.6 正确修改：锁存 AR 事务元数据，不改逐字节算法

**修复设计（最小 RTL 修改原则）**：

```systemverilog
logic [1:0]  rgb_head_skip_q;
logic [31:0] rgb_payload_bytes_q;

// 加入已有的时序逻辑/Reset 分支；示意如下。
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        rgb_head_skip_q     <= 2'd0;
        rgb_payload_bytes_q <= 32'd0;
    end else if (rd_state_q == RD_INPUT_CMD
                 && mem_arvalid && mem_arready
                 && run_input_rgb888_en) begin
        // AR 握手时：固定该事务的有效字节窗口。
        rgb_head_skip_q      <= rgb_head_skip;
        rgb_payload_bytes_q  <= rgb_payload_bytes;
    end
end
```

接收 R Beat 时仍然逐 Byte 判断，只改变范围基准：

```systemverilog
for (rgb_i = 0; rgb_i < 4; rgb_i = rgb_i + 1) begin
    rgb_abs_index = rgb_raw_byte_index_q + rgb_i;
    rgb_byte_use[rgb_i] =
        (rgb_abs_index >= $unsigned(rgb_head_skip_q))
        && (rgb_abs_index <
            ($unsigned(rgb_head_skip_q) + rgb_payload_bytes_q));
end
```

完成条件对应使用同一事务的 Payload 长度：

```systemverilog
if (rgb_seen_last_q
    && (rgb_payload_accepted_q == rgb_payload_bytes_q)
    && (rgb_fifo_count_q == 0)
    && !rgb_entry_pending_q
    && !rgb_pop_pixel) begin
    // 原来的 PAD_RIGHT / NEXT_ROW 选择逻辑保持不变
end
```

**为什么建议 `==` 而不是 `>=`？** 对每次 Burst，真正接收的有效 Byte 应与预期数量**完全相等**；多收不应该算完成。`==` 是验收不变量的一部分，但单改 `==` 不会自行修好原来的字节过滤窗口。

**代码落地注意**：此处给的是 RTL 修复思路和关键改法，不是声称已经在交付 ZIP 的 RTL 中打入补丁。新的寄存器应整合进已有复位/事务边界逻辑，且同一 Beat 内 pop/push、FIFO 容量以及 RLAST 的计算关系仍需保持原语义。

### 最推荐的快速诊断断言

在验证 TB 中加入可定位的状态与超时，比等待整个 V8.27 超时更高效：

```systemverilog
// 伪代码：对收到最后 R Beat 后的 draining phase 做有界监控。
// 不在同一拍直接断言 FIFO 必须为 0；要留足两个 IBUF 半写周期。
if (rgb_seen_last_q && rgb_fifo_count_q inside {[1:2]}
    && !rgb_entry_pending_q) begin
    // 一旦最后 R Beat 已结束且没有后续生产者，
    // FIFO 只有 1/2 Byte、也不会再 pop：立即报出诊断。
    $error("RGB FIFO stranded: count=%0d accepted=%0d expected=%0d",
           rgb_fifo_count_q, rgb_payload_accepted_q,
           rgb_payload_bytes_q);
end
```

这段用于说明检查意图；实际写入 Checker 时要保证采样边沿及状态条件与 DUT 的时序一致，避免把 NBA 更新前的瞬态错误当成故障。

## 1.7 为什么之前的 Case 没发现？

**原来不是没有 RGB 测试，而是没有强制交叉命中「长 Burst × Pixel Pending × R Beat 握手」**。

| 之前覆盖的东西 | 为什么不够 |
|---|---|
| V3.18～20：RGB 小型 E2E | 有 RGB 功能路径，但有效行短；RDATA 可能在后续 Pixel Pending 前已经收完 |
| V7.38～41：RGB、Padding、OC Tail、多 Tile 等 | 覆盖了功能维度，不等于覆盖同一个 Burst 内的长时间重叠与所有握手相位 |
| V8.24：RGB/Native 模式切换 | 证明模式切换，不必然保证 RGB 长 Burst 的边界稳定 |
| V8.11～20 随机重复 | 这些用例主要设置 `rgb_v=0`，重复很多次也不会覆盖 RGB FIFO |
| 只比较 `npu_done` 和最终 DSRAM Golden | 如果任务没有结束，最终 Checker 根本执行不到；定位信息太少 |

**不是图像必须大才有 Bug。** 只要一个 Burst 足够长，使 R Beat 在后续 Pixel Pending 时到达，并形成地址偏移变化，就可能触发。V8.27 的价值是**提高了这个时序组合出现的机会**，还把它放到了真实网络工作量下。

### 应补的最小定向回归

1. 有效 RGB Pixel 数：1～12，重点关注能够跨多个 R Beat 的长度。
2. AR 起始地址低 2 位：`0、1、2、3` 全覆盖。
3. RVALID/RREADY 相位：连续 R Beat、间歇 R Beat、Pixel Pending 时握手、最后一个 R Beat 立刻到达。
4. FIFO：Byte Push/Pop、`accepted == 3×pixel_count`、`count` 不超容量、最后必定 0。
5. IBUF：低半写入 `{0,B,G,R}`（按实际 Byte lane 定义核对），高半清零，Pixel 序号和物理写地址正确。
6. 行结束：按 Padding 走 `PAD_RIGHT` 或走 `NEXT_ROW`，不丢、不重复、不跨行串字节。
7. E2E：保留 V8.27 这种真实负载作为最终回归，不拿简化版本替代。

## 1.8 面试时怎么把这个 Bug 讲得专业

**面试官：遇到过最难定位的 RTL Bug？**

> 我遇到过一个 RGB888 Input Loader 的死锁。NPU 从 32-bit 内存总线读取 3 Byte/Pixel 的 RGB 数据，内部需要一个 Byte FIFO 来跨 Word 拼 Pixel。完成状态机要求收到 RLAST、有效字节数达标、FIFO 排空并且 IBUF 两半写结束。问题是 FIFO 只能按 3 Byte 弹出，如果行末多出或少收字节，最后剩 1～2 Byte，就永远无法满足 FIFO 为空的状态迁移条件。
>
> 我沿着 AR 地址、R Beat 字节索引和 Pixel Pending 之间的时序排查，发现同一 Burst 的头部对齐偏移来自一个会随写入 Pixel 坐标改变的组合地址，导致逐字节过滤范围在 Burst 途中漂移。修复方向是在 AR 握手锁存字节窗口，此后每个 R Beat 仍逐 Byte 过滤，但使用这个不变的窗口。为了避免以后回归再漏掉，我增加长 Burst、四种地址对齐、背压相位和行末 FIFO 排空检查。这个问题之前的小规模 RGB Case 容易漏掉，加入完整卷积 Case 后才把时序组合暴露出来。

**面试官继续追问：为什么不把 `count==0` 改成 `count<3`？**

> 那样只是允许残缺 Pixel 被丢弃，状态机能走了，但输入数据错了。我的目标是保证 `accepted_bytes == 3×valid_pixels` 且最终 FIFO 精确清空，不能用跳过尾数掩盖 Producer/Consumer 的协议错误。

**面试官继续追问：锁存 head_skip 后，不就不能每 Byte 不同了吗？**

> 不会。锁存的是本 Burst 的合法字节区间边界；每 Beat 的 `raw_byte_index` 仍加 4，循环 `rgb_i=0..3` 仍逐字节计算 `rgb_byte_use`。动态的是当前位置，静态的是本次请求的边界。

---

# 问题 02｜Store WDATA/WLAST 错位：以为 RTL Store 出错，实则 TB 采样竞争

## 2.1 当时的现象

V7.46 等 Store 压力场景里，出现逐 Beat 检查失败：`WDATA` 对不上、`WLAST` 错位、**预期 128 Beat 却只数到 127 Beat**。这类报错非常容易让人先怀疑 OBUF→Store 的数据通路或最后一拍生成器。

但从修复记录看，问题指向的是 TB **不在真实握手边沿统计总线事务**。

## 2.2 错误时间轴

旧 Checker 的主体在：

```systemverilog
@(negedge clk);
// 同一轮逻辑还可能修改 dsram_wready_enable
if (mem_wvalid && mem_wready) begin
    // 此处推断上一个写 Beat 是否被接收
end
```

DSRAM 接收方在 `posedge clk` 上以 `WVALID && WREADY` 采样；但 TB 到了 `negedge` 才读取**当前组合 WREADY**。如果在这一刻又改变 `dsram_wready_enable`，看到的 READY 可能是新值，也可能受 Delta Cycle 调度影响尚未稳定。

```text
posedge N：DSRAM 真正接收 Beat K
     │
     └─ RTL/DSRAM 内部寄存器更新
negedge N：TB 修改 WREADY / 检查实时 WVALID/WREADY
     │
     └─ 看到的组合值未必代表 posedge N 的接收结果
⇒ Beat 被漏数、重复数，或者后续 expected ordinal 整体错位
```

旧代码还用过 `e2e_store_beat_checked` 一类避免重复计数的标志；在竞争条件下它可能保持为 1，**跳过一次本应检查的 Beat**。

## 2.3 修复原则：在真正握手沿抓取快照

参考 `NPU_Store_AW_R_W_握手同步_完整修复.patch`：

```systemverilog
// 与 DSRAM 接收方同一个 posedge，NBA 之前抓取事实。
@(posedge clk);
e2e_aw_accepted      = mem_awvalid && mem_awready;
e2e_awaddr_accepted  = mem_awaddr;
e2e_awlen_accepted   = mem_awlen;
e2e_r_accepted       = mem_rvalid && mem_rready;
e2e_r_cmd_accepted   = dut.u_npu_mem_engine.rd_cmd_q;
e2e_w_accepted       = mem_wvalid && mem_wready;
e2e_wdata_accepted   = mem_wdata;
e2e_wstrb_accepted   = mem_wstrb;
e2e_wlast_accepted   = mem_wlast;

@(negedge clk);
// 后面的检查消费的是上一 posedge 的快照，
// 而不是重新用 live mem_wready 推断历史。
if (e2e_w_accepted) begin
    // 比对 expected WDATA / WSTRB / WLAST
end
```

**不仅 W 通道，AW 和 R 也应一致处理**：

- AW：实际握手后才确认 Store Context、`AWADDR`、`AWLEN` 和 Row 数。
- R：实际握手后才计入真正接受的 Input Read Beat。
- W：实际握手后才推进 expected beat ordinal，逐拍验证数据、Strobe 和 Last。

不能只修 W 而留下 AW 的同类调度竞争。

## 2.4 如何避免把 TB Bug 误判成 RTL Bug

**交叉证据**：如果 AW 地址/长度和最终 DSRAM 内容与 Golden 一致，但逐 Beat W Checker 显示 127/128 或数据整体错一个 Beat，应优先确认 Checker 的握手采样相位，而不是立即修改 RTL。

临时“在 negedge 后 `#1` 等稳定”的方案能减轻某些采样竞争，但不是统一的历史事务记录方式。**最终应记录 posedge 被接收的事实**。

### 面试 30 秒表达

> 我遇到过 Store 总线逐 Beat Checker 报 WDATA/WLAST 错位，但最终内存内容正确的情况。定位发现 TB 在 negedge 改变 READY 后又用当前组合 READY 统计上一个周期的握手，存在仿真事件调度竞争。我改成 posedge 采样 AW/R/W 的 accepted 信号和 Payload，negedge 仅处理快照。修复的是监控器的时间语义，而不是 RTL Store 数据路径。

---

# 问题 03｜Ping/Pong：检查了一个「名字像 Bank」的信号，实际上不是 Set

## 3.1 V3.25 / V3.27 的错误

旧检查把 `load_wbuf_dst_bank` 当作 WBUF Ping/Pong Bank：

```systemverilog
check1(dut.u_npu_addr_gen.load_wbuf_dst_bank,
       1'b0, "cb2_ping_bank");
```

但是：`load_wbuf_dst_bank` 属于 **OC Lane / 物理 Bank 选择**，并不代表 **Ping/Pong Set**。于是所谓“第二个 C_BLOCK 回到 Ping”的断言，根本没有观察到应该验证的对象。

V3.25 原版还用 `force wbuf_wbank`、`force wbuf_rd_pp` 等手段形成目标状态，绕开自动交替路径。这样只适合验证被 force 后的局部行为，不能证明 Controller 在真实流水中自动轮转。

**正确思路**：选择两个及以上真实 C_BLOCK 的 E2E Job，以独立 C_BLOCK ordinal 推导预期 Set，核对实际 WBUF 写 Set、Compute 读 Set，确认同一 CB 的读写配对和跨 CB 交替。

### 面试表达

> 我审计过一个表面上通过的 Ping/Pong Test，发现它把物理 OC Bank 和双缓冲 Set 混为一谈。后来把检查从“看某个 Bank 信号”改成真实 C_BLOCK 事务的 Set 级追踪，避免 false-pass。

## 3.2 V3.38：事务次数不等于并发/交替

旧断言类似：

```systemverilog
check1(e2e_last_store_starts > 1, 1'b1,
       "multiple_banks_used");
```

**两次 Store 也完全可能都使用同一 Bank**；`Store_Start > 1` 不是“使用多个 Bank”的证据，更不是“前一 Tile Store 和后一 Tile PP 并发”的证据。

更有效的定向场景：

1. 让第一个 Store 发出 WVALID 后，**把 WREADY 拉低**，保持 Store Worker 正忙。
2. 不强制上游 Controller，而是让下一个 Tile 自主进入 `postprocess_start`。
3. 此时检查 `postprocess_obuf_bank != output_store_bank`（两者分属不同 OBUF Bank），并实际观察 PP/Store 重叠。
4. 再恢复 WREADY，验证 Store 完成、内存数据正确。

参考文件：`V3_38_WREADY_等待下一PTILE_PP.patch`。这里的验证目标是**真实活动重叠**，不是预测某个调度过程一定发生。

---

# 问题 04｜流水 Checker：Token 数够了，不代表无 Bubble、无乱序

V4.40 曾以 `c0/c1/c2/c3_max_run > 1` 和各级 Token 总量相等，作为流水能力的验证。但这只能说明“曾经连续运行过”和“数量看起来相当”，不能推出：

- C0 连续发起后，C1/C2/C3 是否按流水延迟连续响应；
- 是否混入 Bubble；
- 是否存在 Token 丢失后又重复一笔导致总数相等；
- C1 读出的 IBUF/WBUF 数据是否属于同一个 Token；
- Last Token / C_BLOCK 边界是否与完成信号严格匹配。

**正确验证结构**：给每次有效 C0 Request 分配独立 Token 序号，沿 C1→C2→C3 跟踪其 valid、坐标、P/IC/Kernel 信息和对应数据；在确定应连续的窗口内逐拍检查 `valid`，同时检查每级精确计数和顺序。数据期望应来自 TB 的独立公式，而不是读 DUT 自己的“期望地址”。

还踩过 Checker 补丁自身的错误：例如新增局部 `pipe_launch_tokens_*` 却在另一个 Task 中引用，造成 **SystemVerilog 作用域错误**；或者缺少 `begin/end`，使 IBUF Scoreboard 每拍被错误清零；再或者忘记用 `observation_scope_v` 限制新断言，污染其他 Case。见 `NPU_V4-V8_完整Patch_静态审查报告.md`。

**经验**：加强检查不只看“断言变多”，还要看新断言是不是放对作用域、变量寿命是不是正确、是否能检测对应的故障注入。

---

# 问题 05｜数据太整齐，错读 Batch/Lane 也 PASS

V6.24～V6.28 的 Postprocess P Scan 用过一种很容易漏检的方式：把多个 `post_psum[0..7]` 强制成**相同数值**。

```systemverilog
force dut.post_psum[0] = ps;
force dut.post_psum[1] = ps;
// ……其他 Lane 也一样
```

假设正确的目标是从 `PSUM[Lane 5]` 取值，RTL 错读成 `PSUM[Lane 4]`，由于两者相同，最终 Requant 仍然一致。Checker 可能发现 P Index 顺序正常，却无法证明数据选路正确。

**更有效的方法**：为每个 `(P, OC)` 分配可区分的 PSUM 图样，例如用 `3*P + OC` 这种让轴变化能够反映到值上的模式，并同时逐 P 检查 MUX 数据、Quant 输出及 OBUF 写入坐标。设计 Pattern 时还要注意**组合唯一性**：`3*P+OC` 会存在不同 `(P,OC)` 组合碰撞，如果要严格抓跨轴互换，可采用保证测试范围内唯一的编码。

类似问题出现在 V4.26～35：TB 直接 `force c2_p_batch_idx`、`force c2_p_valid_mask` 验 PE 对 Batch/Mask 的响应，这是**合法单元验证**，但不能由此宣称 Compute Sequencer 自动产生正确的 Batch/Mask。上游自动调度应由真实 E2E Token Checker 负责。

### 面试表达

> 我发现某些分层单测虽然有数据比较，但测试图样所有通道都相同，错选 Lane 也会得到正确数值。我把 Pattern 改成能区分 P/OC/Batch/Lane 的编码，再配独立参考模型；同时明确 force 测单元、E2E 测调度的验证边界。

---

# 问题 06｜Store 地址/数据：必须做「事务级完整性」而不只是最后结果

V6.40 有一个定向 Store Tile 场景：Output Shape `4×8`，在 `(OH=2, OW=1)` 位置存储 `2×4` Tile，Output Base `0x9000`。每行 4 Pixel、每 Pixel 8 Byte，因此一行 32 Byte，即 **8 个 32-bit W Beat**；两行共 16 Beat。

正确的行首 AW 地址是：

```text
第 0 行: 0x9088
第 1 行: 0x90C8
```

这类 Case 应分别验：

- AW：每行一条正确 `AWADDR`、`AWLEN`；
- W：每 Beat 的 `WDATA / WSTRB / WLAST`；
- 最终 DSRAM：独立 Golden；
- 行和 Tile 的边界：没有越界、多写、少写；
- 背压：READY=0 时，VALID/Payload 必须稳定，且只在真实握手后计数。

**为什么不能只看最后内存？** 因为错误的 WSTRB、无效重复写、错误 AW 切分，有时可能偶然留下正确结果。反过来，若逐 Beat Checker 采样错，也会出现最后内存正确但 Checker FAIL（问题 02）。两套证据应独立互补。

---

# 问题 07｜弱断言：`>=` 和 `stalls>0` 可能放走错误

## 7.1 V5.12～15：Launch 次数检查过宽

例如某些 Case 想验证 16 次 Compute Launch，却用了与 `idx-10` 相关的宽松 `>=` 关系；这只能证明“至少几次”，不能排除少发、重复发或提前完成。

**正确做法**：由 `P_TILE × OC_BLOCK × IC_BLOCK` 等独立配置算精确次数，检查 `actual == expected`；并检查每次事务的 Token/坐标，避免一次少发加一次重复让计数也正确。

## 7.2 V8.2～5 / V8.10：压力等级不等于发生过一次 Stall

设置 10%/25%/50%/75% 的伪随机背压，不代表有效事务中真的有对应比例。如果验收只是 `stall_count > 0`，只能证明“发生过至少一次 Stall”。

应统计 **eligible cycles、stall cycles、handshakes、最长连续停顿**，并确认 W/R/AW/AR 对应的压力确实作用在有效事务窗口；对单独承诺的 75% severe 情况，不能只引用 PRNG 配置。

---

# 问题 08｜Watchdog：测试运行时间预算没跟重复次数匹配

V8.11、V8.12、V8.13 分别重复 `100 / 500 / 1000` 次。单次 Run 的任务超时可以允许约 200,000 Cycle，但如果全局 Watchdog 仍然只给固定 100,000 Cycle，那么重复任务会被 TB 的固定总超时**提前杀死**。

当时采用的修正方向（`V8_11-13_仅修全局Watchdog.patch`）：

```systemverilog
watchdog_cycles = TB_DEFAULT_TIMEOUT;
if (watchdog_reps != 0)
    watchdog_cycles = 64'd201000 * watchdog_reps
                    + TB_DEFAULT_TIMEOUT;
```

这属于**测试平台时间预算错误**，不是 NPU 超时错误。重要原则：

- 单次任务超时用于定位单次死锁；
- 全局 Watchdog 用于控制整个 Regression 资源上限；
- 两者不能互相替代；
- 对重复长任务应增加明确进度，不要只有最后 PASS/FAIL。

---

# 问题 09｜V8.27 / V8.28：8 MiB DSRAM 与编译宏门槛

大型 E2E 的数据地址布局（TB）：

```text
Input:  0x0000_1000
Weight: 0x0008_0000
Bias:   0x0010_0000
Output: 0x0012_0000
```

原有 TB DSRAM 默认 `MEM_WORDS=65536`，对应 `65536×4=256 KiB`；大图输出需要更大的空间，因此 TB 提供宏 `TB_LARGE_E2E_MEM`，将模型实例化为 `MEM_WORDS=2097152`（8 MiB）。

但旧 `compile.do` 只做了：

```tcl
set tb_large_defs [list]
if {[info exists ::env(TB_LARGE_E2E_MEM)]
    && $::env(TB_LARGE_E2E_MEM) eq "1"} {
    lappend tb_large_defs "+define+TB_LARGE_E2E_MEM"
}
```

**这段并不会设置环境变量**。所以运行时触发：

```text
[TB][V8.27] Recompile with +define+TB_LARGE_E2E_MEM for 8 MiB DSRAM
```

这不是 RTL 的计算错误，是 TB 编译时容量条件未满足。后续将 TB 编译命令改为**始终**添加：

```tcl
vlog -sv +define+TB_LARGE_E2E_MEM ...
```

优点：`do compile.do` 即可，V8.27/28 不再靠手动环境变量。代价：所有 Case 都编译 8 MiB TB 模型，增加内存/初始化资源。**TB 容量切换不是 RTL 片上 SRAM 扩容，更不是 ASIC SRAM Macro 映射。**

---

# 问题 10｜跑十分钟没进度：怎么区分初始化慢、TB 过重和 RTL 卡死

V8.27 的输入 RGB 填充循环：

```systemverilog
for (y = 0; y < ih_v; y++)
    for (x = 0; x < iw_v; x++)
        for (ic = 0; ic < 3; ic++) begin
            iv = tb_input_pattern(y, x, ic, seed_v);
            tb_mem_write_byte(
                e2e_input_base_v + ((y*iw_v+x)*3) + ic, iv);
        end
```

它执行 `224×224×3 = 150528` 次字节写。因为没有 `@(posedge clk)` 或 `#delay`，CPU 花时间做这些写操作时 **仿真 `$time` 可能不变化**。同时，TB 的 Golden 如果在每个 `WVALID` 周期都按 `Cin×KH×KW` 重算卷积，遇到 WREADY 长期背压会反复计算相同 Beat，主机开销也会很大。

不过**不能**把“没日志”当成“正在填存储器”。正确定位顺序：

```text
START 日志
   ↓ tb_mem_clear()
PLAN 日志
   ↓ Input / Weight / Bias 初始化
INIT_DONE 日志（建议增加）
   ↓ MMIO 启动 NPU
AR/R/IBUF/Compute/PP/Store 事务推进
   ↓ 每完成若干真实 Store Tile
store_tiles=N/TOTAL 日志
```

**诊断规则**：

- 无 START：尚未进入这段 E2E Runner；
- 有 START 无 PLAN：关注中间 Clear/统计逻辑；
- 有 PLAN 无 INIT_DONE：关注初始化循环；
- 有 INIT_DONE 无 Store Tile：关注 DUT FSM、R/W 握手、FIFO Pending、Compute/PP/Store 等实际进展；
- 有 Tile 但很慢：考虑 TB Golden 重复计算、握手 stall 和实际任务量。

**进度日志要用实际完成事件**：例如实际 Store Worker Done 的 Tile 数，而不是把仿真周期除以一个估计周期数冒充完成率。V8.27 的输出 Tile 数：`(224/4)×(224/8)×(64/8)=12544`；V8.28：`(56/4)×(56/8)×(256/8)=3136`。V8.28 因 `Cin=128`，Compute Launch 会多于 Store Tile 数。

---

# 工程方法总结｜从这轮 Debug 学到了什么

## 定位顺序：先找「第一处不再推进的流水边界」

```text
现象：任务没完成 / Checker FAIL
        │
        ▼
1. 分清 TB 配置错误、仿真慢、DUT 真正停滞
        │
        ▼
2. 查 DUT 当前 FSM + 上/下游 VALID/READY
        │
        ▼
3. 在同一握手边沿捕获事实，不用另一个边沿推断过去
        │
        ▼
4. 对齐事务边界：AR 的地址与 R 的过滤；AW 与 W Beat
        │
        ▼
5. 检查库存守恒：Push Bytes - Pop Bytes = FIFO Count
        │
        ▼
6. 检查精确边界：预期 Byte、Pixel、Beat、Tile 数
        │
        ▼
7. 最小修复 + 定向回归 + 原 E2E Golden
```

### 必须会讲的 5 条原则

1. **协议状态与消费者状态不是一回事。** `RLAST` 仅证明 Bus 传输结束，不证明输入已写进 IBUF。
2. **事务配置一旦发出，就要与接收过程保持一致。** AR 起点/有效范围不要在 RDATA 消费期间重新从动态坐标计算。
3. **用实际握手采样事务。** `VALID && READY` 必须在接收方采样的边沿统计；不能用另一个边沿的组合信号重构历史。
4. **Checker 必须独立、可区分且精确。** 不拿 DUT 的计算结果作为期望，不用相同数据掩盖路由错误，不用 `>0` 冒充覆盖。
5. **大 Case 的意义不只是更多 MAC。** 它带来更多 Burst、更多重叠相位和更长状态机活动时间，更容易揭示小 Case 未覆盖的协议时序组合。

---

# 面试题速查卡

| 追问 | 关键词回答 |
|---|---|
| 为什么 RGB888 比 Native INT8 更容易出现拼接问题？ | 3 Byte/Pixel 对 4 Byte/Beat；跨 Word；必须 FIFO 和逐字节对齐 |
| RGB FIFO 剩 2 Byte 为什么会死锁？ | Pop 门槛 3；Last 已到，无后续 Push；完成要求 Count=0 |
| 为什么不把完成条件改为 `<3`？ | 会丢残缺 Byte、掩盖数据错位；要修源头 |
| AR 发出后应该锁住什么？ | Burst 头部偏移和 Payload 有效 Byte 长度；不锁定每 Byte 的 Use 结果 |
| 为什么小 RGB Case PASS 了还漏？ | Burst 太短，没覆盖 Pending 与后续 R Beat 的重叠相位；随机还可能根本没走 RGB |
| WLAST 错位一定是 RTL 吗？ | 不一定；先核对 TB 是否在真实 posedge 采样握手，和最终 DSRAM Golden 是否一致 |
| Count 相等能证明流水正确吗？ | 不能；少一笔+重复一笔、错序、Bubble 都可能漏；要序号/时序/数据三维检查 |
| Force 测试是否无效？ | 不是；合法的单元隔离手段，但不能宣称被绕开的 Controller 自动调度也得到验证 |
| Ping/Pong 的 Bank 和 Set 有何区别？ | Bank 可表示 OC lane/物理路由；Set 是双缓冲 Ping/Pong；观察点必须对语义 |
| ASIC 综合前最大教训是什么？ | 先修功能/验证盲区；综合还要单独看 RAM Macro 映射、可变除法、关键路径 |

---

## 附录｜本次复盘的代码/补丁索引

| 文件 | 用途 |
|---|---|
| `rtl/npu/memory/npu_mem_engine.sv` | RGB Read FSM、Head Skip、FIFO、Pixel Pending、IBUF 写入；**RTL 问题核心** |
| `npu/common/tb_e2e_utils.svh` | E2E 初始化、握手监控、Store Golden、运行进度 |
| `npu/tests/v8_test_tasks.svh` | V8.27/28 配置入口、RGB/Native 大卷积 |
| `NPU_Store_AW_R_W_握手同步_完整修复.patch` | AW/R/W 在真实握手边沿采样的 TB 修复 |
| `V3_38_WREADY_等待下一PTILE_PP.patch` | 用 WREADY 定向构造真实 PP/Store 并发场景 |
| `V8_11-13_仅修全局Watchdog.patch` | 长重复任务 Watchdog 扩容 |
| `NPU_V1-V8_验证有效性审查报告.md` | V3/V4/V6/V8 验证盲区和 weak checks 的审计依据 |
| `NPU_V4-V8_完整Patch_静态审查报告.md` | Checker 补丁中的作用域、`begin/end`、Scope 问题 |

### 两年后重看时，先记住三句话

> **Bug 1：RGB 的有效字节窗口应该跟着 AR 走，不应该跟着正在写入的 Pixel 走。**
>
> **Bug 2：真正发生过的握手，要在真正的握手边沿记录。**
>
> **Bug 3：测试 PASS 只能证明它实际观察过的东西，不能证明名字里写的全部目标。**
