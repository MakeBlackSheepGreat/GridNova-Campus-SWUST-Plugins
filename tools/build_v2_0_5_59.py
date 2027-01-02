#!/usr/bin/env python3
"""生成 0.5.59：选课页补内容——轮次 / 时间窗 / 已选学分，消除大面积空白。

问题（UI-01，2027-01-03 真机复核）：学业 →「选课」页签只有标题、一个按钮和一行说明，约 70% 空白。

做法：loadSelectionStatus 从同一页 HTML 再抽四项；「选课」页签加信息卡。
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.59"
EXPECTED_SRC = "0.5.57"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def extract(step_id, pattern, save):
    return {
        'id': step_id,
        'op': 'extract',
        'input': 'selectionPage',
        'format': 'regex',
        'pattern': pattern,
        'group': 1,
        'optional': True,
        'default': '',
        'saveAs': save,
    }


def selection_extra_steps():
    return [
        extract('selTerm', '(\\\\d{4}-\\\\d{4})\\\\s*学年', 'selTermRaw'),
        extract('selRound', '第\\\\s*(\\\\d)\\\\s*轮', 'selRoundRaw'),
        extract('selWindow', '选课时间：\\\\s*([^）)]+)', 'selWindowRaw'),
        extract('selCredit', '本学期已选学分\\\\s*([0-9.]+)', 'selCreditRaw'),
        extract('selMax', '最高\\\\s*([0-9]+)', 'selMaxRaw'),
        {'id': 'selTermText', 'op': 'set', 'value': '{{selTermRaw}} 学年', 'saveAs': 'selectionTermText'},
        {'id': 'emitSelTerm', 'op': 'emit', 'input': 'selectionTermText', 'saveAs': 'selectionTermText'},
        {'id': 'selRoundText', 'op': 'set', 'value': '第 {{selRoundRaw}} 轮', 'saveAs': 'selectionRoundText'},
        {'id': 'emitSelRound', 'op': 'emit', 'input': 'selectionRoundText', 'saveAs': 'selectionRoundText'},
        {'id': 'emitSelWindow', 'op': 'emit', 'input': 'selWindowRaw', 'saveAs': 'selectionWindowText'},
        {'id': 'emitSelCredit', 'op': 'emit', 'input': 'selCreditRaw', 'saveAs': 'selectionCreditText'},
        {'id': 'emitSelMax', 'op': 'emit', 'input': 'selMaxRaw', 'saveAs': 'selectionMaxText'},
    ]


def find_segment(node):
    if isinstance(node, dict):
        if node.get('segment') == 'gradesSegment' and node.get('equals') == 3:
            return node
        for value in node.values():
            found = find_segment(value)
            if found is not None:
                return found
    elif isinstance(node, list):
        for item in node:
            found = find_segment(item)
            if found is not None:
                return found
    return None


def patch_view(views):
    target = find_segment(views['pages']['academics']['root'])
    if target is None:
        raise SystemExit('ERROR 找不到选课页签节点')
    children = target['children'][0]['children']
    if any(isinstance(c, dict) and c.get('id') == 'selectionInfoCard' for c in children):
        return views
    card = {
        'id': 'selectionInfoCard',
        'type': 'panel',
        'tone': 'surface',
        'padding': 12,
        'gap': 6,
        'children': [
            {'type': 'styledText', 'value': '选课信息', 'style': 'subtitle'},
            {'type': 'styledText', 'value': '学期 {{selectionTermText}} · {{selectionRoundText}}', 'style': 'body'},
            {'type': 'styledText', 'value': '时间窗：{{selectionWindowText}}', 'style': 'caption', 'color': 'muted'},
            {'type': 'styledText', 'value': '已选学分 {{selectionCreditText}} / 上限 {{selectionMaxText}}', 'style': 'body'},
        ],
    }
    children.insert(1 if len(children) > 1 else len(children), card)
    reload_on_load = views['pages']['academics'].get('actionReloadOnLoad')
    if isinstance(reload_on_load, list) and 'loadSelectionStatus' not in reload_on_load:
        reload_on_load.append('loadSelectionStatus')
    return views


def build():
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')

    steps = flows['flows']['loadSelectionStatus']['steps']
    existing = {s['id'] for s in steps}
    extra = [s for s in selection_extra_steps() if s['id'] not in existing]
    if extra:
        first_emit = next((i for i, s in enumerate(steps) if s.get('op') == 'emit'), len(steps))
        flows['flows']['loadSelectionStatus']['steps'] = steps[:first_emit] + extra + steps[first_emit:]

    views = patch_view(views)
    return {'manifest': manifest, 'views': views, 'flows': flows}


def main(argv):
    built = build()
    if '--check' in argv:
        problems = [name for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows')) if load(TARGET / name) != built[key]]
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
        (TARGET / name).write_text(json.dumps(built[key], ensure_ascii=False, indent=2) + chr(10), encoding='utf-8')
    print('built ' + str(TARGET))
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))
