#!/usr/bin/env python3
"""生成 0.5.56：应用内抓全素质选修课——复刻选课页的分页 POST。

关键发现（浏览器实测）：列表每页条数由隐藏字段 `#xkmcjzxskcs` 控制（默认 10），
把它设成 500 再查询，服务端一次返回全部课程（`#isEnd=true`），素质选修课共 220 门。

插件没有 JS 运行时，所以这一版直接复刻那次 POST：
1. GET 选课页 HTML，用正则取出会话隐藏字段（xqh_id/jg_id_1/njdm_id/zyh_id/zyfx_id/bh_id/…）；
2. POST `zzxkyzb_cxZzxkYzbPartDisplay.html?gnmkdm=N253512`，表单里带上这些字段 +
   `kklxdm=10`（素质选修课）+ `xkmcjzxskcs=500`；
3. 把返回的课程卡片数、其中含「美育」的条数写进插件存储 `electives_probe`。

用法：
  python tools/build_v2_0_5_54.py
  python tools/build_v2_0_5_54.py --check
"""

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DST_VERSION = "0.5.56"
EXPECTED_SRC = "0.5.53"
HOST_RANGE = ">=1.41.0 <2.0.0"

BASE = ROOT / 'plugins-v2/cn.swust.campus-v2' / EXPECTED_SRC
TARGET = ROOT / 'plugins-v2/cn.swust.campus-v2' / DST_VERSION
VERSION = DST_VERSION

INDEX_URL = 'https://jwxt.swust.edu.cn/xsxk/zzxkyzb_cxZxzkYzbIndex.html?gnmkdm=N253512&layout=default'.replace('cxZxzkYzb', 'cxZzxkYzb')
POST_URL = 'https://jwxt.swust.edu.cn/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html?gnmkdm=N253512'

# 页面隐藏字段（值取不到时用默认值，与页面里 $(...).val() 的行为一致）
FIELDS = [
    ('xqh_id', ''),
    ('jg_id_1', ''),
    ('njdm_id', ''),
    ('zyh_id', ''),
    ('zyfx_id', ''),
    ('bh_id', ''),
    ('xkxnm', ''),
    ('xkxqm', ''),
    ('xslbdm', ''),
    ('xbm', ''),
    ('mzm', ''),
    ('xz', ''),
    ('ccdm', ''),
    ('xsbj', ''),
    ('njdm_id_1', ''),
    ('zyh_id_1', ''),
]


def load(path: pathlib.Path):
    return json.loads(path.read_text(encoding='utf-8'))


def camel(name: str) -> str:
    parts = name.split('_')
    return parts[0] + ''.join(p[:1].upper() + p[1:] for p in parts[1:])


def probe_steps():
    steps = [
        {
            'id': 'p54IndexPage',
            'op': 'request',
            'method': 'GET',
            'url': INDEX_URL,
            'headers': {'User-Agent': '{{uaDesktop}}'},
            'responseType': 'html',
            'saveAs': 'p54IndexHtml',
        },
    ]
    for name, default in FIELDS:
        steps.append({
            'id': 'p54F' + camel(name),
            'op': 'extract',
            'input': 'p54IndexHtml',
            'format': 'regex',
            'pattern': 'id="' + name + '"[^>]{0,80}value="([^"]{0,24})"',
            'group': 1,
            'optional': True,
            'default': default,
            'saveAs': 'p54V' + camel(name),
        })
    form = {'kklxdm': '10', 'xkmcjzxskcs': '500', 'rwlx': '1', 'xklc': '1', 'xkly': '1', 'bklx_id': '0'}
    for name, _ in FIELDS:
        form[name] = '{{p54V' + camel(name) + '}}'
    steps.extend([
        {
            'id': 'p54PartDisplay',
            'op': 'request',
            'method': 'POST',
            'url': POST_URL,
            'headers': {
                'User-Agent': '{{uaDesktop}}',
                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                'X-Requested-With': 'XMLHttpRequest',
            },
            'form': form,
            'responseType': 'html',
            'saveAs': 'p54PartHtml',
        },
        {
            'id': 'p54Cards',
            'op': 'parse_html_records',
            'input': 'p54PartHtml',
            'itemSelector': 'div.panel.panel-info',
            'allowEmpty': True,
            'saveAs': 'p54CardRows',
            'fields': {'text': {'textFallback': True}},
        },
        {
            'id': 'p54Aesthetic',
            'op': 'filter_list',
            'input': 'p54CardRows',
            'field': 'text',
            'matches': '美育',
            'saveAs': 'p54AestheticRows',
        },
        {
            'id': 'p54TotalCount',
            'op': 'count_list',
            'input': 'p54CardRows',
            'saveAs': 'p54Total',
        },
        {
            'id': 'p54AestheticCount',
            'op': 'count_list',
            'input': 'p54AestheticRows',
            'saveAs': 'p54Aesthetic',
        },
        {
            'id': 'p54Summary',
            'op': 'set',
            'value': '{{p54Total}}/{{p54Aesthetic}}',
            'saveAs': 'p54Summary',
        },
        {
            'id': 'p54Write',
            'op': 'storage_write',
            'key': 'electives_probe',
            'input': 'p54Summary',
        },
    ])
    return steps


def build() -> dict:
    manifest = load(BASE / 'manifest.json')
    manifest['version'] = VERSION
    manifest['hostRange'] = HOST_RANGE
    views = load(BASE / 'views.json')
    flows = load(BASE / 'flows.json')

    steps = flows['flows']['refreshCredit']['steps']
    meta = flows['flows']['refreshCredit']
    added = [s for s in probe_steps() if not any(x.get('id') == s['id'] for x in steps)]
    # 探针放在流程最前：先拿数据再走原有逻辑
    # 探针放在流程末尾，且每一步都允许失败继续：它只负责把门数写进存储，
    # 绝不能因为选课页结构变化而中断学分页本身的计算（0.5.55 就是这样把学分页打成空白的）。
    for step in added:
        step.setdefault('onFail', 'continue')
    flows['flows']['refreshCredit'] = {
        **{k: v for k, v in meta.items() if k != 'steps'},
        'steps': steps + added,
    }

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