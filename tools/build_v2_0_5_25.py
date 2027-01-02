#!/usr/bin/env python3
"""生成 0.5.25：修四个 full 流程的 emit 变量缺失，并放宽培养方案表格选择器。

派生自 0.5.24：
1. `syncJwglxtGrades/Timetable/Plan/Profile` 都 `emit w78JwglxtCaptchaFlag`，
   但该变量只在 `syncJwglxtLight`/`syncJwglxtExams` 里由 `set` 产出、或在
   `refreshSources` 里由 `storage_read` 读入。full 流程直接 emit → 真机报
   `FLOW_VARIABLE_MISSING: emit 输入变量不存在`。修法：在 emit 前插一步
   `storage_read key=captcha_jwglxt default=false`（与 refreshSources 同口径）。
2. 培养方案页解析选择器 `table.table.text-center` 在真实页面上没命中
   （真机 `PARSER_TABLE_NOT_FOUND`），放宽为 `table`，交给列映射与后续过滤筛选。

用法：
  python tools/build_v2_0_5_25.py
  python tools/build_v2_0_5_25.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.25"
EXPECTED_SRC = "0.5.24"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

CAPTCHA_EMIT_FLOWS = (
    ('syncJwglxtGrades', 'w78JwglxtCaptchaEmit'),
    ('syncJwglxtTimetable', 't95EmitCaptcha'),
    ('syncJwglxtPlan', 'p95EmitCaptcha'),
    ('syncJwglxtProfile', 's95EmitCaptcha'),
)


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def build() -> dict:
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')

    for flow_name, emit_id in CAPTCHA_EMIT_FLOWS:
        steps = flows['flows'][flow_name]['steps']
        index = next((i for i, s in enumerate(steps) if s.get('id') == emit_id), None)
        if index is None:
            raise SystemExit('ERROR 找不到 %s 的 %s' % (flow_name, emit_id))
        read_id = emit_id + 'Read'
        if any(s.get('id') == read_id for s in steps):
            raise SystemExit('ERROR %s 已有 %s，构建脚本待更新' % (flow_name, read_id))
        steps.insert(
            index,
            {
                'id': read_id,
                'op': 'storage_read',
                'key': 'captcha_jwglxt',
                'saveAs': 'w78JwglxtCaptchaFlag',
                'default': False,
            },
        )

    plan_steps = flows['flows']['syncJwglxtPlan']['steps']
    retargeted = 0
    for step in plan_steps:
        if step.get('tableSelector') == 'table.table.text-center':
            step['tableSelector'] = 'table'
            retargeted += 1
    if retargeted == 0:
        raise SystemExit('ERROR 培养方案页选择器已不是 table.table.text-center，构建脚本待更新')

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
