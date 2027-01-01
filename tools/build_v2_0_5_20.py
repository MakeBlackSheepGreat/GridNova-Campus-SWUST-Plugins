#!/usr/bin/env python3
"""生成 0.5.20（学分页分组默认展开 + 校历按月持久化）。

派生自 0.5.17，三处改动：
1. views：`creditGroups` 增加 `expandAll: true`（协议 1.41.0），去掉 `initialExpanded`；
2. flows `pickMonth`：`storage_write calendar_month = pickedMonthSeed`，
   `holiday_overview.month` 与输出 `calendarMonthView` 都取 `pickedMonthSeed`；
3. flows `refreshCalendar`：首步 `storage_read calendar_month → pickedMonth`，
   `semester_overview.monthIn = pickedMonth`、`saveMonthAs = calendarMonthView`；
   `holiday_overview.month` 与 `emit` 输出改用 `calendarMonthView`；
4. views：日历节点绑定 `{{calendarMonthView}}`。

用法：
  python tools/build_v2_0_5_20.py            # 生成 0.5.20/
  python tools/build_v2_0_5_20.py --check    # 只校验 0.5.20 与派生结果语义一致
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

# 链校验（validate_v2_chain.py）按这三个常量识别派生关系，改名会让检查失效。
DST_VERSION = "0.5.20"
EXPECTED_SRC = "0.5.17"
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

    # 1) creditGroups expandAll
    found = {}

    def visit(node):
        if isinstance(node, dict):
            if node.get('id') == 'creditGroups':
                found['node'] = node
            for value in node.values():
                visit(value)
        elif isinstance(node, list):
            for item in node:
                visit(item)

    visit(views)
    if 'node' not in found:
        raise SystemExit('ERROR 找不到 creditGroups')
    groups = found['node']
    groups['expandAll'] = True
    groups.pop('initialExpanded', None)

    # 4) 日历绑定自有变量
    calendar = views['pages']['calendar']['root']['children'][0]['children'][1]
    if calendar.get('type') != 'calendar':
        raise SystemExit('ERROR 日历节点位置变了，检查 views 结构')
    calendar['month'] = '{{calendarMonthView}}'
    # 3.5) 学期卡种子改用宿主不提供的键，避免被宿主默认 calendarMonth 覆盖
    term_list = views['pages']['calendar']['root']['children'][1]
    if term_list.get('id') != 'termList':
        raise SystemExit('ERROR 学期列表节点位置变了，检查 views 结构')
    term_list['item']['seed'] = {'pickedMonthSeed': 'startMonth'}

    # 2) pickMonth
    pick = flows['flows']['pickMonth']
    steps = [
        {
            'id': 'cmWrite',
            'op': 'storage_write',
            'key': 'calendar_month',
            'input': 'pickedMonthSeed',
        }
    ] + pick['steps']
    pick['steps'] = steps
    for step in pick['steps']:
        if step.get('op') == 'holiday_overview':
            step['month'] = 'pickedMonthSeed'
        if step.get('op') == 'emit' and step.get('input') == 'calendarMonth':
            step['input'] = 'pickedMonthSeed'
            step['saveAs'] = 'calendarMonthView'

    # 3) refreshCalendar
    refresh = flows['flows']['refreshCalendar']
    refresh['steps'] = [
        {
            'id': 'cmRead',
            'op': 'storage_read',
            'key': 'calendar_month',
            'default': '',
            'saveAs': 'pickedMonth',
        }
    ] + refresh['steps']
    for step in refresh['steps']:
        if step.get('op') == 'semester_overview':
            step['monthIn'] = 'pickedMonth'
            step['saveMonthAs'] = 'calendarMonthView'
        if step.get('op') == 'holiday_overview':
            step['month'] = 'calendarMonthView'
        if step.get('op') == 'emit' and step.get('input') == 'calendarMonth':
            step['input'] = 'calendarMonthView'
            step['saveAs'] = 'calendarMonthView'

    return {'manifest': manifest, 'views': views, 'flows': flows}


def main(argv):
    check = '--check' in argv
    built = build()
    if check:
        problems = []
        for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows')):
            actual = load(TARGET / name)
            if actual != built[key]:
                problems.append(name)
        if problems:
            print('MISMATCH ' + ', '.join(problems))
            return 1
        print('check ok ' + VERSION)
        return 0
    out = TARGET
    out.mkdir(parents=True, exist_ok=True)
    (out / 'manifest.json').write_text(
        json.dumps(built['manifest'], ensure_ascii=False, indent=2) + '\n', encoding='utf-8'
    )
    (out / 'views.json').write_text(
        json.dumps(built['views'], ensure_ascii=False, indent=2) + '\n', encoding='utf-8'
    )
    (out / 'flows.json').write_text(
        json.dumps(built['flows'], ensure_ascii=False, indent=2) + '\n', encoding='utf-8'
    )
    print('built ' + str(out))
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))
