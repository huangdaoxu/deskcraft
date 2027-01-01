#!/usr/bin/env bash
# 查两种语言有没有对齐，约半分钟。界面上的中文原文就是键，英文在 lang/en.lproj。
set -euo pipefail
cd "$(dirname "$0")/.."
T=build/tests/lang
rm -rf $T; mkdir -p $T
# 编译器会列出代码里所有能翻译的字符串
swiftc -parse-as-library -target arm64-apple-macosx27.0 -emit-localized-strings -emit-localized-strings-path $T src/*.swift -o $T/app
plutil -convert json -o $T/en.json lang/en.lproj/Localizable.strings
plutil -convert json -o $T/zh.json lang/zh-Hans.lproj/Localizable.strings
python3 -I - $T <<'PY'
import glob, json, re, sys
T = sys.argv[1]
load = lambda p: json.load(open(p, encoding="utf-8"))
chinese = re.compile(r"[\u4e00-\u9fff]")
holes = lambda s: sorted(re.findall(r"%(?:\d+\$)?(?:@|lld|lf)", s))
keys, places = set(), set() # places：哪个文件哪一行有哪句
for f in glob.glob(T + "/*.stringsdata"):
    d = load(f)
    for e in (e for t in d["tables"].values() for e in t):
        keys.add(e["key"]); places.add((d["source"].split("/")[-1], e["location"]["startingLine"], re.sub(r"%(lld|lf|@)", "%@", e["key"])))
en, zh = load(T + "/en.json"), load(T + "/zh.json")
bad = []
bad += [f"没有英文：{k}" for k in sorted(keys - en.keys()) if chinese.search(k) or k in zh]
bad += [f"代码里已经没有这句：{k}" for k in sorted(en.keys() - keys)]
bad += [f"英文里还有中文：{v}" for v in en.values() if chinese.search(v)]
bad += [f"占位符对不上：{k}" for k, v in en.items() if chinese.search(k) and holes(k) != holes(v)]
# 界面上的中文忘了写成能翻译的样子。日志、诊断和假数据不用翻译，那几行标着「日志」
inside = r"\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)"
for f in sorted(glob.glob("src/*.swift")):
    for n, line in enumerate(open(f, encoding="utf-8"), 1):
        if re.search(r"Trace\.|NSLog|why = |//.*日志$", line.rstrip()): continue
        for m in re.finditer(r'"(?:' + inside + r'|[^"\\]|\\.)*"', re.sub(r"(?<!:)//.*$", "", line)):
            text = re.sub(inside, "%@", m.group(0)[1:-1]).replace("\\n", "\n").replace('\\"', '"')
            if chinese.search(text) and (f[4:], n, text) not in places and text not in zh.values(): bad.append(f"没法翻译：{f}:{n} {m.group(0)}")
print("\n".join(bad) or f"通过 {len(en)} 句都有英文，没有多余的，占位符一致")
sys.exit(1 if bad else 0)
PY
