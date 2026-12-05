## FLASH

# W25Q128JV

# 片间引脚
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