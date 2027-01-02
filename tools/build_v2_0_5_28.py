#!/usr/bin/env python3
"""生成 0.5.27：培养方案页诊断（修正 extract 的字段名）。

派生自 0.5.25，在 `fetchPlanPage` 之后插入：
  extract(format=regex, pattern=..., group=1) → planPageHead
  storage_write(key=plan_page_head) → 插件存储

0.5.26 用了 `regex` 键、0.5.27 用了 `(?s)` 内联标志，宿主都判 FLOW_INVALID（真机实测）；\n0.5.28 改用 `[\\s\\S]{0,400}` 这种 Dart RegExp 支持的写法。

用法：
  python tools/build_v2_0_5_27.py
  python tools/build_v2_0_5_27.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.28"
EXPECTED_SRC = "0.5.25"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def build() -> dict:
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')

    steps = flows['flows']['syncJwglxtPlan']['steps']
    index = next((i for i, s in enumerate(steps) if s.get('id') == 'fetchPlanPage'), None)
    if index is None:
        raise SystemExit('ERROR 找不到 fetchPlanPage')
    steps.insert(
        index + 1,
        {
            'id': 'diagPlanPageHead',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '^[\\s\\S]{0,400}',
            'group': 1,
            'optional': True,
            'default': '',
            'saveAs': 'planPageHead',
        },
    )
    steps.insert(
        index + 2,
        {
            'id': 'diagPlanPageHeadWrite',
            'op': 'storage_write',
            'key': 'plan_page_head',
            'input': 'planPageHead',
        },
    )

    return {'manifest': manifest, 'views': views, 'flows': flows}


def main(argv):
    built = build()
    if '--check' in argv:
        problems = [
            name
            for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows'))
            if load(TARGET / name) != built[key]
        ]
        if problems:
            print('MISMATCH ' + ', '.join(problems))
            return 1
        print('check ok ' + VERSION)
        return 0
    TARGET.mkdir(parents=True, exist_ok=True)
    for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows')):
        (TARGET / name).write_text(
            json.dumps(built[key], ensure_ascii=False, indent=2) + '\n', encoding='utf-8'
        )
    readme = BASE / 'README.md'
    if readme.exists():
        (TARGET / 'README.md').write_text(readme.read_text(encoding='utf-8'), encoding='utf-8')
    print('built ' + str(TARGET))
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))