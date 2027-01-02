#!/usr/bin/env python3
"""生成 0.5.24：修 0.5.23 引入的「课程 0 门」回归。

派生自 0.5.23，唯一改动：`syncJwglxtLight.filterCourseId` 的过滤字段由 `id`
改为 `name`。

为什么：0.5.23 去掉了新教务课程行的 `id`（课程号），但该过滤步骤仍按
`field: id, notEmpty: true` 筛行，于是所有课程都被滤掉，真机表现为
「轻量同步：课程 0 门、时段 19 条」，课表写回被判为「未取到新数据」跳过。

用法：
  python tools/build_v2_0_5_24.py
  python tools/build_v2_0_5_24.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.24"
EXPECTED_SRC = "0.5.23"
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

    steps = flows['flows']['syncJwglxtLight']['steps']
    gate = next((s for s in steps if s.get('id') == 'filterCourseId'), None)
    if gate is None:
        raise SystemExit('ERROR 找不到 filterCourseId')
    if gate.get('field') != 'id':
        raise SystemExit('ERROR 过滤字段已不是 id，构建脚本待更新')
    gate['field'] = 'name'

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
