#!/usr/bin/env python3
"""生成 0.5.49：修 0.5.48 的字段类型——inPlan 须为布尔值（SFJHKC 是「是/否」文本）。

依据（2027-01-02 浏览器实测）：

- 学生信息页 `xsgrxxwh_cxXsgrxx.html?gnmkdm=N100801` 带隐藏域 `jxzxjhxx_id=202531105`；
- 学业情况页的学分要求节点 id 就是「计划号 + 后缀」：`202531105zx1wfx`、`202531105zx2wfx`，
  外加固定节点 `qtkcxfyq`（其他课程）；
- `POST xsxyqk_cxJxzxjhxfyqKcxx.html?gnmkdm=N105515`，表单只需
  `{fromXh_id:'', xfyqjd_id:<节点>, xh_id:<页面隐藏域>}` → JSON 数组（必修 66 / 限选 30 / 其他 20）。

这样就不再依赖那份由 JS 生成的学分要求树（原始 HTML 里没有 `<li xfyqjd_id>`）。

用法：
  python tools/build_v2_0_5_48.py
  python tools/build_v2_0_5_48.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.49"
EXPECTED_SRC = "0.5.48"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

PROFILE_URL = 'https://jwxt.swust.edu.cn/xsxxxggl/xsgrxxwh_cxXsgrxx.html?gnmkdm=N100801'
API_URL = 'https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxJxzxjhxfyqKcxx.html?gnmkdm=N105515'

# 0.5.48 已经带了 p48 链路，这里要整体重建（否则「已存在就跳过」会让新字段映射不生效）。
DROP_PREFIXES = ('p43', 'p44', 'p45', 'p46', 'p48')


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def chain_steps():
    return [
        {
            'id': 'p48Profile',
            'op': 'request',
            'method': 'GET',
            'url': PROFILE_URL,
            'headers': {'User-Agent': '{{uaDesktop}}'},
            'responseType': 'html',
            'saveAs': 'p48ProfileHtml',
        },
        {
            'id': 'p48PlanId',
            'op': 'extract',
            'input': 'p48ProfileHtml',
            'format': 'regex',
            'pattern': 'name="jxzxjhxx_id"[^>]{0,90}value="([0-9]{4,14})"',
            'group': 1,
            'optional': True,
            'default': '',
            'saveAs': 'p48PlanId',
        },
        {
            'id': 'p48XhId',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': 'name="xh_id"[^>]{0,70}value="([0-9]{4,20})"',
            'group': 1,
            'optional': True,
            'default': '',
            'saveAs': 'p48XhId',
        },
        {
            'id': 'p48Nodes',
            'op': 'set',
            'value': [
                {'id': '{{p48PlanId}}zx1wfx'},
                {'id': '{{p48PlanId}}zx2wfx'},
                {'id': 'qtkcxfyq'},
            ],
            'saveAs': 'p48Nodes',
        },
        {
            'id': 'p48FetchNodes',
            'op': 'repeat',
            'over': 'p48Nodes',
            'as': 'p48Node',
            'indexAs': 'p48Idx',
            'maxIterations': 8,
            'steps': [
                {
                    'id': 'p48NodeId',
                    'op': 'extract',
                    'input': 'p48Node',
                    'format': 'json',
                    'path': 'id',
                    'optional': True,
                    'default': '',
                    'saveAs': 'p48NodeId',
                },
                {
                    'id': 'p48Post',
                    'op': 'request',
                    'method': 'POST',
                    'url': API_URL,
                    'headers': {
                        'User-Agent': '{{uaDesktop}}',
                        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                        'X-Requested-With': 'XMLHttpRequest',
                    },
                    'form': {
                        'fromXh_id': '',
                        'xfyqjd_id': '{{p48NodeId}}',
                        'xh_id': '{{p48XhId}}',
                    },
                    'responseType': 'json',
                    'saveAs': 'p48Rows',
                },
                {
                    'id': 'p48Acc',
                    'op': 'append_list',
                    'inputs': ['p48Acc', 'p48Rows'],
                    'saveAs': 'p48Acc',
                },
            ],
        },
        {
            'id': 'p48MapCourses',
            'op': 'map_records',
            'input': 'p48Acc',
            'itemsMissingAsEmpty': True,
            'skipNonMapItems': True,
            'saveAs': 'planCourses',
            'fields': {
                'courseName': {'path': 'KCMC', 'type': 'string', 'default': ''},
                'courseCode': {'path': 'KCH', 'type': 'string', 'default': ''},
                'credit': {'path': 'XF', 'type': 'auto', 'default': None},
                'planCredit': {'path': 'JHXF', 'type': 'auto', 'default': None},
                'courseType': {'path': 'KCXZMC', 'type': 'string', 'default': ''},
                'category': {'path': 'KCLBMC', 'type': 'string', 'default': ''},
                'status': {
                    'path': 'XDZT',
                    'type': 'string',
                    'map': {'1': '1', '2': '2', '3': '3', '4': '4'},
                    'default': None,
                },
                'scoreText': {'path': 'CJ', 'type': 'string', 'default': ''},
                'score': {'path': 'CJ', 'type': 'auto', 'default': None},
                'actualYear': {'path': 'XNMC', 'type': 'string', 'default': ''},
                'actualTerm': {'path': 'XQMMC', 'type': 'string', 'default': ''},
                'suggestedYear': {'path': 'JYXDXNMC', 'type': 'string', 'default': ''},
                'suggestedTerm': {'path': 'JYXDXQMC', 'type': 'string', 'default': ''},
                'semesterName': {'path': 'XNMC', 'type': 'string', 'default': ''},
                'inPlan': {
                    'path': 'SFJHKC',
                    'type': 'bool',
                    'map': {'是': True, '否': False},
                    'default': False,
                },
            },
        },
    ]


def build() -> dict:
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')

    steps = flows['flows']['syncJwglxtPlan']['steps']

    index = next((i for i, s in enumerate(steps) if s.get('id') == 'parsePlanRequirements'), None)
    if index is None:
        raise SystemExit('ERROR 找不到 parsePlanRequirements')

    head = steps[: index + 1]
    tail = [
        s
        for s in steps[index + 1 :]
        if not any(str(s.get('id', '')).startswith(p) for p in DROP_PREFIXES)
    ]

    added = [s for s in chain_steps() if not any(x.get('id') == s['id'] for x in head + tail)]
    flows['flows']['syncJwglxtPlan']['steps'] = head + added + tail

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