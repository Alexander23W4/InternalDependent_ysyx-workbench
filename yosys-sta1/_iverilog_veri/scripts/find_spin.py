#!/usr/bin/env python3
# 找出 VCD 里"在同一个时间戳内反复变化"的信号 —— 也就是 iverilog 卡住时在不停转的那几根线。
# 用法:  python3 scripts/find_spin.py wave.vcd [topN]
import sys, re, collections

vcd = sys.argv[1] if len(sys.argv) > 1 else 'wave.vcd'
topn = int(sys.argv[2]) if len(sys.argv) > 2 else 15

txt = open(vcd, errors='ignore').read()

# ---- 1) header: 建立 vcd id -> 完整信号名 ----
names, scope = {}, []
for line in txt.split('\n'):
    m = re.match(r'\$scope module (\S+)', line)
    if m:
        scope.append(m.group(1)); continue
    if line.startswith('$upscope'):
        if scope: scope.pop()
        continue
    m = re.match(r'\$var \S+ (\d+) (\S+) (\S+)', line)
    if m:
        names[m.group(2)] = '.'.join(scope + [m.group(3)])
    if line.startswith('$enddefinitions'):
        break

# ---- 2) body: 每个时间戳内每个 id 变化次数 ----
cur, stats, nts = None, collections.defaultdict(collections.Counter), 0
for line in txt.split('\n'):
    if line.startswith('#'):
        cur = line[1:].strip(); nts += 1; continue
    if cur is None or not line:
        continue
    m = re.match(r'^[01xz](\S+)$', line) or re.match(r'^b[01xz]+\s+(\S+)$', line)
    if m:
        stats[cur][m.group(1)] += 1

if not stats:
    print("VCD 里没有任何值变化记录（文件可能被截断/只写了一次初值）")
    sys.exit(0)

print(f"时间戳个数: {nts}   最后一个时间戳: #{list(stats)[-1]}")
# 找"单时间戳内变化最多"的那个时间戳
worst = max(stats, key=lambda t: sum(stats[t].values()))
print(f"最繁忙的时间戳: #{worst}  (该时刻内共 {sum(stats[worst].values())} 次值变化)")
print(f"== 该时间戳内反复变化的信号 top{topn} ==")
for vid, c in stats[worst].most_common(topn):
    print(f"  {c:8d}  {names.get(vid, vid)}")
