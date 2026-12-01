Memory map：

| 地址范围                        | 大小    | 模块              | 用途                               |
| --------------------------- | -----:| --------------- | -------------------------------- |
| `0x0000_0000 ~ 0x0000_0FFF` | 4 KB  | Boot ROM        | Reset 后启动代码                      |
| `0x0001_0000 ~ 0x0001_FFFF` | 64 KB | ISRAM           | Firmware 指令                      |
| `0x1000_0000 ~ 0x1000_FFFF` | 64 KB | DSRAM           | 数据、stack、NPU input/output/weight |
| `0x4000_0000 ~ 0x4000_0FFF` | 4 KB  | NPU MMIO        | NPU 控制/状态寄存器                     |
| `0x4000_1000 ~ 0x4000_1FFF` | 4 KB  | UART MMIO       | 调试输出                             |
| `0x4000_2000 ~ 0x4000_2FFF` | 4 KB  | Flash Ctrl MMIO | CPU 访问 NAND Flash Controller     |

接口：

ROM：用于上电直接运行，只读

```
input  logic        en;
input  logic [31:0] addr;
output logic [31:0] rdata;        //I-side
```

ISRAM：用于 boot code 将 固件 从 nand 读到 isram ，而后 cpu 跳转运行 isram

```
// CPU instruction read port
input  logic        imem_en;
input  logic [31:0] imem_addr;
output logic [31:0] imem_rdata;        //I-side

// Boot write port
input  logic        boot_we;
input  logic [31:0] boot_addr;
input  logic [31:0] boot_wdata;
input  logic [3:0]  boot_wstrb;        //D-side
```

I-side decode/mux：控制 ROM 和 ISRAM 写访问

D-side decode/mux：同时控制 DSRAM，ISRAM 写，NPU 以及 nandflash ctrl 访问

```
Data Side
dmem_read
dmem_writ   
dmem_addr
dmem_wdata
dmem_wstrb
dmem_rdata
dmem_ready
```

整个 Interconnect 的架构如下：

                         CPU
                ┌─────────┴─────────┐
                │                   │
             I-side              D-side
                │                   │
         I-Interconnect       D-Interconnect
          ┌─────┴─────┐      ┌─────┼─────┬─────┐
          │           │      │     │     │     │
      Boot ROM      ISRAM  DSRAM  ISRAM  NPU  Flash
                    Read          Write       Controller



# 一、Rom

采用 **32-bit word、同步 1-cycle read**，只有读通道

地址范围 `0x0000_0000 ~ 0x0000_0FFF`

保存固件 boot code，用于上电运行，接收来自 I_interconnect 的 read cmd，并在下一拍吐出 rdata

Reset 后 CPU 从 `0x0000_0000` 开始执行 Boot ROM；Bootloader 将 NAND Flash 中的 firmware 搬入 ISRAM，完成后跳转到 `0x0001_0000`，CPU 开始从 ISRAM 执行 firmware。

test case：

| Case          | flow                    | 验证目的                           |
| ------------- | ----------------------- | ------------------------------ |
| Case 1：基本读取   | `en=1`，访问 `0x0000_0000` | 正确读出 `boot_rom.hex` 第 0 个 word |
| Case 2：连续读取   | 连续访问 `0x0、0x4、0x8、0xC`  | 每个地址对应正确 word，支持连续每拍读          |
| Case 3：同步读时序  | posedge 前给出 `en + addr` | 数据在该 posedge 后更新               |
| Case 4：`en=0` | 关闭 `en` 并改变地址           | `rdata` 保持上一次读取值               |
| Case 5：初始状态观察 | 尚未发生任何有效读取              | `rdata=X`                      |



# 二、ISRAM

读写双通道

写通道用于 Boot 阶段，Bootloader 从 NAND/Flash Controller 获得 firmware 后，将 Firmware 通过 D_interconnect 写到 ISRAM，

读通道用于 Running 阶段，CPU 从 Rom 跳转到 ISRAM 后，通过 I_interconnect 读取指令

由于使用场景的固定，ISRAM 被设计成不允许同时读写同一地址，会读取到旧数据

test case：

| Case    | flow                         | 验证目的                    |
| ------- | ---------------------------- | ----------------------- |
| Case 1  | `w_strb=1111` 写 `0x11223344` | 完整 32-bit 写入            |
| Case 2  | `w_strb=0001`                | 只修改 `[7:0]`             |
| Case 3  | `w_strb=0010`                | 只修改 `[15:8]`            |
| Case 4  | `w_strb=0100`                | 只修改 `[23:16]`           |
| Case 5  | `w_strb=1000`                | 只修改 `[31:24]`           |
| Case 6  | 写不同 word 地址                  | 不影响原地址内容                |
| Case 7  | 连续同步读取                       | 地址映射和数据正确               |
| Case 8  | `r_en=0`                     | `r_data` 保持             |
| Case 9  | 同地址同时 Read/Write             | 观察 Read-During-Write 行为 |
| Case 10 | 初始状态                         | `r_data=X`              |



# 三、I_interconnect

接收 CPU IF 发来的 read cmd，根据 addr 与 Memory map 比较，来选择转发给 Rom 或 ISRAM

寄存 选择结果，在下一拍来临的时候，选择来自 Rom 或 ISRAM 的 rdata 转发给 CPU IF

对于非法地址，忽略 cmd，不返回 error

test case：

| Case                         | flow             | 验证目的                        |
| ---------------------------- | ---------------- | --------------------------- |
| Case 1：Boot ROM 地址           | `0x0000_xxxx`    | `bootrom_en=1, isram_en=0`  |
| Case 2：Boot ROM addr routing | 给定 CPU 地址        | `bootrom_addr == imem_addr` |
| Case 3：Boot ROM response     | TB 给 ROM 固定数据 A  | `imem_rdata=A`              |
| Case 4：ISRAM 地址              | `0x0001_xxxx`    | `isram_en=1, bootrom_en=0`  |
| Case 5：ISRAM addr routing    | 给定 CPU 地址        | `isram_addr == imem_addr`   |
| Case 6：ISRAM response        | TB 给 SRAM 固定数据 B | `imem_rdata=B`              |
| Case 7：`imem_en=0`           | 地址仍然有效           | 两个 memory `en` 都为 0         |
| Case 8：非法地址                  | 如 `0x2000_0000`  | 两个 memory 都不选中              |
| Case 9：非法 response           | 非法地址 request     | 返回默认 `0x00000013` NOP       |
| Case 10：ROM→ISRAM            | 连续两拍访问不同 region  | response 不串                 |
| Case 11：ISRAM→ROM            | 反方向连续切换          | response 不串                 |



联调验证 I_interconnect，Rom，ISRAM：通过 I_interconnect 直接控制 Rom，ISRAM 访问操作

| step | 验证内容                                        |
|:----:| ------------------------------------------- |
| 1    | 通过 Interconnect 实际读取 Boot ROM 第一个 word      |
| 2    | Boot ROM 连续地址读取                             |
| 3    | 预先通过 ISRAM write port 写入 firmware-like 数据   |
| 4    | CPU I-side 地址切换到 `0x0001_0000`              |
| 5    | 通过 Interconnect 实际读取 ISRAM                  |
| 6    | ISRAM 连续取指式读取                               |
| 7    | Boot ROM → ISRAM back-to-back region switch |
| 8    | 检查最终 `imem_rdata` 来自正确 physical memory      |

遇到的一些问题：仅记录一下，都是无关痛痒的小问题

| 问题                                   | 处理                                            |
| ------------------------------------ | --------------------------------------------- |
| `$readmemh` 找不到 `boot_rom.hex`       | 不复制多份 HEX；后续统一仿真路径/初始化文件管理                    |
| ROM/ISRAM 初始 `rdata=X`               | 不初始化，系统通过 valid 保证不使用无效数据                     |
| ISRAM same-address R/W 返回 old data   | 不加 bypass，系统不依赖该行为                            |
| 返回的 rdata 不是上一拍 detect 的，而是下一个 流水地址的 | request 时记录 `resp_sel`，下一拍用于 response routing |



四、DSRAM

地址：0x1000_0000 ~ 0x1000_FFFF，用于数据存储器，本系统用于存放

```
Firmware 的普通数据
Input Feature Map
Weight
Bias
NPU Output
CPU 普通 load/store 数据
```

host 有两个：CPU ，NPU，双端口读写

Port A：CPU 通过 D-Interconnect 访问 DSRAM，接口为：

```

```

Port B：用于 NPU boost read write Input，Weight，Output 等





五、D_interconnect
