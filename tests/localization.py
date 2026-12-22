"""Check translations, interpolation arity and literal references, including in multiline Swift calls."""
import json, re, pathlib
root = pathlib.Path(__file__).resolve().parents[1] / 'mac'
strings = {}
for source in sorted((root / 'i18n').glob('*.json')):
    for key, pair in json.loads(source.read_text()).items():
        assert len(pair) == 2 and all(v.strip() for v in pair), key
        assert all(v.count('%@') == key.count('%@') for v in pair), key
        assert strings.get(key, pair) == pair, key
        strings[key] = pair
missing = set()
for file in root.glob('*.swift'):
    for literal in re.findall(r'\bL\(\s*("(?:\\.|[^"\\])*")', file.read_text()):
        key = json.loads(literal)
        if key not in strings:
            missing.add(key)
assert not missing, missing
print(f'PASS {len(strings)} keys in Simplified Chinese, Traditional Chinese and English')
