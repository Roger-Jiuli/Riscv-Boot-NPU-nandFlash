1. 先看参数
定义是：
task run_e2e_conv_core(
    input integer cin_v, input integer cout_v,
    input integer oh_v, input integer ow_v,
    input integer kh_v, input integer kw_v,
    input integer stride_v, input integer pad_v,
    input integer pt_h, input integer pt_w,
    input integer rgb_v, input integer residency_v,
    input integer seed_v, input integer timing_seed_v, input integer random_stall_v,
    input string test_id,
    input integer reset_before_run_v,
    input integer finish_after_run_v
);

可以分成 5 组。

第一组是卷积本身：
cin_v
cout_v

oh_v
ow_v

kh_v
kw_v

stride_v
pad_v

注意这里直接传的是：
Output H/W

不是 Input H/W。

Input H/W 是 helper 自己反推出来的：
ih_v = (oh_v-1)*stride_v - 2*pad_v + kh_v;
iw_v = (ow_v-1)*stride_v - 2*pad_v + kw_v;

这是标准卷积关系：
OH = floor((IH + 2P - KH)/S) + 1

这里反解 IH。
第二组是 P_TILE：
pt_h
pt_w

例如：
OH×OW = 4×8
P_TILE = 2×4

那么：
tiles_h = 2
tiles_w = 2

p_tiles = 4

第三组是 NPU mode：
rgb_v
residency_v

分别控制：
RGB888 expansion
Weight Residency

第四组是 pattern / timing：
seed_v
timing_seed_v
random_stall_v

seed_v 主要决定：
Input pattern
Weight pattern
部分 Bias/Requant stress

timing_seed_v 主要决定：
随机 backpressure timing
mid-run reset 插在哪个阶段

两者故意拆开。
第五组是 runner 控制：
test_id
reset_before_run_v
finish_after_run_v

这是为了支持：
单独 testcase

以及：
连续两次 run、不 reset

这种 V1/V7/V8 场景。
2. 第一阶段：决定要不要 reset
开头：
if (reset_before_run_v != 0)
    tb_reset_clean();
else begin
    release_all_stage_done();
    ...
    repeat (2) @(negedge clk);
    check_job_recycled_idle({test_id,".pre_run_recycled"});
end

普通 case：
reset_before_run_v = 1

所以直接 reset。

如果是 back-to-back job：
reset_before_run_v = 0

那它不能 reset DUT。

它只做：
释放可能残留的 force
恢复 DSRAM model ready/valid
确认上一 job 已经回到合法 idle

所以这个参数不是省事用的，而是专门支持：
Run A
不 reset
Run B

3. tb_mem_clear()
接着：
tb_mem_clear();

注意：
DUT 不 reset，不等于 DSRAM test memory 不能清。

所以 no-reset testcase 仍然可以换一整套新的 Input / Weight / Output 数据。
4. 根据参数计算派生几何
例如：
ic_blocks = (cin_v+7)/8;
oc_blocks = (cout_v+7)/8;

因为：
C_BLOCK = 8
OC_PARALLEL = 8

所以：
Cin=13
ic_blocks=2

Cout=17
oc_blocks=3

然后：
tiles_h = (oh_v + pt_h - 1) / pt_h;
tiles_w = (ow_v + pt_w - 1) / pt_w;
p_tiles = tiles_h * tiles_w;
expected_tiles = p_tiles * oc_blocks;

expected_tiles 非常重要。

比如：
OH×OW = 4×8
P_TILE = 2×4

p_tiles = 4
Cout = 16
oc_blocks = 2

expected_tiles = 8

也就是说整个 job 要产生：
8 次 P_TILE output
8 次 Postprocess
8 次 Store

后面都会核数量。
5. 它会自己算“IBUF 应该写多少次”
这段看起来复杂：
for (tile_y_i=0; tile_y_i<oh_v; tile_y_i=tile_y_i+pt_h) begin
    ...
    union_h_i = (tile_h_i-1)*stride_v + kh_v;
    union_w_i = (tile_w_i-1)*stride_v + kw_v;

是在算：
当前 P_TILE 为了卷积，需要加载多大的 Input Union。

例如：
P_TILE = 2×4
K = 3×3
stride=1

那么：
union_h = (2-1)*1+3 = 4
union_w = (4-1)*1+3 = 6

所以这个 tile 需要：
4×6 input spatial positions

每个 spatial logical entry 是：
64-bit

但物理 IBUF 写两次 32-bit：
low32
high32

所以：
expected_ibuf_writes =
    2 * union_h * union_w * ic_blocks;

最后还乘：
oc_blocks

为什么？

因为当前架构每个 OC_TILE 会重新走对应 P_TILE 的 input lifecycle。
6. 它还独立算 Padding 情况下 DSRAM 应该读多少 beat
这段：
valid_spatial_i = 0;

for (union_y_i=0; ...)
    for (union_x_i=0; ...) begin
        input_y_i = ...
        input_x_i = ...

        if (inside input)
            valid_spatial_i++;
    end

意思是：
IBUF union 里所有位置都会写
但只有真正落在 Input 图像里的位置才访问 DSRAM

Padding：
IBUF 要写 0
但不能读 DSRAM

所以：
expected_input_r_beats =
    2 * valid_spatial_i * ic_blocks;

这个计数后来用于：
check32(e2e_last_input_r_beats,
        expected_input_r_beats,...);

所以如果 DUT Padding 错误地访问 DSRAM，会被抓。
7. Weight Residency 是否应该真正启用，也由 TB 独立计算
if ((residency_v != 0) &&
    ((((ic_blocks + 1) / 2) * 8 * kh_v * kw_v) <= 256))
    residency_active_expected = 1;

对应 Freeze：
capacity =
ceil(num_ic_blocks / 2)
× 8
× KH
× KW
<= 256

所以用户虽然可能配置：
residency_v = 1

但如果实际容量装不下：
run_weight_residency_en

必须自动 fallback 到 0。

后面启动后马上检查：
check1(dut.run_weight_residency_en,
       residency_active_expected[0],...);

这就是 V3.28 / V3.30 之类 testcase 能直接复用这个 helper 的原因。
8. 然后开始真正往 DSRAM 填 Input
Native 模式：
for (icb=0; icb<ic_blocks; ...)
    for (y...)
        for (x...)
            for (ic=0; ic<8; ic++) begin

地址布局：
[IC_BLOCK][H][W][8]

地址：
addr = 32'h1000 +
    (((icb*ih_v*iw_v + y*iw_v+x)*8) + ic);

比如：
IC_BLOCK0
pixel(0,0)

8 个 lane 就连续占：
0x1000 ... 0x1007

下一个 pixel：
0x1008 ... 0x100F

9. IC tail 怎么处理
这里：
iv = (icb*8+ic < cin_v) ?
     tb_input_pattern(...) :
     8'sd0;

例如：
Cin=13

第二个 C_BLOCK：
lane0 = IC8
...
lane4 = IC12
lane5~7 = 0

注意：
DSRAM 输入数据本身也 deterministic zero-fill tail。

这样 DUT 即使错误地把 invalid IC MAC 进去，也可能被 mask checker / PSUM checker继续抓，而不会因为 memory 未初始化导致 X 污染。
10. RGB888 模式完全不同
如果：
rgb_v != 0

布局变成：
[H][W][3]

只写：
R
G
B

每 pixel 3 byte。

然后 DUT 必须自己扩成：
R,G,B,0,0,0,0,0

这就是为什么 E2E monitor 后面还会专门检查：
rgb_lane3_zero
rgb_high_half_zero

11. Weight memory 初始化
Weight layout：
[OC_BLOCK]
[IC_BLOCK]
[IC]
[KH]
[KW]
[OC lane]

代码：
for (ocb...)
    for (icb...)
        for (ic...)
            for (ky...)
                for (kx...)
                    for (ocl...)

这实际上对应 NPU Weight Load 的真实存储格式。

地址基址：
0x0001_0000

不是随便填数组。

所以 Memory Engine 地址公式错一位，最终 Golden 就会错。
12. Bias 初始化
Bias base：
0x18000

普通 testcase Bias 默认：
0

这样普通 E2E 主要验证：
Conv
+
requant identity

不会让算术过于复杂。

但 seed_v 在特定范围时，helper 会进入 V8 stress：
1700~1799
1800~1899
1900~1999

构造：
signed extreme
exact half rounding
positive saturation boundary
negative saturation boundary

所以同一个 runner 也能支持 V8.17/V8.18。
13. 普通 requant 默认是 identity
默认：
requant_mul_v   = 1;
requant_shift_v = 0;

所以：
output =
saturate(PSUM + Bias)

普通 testcase 不需要一边 debug 地址、一边还 debug复杂 requant。

这是合理的 isolation。
14. 接着就是配置 MMIO
这段非常关键：
mmio_write32(NPU_REG_MODE,...);
mmio_write32(NPU_REG_INPUT_BASE,0x1000,...);
mmio_write32(NPU_REG_WEIGHT_BASE,0x10000,...);
mmio_write32(NPU_REG_BIAS_BASE,0x18000,...);
mmio_write32(NPU_REG_OUTPUT_BASE,0x20000,...);
...

也就是说 runner 不 force Controller config。

它通过：
真实 MMIO

配置 DUT。

然后：
INPUT_HW
INPUT_C
OUTPUT_HW
OUTPUT_C
KERNEL
STRIDE
PADDING
P_TILE
REQUANT

全部真实写进去。

所以整个流程是：
CPU MMIO view
→ config register
→ START snapshot
→ run context

都被一起覆盖。
15. 接下来初始化一大堆 e2e_last_xxx
你看到几十个变量：
e2e_last_compute_launches
e2e_last_store_starts
e2e_last_ibuf_writes
e2e_last_wbuf_writes
...

它们本质上分 4 类。
事务次数
例如：
compute launches
input loads
weight loads
bias loads
store starts

Buffer write 次数
IBUF writes
WBUF writes
BBUF writes
OBUF writes

并发统计
read/write overlap
compute/store overlap
PP/store overlap
load/compute/store triple overlap

stall / pipeline 统计
AR stall
R stall
AW stall
W stall

C0/C1/C2/C3 valid cycles
max continuous valid run

这些变量并不是都在这个 task 结尾检查。

很多是给调用它的 testcase：
V3/V4/V5/V8

回来后继续做 testcase-specific check。

这点很重要。

比如：
run_e2e_conv_core(...);

check1(e2e_last_pp_store_overlap_count > 0,...);

所以 runner 除了是执行器，还是：
一次 job 的统计信息采集器。

16. issue_start()
所有东西准备好以后：
issue_start();

这个才真正启动 NPU。

紧接着马上检查：
npu_done == 0
npu_busy == 1

以及：
requant snapshot
residency decision

这一步在检查：
START 发生后 live config 是否正确快照到 run context。

17. random_stall_v 是干什么的
这个参数比较复杂。

它不是单纯 Boolean。

不同数字表示不同 traffic stress mode。

例如：
0 = no stall

1 / 5
= DSRAM model 自己 random gap/stall

2
= deterministic AR stall

3
= deterministic R stall

4
= deterministic AW stall

7
= deterministic W stall

8/9/10/11/12
= 10/25/50/75% pseudo-random backpressure

6
= mid-run reset

所以这个参数实际上应该理解成：
timing_mode

名字 random_stall_v 有点历史遗留。
18. 为什么 monitor loop 用 @(negedge clk)
核心 loop：
while (!npu_done && timeout < 200000) begin
    @(negedge clk);

这是故意的。

因为 DUT 在：
posedge

更新同步状态。

TB 到：
negedge

再检查：
这一拍已经稳定下来的结果

避免和 DUT NBA update 打架。

这和你前面 V2.26 的原则是一致的：
DUT posedge sample/update
TB negedge observe/drive

19. deterministic stall 是怎么做的
例如 AR stall：
dsram_arready_enable = 0;

等：
mem_arvalid == 1

后记住：
ARADDR
ARLEN

然后连续 30 cycle：
check1(mem_arvalid,1,...);
check32(mem_araddr,held_addr,...);
check32(mem_arlen,held_len,...);

这是在验证 AXI-like：
VALID 一旦拉起，在 READY 到来前 command payload 必须稳定。

W channel同理会锁：
WDATA
WSTRB
WLAST

所以这个 runner不仅验“最后结果对”，还验 protocol hold behavior。
20. 每拍都会统计 stall
if (mem_arvalid && !mem_arready)
    ar_stall_cycles++;

...

还有：
if (read side stalled && write side stalled)
    simultaneous_rw_stall_cycles++;

这些主要服务 V8。
21. C0～C3 pipeline monitor
这部分很重要。

当前实现把：
C0 ≈ ibuf_rd_en
C1 ≈ ibuf_rd_valid
C2 = c2_valid
C3 = c3_commit_valid

作为 observability point。

每拍统计：
e2e_last_c0_valid_cycles++;

并计算连续 run 长度：
c0_run
c1_run
c2_run
c3_run

这样 V4 可以验证：
pipeline 是否连续
有没有无意义 bubble
各 stage valid count 是否匹配

22. C0 / C1 时为什么直接要求 compute_done==0
例如：
if (dut.ibuf_rd_en)
    check1(dut.compute_done,0,...);

含义是：
Compute 还在 C0/C1 阶段，不可能已经 done。

因为真正 done 必须等：
final C3 commit

这属于全局 invariant。
23. IBUF monitor 怎么重建一个 logical 64-bit entry
这是一个很好理解 runner 的地方。

DUT IBUF 每个 logical entry 是 64-bit。

但物理写是：
第1次 ibuf_we: low32
第2次 ibuf_we: high32

所以 monitor：
ibuf_entry_index =
    (e2e_last_ibuf_writes-1) >> 1;

奇数次 write：
记录 low32
bank
addr

偶数次：
记录 high32

并检查：
low 和 high
必须同一个 bank
必须同一个 addr

最后组成：
e2e_ibuf_entry_low[]
e2e_ibuf_entry_high[]
e2e_ibuf_entry_bank[]
e2e_ibuf_entry_addr[]

这就是 V3.4～8 后面为什么能直接读这些数组。
24. RGB888 额外检查
如果是 RGB：

low32 应该：
byte0 R
byte1 G
byte2 B
byte3 0

high32：
全 0

所以 monitor当场检查：
rgb_lane3_zero
rgb_high_half_zero

不是等最终卷积结果。

这个非常有价值，因为即使 invalid IC masking 最终让 output 恰好正确，Buffer 里脏数据仍然会被抓。
25. WBUF monitor
每次：
dut.wbuf_we

都会：
wbuf_writes++

第一次还保存：
e2e_first_wbuf_bank_we
e2e_first_wbuf_data[0:7]

给 V3.22 用。

同时有一个公共 checker：
wbuf_bank_we == oc_valid_mask

也就是说 OC tail 时：
不能写 invalid OC bank

26. Load start / done 为什么用边沿计数
例如：
if (dut.input_load_done && !prev_input_load_done)
    input_load_dones++;

因为：
Bias/Input/Weight start
是 held-level request

如果每拍只看：
input_load_start == 1

会把一次 request 数很多次。

所以这里专门：
0→1

算一次 transaction。

这就是：
dut.input_load_start && !prev_input_load_start

27. Weight Load 还检查顺序
当 Weight request第一次拉起：
check1(input_load_entries >= weight_load_entries,...);
check1(input_load_dones >= weight_load_entries,...);

也就是说：
Weight Prefill 不能比对应 Input Prefill 更早。

这是 Controller scheduling invariant。
28. Compute done 的核心 checker
这块是整个 runner 很重要的一部分。

当：
c2_valid && c2_last

时：
check1(compute_done,0,...);

因为 C2 last：
还没真正 commit

真正完成还要到 C3。

然后：
if (compute_done) begin
    check1(c3_commit_valid,1,...);
    check1(c3_last_commit,1,...);
end

反过来：
if (c3_commit_valid && c3_last_commit)
    check1(compute_done,1,...);

所以锁死：
compute_done
⇔
final C3 commit

不是大概“差不多最后几拍”。
29. compute_start 时检查什么
每次真实 Compute launch：
e2e_last_compute_launches++;

然后：
compute_start_ready == 1

这就是之前那个架构 invariant。

还检查：
Input Prefill 已完成

Streaming 模式下：
Weight Prefill 也必须完成

另外：
compute_bank ==
    ((launch_index % ic_blocks) & 1)

就是检查：
CB0 Ping
CB1 Pong
CB2 Ping
CB3 Pong

30. Runner 会自己推导当前应该是哪个 P_TILE
这里很巧。

当 Controller 进入某个关键状态：
main_state_q == 4'd3

并且是刚进入：
prev_main_state != 3

runner 认为：
一个新的 output tile context 开始了。

然后根据：
tile_ordinal

独立计算：
expected OC block
expected tile index
expected tile OH
expected tile OW
expected tile H/W
expected OC mask

例如：
OH×OW=4×8
P_TILE=2×4
Cout=16

tile 序列预期：
OC block0:
tile(0,0)
tile(0,4)
tile(2,0)
tile(2,4)

OC block1:
再来同样四个

然后和 DUT live context逐项比。

所以 Controller tile scheduler 出错，不需要等最终 Golden，现场就能报。
31. Postprocess monitor
当进入：
MAIN_POSTPROCESS

时：
e2e_last_postprocess_entries++;

第一次还保存：
e2e_last_post_psum00

给某些 V4 case检查。

同时观察：
postprocess_obuf_bank

如果前后 tile换 bank：
obuf_bank_switches++

所以 V3/V5 可以验证 Ping/Pong 是否真的使用。
32. Store snapshot checker 是这个 runner 里很强的一块
每次：
output_store_start

runner独立根据：
store_ordinal

算出：
这次应该 Store 哪个 OC block
哪个 P_TILE
tile oh/ow
tile h/w
oc_valid_mask

然后和：
dut.output_store_xxx

比较。

这非常关键，因为架构 Freeze 是：
Store 必须使用 OBUF bank snapshot context，不能使用当前 live Controller context。

所以一旦 DUT 偷懒拿当前：
current_p_tile_xxx

在 overlap 时很容易 FAIL。
33. 为什么还要把 Store context 保存到 *_hold
一旦 Store START：
store_bank_hold
store_oc_base_hold
store_oh_hold
...

全部 latch 到 TB local variable。

后面整个 Store 期间不断检查：
context不能变化

这就是：
store_bank_context_stable
store_oc_context_stable
...

所以不仅 START 当拍 snapshot 对。

还要求：
Store busy 期间 snapshot 不能被 Controller 下一 tile 覆盖。

34. AWADDR 也独立重算
每个真实 AW handshake：
mem_awvalid && mem_awready

runner计算：
expected_aw_addr =
    output_base +
    ((((oc_block * OH +
        tile_row) * OW +
        tile_col) * 8));

其实对应布局：
[OC_BLOCK][OH][OW][8]

而：
expected_aw_len = store_w_hold * 2;

因为每个 P：
64 bit
= 2 × 32-bit W beat

例如 tile width=4：
AWLEN expected = 8 beats

35. 每个 Store 必须恰好有 tile_h 个 row burst
store_expected_aw_rows = expected_tile_h;

每个 AW：
store_aw_rows_seen++

Store done 时：
check32(store_aw_rows_seen,
        store_expected_aw_rows,...);

所以少一 row、多一 row，都能抓。
36. Producer / Consumer bank isolation
如果：
Store 正在读某个 OBUF bank

而 Postprocess：
dut.obuf_we

则：
obuf_wbank != store_bank_q

必须成立。

这就是：
Producer 不得覆盖 Consumer 正在 Store 的 bank

37. 两个 OBUF 都 busy 时
obuf_busy_q == 2'b11

runner：
full_obuf_wait_count++

并检查：
postprocess_start == 0

也就是：
没 free bank 时，Controller 必须停，不能硬覆盖。

这是 V5.28 的核心底层 invariant。
38. overlap counters
每拍看 subsystem FSM：
Read Worker busy
Compute Sequencer busy
Write Worker busy
Requant busy

统计：
Read + Write
Compute + Store
PP + Store
Load + Compute + Store

例如：
if (rd_busy && compute_busy && wr_busy)
    triple_overlap++;

这些计数本身不决定 PASS。

它们给 V5：
“你说 Triple Concurrency，
那我就要求 triple_overlap > 0”

39. 为什么每拍最后要保存 prev_*
例如：
prev_input_load_start = dut.input_load_start;

这是给下一拍：
edge detection

用的。

还有：
prev_main_state

用来识别：
刚进入某个 state

而不是在那个 state 里每拍都计一次。
40. 主 loop 什么时候结束
条件：
while (npu_done != 1 && timeout < 200000)

也就是说 job 完成必须看到：
npu_done

如果超时：
$fatal(...)

还会打印：
main_state
rd_state
wr_state

便于看卡在哪里。
41. Job 结束以后不是马上只看 output
它先做一大堆 structural count check。

例如：
exact_tile_count
exact_postprocess_count
exact_store_count
exact_compute_launch_count

这是非常重要的。

因为只做最终 Golden 的话可能出现这种 bug：
某个 tile算两次
某个 tile漏算
但碰巧最后 memory 被后一次覆盖成正确

Golden 可能没发现。

Exact transaction count会发现。
42. Compute launch 数应该是多少
expected_tiles * ic_blocks

因为：
每个 output tile
要遍历所有 C_BLOCK

例如：
8 output tiles
Cin=16 => 2 CB

应该：
16 次 compute_start

43. Input load 次数也是 tiles × C_BLOCK
exact_input_load_count =
expected_tiles * ic_blocks

因为当前调度每个：
OC_TILE × P_TILE × C_BLOCK

都要有 Input data。
44. Bias load 次数却只是 oc_blocks
bias_load_entries == oc_blocks

因为：
每个 OC_TILE load 一次 Bias

不需要每个 P_TILE 重载。

这正是 count checker可以抓 Controller 调度错误的地方。
45. Weight load 次数是 Streaming / Residency 最大差异
Streaming：
weight_load_entries ==
expected_tiles * ic_blocks

即：
每个 P_TILE 都重新 load weights

Residency：
weight_load_entries ==
oc_blocks * ic_blocks

即：
每个 OC_TILE建立一次 resident set
后续 P_TILE reuse

这也是 V7.37 为什么我们要让它至少有两个 P_TILE。

如果只有一个 P_TILE：
两种模式 load 次数几乎没区别

就测不出 reuse。
46. WBUF write 数怎么推
expected_wbuf_writes =
    weight_load_entries * 8 * kh * kw;

注意这里一笔 wbuf_we 是：
8个 OC bank 同拍写

所以不是再乘 OC 8。

比如：
K3x3

每个 C_BLOCK：
8 IC × 9 kernel
= 72 次 WBUF row write

47. OBUF write 总数
oh_v * ow_v * oc_blocks

因为每个：
output spatial P
×
OC block

产生一条 64-bit OBUF entry。

例如：
OH×OW=4×8 = 32 P
Cout=16 => 2 OC blocks

应该：
64 次 OBUF write

48. Store W beat 数
2 * oh * ow * oc_blocks

因为每个 OBUF entry：
low32
high32

固定 2 beat。

即使 OC tail：
仍然两 beat
只是 WSTRB mask不同

49. 最后才是软件 Golden
这部分就是：
真正从数学定义重新算卷积

四重/六重循环：
OC_BLOCK
OH
OW
OC lane

然后里面：
IC
KH
KW

每个 output：
sum_v += input * weight;

Padding 坐标：
超出 input
→ 不累加

然后：
expected_v =
    tb_requant_ref(sum_v,bias,mul,shift);

50. 最后的 output 是从哪里读
不是从 DUT 内部 OBUF。

而是：
u_dsram_model.mem[]

即真正 Store 结束后的 DSRAM。

地址重新按：
[OC_BLOCK][OH][OW][8]

计算。

所以这条 Golden 覆盖整条链：
Input Load
Weight Load
Compute
Bias
Requant
OBUF
Store

任意一层错，理论上都会造成 memory output 不匹配。
51. 为什么它既做 structural check 又做 Golden
这是 run_e2e_conv_core() 最值得理解的一点。

如果只做 Golden：
结果错了
但不知道是哪里错

如果只做 structural：
所有 transaction 数对
不代表 MAC 数值对

所以它同时做：
结构正确性
+
数值正确性

例如：
compute_start count错
→ structural fail

Store AWADDR错
→ Store checker fail

MAC算错
→ Golden fail

Padding访问DSRAM
→ R beat count fail

OBUF bank覆盖
→ isolation fail

定位速度会高很多。
52. 最后恢复 TB 环境
跑完以后：
dsram_random_r_gaps = 0;
dsram_random_w_stalls = 0;
ready/valid enable = 1;

避免这个 testcase 的 timing stress污染下一个 testcase。

然后等 Controller：
MAIN_DONE
→ MAIN_IDLE

最多 20 negedge。

最后：
check_job_recycled_idle(...)

确保：
busy=0
worker idle
ownership cleaned

这样才能安全支持：
下一 run 不 reset

53. finish_after_run_v
最后：
if (finish_after_run_v != 0)
    finish_test(test_id);

普通 wrapper：
=1

直接结束 testcase。

但 V3/V4/V5 某些 case：
=0

因为 run_e2e_conv_core() 跑完以后还要：
check e2e_last_xxx

例如：
overlap count
first WBUF data
bank switch
post PSUM

再由外层：
finish_test()

收尾。
你可以把整个 task 压缩成这张图
参数
 │
 ▼
计算卷积几何
 │
 ├── IC/OC blocks
 ├── P_TILE 数
 ├── Input Union
 ├── 预期 transaction 数
 └── Residency 是否应生效
 │
 ▼
构造 DSRAM
 │
 ├── Input
 ├── Weight
 └── Bias
 │
 ▼
MMIO 配置
 │
 ▼
START
 │
 ▼
────────── 运行期监控 ──────────
 │
 ├── AXI-like stall/hold
 ├── Load start/done
 ├── C0/C1/C2/C3
 ├── compute_start
 ├── Tile scheduling
 ├── IBUF/WBUF/OBUF write
 ├── Postprocess
 ├── Store snapshot
 ├── AWADDR/AWLEN
 ├── OBUF ownership
 └── concurrency counters
 │
 ▼
NPU DONE
 │
 ▼
结构计数检查
 │
 ├── tile count
 ├── load count
 ├── compute count
 ├── buffer write count
 └── store transaction count
 │
 ▼
软件 Golden 卷积
 │
 ▼
逐 byte 对比 DSRAM Output
 │
 ▼
恢复 TB 环境
 │
 ▼
回 IDLE

所以你看到它 700 多行，不是因为核心逻辑真的有 700 行难度，而是：
它把一整次 NPU job 的 driver + monitor + scoreboard + protocol checker 都集中在一个 task 里。

真正理解时，最值得先抓住三根主线：
第一根：前半段构造“应该发生什么”

第二根：while loop观察“实际发生什么”

第三根：结尾比较“实际 vs 应该”

一旦按这三根线看，`run_e2e_conv_core()` 就没那么乱了。