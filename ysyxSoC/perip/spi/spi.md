## FLASH

# W25Q128JV

# SPI控制器   APB -> SPI控制器 -> SPI
spi控制器选用wisbone做过渡总线
先把  APB->wisbone
再把  wisbone->spi

spi控制器(spi master)有片选的职责, 驱动多个slave(spi-slave, flash...)


# 片间引脚 SPI    最少 6个通信引脚(可以复用reset hold等逻辑) + 2个电源引脚     支持多种SPI传输
这些是 SPI 控制器和 W25Q128JV Flash 之间的 6 根信号线。
`CLK` 和 /CS 负责时序与片选，`IO0`～`IO3` 的用途取决于使用普通 SPI、Dual SPI 还是 Quad SPI。

信号	     中文	              作用
CLK	        串行时钟	        由 SPI 控制器输出，规定双方什么时候发送、采样数据。
/CS	        片选	            控制器拉低它，选中这颗 Flash 并开始一次通信。拉高后，Flash 释放数据线。`/` 表示低电平有效。
IO0 / DI	数据输入／数据线 0	  普通 SPI 下，控制器 → Flash，传命令、地址和要写入的数据。接控制器的 MOSI。
IO1 / DO	数据输出／数据线 1	  普通 SPI 下，Flash → 控制器，返回读取的数据或状态。接控制器的 MISO。
IO2 / /WP	数据线 2／写保护输入	在引脚配置为 /WP 时用于硬件写保护。Quad SPI 中复用为数据线。
IO3 / /HOLD	数据线 3／暂停输入	   在引脚配置为 /HOLD 时可暂停当前 SPI 通信。部分封装和配置下也可作 /RESET。Quad SPI 中复用为数据线。


DI 和 DO 是站在 Flash 的角度命名的，所以控制器的 MOSI 接 Flash 的 DI，Flash 的 DO 接控制器的 MISO。mouser.com
读 Flash 时，Dual 和 Quad 有什么区别？
读取方式	Flash 返回数据用哪些线	返回 1 字节需要的时钟周期
普通 SPI	IO1	8
Dual SPI	IO0、`IO1` 并行	4
Quad SPI	IO0～`IO3` 并行	2

# SPI控制器(APB->SPI_mater部分)具体实现

要实现XIP状态机
如果是APB总线传来的地址paddr是flash地址, 则启动XIP状态机 配置flash寄存器和flash交互

寄存器	CPU 可访问的 APB 地址	     XIP 状态机怎么用
DIV	    0x1000_1014	             写 1，配置 SPI 时钟分频。
SS	    0x1000_1018	             写 1 选中 spi_ss[0] 对应的 Flash，传输完写 0 释放片选。
TX_1	0x1000_1004	             写入 0x03 读命令和 24 位 Flash 地址，共 32 位。
TX_0	0x1000_1000              写 0。发送命令和地址后，控制器继续输出 32 个时钟，让 Flash 返回数据。
CTRL	0x1000_1010	             写 0x0000_0140，设置传输长度为 64 位并置位 GO。随后观察 GO 清零，判断传输结束。
RX_0	0x1000_1000              读回 Flash 返回的 32 位数据，调整字节顺序后交给 APB。


将需要发送给flash颗粒的命令设置到SPI master的TX寄存器中

设置除数DIV寄存器

设置SS寄存器, 选择flash颗粒作为slave, 其slave编号为0

设置控制寄存器:
CHAR_LEN - 由于读命令的长度共32位, 且需要读出32位数据, 因此传输长度应为64位
Rx_NEG和Tx_NEG - 需要根据slave的相关文档进行设置
LSB - 需要根据slave的相关文档进行设置, 在必要情况下, 读出的数据可通过软件调整其尾端
IE - 目前我们不使用中断功能
ASS - 是否设置均可, 但需要与软件协同考虑

位	    字段	        含义	                                       
[31:14]	保留	      保留位	
[13]	ASS	        0 由 SS 寄存器手动控制片选。`1` 由 SPI 核在传输期间自动拉低片选。
[12]	IE	        1 时，传输完成产生中断。	
[11]	LSB	        0 最高位先传（MSB first）。`1` 最低位先传。	
[10]	Tx_NEG	    0 在 SCK 上升沿更新 MOSI。`1` 在下降沿更新 MOSI。      1	
[9]	    Rx_NEG	    0 在 SCK 上升沿采样 MISO。`1` 在下降沿采样 MISO。	   0
[8]	    GO_BSY	     写 1 启动。读到 1 表示忙，传输结束后硬件自动清零。	配置时 0，启动时 1
[7]	    保留	     保留位	
[6:0]	CHAR_LEN	一次传输的总位数。在这版 SPI 核里，`0` 编码为 128 位。	7'd64，即 0x40

轮询控制寄存器中的完成标志, 直到SPI master完成数据传输
从SPI master的RX寄存器中读出slave返回的数据

事实上, SPI master还支持中断通知模式, 
设置控制寄存器的IE位后, SPI master在传输结束后将会发出中断信号, XIP模式的状态机可以通过等待这个中断信号来等待SPI master传输完成. 