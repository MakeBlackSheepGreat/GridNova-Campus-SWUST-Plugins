#!/usr/bin/env python3
"""生成 0.5.33：恢复培养方案 Index 页，并把 4000-8000 / 8000-12000 字符也落存储。

派生自 0.5.28，改动只有 `syncJwglxtPlan.fetchPlanPage` 的 URL：

  旧：https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default
  新：https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515

为什么：真机连续三个版本都是 `PARSER_TABLE_NOT_FOUND: 实得 0 张`（选择器已放宽到 `table`），
而 0.5.28 的诊断步骤写进存储的 `plan_page_head` 也是空串——`extract(regex)` 在非文本响应上取不到内容。
两者合起来说明这个请求拿回来的不是 HTML 表格页，而是 `echarts=1` 触发的图表数据。
去掉 `echarts` / `layout` 让服务端回表格页。

另外把最终 URL 与页面长度写进插件存储（`plan_page_url`），下一次真机同步可直接读出定位。

用法：
  python tools/build_v2_0_5_29.py
  python tools/build_v2_0_5_29.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.33"
EXPECTED_SRC = "0.5.32"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

OLD_URL = 'https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqk.html?gnmkdm=N105515'
NEW_URL = 'https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515'

OLD_PATTERN = '^([\\s\\S]{0,4000})'
SLICE_MID_PATTERN = '^[\\s\\S]{4000}([\\s\\S]{0,4000})'
SLICE_TAIL_PATTERN = '^[\\s\\S]{8000}([\\s\\S]{0,4000})'
NEW_PATTERN = '^([\\s\\S]{0,4000})'


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def build() -> dict:
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')

    steps = flows['flows']['syncJwglxtPlan']['steps']
    fetch = next((s for s in steps if s.get('id') == 'fetchPlanPage'), None)
    if fetch is None:
        raise SystemExit('ERROR 找不到 fetchPlanPage')
    if fetch.get('url') != OLD_URL:
        raise SystemExit('ERROR fetchPlanPage.url 与预期不符: ' + str(fetch.get('url')))
    fetch['url'] = NEW_URL

    diag = next((s for s in steps if s.get('id') == 'diagPlanPageHead'), None)
    if diag is None:
        raise SystemExit('ERROR 找不到 diagPlanPageHead')
    if diag.get('pattern') != OLD_PATTERN:
        raise SystemExit('ERROR diagPlanPageHead.pattern 与预期不符: ' + str(diag.get('pattern')))
    diag['pattern'] = NEW_PATTERN

    # 0.5.33：再抓中段与尾段，用来找页面自己的数据接口调用。
    if not any(s.get('id') == 'diagPlanPageMid' for s in steps):
        head_index = steps.index(diag)
        steps.insert(
            head_index + 2,
            {
                'id': 'diagPlanPageMid',
                'op': 'extract',
                'input': 'syncPlanPage',
                'format': 'regex',
                'pattern': SLICE_MID_PATTERN,
                'group': 1,
                'optional': True,
                'default': '',
                'saveAs': 'planPageMid',
            },
        )
        steps.insert(
            head_index + 3,
            {
                'id': 'diagPlanPageMidWrite',
                'op': 'storage_write',
                'key': 'plan_page_mid',
                'input': 'planPageMid',
            },
        )
        steps.insert(
            head_index + 4,
            {
                'id': 'diagPlanPageTail',
                'op': 'extract',
                'input': 'syncPlanPage',
                'format': 'regex',
                'pattern': SLICE_TAIL_PATTERN,
                'group': 1,
                'optional': True,
                'default': '',
                'saveAs': 'planPageTail',
            },
        )
        steps.insert(
            head_index + 5,
            {
                'id': 'diagPlanPageTailWrite',
                'op': 'storage_write',
                'key': 'plan_page_tail',
                'input': 'planPageTail',
            },
        )

    # 把实际 URL 落到存储，便于下次真机同步直接核对取的是哪一页。
    # 0.5.29 已经插过这一步，重复插入会让导入报「流程内步骤 id 重复」（真机实测）。
    if any(s.get('id') == 'diagPlanPageUrl' for s in steps):
        return {'manifest': manifest, 'views': views, 'flows': flows}
    index = steps.index(fetch)
    steps.insert(
        index + 1,
        {
            'id': 'diagPlanPageUrl',
            'op': 'storage_write',
            'key': 'plan_page_url',
            'input': 'syncPlanUrl',
        },
    )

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
        (TARGET / 'README.md').write_text(
            readme.read_text(encoding='utf-8'), encoding='utf-8'
        )
    for name, key in (('manifest.json', 'manifest'), ('views.json', 'views'), ('flows.json', 'flows')):
        (TARGET / name).write_text(
            json.dumps(built[key], ensure_ascii=False, indent=2) + chr(10),
            encoding='utf-8',
        )
    print('built ' + str(TARGET))
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))