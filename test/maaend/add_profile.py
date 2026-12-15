"""Add a second PlayCover profile to a staged MaaEnd release, preserving task availability."""
import copy
import json
import sys
from pathlib import Path

import json5

root = Path(sys.argv[1])
profile = "PlayCover-SCK"


def extend(item):
    count = 0
    if isinstance(item, list):
        return sum(extend(child) for child in item)
    if not isinstance(item, dict):
        return 0
    names = item.get("controller")
    if isinstance(names, list) and "PlayCover" in names and profile not in names:
        names.insert(names.index("PlayCover") + 1, profile)
        count += 1
    return count + sum(extend(child) for child in item.values())


def dump(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False, indent=4) + "\n", encoding="utf8")


interface = root / "interface.json"
config = json5.loads(interface.read_text(encoding="utf-8-sig"))
controllers = config["controller"]
legacy = next(c for c in controllers if c["name"] == "PlayCover")
sck = copy.deepcopy(legacy)
sck["name"] = profile
sck["label"] = "PlayCover-SCK"
sck["playcover"]["screencap"] = "ScreenCaptureKit"
controllers.insert(controllers.index(legacy) + 1, sck)
count = extend(config)
dump(interface, config)
for path in (root / "tasks").rglob("*.json"):
    text = path.read_text(encoding="utf-8-sig")
    if '"PlayCover"' not in text:
        continue
    doc = json5.loads(text)
    added = extend(doc)
    if added:
        count += added
        dump(path, doc)
print("PlayCover-SCK task/option controller lists extended:", count)
assert count > 0
