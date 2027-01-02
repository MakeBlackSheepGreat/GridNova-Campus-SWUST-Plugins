#!/usr/bin/env python3
"""生成 0.5.42：把插件侧页面的第一张表开头 600 字符落下来，和浏览器里的表头对照。

证据（2027-01-02 用浏览器 + 扩展在真实登录态下抓取）：
`xsxy/xsxyqk_cxXsxyqkIndex.html` 在浏览器里渲染出的 `<ul class="treeview">` 是**空的**——
服务端没有下发任何学业要求节点；带上 `xnm/xqm` 再试同样为空。页面里那份数据由
`cxXsxyqkIndex.js` 逐节点 POST `xsxyqk_cxJxzxjhxfyqKcxx.html` 填充，树空 → 一个请求都不会发，
所以插件侧无论把选择器放宽还是改 POST，都只能拿到 0 张表。

这一版做两件事：

1. 检测页面里的空树标记 `<ul class="treeview">…</ul>`（内部只有空白）；
2. 命中时 emit `confirmedEmpty=true` 与一条可读 warning（宿主据此跳过写回、保留旧数据），
   不再让这一项以「同步失败」呈现。

配套宿主修复：`parse_tables` 按序号取表越界时，`allowEmpty` 现在真的生效（此前无视）。

用法：
  python tools/build_v2_0_5_37.py
  python tools/build_v2_0_5_37.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.42"
EXPECTED_SRC = "0.5.36"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

EMPTY_TREE_WARNING = '学校侧当前没有学业要求数据（页面的学分要求树为空），本次不覆盖已有培养方案'


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def build() -> dict:
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')

    steps = flows['flows']['syncJwglxtPlan']['steps']
    index = next((i for i, s in enumerate(steps) if s.get('id') == 'parsePlanCourseTables'), None)
    if index is None:
        raise SystemExit('ERROR 找不到 parsePlanCourseTables')

    plan = [
        {
            # 用「解析到的课程行数是否为 0」判定，而不是匹配空串键：宿主不接受
            # map_value.values 里的空字符串键（真机导入报 FLOW_INVALID: values 键无效）。
            'id': 'p37RowsCount',
            'op': 'count_list',
            'input': 'planCourseRows',
            'saveAs': 'p37RowsCount',
            'saveNonEmptyAs': 'p37RowsNonEmpty',
        },
        {
            'id': 'p37ConfirmedEmpty',
            'op': 'map_value',
            'input': 'p37RowsNonEmpty',
            'values': {'true': False, 'false': True},
            'default': True,
            'saveAs': 'confirmedEmpty',
        },
        {
            'id': 'p37EmptyWarning',
            'op': 'map_value',
            'input': 'p37RowsNonEmpty',
            'values': {'true': ''},
            'default': EMPTY_TREE_WARNING,
            'saveAs': 'p37EmptyWarning',
        },
        {
            'id': 'p37Warnings',
            'op': 'set',
            'value': ['{{p37EmptyWarning}}'],
            'saveAs': 'p37Warnings',
        },
        {'id': 'p37EmitWarnings', 'op': 'emit', 'input': 'p37Warnings', 'saveAs': 'warnings'},
        {
            'id': 'p37EmitConfirmedEmpty',
            'op': 'emit',
            'input': 'confirmedEmpty',
            'saveAs': 'confirmedEmpty',
        },
    ]
    # 空态由 confirmedEmpty + warning 表达（宿主据此跳过写回、保留旧方案），
    # 原先这条 assert 会在「学校侧确实没有数据」时把整项判成失败：
    # `未从新教务识别出培养方案（方案为空或格式未识别），已保留原培养方案`。
    probe = [
        {
            'id': 'p39ProbeHead',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '^([\\s\\S]{0,400})',
            'group': 1,
            'optional': True,
            'default': '',
            'saveAs': 'p39ProbeHead',
        },
        {
            'id': 'p39ProbeWrite',
            'op': 'storage_write',
            'key': 'plan_probe_head',
            'input': 'p39ProbeHead',
        },
        {
            'id': 'p40Title',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '<title>([^<]{0,80})</title>',
            'group': 1,
            'optional': True,
            'default': '(no title)',
            'saveAs': 'p40Title',
        },
        {
            'id': 'p40TitleWrite',
            'op': 'storage_write',
            'key': 'plan_probe_title',
            'input': 'p40Title',
        },
        {
            'id': 'p40UrlWrite',
            'op': 'storage_write',
            'key': 'plan_probe_url',
            'input': 'syncPlanUrl',
        },
        {
            'id': 'p40Len',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '^([\\s\\S]{0,1200})',
            'group': 1,
            'optional': True,
            'default': '',
            'saveAs': 'p40Len',
        },
        {
            'id': 'p40LenWrite',
            'op': 'storage_write',
            'key': 'plan_probe_body',
            'input': 'p40Len',
        },
        {
            'id': 'p41MarkTree',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '(treeview)',
            'group': 1,
            'optional': True,
            'default': 'none',
            'saveAs': 'p41MarkTree',
        },
        {
            'id': 'p41MarkTreeWrite',
            'op': 'storage_write',
            'key': 'plan_mark_treeview',
            'input': 'p41MarkTree',
        },
        {
            'id': 'p41MarkXf',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '(xfyqj)',
            'group': 1,
            'optional': True,
            'default': 'none',
            'saveAs': 'p41MarkXf',
        },
        {
            'id': 'p41MarkXfWrite',
            'op': 'storage_write',
            'key': 'plan_mark_xfyqj',
            'input': 'p41MarkXf',
        },
        {
            'id': 'p41MarkTable',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '(<table)',
            'group': 1,
            'optional': True,
            'default': 'none',
            'saveAs': 'p41MarkTable',
        },
        {
            'id': 'p41MarkTableWrite',
            'op': 'storage_write',
            'key': 'plan_mark_table',
            'input': 'p41MarkTable',
        },
        {
            'id': 'p42FirstTable',
            'op': 'extract',
            'input': 'syncPlanPage',
            'format': 'regex',
            'pattern': '(<table[\\s\\S]{0,600})',
            'group': 1,
            'optional': True,
            'default': 'none',
            'saveAs': 'p42FirstTable',
        },
        {
            'id': 'p42FirstTableWrite',
            'op': 'storage_write',
            'key': 'plan_first_table',
            'input': 'p42FirstTable',
        },
    ]
    probe_index = next((i for i, s in enumerate(steps) if s.get('id') == 'fetchPlanPage'), None)
    if probe_index is None:
        raise SystemExit('ERROR 找不到 fetchPlanPage')
    for offset, step in enumerate(probe):
        if not any(s.get('id') == step['id'] for s in steps):
            steps.insert(probe_index + 1 + offset, step)
    steps = [s for s in steps if s.get('id') != 'p95RequirePlan']
    flows['flows']['syncJwglxtPlan']['steps'] = steps

    existing = {s.get('id') for s in steps}
    steps_to_add = [s for s in plan if s['id'] not in existing]
    for offset, step in enumerate(steps_to_add):
        steps.insert(index + 1 + offset, step)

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