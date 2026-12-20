#!/usr/bin/env python3
import re, sys, xml.etree.ElementTree as ET
path, pattern = sys.argv[1], sys.argv[2]
index = int(sys.argv[3]) if len(sys.argv) > 3 else 0
rx = re.compile(pattern, re.S | re.M)
hits = []
for node in ET.parse(path).iter("node"):
    label = (node.get("text") or "") + "\n" + (node.get("content-desc") or "")
    if rx.search(label):
        m = re.findall(r"\d+", node.get("bounds", ""))
        if len(m) == 4:
            x1, y1, x2, y2 = map(int, m)
            if x2 > x1 and y2 > y1:
                hits.append(((x1 + x2) // 2, (y1 + y2) // 2))
if len(hits) <= index:
    sys.exit(1)
print(*hits[index])
