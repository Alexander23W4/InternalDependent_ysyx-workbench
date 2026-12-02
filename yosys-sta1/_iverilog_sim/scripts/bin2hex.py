#!/usr/bin/env python3
# 把原始二进制镜像转成 $readmemh 用的 hex (@00000000 起, 每行 16 字节)
import sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
with open(dst, 'w') as f:
    f.write('@00000000\n')
    for i in range(0, len(data), 16):
        f.write(' '.join(f'{b:02x}' for b in data[i:i+16]) + '\n')
print(f"[bin2hex] {src} -> {dst} ({len(data)} bytes)")
