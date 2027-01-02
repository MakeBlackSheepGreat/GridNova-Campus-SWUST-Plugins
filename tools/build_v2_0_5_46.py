#!/usr/bin/env python3
"""生成 0.5.46：抓出 xh_id 的完整标签与 treeview li 片段，判断是元素还是 JS 字符串。

证据链（2027-01-02 用浏览器扩展在真实登录态下抓取）：

- 页面 `xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default` 的 HTML 里，
  学分要求树是服务端渲染的 `li[xfyqjd_id]`，但**课程表格是 JS 字符串模板**，
  行的数据来自页面自己的 `jQuery.post`：
  `POST /xsxy/xsxyqk_cxJxzxjhxfyqKcxx.html?gnmkdm=N105515`
  表单 `{fromXh_id:'', xfyqjd_id:<节点>, xh_id:<页面隐藏域>}` → JSON 数组。
- 实测：必修 66 行 + 限选 30 行 + 其他课程 20 行 = 116 行；
  字段 `KCMC/KCH/XF/JHXF/KCXZMC/KCLBMC/XDZT/CJ/XNMC/XQMMC/JYXDXNMC/JYXDXQMC/SFJHKC`。
- 因此插件不再解析表格 HTML（那里面没有行数据），改为逐节点取 JSON。

用法：
  python tools/build_v2_0_5_43.py
  python tools/build_v2_0_5_43.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.46"
EXPECTED_SRC = "0.5.45"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

API_URL = 'https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxJxzxjhxfyqKcxx.html?gnmkdm=N105515'
PAGE_URL = 'https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default'


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def plan_steps():
    return [
        {
            'id': 'p43XhIdRows',
            'op': 'parse_html_records',
            'input': 'syncPlanPage',
            'itemSelector': '#xh_id',
            'allowEmpty': True,
            'saveAs': 'p43XhIdRows',
            'fields': {'v': {'attributes': ['value'], 'textFallback': False}},
        },
        {
            'id': 'p43XhId',
            'op': 'extract',
            'input': 'p43XhIdRows',
            'format': 'json',
            'path': '0.v',
            'optional': True,
            'default': '',
            'saveAs': 'p43XhId',
        },
        {
            'id': 'p43WfxNodes',
            'op': 'filter_list',
            'input': 'planRequirementsRaw',
            'field': 'id',
            'matches': 'wfx$',
            'saveAs': 'p43WfxNodes',
        },
        {
            'id': 'p43OtherNodes',
            'op': 'filter_list',
            'input': 'planRequirementsRaw',
            'field': 'id',
            'equals': 'qtkcxfyq',
            'saveAs': 'p43OtherNodes',
        },
        {
            'id': 'p43Nodes',
            'op': 'append_list',
            'inputs': ['p43WfxNodes', 'p43OtherNodes'],
            'saveAs': 'p43Nodes',
        },
        {
            'id': 'p43FetchNodes',
            'op': 'repeat',
            'over': 'p43Nodes',
            'as': 'p43Node',
            'indexAs': 'p43Idx',
            'maxIterations': 16,
            'steps': [
                {
                    'id': 'p43NodeId',
                    'op': 'extract',
                    'input': 'p43Node',
                    'format': 'json',
                    'path': 'id',
                    'optional': True,
                    'default': '',
                    'saveAs': 'p43NodeId',
                },
                {
                    'id': 'p43Post',
                    'op': 'request',
                    'method': 'POST',
                    'url': API_URL,
                    'headers': {
                        'User-Agent': '{{uaDesktop}}',
                        'Referer': PAGE_URL,
                        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                        'X-Requested-With': 'XMLHttpRequest',
                    },
                    'form': {
                        'fromXh_id': '',
                        'xfyqjd_id': '{{p43NodeId}}',
                        'xh_id': '{{p43XhId}}',
                    },
                    'responseType': 'json',
                    'saveAs': 'p43Rows',
                },
                {
                    'id': 'p43Acc',
                    'op': 'append_list',
                    'inputs': ['p43Acc', 'p43Rows'],
                    'saveAs': 'p43Acc',
                },
            ],
        },
        {
            'id': 'p46Tag',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '(<input[^>]{0,120}id="xh_id"[^>]{0,80}>)',
            'group': 1,
            'optional': True,
            'default': 'NO-TAG',
            'saveAs': 'p46Tag',
        },
        {
            'id': 'p46TagWrite',
            'op': 'storage_write',
            'key': 'plan_probe_tag',
            'input': 'p46Tag',
        },
        {
            'id': 'p46Li',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '(<li xfyqjd_id="[^"]{0,30}")',
            'group': 1,
            'optional': True,
            'default': 'NO-LI',
            'saveAs': 'p46Li',
        },
        {
            'id': 'p46LiWrite',
            'op': 'storage_write',
            'key': 'plan_probe_li',
            'input': 'p46Li',
        },
        {
            'id': 'p45ReqFirst',
            'op': 'extract',
            'input': 'planRequirementsRaw',
            'format': 'json',
            'path': '0.id',
            'optional': True,
            'default': 'EMPTY',
            'saveAs': 'p45ReqFirst',
        },
        {
            'id': 'p45ReqFirstWrite',
            'op': 'storage_write',
            'key': 'plan_probe_req_first',
            'input': 'p45ReqFirst',
        },
        {
            'id': 'p45HasXh',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '(id="xh_id")',
            'group': 1,
            'optional': True,
            'default': 'NO',
            'saveAs': 'p45HasXh',
        },
        {
            'id': 'p45HasXhWrite',
            'op': 'storage_write',
            'key': 'plan_probe_has_xhid',
            'input': 'p45HasXh',
        },
        {
            'id': 'p44XhWrite',
            'op': 'storage_write',
            'key': 'plan_probe_xhid',
            'input': 'p43XhId',
        },
        {
            'id': 'p44NodeWrite',
            'op': 'storage_write',
            'key': 'plan_probe_node',
            'input': 'p43NodeId',
        },
        {
            'id': 'p44FirstCourse',
            'op': 'extract',
            'input': 'p43Acc',
            'format': 'json',
            'path': '0.KCMC',
            'optional': True,
            'default': 'EMPTY',
            'saveAs': 'p44FirstCourse',
        },
        {
            'id': 'p44FirstCourseWrite',
            'op': 'storage_write',
            'key': 'plan_probe_first_course',
            'input': 'p44FirstCourse',
        },
        {
            'id': 'p43MapCourses',
            'op': 'map_records',
            'input': 'p43Acc',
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
                'inPlan': {'path': 'SFJHKC', 'type': 'string', 'default': ''},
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

    # 旧的表格路径不再产出 planCourses：数据本来就不在表格 HTML 里。
    drop_ids = ('mapPlanCourses', 'filterPlanCourseName')
    steps_before = [s for s in steps[: index + 1]]
    steps_after = [s for s in steps[index + 1 :] if s.get('id') not in drop_ids]

    existing = {s.get('id') for s in steps_before + steps_after}
    added = [s for s in plan_steps() if s['id'] not in existing]
    flows['flows']['syncJwglxtPlan']['steps'] = steps_before + added + steps_after

    # 空态判定改看新的 planCourses。
    for step in flows['flows']['syncJwglxtPlan']['steps']:
        if step.get('id') == 'p37RowsCount':
            step['input'] = 'planCourses'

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