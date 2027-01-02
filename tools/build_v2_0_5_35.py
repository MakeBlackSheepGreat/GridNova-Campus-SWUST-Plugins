#!/usr/bin/env python3
"""生成 0.5.35：培养方案页实验——POST 提交 + 再抓 12000-20000 字符。

派生自 0.5.34。在 `fetchPlanPage` 之后插入四个诊断步骤：

1. `diagPostPlan`：POST 回 `xsxyqk_cxXsxyqkIndex.html`（带 zfsoft 惯用的 queryModel 表单字段）
2. `diagPostHead`：把 POST 响应前 2000 字符写进存储 `plan_post_head`
3. `diagSlice3` / `diagSlice4`：把 GET 页面的 12000-16000、16000-20000 字符写进存储

目的：判断 POST 能否让服务端渲染出表格；同时看 GET 页面靠后位置有没有培养方案真正的表单字段。

用法：
  python tools/build_v2_0_5_35.py
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.35"
EXPECTED_SRC = "0.5.34"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

PLAN_URL = 'https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515'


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

    inserted = [
        {
            'id': 'diagPostPlan',
            'op': 'request',
            'method': 'POST',
            'url': PLAN_URL,
            'headers': {
                'User-Agent': '{{uaDesktop}}',
                'Referer': PLAN_URL,
                'Content-Type': 'application/x-www-form-urlencoded',
            },
            'form': {
                'xnm': '',
                'xqm': '',
                'queryModel.showCount': '300',
                'queryModel.currentPage': '1',
                'queryModel.sortName': '',
                'queryModel.sortOrder': 'asc',
            },
            'responseType': 'html',
            'saveAs': 'planPostPage',
        },
    ]
    inserted = [s for s in inserted if not any(x.get('id') == s['id'] for x in steps)]
    for offset, step in enumerate(inserted):
        steps.insert(index + 1 + offset, step)

    base_offset = index + 1 + len(inserted)
    extras = [
        (
            'diagPostHead',
            {'op': 'extract', 'input': 'planPostPage', 'format': 'regex',
             'pattern': '^([\\s\\S]{0,2000})', 'group': 1, 'optional': True,
             'default': '', 'saveAs': 'planPostHead'},
            ('diagPostHeadWrite', 'plan_post_head', 'planPostHead'),
        ),
        (
            'diagSlice3',
            {'op': 'extract', 'input': 'syncPlanPage', 'format': 'regex',
             'pattern': '^[\\s\\S]{12000}([\\s\\S]{0,4000})', 'group': 1,
             'optional': True, 'default': '', 'saveAs': 'planPageS3'},
            ('diagSlice3Write', 'plan_page_s3', 'planPageS3'),
        ),
        (
            'diagSlice4',
            {'op': 'extract', 'input': 'syncPlanPage', 'format': 'regex',
             'pattern': '^[\\s\\S]{16000}([\\s\\S]{0,4000})', 'group': 1,
             'optional': True, 'default': '', 'saveAs': 'planPageS4'},
            ('diagSlice4Write', 'plan_page_s4', 'planPageS4'),
        ),
    ]

    write_at = base_offset
    for step_id, spec, (write_id, key, src) in extras:
        if any(s.get('id') == step_id for s in steps):
            continue
        spec = dict(spec)
        spec['id'] = step_id
        steps.insert(write_at, spec)
        steps.insert(write_at + 1, {
            'id': write_id,
            'op': 'storage_write',
            'key': key,
            'input': src,
        })
        write_at += 2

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
