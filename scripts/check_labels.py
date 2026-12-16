import json
from pathlib import Path
rows=json.loads(Path("TarkastusSite/Resources/site-labels.json").read_text())
assert set(rows)==set("en fi sv nb da et lv lt ru fr es it de pl pt cs ro hu el sk bg hr sl uk is nl".split())
assert all(len(row)==394 and all(isinstance(s,str) and s.strip() for s in row) for row in rows.values())
print("394 labels in 25 suite languages plus Icelandic")
