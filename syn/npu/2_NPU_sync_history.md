# NPU 时序优化工作笔记

**六次综合 · 五轮优化 · 100 MHz · SMIC 130 nm · Design Compiler**

这是从第一次综合开始，按实际修改顺序留下的设计记录。每次只回答五个问题：**电路在做什么、为什么在这一段超时、这次改了什么、怎样检查功能不变、综合结果怎么样**。

## 综合结果速览

| 综合 | 主要变动 | 最差路径 | WNS | 逻辑级数 | Cell Area |
|---|---|---|---:|---:|---:|
| V1 | 初始 RTL | Tile Width → C0 IBUF 地址 | -46.64 ns | 572 | 6,998,340 |
| V2 | C0 坐标数学化简 | Tile Width → C0 IBUF 地址 | -5.14 ns | 108 | 6,142,939 |
| V3 | Buffer 数据阵列抽象 | Kernel Width → Weight 读地址 | -4.43 ns | 140 | 1,992,905 |
| V4 | Batch Base、KH/KW 递推 | Kernel Width → Weight 读地址 | -4.75 ns | 133 | 1,992,326 |
| V5 | C0 两级流水、PP Width、Weight Block Base | Tile Width → Input Load Bank Count | -0.59 ns | 82 | 2,001,275.58 |
| V6 | Input Load Geometry、Row/Column 递推 | C0 Metadata → IBUF 读地址 | 0.00 ns | 52 | 1,923,295.35 |

本轮综合目标是 `clk=100 MHz`（10 ns）；Timing、Area 取各版本的 DC 报告。时序指标为综合阶段的 Setup 分析。

---

# 第一次综合｜V1：C0 地址生成严重超时（WNS -46.64 ns）


## 1. 当时拿到的原始数据

| 项目 | 原始报告值 | 读法 |
|---|---:|---|
| `Critical Path Length` | **55.51 ns** | 最差路径数据到达时间 |
| WNS | **-46.64 ns** | 已超过允许到达时间 46.64 ns |
| TNS | **-1,806,738.12 ns** | 所有负 Slack 路径的累计 |
| Violating Paths | **76,595** | 存在非常大范围的时序不满足 |
| Logic Levels | **572** | 一个时钟周期内映射出的极深组合逻辑 |
| Cell Area | **6,998,339.551332** | 当前标准单元映射的面积数字 |
| Critical Path Required | **8.87 ns** | 不是完整 10 ns，setup/uncertainty 等消耗了预算 |

当时最重要的结论不是“跑得慢一点”，而是**这个结构根本不适合维持单周期路径**。我们需要先找组合路径在做什么，而不是随机加 buffer 或放宽时钟。

## 2. 从 Timing Report 逐字确认真实起点与终点

```text
Startpoint: u_npu_controller/current_p_tile_ow_reg[1]
Endpoint:   u_npu_addr_gen/c0_ibuf_raddr_reg[3][3]
Path group: clk
Path type:  max
Arrival:    55.51 ns
Required:    8.87 ns
Slack:     -46.64 ns
```

`current_p_tile_ow_reg[1]` 属于 Controller 保存的当前输出 Tile 宽度相关状态；它影响 `current_p_tile_w`。终点 `c0_ibuf_raddr_reg[3][3]` 是 AddrGen 内部为计算阶段准备的第 3 个物理 IBUF Bank 的某一位读地址寄存器。**这不是外部存储器加载地址，也不是 PE 的乘法累加路径。** 它是 Compute 阶段 C0 将卷积采样坐标翻译成 IBUF 物理读地址的逻辑。

这件事为什么会影响正确的 MAC？因为 C1 按 `c0_ibuf_raddr` 去 IBUF 读数据。如果地址未能在本次采样沿前稳定，100 MHz 目标下就不满足时序要求；即使 RTL 行为仿真算得对，综合后实际门电路也可能无法按该频率运行。

## 3. C0 的原算法究竟在算什么（由 V1→V2 Patch 删除行还原）

### 第一层：把 8 个 P Lane 的编号转成二维输出位置

一个 P_BATCH 同时处理 8 个空间输出位置，变量：

- `req_p_batch_idx`：第几个 P_BATCH；合法范围 0～3；
- `P_PARALLEL=8`：每批 8 个 Lane；
- `lane`：这批里面第几个 Lane，0～7；
- `c_p[lane]`：Lane 对应的 Tile 内线性输出位置；
- `current_p_tile_w`：Tile 实际有效宽度，边缘 Tile 可能截断，并不保证 2 的幂；
- `c_oh[lane]`、`c_ow[lane]`：线性位置在 Tile 中的输出行、列。

原来的代码相当于：

```systemverilog
c_p[lane] = $unsigned(req_p_batch_idx) * P_PARALLEL + lane;
c_oh[lane] = c_p[lane] / $unsigned(current_p_tile_w);
c_ow[lane] = c_p[lane] % $unsigned(current_p_tile_w);
```

数学上：`p = batch*8+lane`，`oh = floor(p/tile_w)`，`ow = p%tile_w`。这个拆分没有问题；问题在于 RTL 的组织方法：**8 个 Lane 分别用运行时 Tile Width 做除法和取模**。Tile Width 不是综合时固定的常数，所以不能一概当成简单移位。

举例：`tile_w=5`，`batch=1`，则 Lane 0～7 对应 `p=8～15`，输出坐标依次 `(1,3),(1,4),(2,0),(2,1),(2,2),(2,3),(2,4),(3,0)`。同一批 Lane 会跨行，不能用 `lane` 直接当输出列。

### 第二层：用卷积 Kernel 和 Stride 找对应输入坐标

- `run_stride_h/w`：卷积滑动步长 `Sh/Sw`；
- `req_kh_idx/req_kw_idx`：当前 Kernel 高/宽下标 `KH/KW`；
- `c_ih/c_iw`：当前采样的 Input Union 坐标。

```systemverilog
c_ih[lane] = c_oh[lane] * run_stride_h + req_kh_idx;
c_iw[lane] = c_ow[lane] * run_stride_w + req_kw_idx;
```

即 `ih=oh*Sh+KH`、`iw=ow*Sw+KW`。这一步将输出像素和卷积核 Tap 映射回输入缓存中的一个采样位置。

### 第三层：决定该 Input 落在八个物理 Bank 的哪一个

原代码：

```systemverilog
c_q_h[lane] = c_ih[lane] / run_stride_h;
c_q_w[lane] = c_iw[lane] / run_stride_w;
c_bank[lane] =
    (c_q_h[lane] * current_p_tile_w + c_q_w[lane]) % P_PARALLEL;
```

`q_h` 和 `q_w` 是按 Stride 折算后的商。映射规则先把 `(q_h,q_w)` 按 Tile Width 展平，再模 8 得到 Bank 号。Bank 不等于地址：Bank 只选中八路物理存储中的一条；还需生成这个 Bank 内的 Row Address。

### 第四层：查 Row-Base Metadata，计算 Bank 内的物理行地址

`meta_rih[c_bank]` 是按物理 Bank 索引的 Meta 行号；`meta_rbase[bank]` 由 Input Buffer 的 `row_base` 表查询得到。每个 Bank 的输入数据在物理行中不是简单按全局列排列，必须结合行基址和行内偏移。

旧式行内偏移的代码（Patch 删除行）：

```systemverilog
c_a[lane] =
    ((c_ih[lane] / run_stride_h) * current_p_tile_w)
    % P_PARALLEL;
c_d[lane] = (c_bank[lane] + P_PARALLEL - c_a[lane])
            % P_PARALLEL;
c_offset[lane] =
    ((c_iw[lane] - c_d[lane] * run_stride_w)
      / (P_PARALLEL * run_stride_w))
      * run_stride_w
    + (c_iw[lane] % run_stride_w);
```

这里 `a` 表示行方向对 Bank 号的贡献，`d` 表示去掉行贡献后的列方向 Bank 偏移；最后的 `offset` 对应 Bank 内纵向排列的完整 8-bank 组数和 Kernel Tap 在 Stride 内的余数。原式的数学含义是合理的，但存在**多次动态除法、动态取模、乘法和前后依赖**。

然后执行：

```text
c_bank_row = meta_rbase[bank] + c_offset
IBUF address = {c_bank_row[4:0], req_ic_idx[2]}
```

最后写入 `c0_ibuf_raddr_reg`，C1 才能够发起同步 SRAM Read。

## 4. 为什么综合会得到 572 级逻辑

RTL 不是按“你写了多少行”决定延迟，而是按数据依赖链决定。V1 上述 C0 逻辑存在多层串联：

```text
current_p_tile_w  (Controller FF)
  → 每 Lane 的 P / Width、P % Width
  → Output 坐标 × Stride + KH/KW
  → 输入坐标 / Stride
  → Bank 展平乘法、%8
  → 行方向 a、列方向 d 的额外商余运算
  → 计算行内 offset
  → 以 bank、ih 选择 row_base Metadata
  → Row Base + Offset
  → SRAM 地址选择
  → c0_ibuf_raddr_reg (AddrGen FF)
```

此外八 Lane 并行输出还需要合并成物理 Bank 顺序；如果 Lane 发生 Bank 冲突，必须按原始代码的固定优先级选择地址。综合器可能映射成额外 MUX/比较/控制逻辑。因此实际关键路径不仅是“一个除法器”，而是**多个地址变换连续依赖、又夹杂动态查询和选择**。

这也是我们当时决定先从 RTL 代数等价式入手的原因。已经无法依靠单元选择或普通 `compile_ultra` 自动解决几十纳秒的巨大违例。

## 5. 本轮决策 / 留给下一轮的任务

- 优先消除八 Lane 重复的动态除法；
- 尝试用欧几里得商余数恒等式把 `ih/Sh`、`iw/Sw` 简化；
- 把 Bank `%8` 用低 3 位逻辑表达；
- 推导 Row Offset 的等价简式；
- 明确不能改变 Ping/Pong、Meta 访问、Bank 冲突优先级和 C0 时序。


---

# 第二次综合｜V2：C0 数学化简，把组合路径从 55.51 ns 缩到 14.05 ns


## 1. 一开始定下的等价边界

Patch 的注释明确列出了本次优化依赖的合法设计约束：

```text
P_PARALLEL = 8
P_TILE_H * P_TILE_W <= 32
current_p_tile_w ∈ [1,32]
req_p_batch_idx ∈ [0,3]
run_stride_h/w 在合法非零范围（最多 8 bit）
req_kh_idx / req_kw_idx 保留原合法 8-bit 范围
```

最容易踩的坑是：**边缘 Tile 的 Width 不一定是 2 的幂**。不能直接把 `/tile_w` 一律换成移位；也不能让优化只对 RGB888 生效，因为这段是通用 Compute 坐标路径。

## 2. 第一个改动：八套 P 除法变成一次共享除法 + Lane 并行比较

### 以前为什么慢

原先：对每个 Lane 独立计算 `oh=floor((batch*8+lane)/tile_w)` 和 `ow=(batch*8+lane)%tile_w`。八 Lane 的输入 Width 虽然相同，仍写了八份运行时商余表达式。即便综合器可能资源共享，也不应依赖它自然得到最合适的跨 Lane 硬件结构。

### 新思路为什么成立

先只计算当前 Batch 的第一个 P：


1. `p_base = batch*8`；

2. `base_row = floor(p_base/tile_w)`；

3. `base_col = p_base%tile_w`。

对于第 i 个 Lane，列位置是 `x_i=base_col+i`。它比 `tile_w` 大多少，就意味着跨了几行：


1. `crossings_i = floor(x_i/tile_w)`；

2. `oh_i=base_row+crossings_i`；

3. `ow_i=x_i-crossings_i*tile_w`。

因为 `base_col<tile_w`，`i<=7`，`crossings_i<=7`。可以预先形成 0～7 倍 Tile Width 的阈值并行比较，不再为八路各自搭一条通用除法路径。

### 改动后的信号与算法

```systemverilog
logic [4:0] p_base_small;
logic [5:0] tile_w_small;
logic [4:0] base_row_small;
logic [5:0] base_col_small;
logic [7:0] width_multiple [0:7];
logic [7:0] lane_col_sum [0:7];
logic [2:0] lane_crossings [0:7];
```

`p_base_small` 是当前 Batch 的起点；`tile_w_small` 是合法 1～32 的 Width；`width_multiple[k]` 是 `k*Width` 阈值；`lane_col_sum[lane]` 是相对 Batch 起点的列推进；`lane_crossings` 是需要跨过几次行边界。

真实 RTL 的核心写法：

```systemverilog
p_base_small   = {req_p_batch_idx[1:0], 3'b000};
tile_w_small   = current_p_tile_w[5:0];
base_row_small = p_base_small / tile_w_small;
base_col_small = p_base_small % tile_w_small;

for (int k = 0; k < 8; k++)
    width_multiple[k] = tile_w_small * k;

for (int lane = 0; lane < 8; lane++) begin
    lane_col_sum[lane] = {2'b00, base_col_small} + lane;
    for (int k = 1; k < 8; k++)
        if (lane_col_sum[lane] >= width_multiple[k])
            lane_crossings[lane] = k;

    c_oh[lane] = base_row_small + lane_crossings[lane];
    c_ow[lane] = lane_col_sum[lane]
               - width_multiple[lane_crossings[lane]];
end
```

其中 `lane_crossings` 是**优先级最大阈值选择**；各 Lane 互相独立，不是 Lane0→Lane1→……→Lane7 的串行加一链。

### 手算一个有跨行的例子

令 `tile_w=5`，`batch=1`，得到 `p_base=8`、`base_row=1`、`base_col=3`。Lane0～7：

| Lane | `x=base_col+lane` | 最大不超过 x 的 `k*5` | `crossings` | `oh` | `ow` |
|---:|---:|---:|---:|---:|---:|
| 0 | 3 | 0 | 0 | 1 | 3 |
| 1 | 4 | 0 | 0 | 1 | 4 |
| 2 | 5 | 5 | 1 | 2 | 0 |
| 3 | 6 | 5 | 1 | 2 | 1 |
| 4 | 7 | 5 | 1 | 2 | 2 |
| 5 | 8 | 5 | 1 | 2 | 3 |
| 6 | 9 | 5 | 1 | 2 | 4 |
| 7 | 10 | 10 | 2 | 3 | 0 |

这 8 个 `(oh,ow)` 与直接分别计算 `p/tile_w,p%tile_w` 一致；且保留边缘 Tile 宽度 5 这样非 2 的幂的情形。

## 3. 第二个改动：把 Input 坐标再次除以 Stride 的运算合并到共享 KH/KW 商余数

原来的每个 Lane 都要执行：


1. `ih=oh*Sh+KH`，随后 `q_h=floor(ih/Sh)`；

2. `iw=ow*Sw+KW`，随后 `q_w=floor(iw/Sw)`。

利用整数商余恒等式，对非零 `S` 和非负整数 `oh,ow,KH,KW`：


1. `floor((oh*Sh+KH)/Sh)=oh+floor(KH/Sh)`；

2. `floor((ow*Sw+KW)/Sw)=ow+floor(KW/Sw)`；

3. `(ow*Sw+KW)%Sw=KW%Sw`。

于是 Kernel Tap 的商/余数只需要**每个请求统一计算一次**，在 8 Lane 之间共享：

```systemverilog
logic [7:0] kh_quot_shared;
logic [7:0] kw_quot_shared;
logic [7:0] kw_rem_shared;

if (run_stride_h != 0)
    kh_quot_shared = req_kh_idx / run_stride_h;
if (run_stride_w != 0) begin
    kw_quot_shared = req_kw_idx / run_stride_w;
    kw_rem_shared  = req_kw_idx % run_stride_w;
end

c_q_h[lane] = c_oh[lane] + kh_quot_shared;
c_q_w[lane] = c_ow[lane] + kw_quot_shared;
```

注意：这是把通用除法**转移到一组共享 Kernel/Stride 商余数**，不是凭空消除 Kernel/Stride 除法，也没有丢失 Stride=3、7、255 等合法情形。

## 4. 第三个改动：Bank 号只需要模 8，低 3 位足够

原式：`bank=(q_h*tile_w+q_w)%8`。因为 Bank 数为 8：


1. 对 8 的模只取低 3 位；

2. 乘积和加法的高位不会改变低三位。

因此用：

```systemverilog
c_bank[lane] = {
    29'd0,
    ((c_q_h[lane][2:0] * current_p_tile_w[2:0])
      + c_q_w[lane][2:0])
} & 32'd7;
```

`c_bank` 仍保持 32 位 Debug 可观察形式，但运算可局限于低位；`lane_to_bank_next` 取低 3 位。这里真正的优化是**算术位宽和模运算的结构化约束**。

## 5. 第四个改动：推导行内 Offset，删除 `a/d` 和二次商余链

这是 V1→V2 中最容易被一句“公式化简”漏掉的重要步骤。原始定义：


1. `q_w=floor(iw/Sw)`，`r_w=iw%Sw`；

2. `a=(q_h*tile_w)%8`；

3. `bank=(a+q_w)%8`；

d) `d=(bank-a)%8=q_w%8`。

令 `q_w=8k+d`，则 `iw=q_w*Sw+r_w`，因而：


1. `iw-d*Sw = 8k*Sw+r_w`；

2. `floor((iw-d*Sw)/(8*Sw))*Sw+r_w = k*Sw+r_w`；

3. `k=floor(q_w/8)`。

所以原来的：

```systemverilog
c_offset[lane] =
    ((c_iw[lane] - c_d[lane]*run_stride_w)
     /(8*run_stride_w))*run_stride_w
    + (c_iw[lane]%run_stride_w);
```

可等价写成：

```systemverilog
c_offset[lane] =
    (c_q_w[lane] >> 3) * run_stride_w
    + kw_rem_shared;
```

`>>3` 是除以 8（对非负整数而言）。这不仅删除了 `c_a/c_d` 两个中间变量，还把**串联的动态除法/乘法/取模**变成“已经得到的商值右移、一个乘法、一个共享余数相加”。

物理意义：每 8 个 Bank 走完一轮，当前 Bank 的本地地址前进一个 Stride 对应的行内间隔；`kw_rem` 表示 Kernel Tap 在 Stride 内的小偏移。

## 6. 保持不变的功能与接口

Patch 中明确保留：

- `meta_rpp=req_ibuf_pp`；
- `meta_rih` 仍按物理 Bank 写入，Bank 冲突时仍由更靠后的 Lane 覆盖；
- `c_ih>=65`、超出 `input_union_h/w`、无效 Width/Stride 的原有保护；
- `meta_rbase + c_offset` 和 `c_bank_row` 的最终地址关系；
- `c0_*` 请求与输出周期数保持不变（本轮**没有**新增流水级）。

**为什么要强调这些？** 这不是单纯算对一个 Bank 号。只要更改冲突优先级、Mask 或 Pipeline 延迟，C1 可能读错 Lane 的数据，E2E Conv 数值就会错。数学等价和周期等价需要分别检查。

## 7. 综合后的结果：大幅改善，但仍没收敛

```text
V2 Startpoint: u_npu_controller/current_p_tile_ow_reg[3]
V2 Endpoint:   u_npu_addr_gen/c0_ibuf_raddr_reg[2][4]
Arrival:       14.05 ns
Required:       8.91 ns
WNS:           -5.14 ns
TNS:           -350509.19 ns
Violating:      76,525 paths
Logic Levels:  108
Area:           6,142,938.567794
```

与 V1 比较：

| 指标 | V1 | V2 | 差异 |
|---|---:|---:|---:|
| WNS | -46.64 | -5.14 | **+41.50 ns** |
| Data Arrival | 55.51 | 14.05 | **-41.46 ns** |
| Logic Levels | 572 | 108 | -464 |
| TNS | -1,806,738.12 | -350,509.19 | 大幅减少，仍严重 |
| Area | 6,998,339.55 | 6,142,938.57 | **约 -12.22%** |

注意：V2 的最坏路径起点和终点依然属于 **Tile Width → C0 IBUF 地址**。这说明我们大幅缩短了组合链，但没有改变“C0 地址生成仍在同一时钟周期里完成”的微架构边界，所以时序瓶颈还没有消失。

## 8. 接下来准备做的事

接下来考虑 Buffer 的数据阵列实现问题：把大容量 IBUF/WBUF/OBUF 数据存储阵列从普通寄存器综合里隔离出来，探索抽象存储边界，避免面积指标被纯 FF/MUX 存储组织主导。但该做法会带来**Blackbox 和真实性验证问题**，需要把“算法优化”和“存储抽象”明确区分。

---

# 第三次综合｜V3：Buffer 数据阵列抽象，最差路径转到 Weight Load


## 1. 当时为什么做这件事

V1/V2 的标准单元面积很大。Input Buffer 是 2×8×64×32 bit，Weight Buffer 是 2×8×256×8 bit，Output Buffer 是 2×32×64 bit。三者的数据阵列如果写成直接 `logic` 数组，在没有有效 Memory Inference/Mapping 的 DC 流程中可能被展开成大量触发器和读写选择器。

本轮尝试把**数据阵列**变成 `npu_mem_1rw_abstract` 的 1RW Memory Boundary，同时保留 Buffer 外围逻辑。目标是将 NPU 运算和控制的标准单元面积与数据存储区分，后续接入真实 SRAM Macro。

## 2. 修改点一：IBUF 为什么不能整个 Buffer 都当黑盒

原始 `input_buffer.sv`：

```systemverilog
logic [31:0] data_mem
    [0:NUM_SETS-1]
    [0:NUM_BANKS-1]
    [0:DATA_DEPTH-1];

always_ff @(posedge clk)
    if (wr_en)
        data_mem[wr_pp][wr_bank][wr_addr] <= wr_data;
```

它表示 Ping/Pong × Bank × Row 的 32-bit 存储阵列；每个 Bank 是一个物理写目标，C1 需要能从多个 Bank 并行同步读取。

V3 修改为给每个 Ping/Pong/Bank 实例化 `npu_mem_1rw_abstract`；外围保留：

- `wr_pp/wr_bank/wr_addr/wr_data` 的 Bank 写使能译码；
- `rd_pp/rd_en/rd_addr[bank]` 的读路由；
- `rd_valid` 与读数据的固定对齐关系；
- **Row Base Metadata `row_base` 及其组合读**。

特别是最后一点：计算阶段 C0 的 Meta 访问依旧是组合查询，不因数据阵列 Blackbox 就自动变快。它也意味着 V3 之后 `input_buffer` 仍可能保留很大的标准单元面积。

## 3. 修改点二：WBUF 和 OBUF 怎么改

**Weight Buffer：**

原始：`weight_mem[pp][oc_bank][row]`，两套 Ping/Pong、每套 8 个 256×8 Bank。某次写入可能选择一组 OC Bank；Compute 一次需要并行读取多路 Bank。

V3 以 16 个 256×8 的 1RW Boundary 替代数据数组，保留按 `wr_bank_we[b]` 逐 Bank 写入的逻辑、`rd_valid` 和 Ping/Pong 读路由。不改变 Weight 的物理排布，也不改变 MAC 的数据接口。

**Output Buffer：**

原始：`bank0[0:31]`、`bank1[0:31]`，每条 64 bit；Postprocess 一次写入完整 64-bit 输出，Memory Engine 按 Ping/Pong 读出。V3 改为两个 32×64 1RW Boundary，同时保留原有：

- OBUF 的地址合法性检查；
- `mem_rvalid`；
- 输出不读时保持；
- 不合法地址的返回值语义；
- 原读响应延迟与复位行为。

## 4. 什么是 `npu_mem_1rw_abstract`，为什么不能把它说成真实 SRAM

抽象模块的意图是表示一个同步单端口存储阵列，每个周期最多读或写；1RW 表示共用一个 Read/Write 访问端口。

本轮修改约定同一个 PP/Bank 不允许同时读写；Ping/Pong 和多个 Bank 允许整体上并行进行互不冲突的操作。原始 RTL 中数组在语法上可能允许同周期读写；抽象 1RW 则通过接口规约把这个能力限制到真实可实现的访问模式。

该抽象没有真实工艺 SRAM 的 `.db/Liberty` 延迟、Macro 尺寸或物理视图，所以不能把 Blackbox 之外的标准单元面积当作完整芯片总面积。

## 5. 用 V3 报告区分“面积大降”和“时序优化成功”

```text
V3 Startpoint: u_npu_controller/run_kernel_w_reg[3]
V3 Endpoint:   mem_araddr[18]
Arrival:       12.43 ns
Required:       8.00 ns
WNS:           -4.43 ns
TNS:           -11,019.27 ns
Violating:      6,882 paths
Logic Levels:  140
Area:           1,992,905.219027
```

这是一个**寄存器到输出端口**的路径：Controller 的 Kernel Width 参数变化后，组合逻辑生成一个外部读请求地址，最后直接出现在 `mem_araddr` 端口；端口的 `set_output_delay` 决定了允许到达时间的预算。

V3 最坏路径不再是 V1/V2 的 `current_p_tile_w → C0 IBUF`，而是 `run_kernel_w → mem_araddr`。这个变化有两个可能共同原因：前一轮 C0 化简已缩短原路径；这轮存储抽象也改变了部分负载/模型。这一轮的 WNS 变化同时受到路径切换和存储抽象的影响，不能只归因于 Memory Blackbox。

### 这条新的 Weight Load 路径到底在做什么

在卷积 NPU 中，一次 Weight Load 不只是 `weight_base+beat`，而是先根据当前输出通道 Block、输入通道 Block、卷积核高宽，算出外部存储中本 Block 的 Weight Burst 起始位置。这个起始地址由 `npu_addr_gen` 产生，再由 `npu_mem_engine` 的 `RD_WEIGHT_CMD` 发给外部 Memory Bus。

Weight 布局（逻辑层面）：

```text
[OC_BLOCK][IC_BLOCK][IC_LANE][KH][KW][OC_LANE]
```

`run_kernel_w` 会影响每个 IC/OC Block 的 Weight 数据跨度，也参与从 Beat Offset 解码 KH/KW 等坐标。因此如果原 RTL 用一组通用公式反复除法/取模来解码位置，再逆向计算外部地址，就可能使 Kernel Width 位在许多组合级之后才到达 `mem_araddr`。

这里要区分：**V3 本轮没有修改 Weight Burst 公式**。这个问题是在 V3 报告中被定位出来，之后直到 V5-C 才正式针对 Burst 起始地址改造。

## 6. 综合日志里的关键问题：3 个 unresolved references

原始 `100m_v3.zip` 中的 `check_design_postcompile.rpt` 含：

```text
Warning: Cannot find the design 'npu_mem_1rw_abstract'
Warning: Unable to resolve reference 'npu_mem_1rw_abstract' in 'input_buffer'.
Warning: Unable to resolve reference 'npu_mem_1rw_abstract' in 'weight_buffer'.
Warning: Unable to resolve reference 'npu_mem_1rw_abstract' in 'output_buffer'.
```

因此，虽然面积报告写着 `Macro Count=0`，不能据此宣称 SRAM 数据阵列被成功计入完整 PPA，更不能把 V2→V3 的面积下降当成真实 Macro 的面积收益。这里的 3 个 unresolved references 是三个参数化存储**设计引用类别**，不表示全 NPU 只有三个物理 Bank。

同时 `100m_v3.zip` 中的 `check_design` 警告和面积统计可以共存：工具能够继续生成标准单元逻辑指标，但对未解析存储边界没有可信的 Macro 面积和真实 IO Timing。

## 7. 对比与下一步

| 指标 | V2 | V3 |
|---|---:|---:|
| WNS | -5.14 | -4.43 |
| TNS | -350,509.19 | -11,019.27 |
| Violating | 76,525 | 6,882 |
| Arrival | 14.05 | 12.43 |
| Logic Levels | 108 | 140 |
| Area | 6,142,938.57 | 1,992,905.22（存储抽象口径） |

最重要的不是庆祝面积降了 67%，而是记录：**此时剩下最差的是 Weight Burst 请求地址生成；且存储抽象本身未完成真实 Macro 映射，不能把它当成时序签核依据。**

---

# 第四次综合｜V4：Batch Base 预计算与 Kernel 商余数递推


## 1. 为什么第三轮没有直接先修 Weight Burst？

V3 最差确实是 `run_kernel_w → mem_araddr`，但之前 C0 的路径并没有从工程中消失，而且还有算术商余路径和跨模块 Meta 查表问题。V4 实际提交选择了 **C0 的 Batch Base Table 预计算**和**Compute Kernel 商余数递推**，把频繁请求中重复计算的部分移出实时地址路径。

这里不是说这一定是当时唯一或最优选择，而是根据 V3→V4 实际 Patch 如实记录了本轮实施的内容；避免事后把“Weight 地址优化”错误写到 V4。

## 2. V4-A：Batch Base Table 预计算——把 8 Lane 公共的除法从 C0 移出

### V3 的旧写法

V2 已经把每个 Lane 的 `/tile_w` 收敛到一个共享 P_BASE 商余数，但它仍在每个 C0 请求的组合路径上：

```systemverilog
p_base_small   = {req_p_batch_idx[1:0], 3'b000};
tile_w_small   = current_p_tile_w[5:0];
base_row_small = p_base_small / tile_w_small;
base_col_small = p_base_small % tile_w_small;
```

虽然只算一次，但每次请求仍会因 `req_p_batch_idx` 和 Tile Width 进入除法器。C0 的后续 Lane 跨行、Bank、Meta、Row Offset 仍要等待这个结果，所以在 C0 Critical Path 中仍是串联瓶颈。

### 新思路

一次 P_TILE 的 Tile Width 和 P_BATCH 范围固定，`p_base=batch*8` 只有 0、8、16、24 四种。因此可以不在 Compute 发请求时做除法，而是在**对应 Ping/Pong 的 Input Load Start** 时，提前计算四组 `(base_row,base_col)`，写入表中。

因为 Input Load 与后续 Compute 之间本身存在数据准备阶段，利用这段时间做预计算，可以把组合计算移出 Compute 的 C0 时钟窗口。

### 真实新增寄存器和状态

```systemverilog
typedef enum logic { BASE_IDLE, BASE_CALC } base_state_t;
base_state_t base_state_q;
logic input_load_start_d;
logic [1:0] base_calc_batch_q;
logic [5:0] base_calc_tile_w_q;
logic base_calc_pp_q;
logic [4:0] base_row_table [0:1][0:3];
logic [5:0] base_col_table [0:1][0:3];
logic base_table_valid [0:1];
```

变量含义：

- `base_state_q`：计算这四组基础坐标的微状态；
- `input_load_start_d`：检测 Input Load Start 脉冲的边沿，避免重复启动；
- `base_calc_batch_q`：当前正在算 batch0～3 中的哪一项；
- `base_calc_tile_w_q`：此次计算采用的 Tile Width 快照；
- `base_calc_pp_q`：写哪套 Ping/Pong 表；
- `base_row_table[pp][batch]`、`base_col_table[pp][batch]`：四个 P_BATCH 的基础行列坐标；
- `base_table_valid[pp]`：这套表算完了没有，Compute 不能使用尚未准备好的数据。

### 实际计算流程

新建 `BASE_IDLE/BASE_CALC`，每次 Input Load Start 在对应 PP 上启动四拍预计算。每拍根据 `p=batch*8`：

```systemverilog
base_calc_p = {base_calc_batch_q, 3'b000};
base_calc_row = base_calc_p / base_calc_tile_w_q;
base_calc_product = base_calc_row * base_calc_tile_w_q;
base_calc_col = base_calc_p - base_calc_product;
```

其中余数不用第二个动态 `%`，而由 `p - quotient*width` 得到。这里依然有一次除法，但它**不再处于每次 C0 Compute 请求的组合路径**。

对于 `tile_w=5`，四个 Batch Base：

| Batch | P Base | Base Row | Base Col |
|---:|---:|---:|---:|
| 0 | 0 | 0 | 0 |
| 1 | 8 | 1 | 3 |
| 2 | 16 | 3 | 1 |
| 3 | 24 | 4 | 4 |

C0 当前请求则改成小表选择：

```systemverilog
base_row_small = base_row_table[req_ibuf_pp][req_p_batch_idx[1:0]];
base_col_small = base_col_table[req_ibuf_pp][req_p_batch_idx[1:0]];
```

`req_ibuf_pp` 必须和对应 Base Table 的所有权一致。若 Compute 读取 Ping，而 Prefetch 正在写 Pong，不能让 Pong 的 Width 更新覆盖 Ping 的表。

### Ready 为什么从常数 1 改成表有效

旧版本：

```systemverilog
assign req_ready = 1'b1;
```

新版本：

```systemverilog
assign req_ready = base_table_valid[req_ibuf_pp];
```

这不是 C0 中间级或下游 C1 的反压链，而是**请求入口是否已经具备正确的 Base Table 上下文**。如果还未准备完成，Sequencer 暂不发/接受第一条有效 Compute Token，避免查到未初始化的表。

## 3. V4-B：Kernel/Stride 商余数递推——把计算从 AddrGen 移给 Sequencer

### V3 的旧做法

每个 Compute 请求在 AddrGen 中共享执行：

```systemverilog
kh_quot_shared = req_kh_idx / run_stride_h;
kw_quot_shared = req_kw_idx / run_stride_w;
kw_rem_shared  = req_kw_idx % run_stride_w;
```

比 V1 的每 Lane 分别除法已经好，但每次请求中仍有动态除法，且结果要喂给所有 Lane 的 Bank 和 Offset 计算，仍可能进入长组合路径。

### 新思路

Compute Sequencer 本来就按 Kernel Tap 顺序遍历 KH/KW。既然 `kw_idx_q` 在相邻 Tap 中按规律加一，就可以维护 Quotient 和 Remainder，而不是每次把 KW 除以 Stride：

```systemverilog
logic [7:0] kh_quot_q;
logic [7:0] kh_rem_q;
logic [7:0] kw_quot_q;
logic [7:0] kw_rem_q;
```

设 `k=q*s+r`，`0<=r<s`。当 `k→k+1`：

- 若 `r+1<s`：只令 `r←r+1`，`q` 不变；
- 若 `r+1=s`：`r←0`，`q←q+1`。

这只需要比较器、加一器和少量寄存器，不再需要每 Token 的通用除法。

Patch 在 Sequencer 和 AddrGen 之间增加三个信号：

```systemverilog
req_kh_quot
req_kw_quot
req_kw_rem
```

AddrGen 的旧代码：

```systemverilog
c_q_h[lane] = c_oh[lane] + kh_quot_shared;
c_q_w[lane] = c_ow[lane] + kw_quot_shared;
c_offset[lane] = (c_q_w[lane] >> 3)*run_stride_w
               + kw_rem_shared;
```

改为：

```systemverilog
c_q_h[lane] = c_oh[lane] + req_kh_quot;
c_q_w[lane] = c_ow[lane] + req_kw_quot;
c_offset[lane] = (c_q_w[lane] >> 3)*run_stride_w
               + req_kw_rem;
```

**特别注意**：新的 `req_kh_quot/req_kw_quot/req_kw_rem` 必须和同一 Compute 请求的 `req_kh_idx/req_kw_idx` 对齐；否则即使各单独表达式正确也会产生错地址。

### 为什么这次改动不增加 C0 输出延迟

商余数在 Sequencer 内部随 KH/KW 计数器推进维护，C0 获取的是当前请求的已知商余数，而不是另加一次 C0 流水。所以 V4 没有像 V5 那样把 C0 由一级改成两级。

## 4. V4 的整体验证边界

V3→V4 Patch 实际修改了：

1. `rtl/npu/control/npu_addr_gen.sv`：加入 Base Table、使用 Sequencer 提供的商余数、`req_ready` 检查；
2. `rtl/npu/compute/compute_sequencer.sv`：新增 KH/KW 商余数递推状态与输出；
3. `rtl/npu/npu_top.sv`：为 Load Start 和 Ping/Pong、商余数信号建立顶层连接。

原 C1～C3、PE、WBUF/IBUF 数据结构没有被这份 Patch 修改。

需要特别核对的运行行为：

- `base_table_valid` 只给匹配的 PP 使用；
- `input_load_start` 边沿是否每次都只启动一轮预计算；
- 前四拍写入 Base Table 时是否会碰到 Compute 读取同 PP；
- `req_ready` 是否正确阻止未准备好的 Token；
- KH/KW 递推在行末、Kernel Wrap、下一 C_BLOCK 的初始值是否归零；
- Stride 非 1 时，Quotient/Remainder 是否与原始动态除法等价。

这些约束决定了回归测试的重点：既要检查算术等价，也要检查请求和数据在时钟沿上的对齐。

## 5. 新一轮综合结果：C0 部分可能更轻，但 Weight Burst 仍是最差

```text
V4 Startpoint: u_npu_controller/run_kernel_w_reg[5]
V4 Endpoint:   mem_araddr[21]
Arrival:       12.75 ns
Required:       8.00 ns
WNS:           -4.75 ns
TNS:           -9,911.20 ns
Violating:      6,969 paths
Logic Levels:  133
Area:           1,992,326.496563
```

与 V3：

| 指标 | V3 | V4 | 变化 |
|---|---:|---:|---:|
| WNS | -4.43 | -4.75 | **-0.32 ns**，略退化 |
| TNS | -11,019.27 | -9,911.20 | **+1,108.07 ns**，整体违例严重度改善 |
| Violating Paths | 6,882 | 6,969 | **+87 条** |
| Logic Levels | 140 | 133 | **-7** |
| Cell Area | 1,992,905.22 | 1,992,326.50 | **-578.72** |

### 为什么 C0 已经修改，WNS 还是略有退化

WNS 是所有路径中最差的一条。V4 优化的重点是 C0 通用商余数和 P Base，不是 V3 已经成为全局最差的 Weight Burst `mem_araddr`。因此 V4 的优化可能改善部分 C0 路径，而最差的 Weight 路径仍未解决，甚至由于重映射、负载变化，WNS 略退化。这不能直接证明 V4-A/B 没有价值；必须分别看对应路径类的 Slack 分布。

### V4 还有一个非常重要的次差路径

历史记录的 C0 Meta 路径：

```text
Startpoint: current_p_tile_ow_reg_1_
Endpoint:   u_npu_addr_gen/c0_ibuf_raddr_reg_4__5_/D
Arrival:    13.19 ns
Required:    8.86 ns
Slack:      -4.33 ns
```

这是 **C0 坐标/Meta/Row Offset → 最终 IBUF 地址** 的问题，而非 Weight Burst。这条次差路径很接近当前全局 WNS，为 V5-A 的 C0 流水化提供了直接动机。

## 6. 当时给下一轮留下的两个不同问题

- **Weight Load：** `run_kernel_w → mem_araddr`，需要看 Weight Burst 起始地址为什么经过通用 Beat 坐标计算；
- **Compute C0：** `Tile Width → C0 IBUF`，需要切开 Meta 查询前后的组合链，并确保 WBUF 地址和 Token 同步移动。

因此下一轮 V5 将多个有明确目标的改变一起实现：C0 两级流水、Ping/Pong Tile Width 上下文、Weight Burst Block Base 直接化；统一综合，而不是每改一点就重新跑 DC。

---

# 第五次综合｜V5：C0 两级流水 + Ping/Pong Width + Weight Block Base


**日志日期**：2026-11-22，V5 原始报告生成于 19:25 左右；三路 RTL 优化在此前统一合并。

## 1. V5-A 先解决什么：C0 的一个周期塞得太满

V4 在 C0 一个时钟阶段中同时做 Lane 坐标、物理 Bank、Meta 查表和最终行地址相加。即使 Base Table 预计算已经成功，后段的组合逻辑仍然很长。

**决定把 C0 分成 C0_0 和 C0_1 两级，但仍保留给 `compute_c1` 的原有接口。**

### 修改前的 V4 地址计算

```systemverilog
// 对每个 lane 算好偏移之后，仍在同一组合级读取 Meta 并得到物理 SRAM 行
c_offset[lane] = (c_q_w[lane] >> 3)
               * $unsigned(run_stride_w)
               + $unsigned(req_kw_rem);

c_bank_row[lane] =
    $unsigned(meta_rbase[c_bank[lane][2:0]])
    + c_offset[lane];

if (c_bank_row[lane] < IBUF_ENTRY_DEPTH) begin
    ibuf_raddr_next[c_bank[lane][2:0]] = {
        c_bank_row[lane][4:0], req_ic_idx[2]
    };
end
```

#### 每个变量的硬件意义

- `c_q_w`：当前输入访问按 Stride 划分后的列商位置；
- `(c_q_w >> 3)`：把列商按 8 Bank 为一组，统计越过了多少组完整 8-bank 位置；
- `req_kw_rem`：当前 Kernel 横向偏移在 Stride 内的余数；
- `c_offset`：当前 Bank Row Base 上需要追加的本地偏移；
- `meta_rbase[bank]`：从 Input Buffer Metadata 动态查询得到的当前行首地址；
- `c_bank_row`：最终 Bank 内逻辑行号；
- `IBUF_ENTRY_DEPTH`：防止地址越过 Bank 的实际有效深度；
- `{row[4:0], req_ic_idx[2]}`：形成 6-bit 物理地址，其中最低位选择相应 Half。

关键问题是 **`meta_rbase` 动态查表在前面一系列 Lane/Bank 算术之后**，MUX/译码/加法与前级坐标计算全部串起来。

### 修改后：C0_0（第一级）干什么

在 `req_valid && req_ready` 的接收边沿，寄存：

```systemverilog
c0_s0_valid <= req_valid && req_ready;
if (req_valid && req_ready) begin
    meta_rpp <= meta_rpp_next;
    for (int b = 0; b < P_PARALLEL; b++) begin
        meta_rih[b]          <= meta_rih_next[b];
        c0_s0_bank[b]        <= c_bank[b][2:0];
        c0_s0_offset[b]      <= c_offset[b];
        c0_s0_addr_valid[b]  <= /*原有越界判断组合*/;
        c0_s0_lane_to_bank[b]<= lane_to_bank_next[b];
    end
    c0_s0_wbuf_raddr <= wbuf_raddr_next;
    c0_s0_ibuf_pp    <= req_ibuf_pp;
    c0_s0_wbuf_pp    <= req_wbuf_pp;
    c0_s0_ic_idx     <= req_ic_idx;
    c0_s0_p_batch_idx <= req_p_batch_idx[1:0];
    c0_s0_p_valid_mask <= req_p_valid_mask;
    c0_s0_ic_valid    <= req_ic_valid;
    c0_s0_oc_valid_mask <= req_oc_valid_mask;
    c0_s0_last <= req_last;
end
```

`c0_s0_*` 不是新的功能要求，只是把原来的一个 Token 的地址预处理结果和控制上下文锁住。特别是 `last`、valid mask、IBUF PP、WBUF PP 和 WBUF 地址必须在同一拍采样。

### 修改后：C0_1（第二级）干什么

寄存的 `meta_rih` 已经稳定，Input Buffer 可以组合输出 `meta_rbase`；此时主要剩：

```systemverilog
c0_s1_bank_row[lane] =
    $unsigned(meta_rbase[c0_s0_bank[lane]])
    + c0_s0_offset[lane];

if (c0_s1_bank_row[lane] < IBUF_ENTRY_DEPTH) begin
    ibuf_raddr_s1_next[c0_s0_bank[lane]] = {
        c0_s1_bank_row[lane][4:0], c0_s0_ic_idx[2]
    };
end
```

然后在下一个上升沿：

```systemverilog
c0_valid       <= c0_s0_valid;
c0_wbuf_raddr  <= c0_s0_wbuf_raddr;
c0_ibuf_pp     <= c0_s0_ibuf_pp;
c0_wbuf_pp     <= c0_s0_wbuf_pp;
c0_last        <= c0_s0_last;
// c0_ibuf_raddr[b] 和其他上下文也同时更新
```

**这里最不能犯的错：只延迟 Input，不延迟 Weight。** 因为 C1 的 `ibuf_rd_en` 与 `wbuf_rd_en` 都来自 `c0_valid`；若 WBUF 地址没有同 Token 延迟，就会拿 R(i+1) 的 Weight 去乘 R(i) 的 Input。

### 周期时间线：同时两个连续 Token

| 时钟边沿之后 | C0_0 寄存 | C0_1 输出寄存 | C1 下一次读请求看到 |
|---|---|---|---|
| T0 | R0 | Bubble | 无有效 Token |
| T1 | R1 | R0 | R0 的 IBUF+WBUF 地址 |
| T2 | R2 | R1 | R1 的 IBUF+WBUF 地址 |
| T3 | Bubble | R2 | R2 的 IBUF+WBUF 地址 |
| T4 | R3 | Bubble | 无有效 Token |
| T5 | Bubble | R3 | R3 的 IBUF+WBUF 地址 |

这只是每级寄存器的 Token 对齐示意；真实 C1 同步读在相应边沿采样，分析必须考虑非阻塞赋值的更新先后。关键不变式是：**C0 对外输出的 IBUF/WBUF 地址、PP、IC、Mask、Last 必须属于同一个已接受的请求**。

### 反压、Bubble、FSM 为什么要专门查

- `req_ready = base_table_valid[req_ibuf_pp]`；这里只管 Base Table 是否准备好，不是完整流水级空闲反馈。
- C0_0/C0_1 没有下游 `ready`，属于固定推进流水；不能把它描述成能随意缓存任意 Backpressure 的 Elastic Pipeline。
- 请求断拍通过 `c0_s0_valid=0` 产生 Bubble，C0_1 一拍后同步产生 Bubble。
- Sequencer 最后一个请求发出后进入 DRAIN，等待 `c3_valid && c3_last` 才完成。增加一拍固定延迟后，完成事件也应自然晚一拍，而不能提前完成。
- 物理 Bank 冲突时，保留原先 Lane0→Lane7 后写覆盖前写的地址选择优先级；不能借流水改写顺序。

## 2. V5-B：为什么要把 Tile Width 和 Base Table 绑定到 Ping/Pong

V4 里 Base Table 是双缓冲：

```text
base_row_table[PP][batch]
base_col_table[PP][batch]
```

而 C0 中 `width_multiple[k]` 和 Bank 映射仍使用实时 `current_p_tile_w`。这使得访问上下文不完全归属于正在 Compute 的 PP Set。

修改：

```systemverilog
logic [5:0] tile_width_pp_q [0:1];

if (input_load_start && !input_load_start_d) begin
    tile_width_pp_q[load_ibuf_pp] <= current_p_tile_w[5:0];
end
```

Compute 时：

```systemverilog
c0_tile_w = tile_width_pp_q[req_ibuf_pp];
for (int k=0; k<8; k++)
    width_multiple[k] = c0_tile_w * k;
```

Bank 计算改用 `c0_tile_w[2:0]`。与 Base Table 读索引一致：`req_ibuf_pp`。

**为什么不能全局把 `current_p_tile_w` 都换掉？** Load 正在创建一个新 PP Set 的内容，它必须使用本次新 Tile 的几何尺寸；Compute 则使用已经对应到旧 PP Set 的几何上下文。两个所有权不同，不能混用。

本轮没有无依据扩展成所有 Tile Height、全部 Controller 参数的寄存；当前 RTL 的改动范围只包括相关 Width。

## 3. V5-C：Weight Burst 为什么可以直接求 Block Base

Weight 的完整线性坐标：

```text
[OC_BLOCK][IC_BLOCK][IC_LANE][KH][KW][OC_LANE]
```

旧通用地址先算三个 Stride：

```systemverilog
weight_oc_block_stride = num_ic_blocks*C_BLOCK*KH*KW;
weight_ic_block_stride = C_BLOCK*KH*KW;
weight_ic_lane_stride = KH*KW;
```

再把 Block、Lane、Kernel 坐标乘起来求通用偏移：

```systemverilog
weight_offset =
    ((oc_block_index*weight_oc_block_stride
       + ic_block_index*weight_ic_block_stride
       + weight_ic_lane*weight_ic_lane_stride
       + weight_kh*run_kernel_w + weight_kw)
       << NPU_OC_PARALLEL_LOG2)
    + weight_oc_lane;
```

这一大串通用计算原来在 Weight Burst AR Address 的组合路径上。

### 我们当时检查了一个决定性时序事实

`npu_mem_engine.sv` 中，在 `RD_IDLE` 接受 `weight_load_start` 的同一边沿：

```systemverilog
rd_cmd_q          <= RD_CMD_WEIGHT;
weight_beat_q     <= 16'd0;
weight_low_word_q <= 32'd0;
```

FSM 同步进入 `RD_WEIGHT_CMD`。在该状态 Memory Engine 才把 `weight_addr` 给 `mem_araddr`。所以此时 `weight_beat_q=0`，解码结果：

```text
weight_ic_lane=0
weight_kh=0
weight_kw=0
weight_oc_lane=0
```

**因此 Burst 起始地址只需要本次 `[OC_BLOCK][IC_BLOCK]` 的头地址；Beat 级解码只在接收 `RD_WEIGHT_DATA` 的数据时用于 WBUF 写入。**

把通用公式在 Beat=0 条件下严格化简：

\[
BlockBase=WeightBase+(OC_B\cdot N_{IC}+IC_B)\cdot KH\cdot KW\cdot64
\]

这里 64 来自 `C_BLOCK=8` 与 `OC_PARALLEL=8` 的乘积；与 RGB888 输入像素格式无关。

新 RTL：

```systemverilog
weight_offset =
    (({32'd0, oc_block_index} * {32'd0, num_ic_blocks}
      + {32'd0, ic_block_index})
     * {56'd0, run_kernel_h}
     * {56'd0, run_kernel_w})
    << (`NPU_C_BLOCK_LOG2 + `NPU_OC_PARALLEL_LOG2);
weight_addr = run_weight_base + weight_offset[31:0];
```

**重要的复盘细节**：本轮最初版本曾错误地限定 `run_input_rgb888_en`（只优化第一层 RGB888），用户质疑其依据。重新对照 Memory Engine 的清零边沿和地址使用条件后确认：Block Base 不依赖 RGB888；于是去掉条件，所有合法层统一用此公式。同时清理死掉的旧 Weight Stride 变量，保留 `load_wbuf_*` 和 `weight_beat_q` Data 阶段的正常逻辑。

### 验证动作

- 对照旧通用表达式和新 Block Base 表达式，已留存的独立公式测试执行 102,436 组，包括多 IC/OC Block、不同 Kernel、地址 32-bit 回绕。
- 重新检查 `weight_load_start` 清零计数器的时序，消除了“进 `RD_WEIGHT_CMD` 前 Beat 未清零”的错误担心。
- 检查只改 Burst Base，不改 Weight Beat 到 WBUF 的 Bank/Row 映射。
- 这组检查用于核对地址公式、Token 对齐和修改范围；对应 RTL 回归以原有 ModelSim/Questa 运行记录为准。

## 4. 第五次综合拿到报告

**实测 V5：**

| 项目 | V4（历史记录） | V5（上传原报告） |
|---|---:|---:|
| WNS | -4.75 ns | **-0.59 ns** |
| TNS | **-9,911.20 ns** | **-196.14 ns** |
| Cell Area | **1,992,326.50** | **2,001,275.58** |
| Logic Levels | 133 | **82** |
| Violating Paths | **6,969** | **792** |

WNS 改善 4.16 ns；在组合优化和流水寄存成本之间取得明显时序收益。面积相对 V4 略增，符合增加寄存器和上下文保存的方向，但具体增量不能单独归因于某一项优化，因为三路同时实施。

### 新瓶颈在做什么

V5 的 Critical Path：

```text
Start: u_npu_controller/current_p_tile_ow_reg[6]
  ↓ current_p_tile_w / Union Width 计算
  ↓ Memory Engine 的有效列范围/Union Column
  ↓ AddrGen 由 row,col 计算 Input Load Bank
  ↓ 选择 ibuf_bank_count_q[bank] 并加一
End: u_npu_mem_engine/ibuf_bank_count_q_reg[3][5]/D
```

- Arrival：9.50 ns；WNS：-0.59 ns；Logic Levels：82。
- 这次最差路径不是 C0 Compute 读，而是 **Input Load 写 IBUF 时，根据几何信息确定物理 Bank，再更新该 Bank 已写 Entry 数**。

### 对照原始 Timing Report 再理解一次

```text
clock period         10.00 ns
clock uncertainty    -1.00 ns
library setup time   -0.09 ns
required time         8.91 ns
arrival time          9.50 ns
slack                -0.59 ns
```

这份报告里 Startpoint 的 `current_p_tile_ow_reg[6]` 是 Controller 当前 P_TILE 输出列相关的寄存器位。该位变化影响 Tile Width，再沿 Union Width 和 Bank 计算链影响 `load_ibuf_dst_bank`。到了 `npu_mem_engine` 侧，Bank 选择进入 `ibuf_bank_count_q[3][5]` 的 D 端更新逻辑。**终点不是 SRAM 数据阵列，也不是 PE；是负责记录 Bank 3 已使用 Entry 数的计数器寄存器。**

别被路径中几百个门级网表临时名字 `Uxxxx/nxxxx` 迷惑，真正要解决的问题是**重复做一整套不必要的动态商/乘法，然后还要在当拍决定哪个 Bank Count 加一**。

**这次最重要的决策**：既然 Compute C0 的长链已经被流水切开，下一轮应优化 Input Load 中的商/余数和 Bank 映射，而不是继续无目的地修改 C0。

---

# 第六次综合｜V6：Input Load 改为行、列增量递推


**日志日期**：2026-11-23，最新 V6 `qor.rpt` 报告时间为 13:33:23。

## 1. 原来 Load 在干什么（第一次读 RTL 最容易混淆的地方）

**Input Load 并不一定是每收到一个 32-bit Beat 就前进一个 Column。**

一个物理 IBUF 的逻辑 Entry 由两个 32-bit Half 构成。外部数据可能来自：

1. `RD_INPUT_PAD_LEFT/RIGHT`：没有有效输入像素，Memory Engine 直接写补零；
2. `RD_INPUT_NATIVE_DATA`：从 Memory 读 Native INT8 数据；
3. `RD_INPUT_RGB_DATA`：RGB888 Byte Reservoir 负责重组实际像素/Entry。

在三种路径里，**只有一个逻辑 Entry 的第二 Half 写完才允许把 Bank Count +1、让逻辑 Column 前进到下一格**。如果每次 `mem_rvalid` 都推进，遇到分段、停顿、RGB 字节重组就会错位。

### 原来的 Bank 公式（V5 RTL 实际代码）

```systemverilog
load_q_h = $unsigned(input_union_row)
         / $unsigned(run_stride_h);
load_q_w = $unsigned(input_union_col)
         / $unsigned(run_stride_w);

load_bank =
    (load_q_h * $unsigned(current_p_tile_w)
     + load_q_w) % P_PARALLEL;

load_ibuf_dst_bank = load_bank[2:0];
```

`load_ibuf_dst_bank` 用来动态选择：

```systemverilog
load_bank_row = load_ibuf_bank_count[load_ibuf_dst_bank];
load_ibuf_dst_addr = {load_bank_row[4:0], load_ibuf_half};
```

这意味着从 Controller 的 `tile_w` 到 Bank Count 的 D 端，中间可能穿过：Union Width → 有效列边界 → Row/Col 商 → 宽位乘法/取模 → 动态 Bank 选择 → Bank Count 加一。

**长路径本质：把一串连续访问坐标，当成每拍全新、彼此无关系的随机坐标去做一般除法和乘法。**

## 2. V6-A：Geometry Snapshot，解决跨模块实时组合依赖

### 原来的问题

Input Union 的 `origin_h/w`、`input_union_w/h`、输入 H/W、Stride 等在一笔 Input Load 内本来是稳定的，但 Memory Engine 的组合判断直接依赖上游实时信号：

```systemverilog
global_input_row_s = input_union_origin_h + input_row_q;
valid_col_end_s   = run_input_w - input_union_origin_w;
```

其中 `input_union_w` 还从 Tile Width 和 Stride 组合计算而来。尽管 Controller 在正常 Load 生命周期不应该乱改几何参数，**综合 STA 仍能看到从 Controller 寄存器出发、穿过这些组合网络进入 Memory Engine 的长路径**。

### 这次具体怎么改

在 `rd_state_q == RD_IDLE && input_load_start` 接受 Load 的边沿保存本次上下文：

```systemverilog
load_union_origin_h_q <= input_union_origin_h;
load_union_origin_w_q <= input_union_origin_w;
load_union_h_q        <= input_union_h;
load_union_w_q        <= input_union_w;
load_input_h_q        <= run_input_h;
load_input_w_q        <= run_input_w;
load_stride_h_q       <= run_stride_h;
load_stride_w_q       <= run_stride_w;
load_tile_w_mod8_q    <= current_p_tile_w[2:0];
```

然后 Load FSM 内的有效行列范围、Union Width、地址相关判断改读保存的 `_q`，而不是实时 Controller 信号。

### 为什么这不是无意义的“再打一拍”

进入 `RD_INPUT_ROW_PREP` 的那个边沿，几何快照和状态一起更新。在随后状态做真正输入处理时，这些寄存器已经稳定；**没有单独增加 Load FSM 的一个状态**。

注意这只是把**运行中 Load 的参数依赖**隔离出来，Snapshot D 端自身仍有组合计算路径。这条路径是否变成新关键路径要看综合，不能靠设计图主观认定。

## 3. V6-B：Row Bank Base 预计算/递推，为什么一行只算一次

原公式：

\[
Bank(row,col)=\left(\lfloor row/S_h\rfloor\cdot tile_w+\lfloor col/S_w\rfloor\right)\bmod8
\]

把它拆成：

\[
RowBase(row)=\left(\lfloor row/S_h\rfloor\cdot tile_w\right)\bmod8
\]
\[
ColQ(col)=\lfloor col/S_w\rfloor\bmod8
\]

同一行内 RowBase 是常量。所以不应该每个 Entry 重算 `row / stride_h * tile_w`。

### 新寄存器各自是什么

```systemverilog
logic [7:0] row_stride_rem_q;
logic [2:0] row_bank_base_q;
```

- `row_stride_rem_q`：当前 Union Row 已走过的 Stride H 余数（0…stride_h−1）；
- `row_bank_base_q`：当前 Row 对 8 个 Bank 的循环起始偏移（只需 3 bit）；
- `load_tile_w_mod8_q`：本 Load 的 Tile Width 低 3 位；
- `load_stride_h_q`：本 Load 的 Stride H 快照。

### 具体状态更新（源文件实际逻辑）

```systemverilog
if (rd_state_q == RD_INPUT_NEXT_ROW) begin
    input_row_q <= input_row_q + 16'd1;

    if (load_stride_h_q != 0) begin
        if (row_stride_rem_q == (load_stride_h_q - 8'd1)) begin
            row_stride_rem_q <= 8'd0;
            row_bank_base_q <= row_bank_base_q + load_tile_w_mod8_q;
        end else begin
            row_stride_rem_q <= row_stride_rem_q + 8'd1;
        end
    end else begin
        row_stride_rem_q <= 8'd0;
        row_bank_base_q <= 3'd0;
    end
end
```

### 手算例子：`tile_w=5, stride_h=2`

| Union Row | `floor(row/2)` | `RowBase = floor(row/2)*5 % 8` | 硬件发生什么 |
|---:|---:|---:|---|
| 0 | 0 | 0 | Load Start 初始化 |
| 1 | 0 | 0 | 余数 0→1，Base 不变 |
| 2 | 1 | 5 | 余数 1→0，Base +5 |
| 3 | 1 | 5 | 余数 0→1，Base 不变 |
| 4 | 2 | 2 | 余数 1→0，Base 5+5=10，低 3 位变 2 |
| 5 | 2 | 2 | Base 不变 |
| 6 | 3 | 7 | 再 +5，低 3 位为 7 |

**数学没改变，计算时机改变了**：原来一行的每个 Entry 都重复乘除；现在只在行结束的 `RD_INPUT_NEXT_ROW` 更新计数器，并把下一行 Base 放进寄存器。

## 4. V6-C：Column Quotient 递推，重点是对准 Half Commit

原来：

\[
ColQ=\lfloor input\_union\_col/S_w\rfloor\bmod8
\]

现在维护：

```systemverilog
logic [7:0] col_stride_rem_q;
logic [2:0] col_q_mod8_q;
```

每进入 `RD_INPUT_ROW_PREP`，列状态归零。每完成一个逻辑 64-bit Entry，余数加一；满 `S_w` 后余数清零、`col_q_mod8_q` 加一。

```systemverilog
if (rd_state_q == RD_INPUT_ROW_PREP) begin
    col_stride_rem_q <= 8'd0;
    col_q_mod8_q <= 3'd0;
end else if (load_entry_commit) begin
    if (load_stride_w_q != 0) begin
        if (col_stride_rem_q == (load_stride_w_q - 8'd1)) begin
            col_stride_rem_q <= 8'd0;
            col_q_mod8_q <= col_q_mod8_q + 3'd1;
        end else begin
            col_stride_rem_q <= col_stride_rem_q + 8'd1;
        end
    end else begin
        col_stride_rem_q <= 8'd0;
        col_q_mod8_q <= 3'd0;
    end
end
```

### `load_entry_commit` 是什么，为什么不能按每 Beat 加一

它只负责告诉商余数计数器“完成了一个逻辑 Entry”，不是让我们重构整个 Bank Count。源 RTL 在不同状态下确定：

```systemverilog
// Padding，第二个 Half 完成
((rd_state_q == RD_INPUT_PAD_LEFT) ||
 (rd_state_q == RD_INPUT_PAD_RIGHT)) && pad_half_q

// Native：第 2 个 32-bit Beat 已完成握手
(rd_state_q == RD_INPUT_NATIVE_DATA) &&
 mem_rvalid && mem_rready && native_beat_q[0]

// RGB888：Reservoir 的一个 Entry 已经写到第 2 个 Half
(rd_state_q == RD_INPUT_RGB_DATA) &&
 rgb_entry_pending_q && rgb_entry_half_q
```

为什么这些事件重要：

- Padding：需要写两个 32-bit Half 才算写完一格；
- Native：两个被接受的 Beat 组成一格，Memory `RVALID` 但 `RREADY=0` 时不能推进；
- RGB888：实际有效像素来自字节重组，不应直接按外部 Beat 计列；
- 发生 Stall：保留当前 Row/Column/Bank，下一次继续同一逻辑 Entry。

### 手算例子：`stride_w=2`

| Union Column | 商 `floor(col/2)` | 商低 3 位 | 余数 | 两 Half 完成后的下一列 |
|---:|---:|---:|---:|---|
| 0 | 0 | 0 | 0 | 余数 → 1 |
| 1 | 0 | 0 | 1 | 余数回零、商 → 1 |
| 2 | 1 | 1 | 0 | 余数 → 1 |
| 3 | 1 | 1 | 1 | 余数回零、商 → 2 |
| 4 | 2 | 2 | 0 | 余数 → 1 |

## 5. V6-D：最终只用 3-bit 加法选择 Bank

有了 RowBase 和 ColQ：

\[
Bank=(RowBase+ColQ)\bmod8
\]

因为 Bank 数只有 8，丢弃高位就是取模：

```systemverilog
// Memory Engine 输出 3-bit 状态
load_row_bank_base[2:0]
load_col_q_mod8[2:0]

// AddrGen 生成物理 Bank
load_ibuf_dst_bank = load_row_bank_base + load_col_q_mod8;
```

**这步为什么有效**：在原始组合链中，`/ stride_h`、`/ stride_w`、`* tile_w`、`% 8` 进入一个请求的地址计算；现在 C0/Load 的这个位置只剩 3-bit 加法，复杂计算被前移为周期递推。

### 物理地址和 Bank Count 没有被动过

原来的：

```systemverilog
load_bank_row = load_ibuf_bank_count[load_ibuf_dst_bank];
load_ibuf_dst_addr = {load_bank_row[4:0], load_ibuf_half};
```

依然保留。Memory Engine 里对 `ibuf_bank_count_q` 的三种模式更新语句也没有改，以避免改变旧的半字/状态控制语义。

`npu_top.sv` 只增加两条跨模块连接：

```systemverilog
load_row_bank_base
load_col_q_mod8
```

### RTL 修改范围

| 文件 | 修改内容 |
|---|---|
| `npu/memory/npu_mem_engine.sv` | Geometry 快照；行/列递推寄存器；完成事件；对外输出递推项 |
| `npu/control/npu_addr_gen.sv` | 删除 Input Load 的动态除法/乘法/模 8；改成 3-bit Bank 加法 |
| `npu/npu_top.sv` | 两条递推项的端口连线，及给 Memory Engine 传入 Stride |
| 其他 RTL | 本轮不修改 |

没有新增 `RD_INPUT_*` 状态，没有改变 `ibuf_bank_count_q` 的更新位置，没有添加新的 Load 流水级。

## 6. 验证记录

**独立验证记录**：

- 行递推检查：不同非零 Stride、`tile_w=1..32`、连续 Row；
- 列递推检查：不同非零 Stride、连续 Column；
- 联合公式比较：随机 `row,col,tile_w`；
- Input Load 序列模型：Left/Right Padding、原数据、两 Half 提交、空行、等待周期；
- 静态检查：接口接线、配对、FSM 状态集合、Bank Count 三处旧更新未改。

数学与静态检查完成后进行了 DC 综合；功能回归记录以 ModelSim/Questa 的实际运行日志为准。

## 7. 第六次综合结果：终于不再有负 Slack

| 指标 | V5 | V6 | 变化 |
|---|---:|---:|---:|
| WNS | -0.59 ns | **0.00 ns** | +0.59 ns |
| TNS | -196.14 ns | **0.00 ns** | 清零 |
| Violating Paths | 792 | **0** | 清零 |
| Critical Path Length | 9.50 ns | **8.89 ns** | -0.61 ns |
| Logic Levels | 82 | **52** | -30 |
| Cell Area | 2,001,275.58 | **1,923,295.35** | -77,980.23，约 -3.90% |

综合报告里路径约束恰好达到 0 Slack。并不表示所有真实物理路径都有足够的安全裕量；仅能说明**当前库、当前 SDC 和 DC 时序模型下没有 Setup 负 Slack**。

### 关键路径又转移到 C0 Meta

最新 V6 报告：

```text
Startpoint: u_npu_addr_gen/meta_rih_reg[0][3]
   ↓ Input Buffer row_base 的组合索引读
   ↓ meta_rbase[bank]
   ↓ C0_1 的 Row Base + Offset / 边界检查
Endpoint: u_npu_addr_gen/c0_ibuf_raddr_reg[3][3]/D
```

- Arrival 8.89 ns；Slack 0.00 ns；Logic Levels 52。

这次不是 V4 那种从 Tile Width 一路算到 Meta 的超长路径。V5 已经把 C0_0 切开，当前瓶颈是**C0_1 中 Meta 读 MUX + 行地址后处理**。这再次体现 Critical Path 转移：解决一条链后，另一条链成为相对最慢。

### 对照 V6 报告核算时序

```text
clock period         10.00 ns
clock uncertainty    -1.00 ns
library setup time   -0.11 ns
required time         8.89 ns
arrival time          8.89 ns
slack                 0.00 ns  (MET)
```

Startpoint 已经是 `meta_rih_reg[0][3]`，说明计算完 Bank/Row Index 后先经过一个寄存器边界。终点是 `c0_ibuf_raddr_reg[3][3]/D`，说明数据要在下一拍成为 C1 能发起的真实 IBUF 读地址。**这条路径里的主要电路在“查 row_base 和生成读地址”，不是在计算下一次 Input Load 写哪个 Bank。**

报告中出现多个 Half Adder/选择逻辑，并不代表源码里有一条显式的几十次加法；它是综合器将动态查表、地址运算和条件选择映射到标准单元后的实际实现。

## 8. 关于 0 Slack 的处理

项目曾在 CPU 综合时尝试争取正 Slack，但 DC 在满足目标约束后可能通过面积恢复，选择速度略慢、面积/功耗更优的 cell，消耗掉一些 Slack。

这一点适用于当前 NPU：**不应该只为了把报告中的 WNS 从 0 改成 +0.1 就盲目重写 RTL**。如果未来有物理设计 Guardband，应明确收紧综合目标、使用正确的 PVT/负载/寄生估计，再验证更严格约束，而不是靠“反复优化某个模块”碰碰运气。

---

# 六轮综合结果回看

| 综合 | 当时主要观察到的瓶颈 | 为下一轮采取的思路 | 本轮 WNS | 本轮 Cell Area | 证据 |
|---|---|---|---:|---:|---|
| V1 | Tile Width → C0 IBUF 地址；55.51 ns / 572 级 | AddrGen 数学化简 | -46.64 | 6,998,340 | `100m_v1.zip` 原报告 |
| V2 | Tile Width → C0 IBUF 地址；14.05 ns / 108 级 | Buffer 存储抽象 + 继续定位新 Path | -5.14 | 6,142,939 | `100m_v2.zip` 原报告和 V1→V2 Patch |
| V3 | Weight Load Burst 地址链；同时存储引用 unresolved | Base Table、KH/KW 递推 | -4.43 | 1,992,905 | `100m_v3.zip` 原报告和 V2→V3 Diff |
| V4 | Weight Burst 最差；C0 Meta 局部 -4.33 | C0 两级、Width PP、Block Base 同轮 | -4.75 | 1,992,326 | `100m_v4.zip` 原报告和 V3→V4 Patch |
| V5 | Input Load Bank Count 更新链最差 | Geometry 快照 + Row/Column 递推 + 3-bit Bank | -0.59 | 2,001,275.58 | 上传 V5 三份报告 |
| V6 | C0_1 Metadata 组合查表变成最慢，但没有负 Slack | 综合级暂收敛，后续按约束/物理阶段再处理 | 0.00 | 1,923,295.35 | 上传 V6 三份报告 |

V3 的存储单元存在 unresolved reference，面积对比时需区分标准单元逻辑与尚未解析的存储实例。

---

# 这五轮实际用到的时序优化方法

| 实际方法 | 在工程中怎么用 | 改变的是哪件事 | 代价/局限 |
|---|---|---|---|
| 数学等价变换 | AddrGen 复杂坐标表达式改写 | 同一功能用更浅的算术实现 | 要证明所有边界/位宽相同 |
| 公共基础坐标预计算 | P_BATCH Base Table | 把实时重复除法移到预处理周期 | 需要表和准备完成标志 |
| 阈值并行解码 | 每 Lane 对 `k*tile_w` 独立比较 | 避免 Lane 之间串行推进 | 比较器和 MUX 会占用面积 |
| 商余数递推 | KH/KW、Input Row/Column | 连续访问不用每次从头除法 | 必须有正确“推进事件” |
| 流水切分 | C0_0/C0_1 | 一条超长组合路径拆成两段 | +1 拍、上下文要同步延迟 |
| 参数快照 | Width Ping/Pong、Load Geometry | 避免实时控制参数贯穿长组合链 | 多一些上下文寄存器 |
| 特定消费场景简化 | Weight Burst 只需 Beat=0 Block Base | 不再让一般 Beat 解码参与 AR 起始地址 | 必须验证状态机和采样边沿 |
| 位宽收窄 | Bank `%8` 改成 3-bit 加法 | 宽算术变小算术 | 只能在取模语义严格等价时用 |
| 分离 Load / Compute 上下文 | PP Base/Width 与 Load Geometry | 避免预取覆盖计算上下文 | 依赖 Buffer 所有权协议 |

这里的核心思想可以概括为：

> **这一阶段最有效的方法，是先理解关键路径的计算任务，再利用固定参数、重复坐标和连续遍历规律减少实际硬件计算。**

---

# 后续还可以采用的时序优化方法

以下是一般 ASIC 前端/后端工程中常见的方向，**不是已实施记录**：

1. **Retiming**：在功能允许且验证覆盖的前提下调整寄存器边界，使各段组合延迟更均衡；并不简单等于“随便加一级”。
2. **Logic Replication / Fanout 分治**：高扇出控制/地址信号按使用区域复制组合逻辑，降低单根网驱动负载，代价是面积上升。
3. **Mux 结构重排**：分层选择、提前译码、one-hot 局部化；适合大型 Metadata 查表、动态 Bank 选择。
4. **Pipelined Lookup / Sync RAM**：将组合查表改同步查表；要求重算请求采样时刻、读延迟和 Token 对齐。当前 C0 Metadata 是后续研究候选，但未实施。
5. **Cell Sizing / Vt 优化**：让关键路径用高驱动或低 Vt 单元，非关键路径用小型或高 Vt；由库与综合/物理工具决定，不能在 RTL 凭空假设。
6. **Arithmetic Architecture 选择**：Carry-Save、并行前缀加法、常数乘分解、比较器并行化、分段除法等；根据综合器具体映射和关键路径来选。
7. **Constraint Quality**：确认 `create_clock`、输入/输出延迟、Uncertainty、False Path/Multicycle Path 是否合理；不能用错误 False Path 掩盖真正功能路径。
8. **Placement-aware 优化**：综合级看起来很快的逻辑，布局后可能受线长/拥塞影响；需通过 placement、CTS、routing 及 RC 提取后的 STA 判断。
9. **Clock Skew / CTS 优化**：时钟分布和有用偏斜管理；属于物理阶段，不是这六次 RTL 优化已完成的事情。
10. **逻辑共享与复制的权衡**：共享可能省面积却使扇出/选择变深；复制可能更快却增面积和功耗，要按实际路径决定。


---

