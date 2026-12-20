"""Sample process RSS and CPU plus system-wide GPU counters. Never inspects windows or input."""
from pathlib import Path
import math
import re
import subprocess
import sys
import time

def output(*args):
    return subprocess.check_output(args, text=True)

def report(label, values):
    if not values:
        return
    values.sort()
    percentiles = (values[math.ceil(q*len(values))-1] for q in (0.5, 0.95, 1))
    print(label, f"n={len(values)}", "p50/p95/max", *(round(v, 2) for v in percentiles))

rss, cpu, gpu = [], [], []
path = str(Path.home()/"Applications/WhisperMouse.app/Contents/MacOS/WhisperMouse")
print(output("sysctl", "vm.swapusage").strip())
print(output("memory_pressure", "-Q").splitlines()[-1])
for i in range(int(sys.argv[1]) if len(sys.argv)>1 else 20):
    table = []
    for line in output("ps", "-A", "-o", "pid=,ppid=,%cpu=,rss=,comm=").splitlines():
        p, parent, usage, kb, binary = line.split(maxsplit=4)
        table.append((int(p), int(parent), float(usage), float(kb)/1024, binary))
    root = [row for row in table if row[-1] == path]
    if len(root) != 1:
        raise SystemExit("Run one installed copy.")
    rows = root+[r for r in table if r[1]==root[0][0]]
    cpu.append(sum(r[2] for r in rows))
    rss.append(sum(r[3] for r in rows))
    match = re.search(r'"Device Utilization %"=(\d+)', output("ioreg","-r","-c","IOAccelerator","-d","1"))
    if match:
        gpu.append(float(match[1]))
    time.sleep(0.5)
report("Process + children RSS MiB",rss)
report("CPU % of one core",cpu)
report("Whole system GPU %",gpu)
print(output("sysctl","vm.swapusage").strip())
