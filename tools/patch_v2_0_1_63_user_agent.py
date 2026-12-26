#!/usr/bin/env python3
"""0.1.63 流程补丁：插件请求 UA 池与按轮轮换（v5.1.1 A-40/A-41/A-42）。

背景
----
v5.1.1 用两个固定 UA 池（``lib/auth/user_agents.dart``：移动端 13 条、桌面端
11 条）给每次同步抽一组浏览器标识：CAS 请求用移动端 UA（只有移动端 UA 才会
渲染手机号 + 短信验证码表单），业务页用桌面端 UA（只有桌面端 UA 才返回完整
HTML），整轮复用同一组。当前 0.1.62 把两条 UA 写成流程里的固定字面量，没有
池、也没有轮换。

做法（只用 0.1.62 已支持的声明式能力，不扩宿主）
-----------------------------------------------
1. 池数据：用 ``map_value`` 的「索引 → UA」映射表达两个池，13/11 条目与
   v5.1.1 逐字一致；下标是短字符串键，UA 全文只作为标量值（微信 UA 176 字符
   超过 ``map_value.values`` 键上限 128，因此只能做值，不能做键）。
2. 轮换状态：``storage_read`` 读 ``ua.mobileIndex`` / ``ua.desktopIndex``
   （缺省 ``"0"``），``map_value`` 把索引推进一格（``"12"→"0"``、``"10"→"0"``），
   再用推进后的索引映射出 UA，``storage_write`` 落盘。全部是确定性的表驱动
   步骤：同一份存储状态必然得到同一组 UA，没有随机源、没有时钟、没有外部
   服务，可离线重放。
3. 轮次边界：在 ``loginWithSms`` 的**全部断言之后**追加落盘步骤，因此只有
   登录成功才推进索引，失败重试仍用本轮的同一组 UA；``sendSmsCode`` /
   ``openLoginPage`` / ``submitLogin``（CAS）与业务页请求读同一份状态，
   一次认证会话内 UA 不变。下一轮登录成功后才换到下一组。
4. 消费侧：``request.headers["User-Agent"]`` 改写成 ``{{uaMobile}}`` /
   ``{{uaDesktop}}``（宿主对头模板做插值并拒绝 CRLF），每个用到 UA 的流程
   在首步插入对应的 ``storage_read``，缺省值仍是 0.1.62 的两条字面量，
   升级后未登录过的用户行为与 0.1.62 完全一致。

命中范围
--------
只碰 26 处 ``User-Agent`` 头（10 个流程）与上述新增步骤，其余 ``headers``
键、URL、流程顺序、``views.json``、``catalog.json`` 都不动；任何结构不符
（步骤缺失、头值既不是基线字面量也不是目标模板、UA 头数量变化）直接报错
退出，不做猜测。

幂等
----
重复执行字节一致：已插入的步骤内容相同即视为通过，头值已是模板即跳过；
内容不同则报错。

用法::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_63_user_agent.py \
        --target <0.1.63 版本目录>
    python .../patch_v2_0_1_63_user_agent.py --target <目录> --check
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

MOBILE_VAR = "uaMobile"
DESKTOP_VAR = "uaDesktop"
MOBILE_INDEX_KEY = "ua.mobileIndex"
DESKTOP_INDEX_KEY = "ua.desktopIndex"
MOBILE_KEY = "ua.mobile"
DESKTOP_KEY = "ua.desktop"
MOBILE_READ_ID = "w63ReadMobileUa"
DESKTOP_READ_ID = "w63ReadDesktopUa"
MOBILE_TEMPLATE = "{{" + MOBILE_VAR + "}}"
DESKTOP_TEMPLATE = "{{" + DESKTOP_VAR + "}}"

# 0.1.62 的两条字面量：既是消费侧缺省值，也是补丁的「改前」指纹。
DEFAULT_MOBILE = (
    "Mozilla/5.0 (Linux; Android 13; NX302J) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
)
DEFAULT_DESKTOP = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
)

# --- POOL:BEGIN（由 v5.1.1 lib/auth/user_agents.dart 逐字转录，勿手改）
MOBILE_POOL: tuple[str, ...] = (
    # Chrome/Android
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36",
    "Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36",
    "Mozilla/5.0 (Linux; Android 14; NX302J) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Mobile Safari/537.36",
    "Mozilla/5.0 (Linux; Android 12; V2118A) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36",
    "Mozilla/5.0 (Linux; Android 13; 2211133C) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/127.0.0.0 Mobile Safari/537.36",
    # Edge/Android
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36 EdgA/131.0.0.0",
    "Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36 EdgA/130.0.0.0",
    # Safari/iOS
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Mobile/15E148 Safari/604.1",
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1",
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1",
    # Firefox/Android
    "Mozilla/5.0 (Android 14; Mobile; rv:132.0) Gecko/132.0 Firefox/132.0",
    "Mozilla/5.0 (Android 13; Mobile; rv:131.0) Gecko/131.0 Firefox/131.0",
    # MicroMessenger/Android
    "Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Mobile Safari/537.36 XWEB/1220093 MMWEBSDK/20240404 MicroMessenger/8.0.49.2600",
)
DESKTOP_POOL: tuple[str, ...] = (
    # Chrome/Windows
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36",
    # Edge/Windows
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 Edg/130.0.0.0",
    # Chrome/macOS
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36",
    # Safari/macOS
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15",
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15",
    # Firefox/Windows
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:132.0) Gecko/20100101 Firefox/132.0",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:131.0) Gecko/20100101 Firefox/131.0",
)
# --- POOL:END

MOBILE_COUNT = 13
DESKTOP_COUNT = 11

# 26 处 UA 头：(流程, 步骤 id, 池类型)。顺序与 0.1.60 起各版本一致。
UA_SLOTS: tuple[tuple[str, str, str], ...] = (
    ("loadAcademicPlan", "academicProfile", "desktop"),
    ("sendSmsCode", "sendCode", "mobile"),
    ("loginWithSms", "openLoginPage", "mobile"),
    ("loginWithSms", "submitLogin", "mobile"),
    ("loginWithSms", "verifyMenuApi", "desktop"),
    ("restoreSession", "restoreProbe", "desktop"),
    ("syncJwglxtLight", "probeSession", "desktop"),
    ("syncJwglxtLight", "fetchTimetable", "desktop"),
    ("syncJwglxtLight", "fetchExams", "desktop"),
    ("syncJwglxtFull", "probeSession", "desktop"),
    ("syncJwglxtFull", "fetchTimetable", "desktop"),
    ("syncJwglxtFull", "fetchExams", "desktop"),
    ("syncJwglxtFull", "fetchGrades", "desktop"),
    ("syncJwglxtFull", "fetchPlanPage", "desktop"),
    ("syncJwglxtFull", "fetchProfile", "desktop"),
    ("syncAexpLight", "aexpCas", "mobile"),
    ("syncAexpLight", "aexpWarmIndex", "desktop"),
    ("syncAexpLight", "aexpWarmLeft", "desktop"),
    ("syncAexpLight", "aexpPages", "desktop"),
    ("syncAexpFull", "aexpCas", "mobile"),
    ("syncAexpFull", "aexpWarmIndex", "desktop"),
    ("syncAexpFull", "aexpWarmLeft", "desktop"),
    ("syncAexpFull", "aexpPages", "desktop"),
    ("syncMatrixFull", "matrixCas", "mobile"),
    ("syncMatrixFull", "matrixFetchLinks", "desktop"),
    ("loadPlanPdf", "profile", "desktop"),
)

ROLL_FLOW = "loginWithSms"

# 带 headers 的请求步骤类型（三者都用同一套模板插值，且都拒绝 CRLF）。
UA_STEP_OPS = frozenset({"request", "http_pages", "fetch_urls"})
ROLL_STEP_IDS: tuple[str, ...] = (
    "w63UaMobileIndexRead",
    "w63UaMobileIndexNext",
    "w63UaMobileRolled",
    "w63UaMobileCommit",
    "w63UaMobileIndexCommit",
    "w63UaDesktopIndexRead",
    "w63UaDesktopIndexNext",
    "w63UaDesktopRolled",
    "w63UaDesktopCommit",
    "w63UaDesktopIndexCommit",
)


def load_flows(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def dump_flows(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def _next_index_map(count: int) -> dict[str, str]:
    return {str(index): str((index + 1) % count) for index in range(count)}


def _agent_map(pool: tuple[str, ...]) -> dict[str, str]:
    return {str(index): agent for index, agent in enumerate(pool)}


def read_step(kind: str) -> dict:
    if kind == "mobile":
        return {
            "id": MOBILE_READ_ID,
            "op": "storage_read",
            "key": MOBILE_KEY,
            "default": DEFAULT_MOBILE,
            "saveAs": MOBILE_VAR,
        }
    if kind == "desktop":
        return {
            "id": DESKTOP_READ_ID,
            "op": "storage_read",
            "key": DESKTOP_KEY,
            "default": DEFAULT_DESKTOP,
            "saveAs": DESKTOP_VAR,
        }
    raise SystemExit(f"未知 UA 池类型：{kind}")


def roll_steps() -> list[dict]:
    """登录成功后推进一轮：索引 +1（按池长取模），并把新一组 UA 落盘。

    落盘的 UA 一定来自池表：``map_value`` 的键只有 ``"0".."N-1"``，异常索引
    走 ``default`` 回落到 0.1.62 的基线字面量，不会把任意字符串带进请求头。
    """

    return [
        {
            "id": "w63UaMobileIndexRead",
            "op": "storage_read",
            "key": MOBILE_INDEX_KEY,
            "default": "0",
            "saveAs": "uaMobileIndex",
        },
        {
            "id": "w63UaMobileIndexNext",
            "op": "map_value",
            "input": "uaMobileIndex",
            "values": _next_index_map(MOBILE_COUNT),
            "default": "0",
            "saveAs": "uaMobileIndexNext",
        },
        {
            "id": "w63UaMobileRolled",
            "op": "map_value",
            "input": "uaMobileIndexNext",
            "values": _agent_map(MOBILE_POOL),
            "default": DEFAULT_MOBILE,
            "saveAs": "uaMobileNext",
        },
        {
            "id": "w63UaMobileCommit",
            "op": "storage_write",
            "key": MOBILE_KEY,
            "input": "uaMobileNext",
        },
        {
            "id": "w63UaMobileIndexCommit",
            "op": "storage_write",
            "key": MOBILE_INDEX_KEY,
            "input": "uaMobileIndexNext",
        },
        {
            "id": "w63UaDesktopIndexRead",
            "op": "storage_read",
            "key": DESKTOP_INDEX_KEY,
            "default": "0",
            "saveAs": "uaDesktopIndex",
        },
        {
            "id": "w63UaDesktopIndexNext",
            "op": "map_value",
            "input": "uaDesktopIndex",
            "values": _next_index_map(DESKTOP_COUNT),
            "default": "0",
            "saveAs": "uaDesktopIndexNext",
        },
        {
            "id": "w63UaDesktopRolled",
            "op": "map_value",
            "input": "uaDesktopIndexNext",
            "values": _agent_map(DESKTOP_POOL),
            "default": DEFAULT_DESKTOP,
            "saveAs": "uaDesktopNext",
        },
        {
            "id": "w63UaDesktopCommit",
            "op": "storage_write",
            "key": DESKTOP_KEY,
            "input": "uaDesktopNext",
        },
        {
            "id": "w63UaDesktopIndexCommit",
            "op": "storage_write",
            "key": DESKTOP_INDEX_KEY,
            "input": "uaDesktopIndexNext",
        },
    ]


def _steps(flow: dict, name: str) -> list:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{name} 缺少 steps")
    return steps


def _find(steps: list, step_id: str) -> int:
    hits = [index for index, step in enumerate(steps) if step.get("id") == step_id]
    if len(hits) > 1:
        raise SystemExit(f"步骤 {step_id} 出现多次")
    return hits[0] if hits else -1


def _insert_read(flow_name: str, flow: dict, kind: str) -> bool:
    steps = _steps(flow, flow_name)
    expected = read_step(kind)
    index = _find(steps, expected["id"])
    if index >= 0:
        if steps[index] != expected:
            raise SystemExit(f"{flow_name}.{expected['id']} 已存在但内容不同")
        return False
    steps.insert(0, expected)
    return True


def _rewrite_header(flow_name: str, flow: dict, step_id: str, kind: str) -> bool:
    steps = _steps(flow, flow_name)
    index = _find(steps, step_id)
    if index < 0:
        raise SystemExit(f"{flow_name} 缺少步骤 {step_id}")
    step = steps[index]
    if step.get("op") not in UA_STEP_OPS:
        raise SystemExit(f"{flow_name}.{step_id} 不是带请求头的步骤（op={step.get('op')}）")
    headers = step.get("headers")
    if not isinstance(headers, dict):
        raise SystemExit(f"{flow_name}.{step_id} 缺少 headers")
    current = headers.get("User-Agent")
    target = MOBILE_TEMPLATE if kind == "mobile" else DESKTOP_TEMPLATE
    baseline = DEFAULT_MOBILE if kind == "mobile" else DEFAULT_DESKTOP
    if current == target:
        return False
    if current != baseline:
        raise SystemExit(
            f"{flow_name}.{step_id} 的 User-Agent 既不是基线字面量也不是目标模板"
        )
    headers["User-Agent"] = target
    return True


def _count_user_agents(document: dict) -> int:
    total = 0
    for flow in document["flows"].values():
        for step in flow.get("steps") or []:
            headers = step.get("headers") if isinstance(step, dict) else None
            if isinstance(headers, dict) and "User-Agent" in headers:
                total += 1
    return total


def apply(document: dict) -> dict:
    if document.get("schemaVersion") != 2:
        raise SystemExit("flows.json 的 schemaVersion 应为 2")
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows.json 缺少 flows 对象")

    baseline_ua_total = _count_user_agents(document)
    if baseline_ua_total != len(UA_SLOTS):
        raise SystemExit(
            f"User-Agent 头数量应为 {len(UA_SLOTS)}，实际 {baseline_ua_total}"
        )

    touched_flows: dict[str, list[str]] = {}
    rewritten = 0
    inserted_reads = 0
    for flow_name, step_id, kind in UA_SLOTS:
        flow = flows.get(flow_name)
        if not isinstance(flow, dict):
            raise SystemExit(f"缺少流程 {flow_name}")
        if _rewrite_header(flow_name, flow, step_id, kind):
            rewritten += 1
        actions = touched_flows.setdefault(flow_name, [])
        actions.append(step_id)

    for flow_name, kinds in _flow_read_plan().items():
        flow = flows.get(flow_name)
        if not isinstance(flow, dict):
            raise SystemExit(f"缺少流程 {flow_name}")
        for kind in kinds:
            if _insert_read(flow_name, flow, kind):
                inserted_reads += 1

    roll_flow = flows.get(ROLL_FLOW)
    if not isinstance(roll_flow, dict):
        raise SystemExit(f"缺少流程 {ROLL_FLOW}")
    roll_inserted = _append_roll(roll_flow)

    total = _count_user_agents(document)
    if total != len(UA_SLOTS):
        raise SystemExit(f"补丁后 User-Agent 头数量异常：{total}")

    return {
        "rewritten_headers": rewritten,
        "inserted_reads": inserted_reads,
        "roll_steps_inserted": roll_inserted,
        "flows": sorted(touched_flows),
    }


def _flow_read_plan() -> dict[str, tuple[str, ...]]:
    plan: dict[str, list[str]] = {}
    for flow_name, _step_id, kind in UA_SLOTS:
        kinds = plan.setdefault(flow_name, [])
        if kind not in kinds:
            kinds.append(kind)
    return {name: tuple(kinds) for name, kinds in plan.items()}


def _append_roll(flow: dict) -> int:
    steps = _steps(flow, ROLL_FLOW)
    expected = roll_steps()
    total = len(ROLL_STEP_IDS)
    tail = steps[-total:] if len(steps) >= total else []
    present = [step_id for step_id in ROLL_STEP_IDS if _find(steps, step_id) >= 0]
    if present:
        if [step.get("id") for step in tail] != list(ROLL_STEP_IDS):
            raise SystemExit("轮换步骤不在流程末尾或顺序不符")
        if tail != expected:
            raise SystemExit("轮换步骤已存在但内容不同")
        return 0
    steps.extend(expected)
    return total


def patch_file(target: Path, *, check: bool) -> dict:
    path = target / "flows.json"
    if not path.is_file():
        raise SystemExit(f"缺少 {path}")
    document = load_flows(path)
    summary = apply(document)
    text = dump_flows(document)
    current = path.read_text(encoding="utf-8")
    if check:
        if current != text:
            raise SystemExit(f"{path} 与重算结果不一致")
        return summary
    if current != text:
        path.write_text(text, encoding="utf-8", newline="\n")
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.63 版本目录")
    parser.add_argument("--check", action="store_true", help="只比较，不写目标目录")
    args = parser.parse_args()
    target = Path(args.target).resolve()
    summary = patch_file(target, check=args.check)
    print(("check ok" if args.check else "patched") + f": {target}")
    print(f"  改写 UA 头 {summary['rewritten_headers']} 处")
    print(f"  插入 UA 读取步骤 {summary['inserted_reads']} 个")
    print(f"  插入轮换步骤 {summary['roll_steps_inserted']} 个")
    print(f"  涉及流程 {len(summary['flows'])} 个：{','.join(summary['flows'])}")


if __name__ == "__main__":
    main()
