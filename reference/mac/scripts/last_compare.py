#!/usr/bin/env python3
"""env-health 前回比。

使い方: last_compare.py <check|regress> <出力ファイル> <状態JSON>

check.sh / regress.sh の出力を `::EHSEEN <id>` の区切りで項目ごとに分け、
区切りまでに出た行のうち一番悪い状態をその項目の状態とみなす。
状態JSONの自分のキー（check か regress）だけを書き換え、前回と比べて
「悪化した項目」「改善した項目」を表示する。
"""
import datetime
import json
import os
import re
import sys
import tempfile

ORDER = {"PASS": 0, "SKIPPED": 0, "WARN": 1, "FAIL": 2, "UNKNOWN": 3}
LINE = re.compile(r"^\s+(PASS|WARN|FAIL|UNKNOWN|SKIPPED)\b")


def parse(text):
    res, seg = {}, []
    for ln in text.splitlines():
        if ln.startswith("::EHSEEN "):
            key = ln.split(None, 1)[1].strip()
            agg = {"PASS": 0, "SKIPPED": 0, "WARN": 1, "UNKNOWN": 2, "FAIL": 3}
            res[key] = max(seg, key=lambda s: agg[s]) if seg else "UNKNOWN"
            seg = []
            continue
        m = LINE.match(ln)
        if m:
            seg.append(m.group(1))
    return res


def worse(prev, cur):
    # 測れなくなった（→UNKNOWN）は悪化。UNKNOWN から何かに戻ったのは改善。
    if prev == cur:
        return False
    if cur == "UNKNOWN":
        return True
    if prev == "UNKNOWN":
        return False
    return ORDER[cur] > ORDER[prev]


def main():
    kind, outf, statef = sys.argv[1], sys.argv[2], sys.argv[3]
    cur = parse(open(outf, encoding="utf-8", errors="replace").read())
    try:
        state = json.load(open(statef))
    except Exception:
        state = {}
    prev_entry = state.get(kind) or {}
    prev = prev_entry.get("items", {})

    print()
    print("===== 前回比（%s） =====" % kind)
    if not prev:
        print("  --      前回の記録なし（今回が初回）")
    else:
        print("  --      前回: %s" % prev_entry.get("at", "?"))
        w = [(k, prev[k], v) for k, v in sorted(cur.items()) if k in prev and worse(prev[k], v)]
        b = [(k, prev[k], v) for k, v in sorted(cur.items()) if k in prev and worse(v, prev[k])]
        new = [k for k in cur if k not in prev]
        gone = [k for k in prev if k not in cur]
        for k, p, v in w:
            print("  悪化    %-24s %s -> %s" % (k, p, v))
        for k, p, v in b:
            print("  改善    %-24s %s -> %s" % (k, p, v))
        if new:
            print("  --      新しく増えた項目: %s" % " ".join(sorted(new)))
        if gone:
            print("  --      今回出なかった項目: %s" % " ".join(sorted(gone)))
        if not (w or b):
            print("  --      変化なし")

    state[kind] = {"at": datetime.datetime.now().isoformat(timespec="seconds"), "items": cur}
    try:
        d = os.path.dirname(statef) or "."
        os.makedirs(d, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=d, prefix=".last.", suffix=".json")
        with os.fdopen(fd, "w") as fh:
            json.dump(state, fh, ensure_ascii=False, indent=1)
        os.replace(tmp, statef)
    except Exception as e:  # 記録の失敗は黙らない
        print("  WARN    前回比の記録に失敗: %s" % e)


if __name__ == "__main__":
    main()
