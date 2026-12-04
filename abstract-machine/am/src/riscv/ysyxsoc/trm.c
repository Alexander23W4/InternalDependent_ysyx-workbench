#include <am.h>
#include <klib-macros.h>
#include "ysyxsoc.h"

extern char _heap_start, _heap_end;
int main(const char *args);

Area heap = RANGE(&_heap_start, &_heap_end);      // 这里正式定义 heap 堆区, 然后malloc使用
static const char mainargs[MAINARGS_MAX_LEN] = TOSTRING(MAINARGS_PLACEHOLDER);     // defined in CFLAGS 


void init_uart(void) {
    *(volatile uint8_t *)(YSYXSOC_SERIAL_ADDR + 3) = 0x80;  // LCR: DLAB = 1    line control register, 打开除数锁存访问模式

    // 写除数
    *(volatile uint8_t *)(YSYXSOC_SERIAL_ADDR + 0) = 0x01;  // DLL
    *(volatile uint8_t *)(YSYXSOC_SERIAL_ADDR + 1) = 0x00;  // DLM

    *(volatile uint8_t *)(YSYXSOC_SERIAL_ADDR + 3) = 0x03;  // LCR: 8N1  恢复正常模式, 设置字符长度为8bit, 一位停止位(bit2=0), 无校验位(bit3=0)
    // ⭐: 8N1的具体含义: 8N1 = 8 位数据位、No parity（无校验）、1 位停止位
    // 空闲(1) ─ 起始位(0) ─ D0 D1 D2 D3 D4 D5 D6 D7 ─ [校验位] ─ 停止位(1) ─ 空闲(1)
}

void putch(char ch) {
  while (!(*(volatile uint8_t *)(YSYXSOC_SERIAL_ADDR + 5) & 0x20));  
  *(volatile uint8_t *)(YSYXSOC_SERIAL_ADDR + 0) = ch;               
} 



void halt(int code) {
  asm volatile("ebreak");   // 这里的code传入比如main函数的ret, 存在a0, ebreak来判断这个
  while (1);   // 防止halt函数返回, 如果ebreak没有正确执行, 程序会卡死在这里
}

void _trm_init() {
  init_uart();    // 由于这里输出到 CML 的 uart 是属于 TRM, 所以在这里init, 不在 ioe_init() 初始化
  int ret = main(mainargs);
  halt(ret);
}


/*
SPI master 的设备寄存器(ysyxSoC/perip/spi/rtl/spi_top.v, 字偏移 = in_paddr[4:2]):

    +0x00 TX_0 / RX_0     +0x04 TX_1 / RX_1     +0x08 TX_2 / RX_2     +0x0c TX_3 / RX_3
    +0x10 CTRL            +0x14 DIVIDER         +0x18 SS

CTRL 位(spi_defines.v):
    [6:0]  CHAR_LEN   [8] GO   [9] RX_NEG   [10] TX_NEG   [11] LSB   [12] IE   [13] ASS

⚠ spi_top.v 写 CTRL 的实现是:
      if (wb_sel_i[0]) ctrl[7:0] <= wb_dat_i[7:0] | {7'b0, ctrl[0]};
  也就是 CHAR_LEN 的最低位只能被"置 1"、清不掉, 所以写进去的 CHAR_LEN 只能一直是偶数
  或一直是奇数, 中途换奇偶会出问题. 我们固定用 64(偶数)。

⚠ 实测: CHAR_LEN 就是"实际传输的位数"本身(不是位数减一), 而且是从 data[CHAR_LEN-1]
  开始发. 所以 64 位传输要写 CHAR_LEN = 64, 发送的首位是 data[63] = TX_1 的最高位。

⚠ SS 是"写 1 选中": spi_top.v 里 ss_pad_o = ~ss (ASS=0 时), 所以 SPI_SS = 1<<0
  会把 flash(spi.ss[0]) 的片选拉低。

⚠ 接收到的 32 位数据落在 data[31:0], 从 RX_0 读出来。但 flash 颗粒(flash.v)在往外吐
  数据之前先做了一次字节翻转:
      wire [31:0] data_bswap = {rdata[7:0], rdata[15:8], rdata[23:16], rdata[31:24]};
  也就是线上是"低字节先出、每个字节内部 MSB 先出"。master 用 MSB first 收完, 拿到的是
  字节序相反的 32 位, 需要软件再翻一次(讲义里说的"读出的数据可通过软件调整其尾端")。
*/





