#!/usr/bin/env python3
"""生成 0.5.57：回退 0.5.54–0.5.56 的选课探针，恢复学分页。

0.5.55 把探针放在 refreshCredit 开头、0.5.56 放开 onFail 导致 `FLOW_INVALID: request 含未知字段`，
结果学分修读进度页被打成空白/半截。这一版直接以 0.5.53 为基线出新版本号，内容与 0.5.53 一致；
选课清单的抓取改为独立的 flow + 页面动作（下一版做），不再挂在学分页流程里。

用法：
  python tools/build_v2_0_5_57.py
  python tools/build_v2_0_5_57.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.57"
EXPECTED_SRC = "0.5.53"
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
    readme = BASE / 'README.md'
    if readme.exists() and not (TARGET / 'README.md').exists():
        (TARGET / 'README.md').write_text(readme.read_text(encoding='utf-8'), encoding='utf-8')
    for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows')):
        (TARGET / name).write_text(
            json.dumps(built[key], ensure_ascii=False, indent=2) + chr(10),
            encoding='utf-8',
        )
    print('built ' + str(TARGET))
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))
