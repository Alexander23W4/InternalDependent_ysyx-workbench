## APB总线

input         in_psel,    // APB 选择信号，表示当前设备被选中
input         in_penable, // APB 使能信号，表示传输阶段有效

input  [2:0]  in_pprot,   // APB 保护位，通常用于权限/安全信息

input         in_pwrite,  // 1=写，0=读

input  [31:0] in_paddr,   // APB 地址总线

input  [31:0] in_pwdata,  // APB 写数据总线
input  [3:0]  in_pstrb,   // 写字节掩码，控制 4 个字节是否写入

output [31:0] in_prdata,  // APB 读数据总线

output        in_pready,  // APB 传输准备好，表示当前传输已完成
output        in_pslverr, // APB 错误标志，1 表示访问错误


第1拍：PSEL=1, PENABLE=0     → Setup
第2拍：PSEL=1, PENABLE=1     → Access 保持
数据和地址一直维持直到收到 pready