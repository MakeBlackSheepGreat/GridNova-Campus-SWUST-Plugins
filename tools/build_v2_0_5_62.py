#!/usr/bin/env python3
"""生成 0.5.62：回退选课信息卡（值取不到，先不留空标签）。

0.5.59–0.5.61 在「选课」页签加了信息卡，但轮次/时间窗/已选学分这些文字并不在
`zzxkyzb_cxZzxkYzbIndex.html` 的原始 HTML 里（页面由 JS 渲染），正则取不到，
卡片会显示成「学期 学年 · 第 轮 / 时间窗： / 已选学分 / 上限」这种空标签，比原来更糟。

这一版以 0.5.57 为基线出新号：页面恢复原样，数据来源留待下一版从正确入口取。
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.62"
EXPECTED_SRC = "0.5.57"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def build():
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')
    return {'manifest': manifest, 'views': views, 'flows': flows}


def main(argv):
    built = build()
    if '--check' in argv:
        problems = [name for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows')) if load(TARGET / name) != built[key]]
        if problems:
            print('MISMATCH ' + ', '.join(problems))
            return 1
        print('check ok ' + VERSION)
        return 0
    TARGET.mkdir(parents=True, exist_ok=True)
    readme = BASE / 'README.md'
    if readme.exists() and not (TARGET / 'README.md').exists():
        (TARGET / 'README.md').write_text(readme.read_text(encoding='utf-8'), encoding='utf-8')
    for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows')):
        (TARGET / name).write_text(json.dumps(built[key], ensure_ascii=False, indent=2) + chr(10), encoding='utf-8')
    print('built ' + str(TARGET))
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))
