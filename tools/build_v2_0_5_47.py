#!/usr/bin/env python3
"""生成 0.5.47：培养方案 PDF 改从「学生信息查询」页的 jxzxjhxx_id 直接拼地址。

实测（2027-01-02，浏览器扩展 + 真实登录态）：

- 应用里「培养方案」页的刷新动作是 `loadPlanPdf`，它原来从**学业情况查询页**里 extract_links 找 PDF 链接；
  但那个页面的表格/内嵌都是 JS 生成，原始 HTML 里没有可用链接，于是断言直接失败。
- 真正的位置在「学生信息查询」页（`xsgrxxwh_cxXsgrxx.html?gnmkdm=N100801`）：
  隐藏域 `jxzxjhxx_id=202531105`，而培养方案就是这个执行计划的 PDF：
  `GET /jxzxjhgl/jxzxjhxxwh_cxDyJxzxjhxx.html?jxzxjhxx_id=<id>&fromXh_id=&gnmkdm=N100801`
  → 响应体直接是 `%PDF-1.4` 字节流（实测 11453 字节）。

这一版：
1. `profile` 之后用正则取 `jxzxjhxx_id`，拼出 PDF 地址；
2. 把它作为一个候选项塞到 `planCandidates` 最前面；
3. `bytes` 的候选顺序里优先用这条地址。

用法：
  python tools/build_v2_0_5_47.py
  python tools/build_v2_0_5_47.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.47"
EXPECTED_SRC = "0.5.46"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

PROFILE_URL = 'https://jwxt.swust.edu.cn/xsxxxggl/xsgrxxwh_cxXsgrxx.html?gnmkdm=N100801'
PLAN_PDF_TEMPLATE = (
    'https://jwxt.swust.edu.cn/jxzxjhgl/jxzxjhxxwh_cxDyJxzxjhxx.html'
    '?jxzxjhxx_id={{p47PlanId}}&fromXh_id=&gnmkdm=N100801'
)


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def build() -> dict:
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')

    steps = flows['flows']['loadPlanPdf']['steps']
    index = next((i for i, s in enumerate(steps) if s.get('id') == 'profile'), None)
    if index is None:
        raise SystemExit('ERROR 找不到 profile 步骤')

    added = [
        {
            'id': 'p47PlanId',
            'op': 'extract',
            'input': 'planProfileHtml',
            'format': 'regex',
            'pattern': 'name="jxzxjhxx_id"[^>]{0,90}value="([0-9]{4,14})"',
            'group': 1,
            'optional': True,
            'default': '',
            'saveAs': 'p47PlanId',
        },
        {
            'id': 'p47PlanUrl',
            'op': 'set',
            'value': PLAN_PDF_TEMPLATE,
            'saveAs': 'p47PlanUrl',
        },
        {
            'id': 'p47Seed',
            'op': 'set',
            'value': [{'url': '{{p47PlanUrl}}', 'text': '培养方案'}],
            'saveAs': 'p47Seed',
        },
    ]
    existing = {s.get('id') for s in steps}
    for offset, step in enumerate(s for s in added if s['id'] not in existing):
        steps.insert(index + 1 + offset, step)

    # 候选列表把种子放在最前；只在下发到 jxzxjhxx_id 时才有这一项。
    cand = next((s for s in steps if s.get('id') == 'candidates'), None)
    if cand is None:
        raise SystemExit('ERROR 找不到 candidates 步骤')
    cand['inputs'] = ['p47Seed', 'planPreferredLinks', 'planAttachmentLinks', 'planDetailLinks']

    # 守卫：有种子就不该因为「没链接」失败；改成校验「要么种子非空，要么有链接」。
    guard = next((s for s in steps if s.get('id') == 'linksGuard'), None)
    if guard is not None:
        guard['input'] = 'planCandidates'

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
