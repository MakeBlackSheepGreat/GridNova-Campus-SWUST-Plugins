#!/usr/bin/env python3
"""生成 0.5.36：移除 0.5.26–0.5.35 的培养方案诊断步骤，恢复原请求。

诊断结论（已写进 docs/acceptance/b3-device-sync-2027-01-02.md §12）：
`xsxy/xsxyqk_cxXsxyqkIndex.html` 返回的是 zfsoft 前端框架壳 + 查询表单，
数据要靠 POST 回同一路径（表单含 `xh_id`、学年/学期、各类状态勾选等隐藏参数）才会渲染；
`xsxyqk_cxXsxyqk.html`（去掉 Index）服务端直接报「请求的方法 cxXsxyqk 在对象 XsxyqkAction 中未定义」。

0.5.35 又试了 POST（带 queryModel 表单字段）：响应仍是同一个框架外壳，没有表格——
说明数据要靠页面里的 AJAX 再取（数据区在 20KB 之后）。为此这版把诊断步骤全部移除（避免往插件存储写 12KB 页面片段），
`fetchPlanPage` 恢复为原始 URL，培养方案继续在同步摘要里显示「未保存」，不做假成功。

用法：
  python tools/build_v2_0_5_34.py
  python tools/build_v2_0_5_34.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.36"
EXPECTED_SRC = "0.5.35"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

ORIGINAL_URL = 'https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default'
DIAG_IDS = (
    'diagPlanPageUrl',
    'diagPlanPageHead',
    'diagPlanPageHeadWrite',
    'diagPlanPageMid',
    'diagPlanPageMidWrite',
    'diagPlanPageTail',
    'diagPlanPageTailWrite',
    'diagPostPlan',
    'diagPostHead',
    'diagPostHeadWrite',
    'diagSlice3',
    'diagSlice3Write',
    'diagSlice4',
    'diagSlice4Write',
)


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
    fetch['url'] = ORIGINAL_URL

    kept = [s for s in steps if s.get('id') not in DIAG_IDS]
    if len(kept) == len(steps):
        raise SystemExit('ERROR 没找到要移除的诊断步骤')
    flows['flows']['syncJwglxtPlan']['steps'] = kept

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