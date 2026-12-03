// ring buffer for limited trace record storage:
#include <stdbool.h>
#include <stdio.h>
#include <cpu/cpu.h>

#define MAX_LOGBUF 512
#define MAX_LOGAMT 300
#define I_RING_BUF_LOGFILE "i_ring_buf_log.txt"

typedef struct {
    char ring_buf[MAX_LOGAMT][MAX_LOGBUF]; 
    int amt;
} I_ring_buf;

void i_ring_buf_logout(I_ring_buf* i_ring_buf);
