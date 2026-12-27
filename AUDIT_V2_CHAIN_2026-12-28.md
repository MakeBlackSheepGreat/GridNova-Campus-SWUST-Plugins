# plugins-v2 版本链审计（0.1.11–0.1.80）

日期：2026-12-28。范围：`plugins-v2/cn.swust.campus-v2/` 全部版本目录、`tools/build_v2_*.py`、
`tools/patch_v2_*.py`、`tools/verify_v2_*.dart`、`spec/schemas/`。
本次只读插件源码并要求历史目录冻结，未改任何 `views.json` / `flows.json` / `manifest.json`，
未签名、未进 `catalog.json`、未安装到设备。

## 1. 可安装性结论

| 对象 | 宿主 1.18.0 可安装 | 说明 |
|---|---|---|
| `0.1.69`–`0.1.80` | 是 | `hostRange` 下限 1.13–1.18，均包含当前宿主协议 1.18.0；`schemaVersion: 2` 与 `data.read`/`data.write` 能力都在 `PluginManifest.parse` 支持范围内 |
| `0.1.82`（当前链头，在建） | 是，但功能不全 | `hostRange >=1.18.0 <2.0.0`、20 项 features 均在限内；只含 `0.1.80` 的 auth flow 切片，同样缺 `0.1.75`/`0.1.76`，且尚无验证器 |
| `0.1.80` | 是，但功能不全 | 只含 `0.1.77`→`0.1.80` 的累计切片，缺 `0.1.75` 考试面板与 `0.1.76` 学分/培养方案切片 |
| `0.1.53`–`0.1.55` | 否 | `features[19]` 长度 86/94/103 超过宿主 80 字上限，`PluginManifest.parse` 抛 `MANIFEST_INVALID`；目录冻结，无法原地修 |
| 历史版本目录 | 不改动 | 改写会改变 `digest`，使已签包摘要、签名与应用内已安装记录对不上 |

## 2. 链结构

```
0.1.69 <- 0.1.68
0.1.69 -> 0.1.70 -> 0.1.71 -> 0.1.72 -> 0.1.73 -> 0.1.74
                                                |-> 0.1.75  考试面板（未并入后续）
                                                |-> 0.1.76  学分/培养方案（未并入后续）
                                                |-> 0.1.77 -> 0.1.78 -> 0.1.79 -> 0.1.80
                                                                                        |-> 0.1.82  auth flow 切片（在建）
```

`tools/build_v2_*.py` 的 `EXPECTED_SRC` 与上图逐条核对一致；12 个生成脚本全部 `--check` 通过，
即每个版本都能由声明的基线幂等复现。

## 3. 缺陷

### D1（严重）0.1.80 丢失 0.1.75 / 0.1.76 两个分支的切片

证据一（页面/流程哈希）：`0.1.74` 与 `0.1.77` 的 9 个页面中 8 个逐字节相同、36/37 条 flow 相同，
只有 `calendar` 与 `pickMonth`/`refreshCalendar` 变化。`0.1.76` 的 `credit`/`plan` 与 `0.1.75` 的
`academics` 在 `0.1.77` 中回到 `0.1.74` 的内容，`0.1.78`–`0.1.80` 因此同样缺失。

证据二（特征标记，检查 `0.1.80` 目录）：

| 切片 | 标记 | 0.1.75 / 0.1.76 | 0.1.80 |
|---|---|---|---|
| 0.1.75 考试面板 | `dateBgTone56`、`checkCircle` | 有 | 无 |
| 0.1.76 学分 | `creditCoursesView76`、`segRate76ReqEarned` | 有 | 无 |
| 0.1.76 培养方案 | `planSemesterGroups76`、`planRequirementsView76` | 有 | 无 |

### D2（中）两条并行分支互不回含

`0.1.75` 与 `0.1.76` 都从 `0.1.74` 派生且都没有子版本；两套切片只能分别审阅，
后续版本要拿到它们必须显式合并。

### D3（中，已冻结）0.1.53–0.1.55 的 `features` 超过 80 字

三份历史 manifest 最后一条功能描述为 86/94/103 字，当前宿主解析即失败。三版从未上架，
目录保持原样；需要可用能力只能在更新的版本里重发。

### D4（已修）`spec/schemas` 与宿主契约漂移

- `plugin_manifest.schema.json` 把 `schemaVersion` 钉为 `1`，能力枚举缺 `data.read`/`data.write`，
  `contributes` 不接受 `id`/`label`/`icon`/`order`/`showAppBar`，版本号正则允许前导零，
  使 `0.1.69`–`0.1.80` 全部“不合规”，而宿主实际能正常解析。
- `plugin_views.schema.json` 停在 v1：`schemaVersion: 1`、`title` 只允许字符串、根节点只允许
  `text/list/card/menu`，与 v2 `views.json` 不符。
- `plugin_flows.schema.json` 的 op 枚举只有 10 个，宿主 `kFlowOperationsV2` 有 50 个。

已按 `lib/plugins/runtime/plugin_manifest.dart`、`declarative_views.dart`、
`declarative_flow.dart` 的实际契约重写，并在文件内注明节点/单步字段由宿主解析器校验，
避免再维护一份易漂移的字段表。

### D5（低）部分补丁脚本没有二次应用守卫

`patch_v2_0_1_67_flows.py`、`patch_v2_0_1_68_views.py`、`patch_v2_0_1_68_flows.py`、
`patch_v2_0_1_70_flows.py`、`patch_v2_0_1_76_views.py` 二次应用不报错（输出不变）。
当前不造成重复追加，但缺少显式拦截，误用时不会立刻暴露。

### D6（已修）验证器协议断言写成等式

`verify_v2_0_1_69/71/72/73/74/75/76/77` 断言 `kHostProtocolVersion` 等于 1.13/1.14/1.15/1.16，
宿主升到 1.18 后全部失败。这是断言口径问题，插件本身仍可安装。
已改为「宿主版本落在该版本声明的 `hostRange` 内」，同时保留 `manifest['hostRange']` 等式断言，
历史声明仍被钉住；`0.1.80` 验证器同样改为包含关系，manifest 断言仍是 `>=1.18.0 <2.0.0`。

### D7（已修）`validate_repo.py` 完全不覆盖 `plugins-v2`

该脚本只读 `catalog.json` 与 `plugins/<id>/<version>/`，对整条 v2 源码链零校验。
新增 `tools/validate_v2_chain.py` 补齐结构、manifest 契约、生成复现、补丁幂等、
验证器形态、分支回退与历史目录冻结。

### D8（已修）验证器两种运行形态混用且无检查

`0.1.61`–`0.1.65`、`0.1.78` 是脚本式（`main(List<String> args)`，需
`dart run <file> <plugin-dir>`），其余是 `flutter test` 文件。用 `flutter test` 跑 `0.1.78`
会在加载阶段编译失败，看起来像用例失败。新校验器检查入口形态与头部注释里的调用方式。

### D9（已修）README 版本范围陈述过期

原文写「`0.1.48` 至 `0.1.59`」，实际目录已到 `0.1.80`；已更新并补版本链说明与工具表。

## 4. 0.1.81 / 0.1.82 并行分支的继承风险

`0.1.75`/`0.1.76`/`0.1.77` 三条分支同源 `0.1.74`，只有 `0.1.77` 被继续接长。
如果 `0.1.81` 与 `0.1.82` 继续各自从 `0.1.80`（或更早基线）派生、只写自己切片的补丁：

1. 两条分支都不含对方的页面/流程改动，先合入一方的产物会在并行版本里静默消失；
2. 缺失是静默的：单版本 `build --check`、`validate_repo.py`、自身验证器都会通过；
3. 一旦并行版本签名上架，回滚只能靠更高版本重发，历史 `digest` 不能改。

准入规则：

- 新版本的 `EXPECTED_SRC` 必须是当前链头；要从旧基线派生，先合并链头再写补丁。
- 提交前跑 `python tools/validate_v2_chain.py --from 0.1.80`，出现 `REGRESSION` 或
  “由 X 派生，而链上紧邻的旧版本是 Y”的 `WARN` 即视为未收口。
- 互不相交的切片（例如一边只动成绩、一边只动校历）要么串行接链
  （后一版从上一版派生），要么发布前用 `compose_v2_cumulative.py` 验证可合成。

已观测到的在建切片：`0.1.82` 目录已落盘，`tools/build_v2_0_1_82.py` 的
`EXPECTED_SRC = "0.1.80"`，只应用 `patch_v2_0_1_82_flows.py`（`views.json` 逐字节复制
`0.1.80`），因此 `0.1.82` 完整继承 `0.1.80` 的缺口（仍缺 `0.1.75`/`0.1.76`），
且若 `0.1.81` 同样从 `0.1.80` 派生，两版互不回含。`0.1.82` 的补丁在
`0.1.74 + 0.1.75…0.1.80` 的合成材料上已验证可直接应用（见第 5 节），
即两条并行切片可以在同一基线上叠加，前提是新版本必须显式合并。

## 5. 形成 cumulative bundle 的步骤（已在内存验证）

```bash
python tools/compose_v2_cumulative.py --base 0.1.74 \
  --apply 0.1.75,0.1.76,0.1.77,0.1.78,0.1.79,0.1.80

# 在建切片（目录尚未落盘）只验补丁兼容性
python tools/compose_v2_cumulative.py --base 0.1.74 \
  --apply 0.1.75,0.1.76,0.1.77,0.1.78,0.1.79,0.1.80 --patch-only 0.1.82
```

2026-12-28 实跑：6 个版本补丁全部按序应用成功，`lost_keys=0`，叶子值保留率 100%；
`0.1.75` 的 `academics`、`0.1.76` 的 `credit`/`plan`、`0.1.78` 的 `auth`、
`0.1.80` 的 `addReview` 均为 `MERGED`（后续补丁也改了同一页面）。
合成结果同时含 `dateBgTone56`、`checkCircle`、`creditCoursesView76`、
`planSemesterGroups76`、`jwglxtNeedCaptcha`，且 `0.1.80` 要删的 `reviewEnd` 已不在。
追加 `--patch-only 0.1.82` 后 `0.1.82` 的 auth flow 补丁同样应用成功，无断言冲突。

落地新版本（由插件负责人执行，本审计不代建业务文件）：

1. `--out` 到临时目录，得到合成的 `views.json`/`flows.json`；
2. 新建目标版本目录（例如 `0.1.83`），manifest 取链头后改 `version`、
   `hostRange`（本次合成材料为 `>=1.18.0 <2.0.0`）、`description`、`features`
   （补 `.75`/`.76` 代表项，注意 20 项与 80 字上限）；
3. 写 `tools/build_v2_0_1_83.py`：`EXPECTED_SRC = "0.1.74"`，按序调用
   `patch_v2_0_1_{75..80}_{views,flows}.py`，并支持 `--check`；
4. 写 `tools/verify_v2_0_1_83_*.dart`，断言 `.75`/`.76` 关键标记存在、`hostRange` 含 1.18.0、
   `.80` 的 `reviewEnd` 已移除；
5. 跑 `validate_v2_chain.py`、`compose_v2_cumulative.py --out` 对照、宿主 `flutter test`
   与 `plugin_sdk validate`，之后才走签名与 catalog 登记。

## 6. 验证器当前状态（2026-12-28 实跑）

| 验证器 | 调用方式 | 结果 |
|---|---|---|
| `verify_v2_0_1_69_grade_ui69.dart` | `flutter test` | 11/11 通过（修正协议断言后） |
| `verify_v2_0_1_70_auth_exams_flow.dart` | `flutter test` | 8/8 通过 |
| `verify_v2_0_1_71_credit_plan.dart` | `flutter test` | 23/23 通过 |
| `verify_v2_0_1_72_plan.dart` | `flutter test` | 17/17 通过 |
| `verify_v2_0_1_73_plan.dart` | `flutter test` | 16/16 通过 |
| `verify_v2_0_1_74_grade_ui.dart` | `flutter test` | 9/9 通过 |
| `verify_v2_0_1_75_exams_parity.dart` | `flutter test` | 6/6 通过 |
| `verify_v2_0_1_76_credit_plan_ui.dart` | `flutter test` | 25/25 通过 |
| `verify_v2_0_1_77_calendar.dart` | `flutter test` | 7/7 通过 |
| `verify_v2_0_1_78_need_captcha.dart` | `dart run <file> <0.1.78-dir>` | 7/7 通过（`flutter test` 会在加载阶段失败，属调用方式错误） |
| `verify_v2_0_1_79_hub_innovation_ui.dart` | `flutter test` | 6/6 通过 |
| `verify_v2_0_1_80_exam_duration.dart` | `flutter test` | 5/5 通过 |

`0.1.82` 尚无验证器，`tools/validate_v2_chain.py` 报
`缺少验证器 tools/verify_v2_0_1_82*.dart`；该切片当前只有 builder 与 flow 补丁。

Windows 下首次直跑可能因系统临时目录句柄报错，把 `TEMP`/`TMP` 指向仓库内临时目录即可，属环境问题。

## 7. 待办

- 由插件负责人决定 `0.1.81`/`0.1.82` 的接链顺序，或按第 5 节发一个 cumulative 版本；
- `0.1.82` 还缺 `tools/verify_v2_0_1_82_*.dart`，补齐前不能作为链头证据；
- `0.1.53`–`0.1.55` 的 `features` 超限只能在更高版本修正，历史目录保持冻结；
- `tools/validate_v2_chain.py` 尚未接入 CI（宿主 `campus-checks.yml` 只跑 analyze/test/build），
  是否在插件仓加工作流由负责人决定；
- 合成产物尚未签名、未登记 catalog、未做设备安装与真实账号验收。
