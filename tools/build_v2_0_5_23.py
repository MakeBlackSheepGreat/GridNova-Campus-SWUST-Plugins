#!/usr/bin/env python3
"""生成 0.5.23：新教务课程行不再自带 id（课程号）。

派生自 0.5.22，唯一改动：`syncJwglxtLight` 的 `mapCoursesRaw` 去掉 `id` 字段
（原来是 `path: kch`，即用课程号当课程 id）。

为什么：宿主契约是「课程 id 只由学期 + 课程名派生」。新教务用课程号、实验教务
不传 id 走派生，两边 id 永不相等，于是同一门课各留一条、时段各挂各的，课表里
看起来重复（真机 2027-01-02 课程列表实测：习近平新时代…/公共外语（日语）3/
复变函数与积分变换 各出现两次）。

用法：
  python tools/build_v2_0_5_23.py
  python tools/build_v2_0_5_23.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.23"
EXPECTED_SRC = "0.5.22"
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
    mapper = next((s for s in steps if s.get('id') == 'mapCoursesRaw'), None)
    if mapper is None:
        raise SystemExit('ERROR 找不到 mapCoursesRaw')
    if 'id' not in mapper.get('fields', {}):
        raise SystemExit('ERROR 新教务课程行已不含 id，构建脚本待更新')
    del mapper['fields']['id']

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
