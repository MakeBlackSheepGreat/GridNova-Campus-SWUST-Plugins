#!/usr/bin/env python3
"""生成 0.5.21：去掉实验教务课程行的自带 id。

派生自 0.5.20，唯一改动：`syncAexpFull` 的 `mapAexpCoursesRaw` 不再映射 `id`
（原来写的是 `{{activeSemesterId}}|{{courseName}}`）。

为什么：宿主尊重显式课程 id，而新教务与实验教务对同一门课会给出不同 id，
于是同一门课各写一条、时段各挂各的，课表里看起来重复。课程 id 应只由宿主按
「学期 + 课程名」派生；时段引用的旧 id 由宿主的同名对齐逻辑改写到派生 id，
并在同步摘要里给出「对齐」提示。0.5.11 曾经修过这一处，0.2.x 重基线时丢了。

用法：
  python tools/build_v2_0_5_21.py            # 生成 0.5.21/
  python tools/build_v2_0_5_21.py --check    # 校验与派生结果语义一致
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

# 链校验（validate_v2_chain.py）按这三个常量识别派生关系，改名会让检查失效。
DST_VERSION = "0.5.21"
EXPECTED_SRC = "0.5.20"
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

    steps = flows['flows']['syncAexpFull']['steps']
    mapper = next((s for s in steps if s.get('id') == 'mapAexpCoursesRaw'), None)
    if mapper is None:
        raise SystemExit('ERROR 找不到 mapAexpCoursesRaw')
    if 'id' not in mapper.get('fields', {}):
        raise SystemExit('ERROR 课程行已经不含 id，构建脚本待更新')
    del mapper['fields']['id']

    return {'manifest': manifest, 'views': views, 'flows': flows}


def main(argv):
    check = '--check' in argv
    built = build()
    if check:
        problems = []
        for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows')):
            if load(TARGET / name) != built[key]:
                problems.append(name)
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
    print('built ' + str(TARGET))
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))
