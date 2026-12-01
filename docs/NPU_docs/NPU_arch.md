首先是架构 balance，见 PPT：

./1_NPU_16_Microarchitecture_DSE.pptx

接PPT ，均衡比较 8×8 和 16 × 8 两种架构：

取一整段 CNN 层级，发现 16 × 8 只有 Cin 比较小时，性能会占优势，随着层级的逐步后递，虽然 computer 快，但遇到存储墙，PE 利用率低，和 8×8相比，性能优势不明显，造成资源浪费

而 8×8 的，大部分层 Tmem 与 Tcomp 都非常接近 knee point，并且在前期层级，weight residence 也能起到很好的作用

所以综合来看，8×8 的更加合适，想要再大的 PE array，就要想办法优化存储墙

| 代表层                                      | Weight Residency | Memory Time | 8×8 Compute | **8×8预计时间**  | 16×8 Compute | **16×8预计时间** | 16×8 相对加速 |
| ---------------------------------------- | ----------------:| -----------:| -----------:| ------------:| ------------:| ------------:| ---------:|
| **Early K3**：56×56, Cin=16, Cout=32      | ✓ 1.125 KiB      | 1.20 ms     | 2.26 ms     | **2.26 ms**  | 1.13 ms      | **1.20 ms**  | **1.88×** |
| **Early/Mid K3**：56×56, Cin=32, Cout=64  | ✗ 2.25 KiB       | 8.78 ms     | 9.03 ms     | **9.03 ms**  | 4.52 ms      | **8.78 ms**  | **1.03×** |
| **Mid K3**：28×28, Cin=64, Cout=128       | ✗ 4.50 KiB       | 9.71 ms     | 9.03 ms     | **9.71 ms**  | 4.52 ms      | **9.71 ms**  | **1.00×** |
| **Mid/Late K3**：14×14, Cin=128, Cout=256 | ✗ 9.00 KiB       | 10.94 ms    | 9.03 ms     | **10.94 ms** | 4.52 ms      | **10.94 ms** | **1.00×** |
| **Late K3**：7×7, Cin=256, Cout=512       | ✗ 18.0 KiB       | 10.38 ms    | 9.03 ms     | **10.38 ms** | 4.52 ms      | **10.38 ms** | **1.00×** |
| **Late K1**：14×14, Cin=256, Cout=256     | ✓ 2.00 KiB       | 5.53 ms     | 2.01 ms     | **5.53 ms**  | 1.00 ms      | **5.53 ms**  | **1.00×** |

freeze 硬件参数：

```
parameter P_PARALLEL  = 8;
parameter OC_PARALLEL = 8;
parameter C_BLOCK     = 8;
```

架构流程图：
![0_INT8卷积NPU架构流程图](./0_INT8卷积NPU架构流程图.png)



PPA：硬件参数 freeze ，设计，仿真，验证与综合后，优化时序，面积，功耗，作为 baseline；毕竟是主要的部分，一定要做 PPA 和专业的仿真，加激励做工业测试



后续可能的优化方向是，

1、PSUM buf 想办法不保存 U32，而是做压缩，看会不会有精度损失，或者accumulator bit-width reduction

2、动态 PE array 调度，通过使能不同的 PE 使得规避掉存储墙（就是使能更少 PE，使 P_TILE 更大，延长计算时间，使其与Tmem相等，还能减少功耗）

3、NPU 运行高速时钟，与 CPU 异步，用更少的 PE 更快速的做计算

4、DSRAM 单独给 NPU 开更大的带宽

5、用算法替代可变除法

其实整个 AI soc 可以说成是大的 NPU，CPU 可以是 NPU 内部 RISC-V 核，用于取指令，指导数据流，dsram 可以是 global buffer，用来存Tenser 和权重，内部的 ibuf ，wbuf，obuf 之类的可以是每个 core 专用 buffer，PE array 可以是一个 core，整体就是一个带有 RISC-V 核单 core 的 NPU



网络输入第一层兼容普通 RGB888/HWC，由 Memory Engine 负责连续读取及输入侧 unpack，包装成C_BLOCK内，3通道有效，5通道无效的 block；第一层及后续卷积层的输出统一以 `[Cb][H][W][8]` blocked-channel layout 写回 DSRAM，使后续层可以直接以 C_BLOCK=8 的形式连续 burst 读取，不需要层间重新排列 Feature Map。该布局仅改变物理存储顺序，不改变 CNN 的逻辑 Tensor 与卷积计算结果。

| 数据             | NAND 中的布局                           | 推理时是否需要重排                 |
| -------------- | ----------------------------------- | ------------------------- |
| 第一层 RGB 输入     | 普通 RGB888/HWC 可以接受                  | Memory Engine 负责简单 unpack |
| CNN Weight     | **提前转换成 NPU-native blocked layout** | **不需要**                   |
| 中间 Feature Map | NPU 输出时直接写成 `[Cb][H][W][8]`         | **不需要**                   |



# 一、参数含义：

| 名称                       | 类型             | 当前值/计算方式                                               | 精确定义                                                                        | 举例                          |
| ------------------------ | -------------- | ------------------------------------------------------ | --------------------------------------------------------------------------- | --------------------------- |
| **`P`**                  | 概念             | —                                                      | 一个输出空间位置 `(oh, ow)`                                                         | `(oh=2,ow=3)` 是一个 P         |
| **`P_PARALLEL`**         | **硬件参数**       | **8**                                                  | PE Array 在 P 维拥有的物理并行度，即 **PE 行数**；一个 cycle 的一个 reduction step 最多同时处理 8 个 P | P0~P7 同时进入 8 行 PE           |
| **`OC_PARALLEL`**        | **硬件参数**       | **8**                                                  | PE Array 在 OC 维的物理并行度，即 **PE 列数**                                           | OC0~OC7 同时计算                |
| **`C_BLOCK`**            | **硬件参数**       | **8**                                                  | Input Channel 的分块粒度；一次加载/处理 8 个 IC                                          | CB0=IC0~7，CB1=IC8~15        |
| **PE Array**             | 硬件结构           | `8 × 8`                                                | `P_PARALLEL × OC_PARALLEL` 个 PE                                             | 64 PE                       |
| **`P_TILE_H`**           | Firmware 配置    | runtime                                                | 配置的输出空间 Tile 高度                                                             | 4                           |
| **`P_TILE_W`**           | Firmware 配置    | runtime                                                | 配置的输出空间 Tile 宽度                                                             | 8                           |
| run_p_tile_h             | runtime 派生     | run_p_tile_h <= cfg_p_tile_h;                          | start_pulse 后将上面的 config  配置过来                                              |                             |
| run_p_tile_w             | runtime 派生     | run_p_tile_w <= cfg_p_tile_w;                          | start_pulse 后将上面的 config 配置过来                                               |                             |
| **`current_p_tile_h`**   | runtime        | `min(P_TILE_H, OH-oh_base)`                            | 当前 P_TILE **实际高度**，处理 H tail                                                | 最后可能为 2                     |
| **`current_p_tile_w`**   | runtime        | `min(P_TILE_W, OW-ow_base)`                            | 当前 P_TILE **实际宽度**，处理 W tail                                                | 最后可能为 6                     |
| current_p_tile_oh        | runtime        | current_p_tile_oh <= current_p_tile_oh + run_p_tile_h; | 当前 P_TILE oh_base                                                           |                             |
| current_p_tile_ow        | runtime        | current_p_tile_ow <= current_p_tile_ow + run_p_tile_w; | 当前 P_TILE ow_base                                                           |                             |
| **`p_tile_size`**        | runtime 派生     | `current_p_tile_h × current_p_tile_w`                  | 当前 P_TILE 中实际存在的输出空间位置 P 的数量                                                | `2×6=12`                    |
| **`num_p_batches`**      | runtime 派生     | `ceil(p_tile_size / P_PARALLEL)`                       | 当前 P_TILE 要分成多少批送入 PE Array                                                 | `ceil(12/8)=2`              |
| **`p_batch_idx`**        | runtime 计数器    | `0 ~ num_p_batches-1`                                  | 当前正在计算第几个 P_BATCH                                                           | 0、1                         |
| **`p_base`**             | runtime 派生     | `p_batch_idx × P_PARALLEL`                             | 当前 P_BATCH 对应的第一个局部 P 编号                                                    | batch1 → 8                  |
| **P_BATCH**              | **计算批次概念**     | 每批最多含 `P_PARALLEL` 个 P                                 | P_TILE 在 P 维按照硬件并行度切出来的一个计算批次                                               | P0~P7 为 batch0              |
| **`p_valid_mask[7:0]`**  | runtime mask   | `(p_base+lane)<p_tile_size`                            | 当前 P_BATCH 中哪些 PE row 对应真实 P                                                | 12P 的第二批=`0000_1111`        |
| **`current_c_base`**     | Controller 计数器 | 0,8,16…                                                | 当前 C_BLOCK 第一个 IC 的全局 channel index                                         | 8                           |
| **`ic_valid_mask[7:0]`** | runtime mask   | `c_base+i<Cin`                                         | 当前 C_BLOCK 中哪些 IC lane 有效                                                   | Cin=13, CB1 → `0001_1111`   |
| **`current_oc_base`**    | Controller 计数器 | 0,8,16…                                                | 当前 OC_TILE 第一个 OC 的全局 channel index                                         | 8                           |
| **`oc_valid_mask[7:0]`** | runtime mask   | `oc_base+j<Cout`                                       | 当前 OC_TILE 中哪些 PE column 有效                                                 | Cout=10, OCT1 → `0000_0011` |
| **`OC_TILE`**            | Tile 概念        | 最多 8 OC                                                | 当前同时处理的一组输出通道，由 `OC_PARALLEL` 决定                                            | OC8~OC9 + 6 invalid         |
| **`C_BLOCK` iteration**  | 循环概念           | `ceil(Cin/8)` 次                                        | Cin reduction 被切成多少个 8-channel block                                        | Cin=13 → 2 个                |
| **Weight Tile**          | 数据块            | `C_BLOCK × OC_PARALLEL × Kh × Kw` bytes                | 当前 `(OC_TILE,C_BLOCK)` 所需权重                                                 | K3 → `8×8×3×3=576B`         |





# 二、NPU 配置寄存器

| Offset  | 完整地址          | 寄存器             | 位域                                   | R/W | 作用                                               |
| -------:| -------------:| --------------- | ------------------------------------ |:---:| ------------------------------------------------ |
| `0x000` | `0x4000_0000` | `CTRL`          | `[0] START`                          | W   | 写 1 启动一次 NPU 任务。硬件转换成单周期 `start_pulse`，不是持续保存的状态 |
| `0x004` | `0x4000_0004` | `STATUS`        | `[0] BUSY`                           | R   | `1` 表示 NPU 当前正在执行任务                              |
|         |               |                 | `[1] DONE`                           | R   | 表示当前 NPU 任务已经完成                                  |
| `0x008` | `0x4000_0008` | `MODE`          | `[0] WEIGHT_RESIDENCY_EN`            | R/W | `1` 请求 Weight Residency；`0` 使用 Weight Streaming  |
| `0x010` | `0x4000_0010` | `INPUT_BASE`    | `[31:0]`                             | R/W | 当前层 Input Feature Map 在 DSRAM 中的首地址              |
| `0x014` | `0x4000_0014` | `WEIGHT_BASE`   | `[31:0]`                             | R/W | 当前层 Weight 在 DSRAM 中的首地址                         |
| `0x018` | `0x4000_0018` | `BIAS_BASE`     | `[31:0]`                             | R/W | 当前层 Bias 在 DSRAM 中的首地址                           |
| `0x01C` | `0x4000_001C` | `OUTPUT_BASE`   | `[31:0]`                             | R/W | 当前层 Output Feature Map 在 DSRAM 中的首地址             |
| `0x020` | `0x4000_0020` | `INPUT_HW`      | `[31:16] H` `[15:0] W`               | R/W | 输入 Feature Map 的高度和宽度                            |
| `0x024` | `0x4000_0024` | `INPUT_C`       | `[15:0] Cin`                         | R/W | 输入通道数量                                           |
| `0x028` | `0x4000_0028` | `OUTPUT_HW`     | `[31:16] OH` `[15:0] OW`             | R/W | 输出 Feature Map 的高度和宽度                            |
| `0x02C` | `0x4000_002C` | `OUTPUT_C`      | `[15:0] Cout`                        | R/W | 输出通道数量                                           |
| `0x030` | `0x4000_0030` | `KERNEL`        | `[15:8] Kh` `[7:0] Kw`               | R/W | 卷积核尺寸，例如 3×3 配置为 `Kh=3, Kw=3`                    |
| `0x034` | `0x4000_0034` | `STRIDE`        | `[15:8] Sh` `[7:0] Sw`               | R/W | 卷积纵向/横向步长                                        |
| `0x038` | `0x4000_0038` | `PADDING`       | `[15:8] Ph` `[7:0] Pw`               | R/W | 输入 Feature Map 四周的 padding 大小                    |
| `0x03C` | `0x4000_003C` | `P_TILE`        | `[31:16] P_TILE_H` `[15:0] P_TILE_W` | R/W | 当前层采用的二维 Output Spatial Tile 大小                  |
| `0x040` | `0x4000_0040` | `REQUANT_MUL`   | signed `[31:0]`                      | R/W | INT32 PSUM → INT8 Output 时使用的定点缩放乘数              |
| `0x044` | `0x4000_0044` | `REQUANT_SHIFT` | `[5:0]`                              | R/W | Requantization 的右移位数                             |





# 三、NPU controler

过程由如下几张图展示:

采用三段式状态机：

## 1_NPU控制器FSM状态流转图:

![1_NPU控制器FSM状态流转图](./1_NPU控制器FSM状态流转图.png)

## 2_NPU控制器三层循环结构示意图:

![2_NPU控制器三层循环结构示意图](./2_NPU控制器三层循环结构示意图.png)

## 3_三种Tail与Valid_Mask示意图:

![3_三种Tail与Valid_Mask示意图](./3_三种Tail与Valid_Mask示意图.png)

## 4_Weight_Residency流程:

![4_Weight_Residency流程](./4_Weight_Residency流程.png)

## 5_NPU控制器执行轨迹与Tile划分示意图:

![5_NPU控制器执行轨迹与Tile划分示意图](./5_NPU控制器执行轨迹与Tile划分示意图.png)

## 6_NPU_Tile数据流与执行时序示意图:

![6_NPU_Tile数据流与执行时序示意图](./6_NPU_Tile数据流与执行时序示意图.png)







# 四、NPU addr gen

具体介绍见

./7_NPU_AddrGen.pptx 

讲解 Tenser、weight、bias、output 在 dsram 中的组织形式，应该用怎样的地址 burst，这边只做地址计算生成，由 Memory Engine 打信号，做真正 Memory access

取出来怎样送入 各内部 buf，由后面章节讲解 各 buf 的架构





# 五、Memory Engine

## 1、作用：

做四个数据搬移：

```
Input   ：DSRAM → Input Buffer
Weight  ：DSRAM → Weight Buffer
Bias    ：DSRAM → Bias/PSUM
Output  ：Output Buffer → DSRAM
```

## 2、接口

读写通道相互独立，可支持 **Load 与 Output Store 并行执行**。

读侧根据 Address Generator 提供的地址，将连续 Burst 数据拆分并写入 IBUF/WBUF 对应的 Ping-Pong Buffer；

写侧则从 OBUF 读取 INT8 输出，完成数据打包、尾通道 `wstrb` 生成后进行 Burst 写回。

实现 **Load、Compute、Store 三阶段流水重叠**，降低外部存储访问对 PE Array 计算吞吐的影响。

```
// ========================
// Read Address / Command
// ========================
output logic        mem_arvalid;
input  logic        mem_arready;
output logic [31:0] mem_araddr;
output logic [15:0] mem_arlen;    // number of 32-bit beats

// ========================
// Read Data
// ========================
input  logic        mem_rvalid;
output logic        mem_rready;
input  logic [31:0] mem_rdata;
input  logic        mem_rlast;


// ========================
// Write Address / Command
// ========================
output logic        mem_awvalid;
input  logic        mem_awready;
output logic [31:0] mem_awaddr;
output logic [15:0] mem_awlen;    // number of 32-bit beats

// ========================
// Write Data
// ========================
output logic        mem_wvalid;
input  logic        mem_wready;
output logic [31:0] mem_wdata;
output logic [3:0]  mem_wstrb;
output logic        mem_wlast;
```



## 3、burst 传输

与 CPU 不同，DSRAM 提供双端口读写，NPU 侧采用 burst，连续读取大量地址连续数据

read burst 需要用到 **Read Address Channel** 和 **Read Data Channel** 两个 channel

```
// Read Address
mem_arvalid
mem_arready
mem_araddr
mem_arlen         //读几个 4 byte

// Read Data
mem_rvalid
mem_rready
mem_rdata[31:0]
mem_rlast
```

首先发送一次Burst 请求：Memory Engine 只提交一次 Burst Command

```
mem_arvalid = 1
mem_araddr = 0x10002000
mem_arlen = 10
```

mem\_arvalid & mem\_arready表示 cmd 被接收；



Read Command 被接受以后，DSRAM 通过独立 Read Data Channel 返回数据：

```
Cycle       1       2       3       ...     10

RVALID      1       1       1               1
RREADY      1       1       1               1

RDATA      word0   word1   word2            word9

RLAST       0       0       0               1
```

mem\_rvalid && mem\_rready 成立才表示当前 32-bit 数据真正被 Memory Engine 接收；



Write 同样需要两个通道

```
// Write Address
mem_awvalid
mem_awready
mem_awaddr
mem_awlen

// Write Data
mem_wvalid
mem_wready
mem_wdata[31:0]
mem_wstrb[3:0]
mem_wlast
```

先发送 Burst Command， mem\_awvali & mem\_awready 表示 cmd 被接收；

之后通过 Write Data Channel 连续发送：

```
mem_wvalid
mem_wready

mem_wdata
mem_wstrb    对应 32-bit 数据的四个 Byte
mem_wlast    最后一个 data 立起
```

每个 beat 只有 mem\_wvalid & mem\_wready 表示真正被写进去    

读写双通道的意义：

可以使 load 下一 P_TILE 的input 与 store 本 P_TILE 的 output 同时发生

## 4、Native Input 搬运

一次 burst read input Union 的 一行 P，每个 P 8 byte data

![8_Native_Input_搬运与时序示意图](./8_Native_Input_搬运与时序示意图.png)



## 5、Padding

Padding 不存储在 DSRAM 中，所以 Memory Engine 不会产生真实的读取时序，而是直接 IBUF写0 



## 6、RGB888 Input

模型第一层输入是 三通道 RGB 特征图，需要把它转化成 适配本 NPU 的 [H][W][C_BLOCK] 的 layout

首先需要做RGB 非对齐处理，因为 RGB 是 3byte，而我们需要4byte对齐，但其实由于地址是连续的，只需要处理 input burst 的第一和最后一个 beat，做 4byte address 对齐操作

例子：

```
我们需要
start_addr = 0x1003
data_bytes = 15B

真正需要的范围：
0x1003 ~ 0x1011

但 0x1003 和 0x1011 并不对齐 4 byte，因此需要修正为 burst 如下5个连续的 4 byte
0x1000、0x1004、0x1008、0x100C、0x1010 

Beat0           Beat1        Beat2        Beat3        Beat4
xx  xx  xx  R0 | G0 B0 R1 G1 | B1 R2 G2 B2 | R3 G3 B3 R4 | G4 B4 xx xx
└─丢弃3B─┘                                                   └─丢弃2B─┘
         <--------------- 真正需要的15B -------------------->
```

因此 对于 RGB888 输入，同样适用 read burst，只不过需要额外的 地址对齐，与读后丢弃



## 7、RGB Unpack

读完后，需要把 3 通道 RGB 包装成 C_BLOCK 通道的 [H][W][C_BLOCK] 的 layout 再写入 input buffer

```
由
R0 G0 B0 R1 G1 B1 R2 G2 B2 ...
变成
Pixel 0 → R0 G0 B0 0 0 0 0 0
Pixel 1 → R1 G1 B1 0 0 0 0 0
Pixel 2 → R2 G2 B2 0 0 0 0 0
...
```





## 8、Weight 搬运

weight 会在训练好后，直接在 PC 端离线重排为 6 维，准备好后，再写入 nand flash

前面 地址生成已经讲过 weight 的 layout 了

在 DSRAM 中，一个 OC_BLOCK 的 一个 IC_BLOCK 的全部 weight 是连续存放在一起的，即一轮 computer 所用到的整个感受野的 weight TILE 均连续放在一起，因此只需要从起始地址 burst read 整个感受野长度的 weight 即可

![9_NPU权重搬运与时序示意图](./9_NPU权重搬运与时序示意图.png)



## 9、Bias 搬运

bias 最简单，只要在每次 切换 OC_TILE 的时候，读 \[OC\_PARALLEL=8] × 4 byte 即可



## 10、Output Store

为了让下一层可以直接作为 NPU input 使用，需要将 output 组织成 与 input 相同的 layout：

一次 burst write 1 row

Cout 即为下一层的 Cin，需要按照 C_BLOCK=8 来 store

有一点特殊的是，Cout % C_BLOCK 可能不等于0，因此在最后一个 BLOCK，可能出现如

```
OC8 OC9 OC10 OC11 OC12  X  X  X
 ✓   ✓   ✓    ✓    ✓   ×  ×  ×
```

因此最后 8 byte ，wstrb 就会起作用，防止无效 Channel 被真正写入

![10_输出写回DSRAM搬运示意图](./10_输出写回DSRAM搬运示意图.png)



# 六、IBUF、WBUF、PSUM、OBUF architecture

讲解 各内部 buf 的架构，load 数据到本地 buf ，或者将本地 buf store 到 nand，就需要据此架构 gen 各 buffer address

./NPU_IBUF_WBUF_PSUM_OBUF_Architecture_Freeze.pptx



# 七、NPU Compute Pipeline

四级流水线功能

| Stage | 功能                        | 主要模块                       |
| ----- | ------------------------- | -------------------------- |
| C0    | 请求生成、地址计算、Meta 查询         | Controller、Addr Gen        |
| C1    | IBUF/WBUF 同步 SRAM 读取      | Input Buffer、Weight Buffer |
| C2    | Bank 重排、Byte Select、操作数寄存 | Data Distributor           |
| C3    | 64 PE 并行 MAC、PSUM 更新      | PE Array                   |

## 0、Compute Execution

收到 来自 npu Controller 的 compute\_start 信号，遍历：P\_BATCH → IC → KH → KW 吐给`npu_addr_gen.sv`，引导一轮 P TILE 一个 C_BLOCK的 computer，本 P TILE 的 C_BLOCK 计算完后，产生 computer done，引导 npu Controller 开启下阶段的 load & computer，或 PP

## 1、C0：Address Generation

告诉 IBUF 和 WBUF：下一拍需要读什么数据

Compute Execution 接收到 compute\_start 后，开始遍历：P\_BATCH → IC → KH → KW，吐给 C0

C0 将这些信息交给 `npu_addr_gen.sv`，由 AddrGen 计算本次读取所需的 IBUF 和 WBUF 的 local 地址。

**C0 输出：**

- IBUF 8 个物理 Bank 的读地址，每个地址 6 bit。

- WBUF 的公共读地址，8 bit。

- IBUF/WBUF 的 Ping/Pong 选择。

- 后续计算需要的 Context，例如 `p_batch_idx`、`ic_idx`、Valid Mask、Bank 重排信息。

**C0 只负责准备地址，不等待数据，也不执行 MAC。**

每拍都可以准备下一次 Compute Step 的地址



## 2、C1：Buffer Synchronous Read

C1 的任务是根据 C0 提供的地址，真正从 IBUF、WBUF 读出操作数。

两种 Buffer 在同一时钟沿并行读取。

**IBUF Compute Read**

```
input  logic        ibuf_rd_en;
input  logic        ibuf_rd_pp;
input  logic [5:0]  ibuf_rd_addr [0:7];

output logic [31:0] ibuf_rd_data [0:7];
```

8 个物理 Bank 各读一个 32-bit Word（寻址仍是按照之前介绍的 一个 entry 64bit 的办法，最低位0是第0个 32bit，最低位1是第1个 32bit，），每个 32-bit Word 含有 4 个 INT8 Channel，但当前 Compute Step 只需要其中一个。



**WBUF Compute Read**

```
input  logic       wbuf_rd_en;
input  logic       wbuf_rd_pp;
input  logic [7:0] wbuf_rd_addr;

output logic [7:0] wbuf_rd_data [0:7];
```

8 个 WBUF Bank 使用同一个 Row 地址，分别输出一个 OC 的 INT8 Weight

同步读时序：

- C0 在第一个时钟沿锁存地址。

- C1 在下一个时钟沿采样地址，读出数据。

- SRAM 数据随后提供给 C2 使用。

C1 的 SRAM 输出寄存器本身就是流水线寄存器，不需要再人为增加一拍。

也就是说，C0 由 `npu_addr_gen.sv`产生，C1 由 IBUF、WBUF sv 产生



## 3、C2：Data Distributor

C2 的任务是把 C1 读出来的数据整理成 PE Array 真正需要的 8 个 Input 和 8 个 Weight。

主要有两个工作内容：

一是 IBUF 每个 Bank 返回 32 bit，也就是 4 个 INT8，C2 根据 `ic_idx[1:0]` 选择其中一个 Byte

二是 C1 返回的数据排列是：

```
Bank0_data
Bank1_data
...
Bank7_data
```

但 PE Array 需要的是：

```
P_lane0_input
P_lane1_input
...
P_lane7_input
```

bankx 和 P_lanex 并不是一一对应的，不可以直连，有可能是：

```
P0 → B5
P1 → B6
P2 → B7
P3 → B0
P4 → B1
P5 → B2
P6 → B3
P7 → B4
```

C2 就要对 各个 bank 的数据做 distribute



## 4、C3：PE Array MAC

C3 的任务是使用 C2 输出的操作数执行 64 个并行乘加，并更新 PE 内部 PSUM。

PE array 如下：

```
              Weight0 Weight1 ... Weight7
                  │      │          │
Input P0 ─────► PE00   PE01  ...  PE07
Input P1 ─────► PE10   PE11  ...  PE17
...
Input P7 ─────► PE70   PE71  ...  PE77
```

每个 PE 执行 psum[p_batch_id] <= psum[p_batch_id] + input[p_lane] × weight[oc_lane]

P Tail 和 OC tail invalid 的 id 不更新 psum



## 5、四级流水线

假设依次发出 Compute Step R0、R1、R2、R3：

| 时钟沿 | C0  | C1  | C2  | C3  |
| --- | --- | --- | --- | --- |
| E0  | R0  | —   | —   | —   |
| E1  | R1  | R0  | —   | —   |
| E2  | R2  | R1  | R0  | —   |
| E3  | R3  | R2  | R1  | R0  |
| E4  | R4  | R3  | R2  | R1  |

当前 P TILE 的 C_BLOCK 算完，最后一次 mac 结束， psum 更新完成产生 compute_done会切换 ping pang，算当前 P TILE 的下一 C_BLOCK，

当整个 P TILE 的 所有 C_BLOCK 算完后，进行 PP 和 store

| Stage | RTL                                                  |
| ----- | ---------------------------------------------------- |
| C0    | `npu_addr_gen.sv` Compute Address Generation         |
| C1    | `input_buffer.sv`、`weight_buffer.sv`、`compute_c1.sv` |
| C2    | `data_distributor.sv`                                |
| C3    | `pe.sv`、`pe_array.sv`                                |





# 八、postprocess

postprocess 做 `Bias/Requant/Saturation`、每拍处理 `1P × 8OC`、共需 P_PARALLEL × P_BATCH_CNT = 8 × 4 = 32 cycles，invalid OC 写 0，以及 OBUF 每个 P 一个 64-bit entry，包含 一个 OC_PARALLEL，可直接用于下一层的 input

architecture：

./Postprocess_Architecture_Explained.md

postprocess 后的结果，送入 output ping pang buf，PP 后就可以启动下一 P TILE的 load & computer 了，同时做当前 output 输出到 DSRAM，地址由 Address Generation 生成，接口信号由 Memory Engine 发起





# 九、NPU 微架构设计亮点总结

## 一、计算架构与分块策略

### 基于 DSE 权衡选定的 8×8 PE Array

通过对 16 组 `P_PARALLEL × OC_PARALLEL` 组合进行设计空间探索，综合考虑计算吞吐、DSRAM 带宽、片上存储资源和硬件成本，最终选定 `8×8`、共 64 个 INT8 MAC 的计算阵列。其优势不是 PE 数量越多越好，而是让计算能力与数据供给能力较好匹配，避免增加大量 PE 却因 Memory Wall 无法获得相应的性能提升。

### C_BLOCK 输入通道分块与 PSUM 原地累加

将 Cin 按 `C_BLOCK=8` 分块计算，而不是一次连续完成一个 P_BATCH 的全部输入通道。每个 PE 内部的 INT32 PSUM 寄存器既用于逐 MAC 累加，也用于保存跨 C_BLOCK 的部分和，无需额外的 PSUM Buffer 或中间结果搬运。这使每个 C_BLOCK 的 Input 和 Weight 能在整个 P_TILE 的多个 P_BATCH 间复用，提高数据利用率。

并且有些层级可能有很多 Cin，如果不切割 C_BLOCK，可能整个 input buf 也装不下一个输出位置对应的 input 感受野 Cin，从而 多轮 load 才能完成一个输出位置的 mac，下一个 输出位置又从头 load ，input 复用率极低，C_BLOCK + P TILE 的切割，与 PSUN 实现 C_BLOCK 的累计这一微架构，大大提升了 input 与 weight 的复用率，减少 load 开销

### P_TILE 空间分块与 Input Union 复用

将输出特征图划分为最多 32 个空间位置的 P_TILE。相邻输出位置的卷积窗口存在大量重叠，因此只需加载整个 P_TILE 的 感受野  Input Union，而不必为每个输出位置重复加载完整卷积窗口。P_TILE 的大小与形状同时兼顾 Input 复用率、IBUF 容量、PSUM 容量及 P lane 利用率。

同一 P_TILE 的不同 P BATCH 也因此得以使 同样的 weight 被 复用了 P_BATCH_NUM 次，提升 weight 复用率

### 每个 PE 配置 4 组 PSUM，扩大空间 Tile 覆盖范围

8 个 P lane 配合每个 PE 的 4 组 INT32 PSUM，可在不增加 PE 数量的情况下保存最多 32 个 P 的部分和。通过 PSUM Batch 切换，计算阵列可以分批处理同一 P_TILE 的多个空间位置，提高已加载 Input 和 Weight 的复用机会。

## 二、数据组织与并行供给

5. IBUF 8 Bank 无重复存储、多 P 并行供数

这是 IBUF 最重要的设计特点。通过专门的 **Bank 映射**、 **Row-Base Meta**及 **row offset** 生成，让重叠卷积窗口共享同一份 Input 数据，避免为了多路 P_PARALLEL 并行而不同的 bank 重复存储了同样的 input data，浪费空间；同时仍能在计算周期中向 `P_PARALLEL=8` 的 PE Row ，每拍都准确取出各自需要的 Input，实现 8 bank 同时输出，避免了两个 PE Row 需要的数据来自同一 bank 而产生的 conflict。实现了减少存储冗余与提高并行读带宽的兼顾。

6. C_BLOCK = OC_PARALLEL = 8 的统一数据粒度

Input 按 8 个 IC 组织为一个 C_BLOCK，Output 按 8 个 OC 组织为一个 64-bit 数据组，使上一卷积层的输出能够自然对应下一卷积层的输入通道分组。同时，Weight 按 8 个 OC Bank 组织，与 8 个 PE Column 对应，减少数据格式转换和复杂的数据重排需求。

7. 面向 NPU 数据流设计的 DSRAM 布局

Input、Weight 和 Output 在 DSRAM 中均采用与 NPU 加载和计算方式相匹配的数据排列。Input 以连续的 8-IC 数据组供给 C_BLOCK，可以按照 单次 len= INPUT_UNION_W × C_BLOCK 发起 burst read 节省时间，还方便 NPU 按照，OC_TILE_NUM，P_TILE_NUM，C_BLOCK_NUM， P_BATCH，C_BLOCK，KH，KW 的 外层到内存循环顺序 取数 计算， Weight 按 OC 与 C_BLOCK 的计算顺序组织，即方便 burst read，可以一笔就 burst 完，又可以轻易按拍广播给 OC_PARALLEL，Output 则采用 `[OC_BLOCK][OH][OW][8]` 布局，结构可直接用于下一层 input ，使数据能够通过 Burst 高效加载，并减少片上额外的数据重组。

8. WBUF 的 8 OC Bank 独立存储与列广播

WBUF 将当前 OC_TILE 的 8 个输出通道权重分别存入 8 个 Bank。每个 Bank 对应一个 PE Column，其读出的 Weight 沿该列广播给 8 个 P lane 使用。这让同一个 Weight 同时参与多个输出空间位置的 MAC，充分利用了二维 PE Array 的 Weight 复用能力。

## 三、数据驻留与访存优化

9. Weight Residency：跨 P_TILE 的权重驻留复用

对于能够容纳在 WBUF 中的当前 OC_TILE Weight，将多个 C_BLOCK 的权重长期保留在 Ping/Pong 的驻留槽位中。切换 P_TILE 时无需重复从 DSRAM 加载相同 Weight，从而减少权重访存次数和 Load 时间。这不仅是缓存权重，还包括与 C_BLOCK 索引对应的驻留槽位映射及 Controller 复用策略。

10. IBUF/WBUF Ping-Pong 与 C_BLOCK 预取

Compute 使用当前 C_BLOCK 的 Buffer 时，Memory Engine 可以向另一组空闲 Buffer 加载后续 C_BLOCK 的 Input 或必要的 Weight。通过 Ping-Pong 隔离读写、Controller 提前预取，使 Load 与 Compute 尽可能重叠，隐藏数据加载延迟。

11. 多级并行的数据流调度

NPU 不仅具有 PE 内部的空间计算并行，还通过不同层级的 Buffer 和独立控制路径，实现：

- 当前 C_BLOCK 的 Compute 与后续 C_BLOCK 的 Load 重叠。

- 当前 P_TILE 的 Compute/Postprocess 与上一 P_TILE 的 Output Store 重叠。

- NPU DSRAM 接口的 Read/Write Channel 可分别服务 Load 和 Store。

这让整个 NPU 能够在计算、加载和写回三个方向同时推进，而不是按 Load → Compute → Store 完全串行执行。

## 四、计算流水线与输出处理

12. C0–C3 四级计算流水线

将卷积计算拆分为地址生成（C0）、同步 Buffer 读取（C1）、Input/Weight 分发（C2）和 PE MAC 累加（C3）。既适应片上同步 SRAM 的读取延迟，又让连续 MAC 任务能够流水化执行。`compute_done` 以最后一次 C3 MAC 提交为准，确保 PSUM 计算真正完成后才进入 Postprocess。

13. Postprocess 与 PE Array 解耦

PE Array 只负责 INT8 MAC 和 INT32 PSUM 累加，统一在 P_TILE 计算结束后由 Requant Unit 扫描 PSUM。每周期处理一个 P 的 8 个 OC，完成 Bias Add、Requant、舍入和 Saturation，并打包成 64-bit 输出。这避免了在每个 PE 内重复配置完整的量化后处理逻辑。

14. OBUF Ping-Pong、独立 Bank Context 与异步 Output Store

每个 OBUF Bank 保存一个 P_TILE 的 INT8 输出，并在 Controller 中拥有独立的 OC Base、空间坐标、Tile 尺寸和 OC Mask。Store 使用被消费 Bank 的 Context，由 AddrGen 生成地址，再通过独立的 Store FSM 写回 DSRAM。这样**上一 P_TILE 的 Store** 不会干扰**下一 P_TILE 的计算与输出生成**。也正因 Ping-Pong OBUF 的存在，使得NPU 能够在计算、加载和写回三个方向同时推进
