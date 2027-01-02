#!/usr/bin/env python3
"""生成 0.5.26：给培养方案页加一次性诊断，确认抓到的页面到底是什么。

派生自 0.5.25：在 `syncJwglxtPlan` 的 `fetchPlanPage` 之后插入两步——

1. `extract`（format=regex）取页面开头 400 字符 → `planPageHead`；
2. `storage_write` 写到插件存储 `plan_page_head`。

为什么：真机 `PARSER_TABLE_NOT_FOUND: 实得 0 张，期望序号 0`，即便把选择器放宽到
`table` 仍是 0 张，说明拿到的响应里根本没有表格（可能是登录页 / SPA 外壳 / JSON）。
只有看到页面开头才能决定是改选择器、改请求，还是改解析方式。

用法：
  python tools/build_v2_0_5_26.py
  python tools/build_v2_0_5_26.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.26"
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
    if any(s.get('id') == 'diagPlanPageHead' for s in steps):
        raise SystemExit('ERROR 诊断步骤已存在，构建脚本待更新')

    steps.insert(
        index + 1,
        {
            'id': 'diagPlanPageHead',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'regex': '(?s)^(.{0,400})',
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
