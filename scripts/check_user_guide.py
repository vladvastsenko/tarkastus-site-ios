import re, json
from pathlib import Path
src = Path("TarkastusSite/SiteUserGuide.swift").read_text()
expected = set("en fi ru sv nb da et lv lt de fr es it pl nl pt cs sk hu ro bg hr sl el uk is".split())
for key in ["instructions", "names", "pickerLabels"]:
    match = re.search(r"private static let " + key + r": .*? = \[(.*?)\]\n    private", src, re.S)
    assert match, key
    rows = json.loads("{" + match.group(1) + "}")
    assert set(rows) == expected, (key, set(rows) ^ expected)
    for code, value in rows.items():
        values = value if isinstance(value, list) else [value]
        assert all(isinstance(v, str) and v.strip() for v in values), (key, code)
        if key == "instructions":
            assert len(values) >= 3, code
print(f"Offline iOS quick-start guide: {len(expected)} languages")
