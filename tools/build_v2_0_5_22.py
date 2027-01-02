#!/usr/bin/env python3
"""生成 0.5.22：修实验教务轻量/全量同步的两处真实缺陷。

派生自 0.5.21：
1. `syncAexpLight` 的表头过滤原本读 `aexpRows`（该变量在流程后段才产生），
   改为读解析输出 `aexpRowsRaw`——否则每次轻量同步都在第 51 步抛
   `FLOW_VARIABLE_MISSING: filter_list 输入变量 aexpRows 不存在`（真机实测）。
2. 两个流程的 `mapAexpCoursesRaw` 都不再输出 `id`（0.5.21 只改了全量那份）：
   课程 id 由宿主按「学期 + 课程名」派生，跨源同名课程才会合并。
3. 两个流程的 `dedupeAexpCourses` 去重键从 `id` 改为 `courseName`：
   去掉 id 之后按 id 去重会把所有行压成一条。

用法：
  python tools/build_v2_0_5_22.py            # 生成 0.5.22/
  python tools/build_v2_0_5_22.py --check    # 与派生结果语义一致校验
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.22"
EXPECTED_SRC = "0.5.21"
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

    light = flows['flows']['syncAexpLight']['steps']
    by_id = {s.get('id'): s for s in light}
    header = by_id['aexpRowsWithoutHeader']
    if header.get('input') != 'aexpRows':
        raise SystemExit('ERROR 轻量同步的表头过滤输入已不是 aexpRows，构建脚本待更新')
    header['input'] = 'aexpRowsRaw'

    for name in ('syncAexpLight', 'syncAexpFull'):
        steps = flows['flows'][name]['steps']
        for step in steps:
            if step.get('id') == 'mapAexpCoursesRaw':
                step.get('fields', {}).pop('id', None)
            if step.get('id') == 'dedupeAexpCourses':
                if step.get('uniqueBy') not in (None, 'id'):
                    raise SystemExit(
                        'ERROR 去重键已不是 id：' + str(step.get('uniqueBy'))
                    )
                step['uniqueBy'] = 'courseName'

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
