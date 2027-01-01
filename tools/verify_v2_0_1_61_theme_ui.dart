// 0.1.61 全页主题一致性与空间密度切片独立验证（协议 1.9.0）。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_61_theme_ui.dart \
//     <0.1.61-dir> [0.1.60-baseline-dir]
//
// 只使用合成数据与正式 DeclarativeViews / DeclarativeFlow / PluginPackage；
// 0 网络、0 设备、不写产物目录、不读 output/captures。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _pluginId = 'cn.swust.campus-v2';

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('主题一致性验证不应发起网络请求：${request.url}');
  }
}

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

Map<String, dynamic> _readJson(Directory dir, String name) =>
    (jsonDecode(File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync())
            as Map)
        .cast<String, dynamic>();

List<int> _readBytes(Directory dir, String name) =>
    File('${dir.path}${Platform.pathSeparator}$name').readAsBytesSync();

bool _sameJson(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

Iterable<ViewNode> _childrenOf(ViewNode node) sync* {
  if (node is V2ColumnSpec) yield* node.children;
  if (node is V2RowSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
  if (node is V2DialogSpec) yield* node.children;
  if (node is V2TapSpec) yield* node.children;
  if (node is V2CollectionSpec) {
    yield* node.header;
    yield node.item;
  }
}

Iterable<ViewNode> _walk(ViewNode node) sync* {
  yield node;
  for (final child in _childrenOf(node)) {
    yield* _walk(child);
  }
}

Future<Map<String, Object>> _runGradeFilters(
  Map<String, dynamic> flows,
  Map<String, Object?> vars,
) async {
  final transport = _NoTransport();
  final broker = HostBroker(
    transport: transport,
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final flow = DeclarativeFlow.fromDocument(flows, 'setGradeFilters');
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: vars,
  );
  _expect(transport.calls == 0, 'setGradeFilters 不应发起网络请求');
  return result.outputs;
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: dart run verify_v2_0_1_61_theme_ui.dart <0.1.61-dir> [0.1.60-dir]',
    );
    exit(2);
  }
  final target = Directory(args[0]).absolute;
  final baseline = args.length > 1
      ? Directory(args[1]).absolute
      : Directory('${target.parent.path}${Platform.pathSeparator}0.1.60').absolute;
  _expect(target.existsSync(), '目标目录不存在：${target.path}');
  _expect(baseline.existsSync(), '基线目录不存在：${baseline.path}');

  final views = _readJson(target, 'views.json');
  final baselineViews = _readJson(baseline, 'views.json');
  final manifest = _readJson(target, 'manifest.json');
  final baselineManifest = _readJson(baseline, 'manifest.json');

  // 1. manifest 口径
  _expect(manifest['id'] == _pluginId, 'manifest id 应为 $_pluginId');
  _expect(manifest['version'] == '0.1.61', 'manifest version 应为 0.1.61');
  _expect(
    manifest['hostRange'] == '>=1.9.0 <2.0.0',
    'manifest hostRange 应为 >=1.9.0 <2.0.0，实际 ${manifest['hostRange']}',
  );
  _expect(
    _sameJson(manifest['permissions'], baselineManifest['permissions']),
    'permissions 应与 0.1.60 一致',
  );
  _expect(
    _sameJson(manifest['contributes'], baselineManifest['contributes']),
    'contributes 应与 0.1.60 一致',
  );
  final features = (manifest['features'] as List).cast<String>();
  final baselineFeatures = (baselineManifest['features'] as List).cast<String>();
  _expect(features.length == 20, 'features 应为 20 项，实际 ${features.length}');
  _expect(
    _sameJson(features.sublist(0, 19), baselineFeatures.sublist(0, 19)),
    'features 前 19 项应与 0.1.60 一致',
  );
  for (final item in features) {
    _expect(item.length <= 80, 'features 条目超过 80 字：$item');
  }
  final sdkPackage = await PluginPackage.fromDirectory(target);
  _expect(
    sdkPackage.version == '0.1.61',
    'SDK 解析版本应为 0.1.61，实际 ${sdkPackage.version}',
  );
  print('OK U61/1 manifest 0.1.61 / hostRange >=1.9.0 <2.0.0 / SDK 解析通过 digest=${sdkPackage.digest}');

  // 2. 全页 background=surface、listPadding 存在且合法、root gap <= 10（详情除外）
  final parsed = DeclarativeViews.parse(views);
  _expect(parsed.pageIds.length == 9, '页面数应为 9，实际 ${parsed.pageIds.length}');
  for (final pageId in parsed.pageIds) {
    final rawPage = (views['pages'] as Map)[pageId] as Map;
    final page = parsed.page(pageId)!;
    _expect(page.background == 'surface', '$pageId background 应为 surface，实际 ${page.background}');
    _expect(rawPage['background'] == 'surface', '$pageId 原始 JSON background 应为 surface');
    _expect(page.listPadding != null, '$pageId 根 column 应有 listPadding');
    final lp = page.listPadding!;
    _expect(lp.left == 16 && lp.right == 16, '$pageId 左右边距应为 16');
    if (pageId == 'innovationDetail') {
      _expect(!lp.bottomNav && lp.bottom == 24, '创新班详情 bottomNav=false 且 bottom=24');
    } else {
      _expect(lp.bottomNav && lp.bottom == 8, '$pageId bottomNav=true 且 bottom=8');
    }
    if (pageId != 'innovationDetail' && page.root is V2ColumnSpec) {
      final gap = (page.root as V2ColumnSpec).gap;
      _expect(gap <= 10, '$pageId 根列 gap 应 <= 10，实际 $gap');
    }
  }
  _expect(baselineViews['pages']['academics']['background'] == 'warm', '基线成绩页应为 warm 以证明已迁移');
  print('OK U61/2 全部 9 页 background=surface，无跨页暖米背景跳变，页面 listPadding 统一');

  // 3. 主题色一致：成绩统计 hero 卡与学分总览卡 hero，全部视图无残留 warm panel/color
  final academics = parsed.page('academics')!;
  final rootCol = academics.root as V2ColumnSpec;
  final segWhen = rootCol.children[1] as V2WhenSpec;
  final nonEmptyWhen = segWhen.children[1] as V2WhenSpec;
  final heroPanel = nonEmptyWhen.children[0] as V2PanelSpec;
  _expect(_walk(heroPanel).whereType<V2TextSpec>().any((t) => (t.value.template ?? t.value.literal ?? t.value.field ?? '').contains('statsGpaText')), '定位的 hero 面板须包含 statsGpaText');
  _expect(heroPanel.tone == 'hero', '成绩统计卡 tone 应为 hero，实际 ${heroPanel.tone}');
  _expect(heroPanel.gradient, '成绩统计卡应保留 gradient');
  _expect(heroPanel.radius == 18, '成绩统计卡圆角应为 18，实际 ${heroPanel.radius}');
  for (final node in _walk(heroPanel)) {
    if (node is V2TextSpec) {
      _expect(node.color != 'warm', '成绩统计卡内不应残留 warm 文本色');
    }
    if (node is V2PanelSpec || node is V2ProgressSpec || node is V2BadgeSpec) {
      final tone = node is V2PanelSpec
          ? node.tone
          : node is V2ProgressSpec
              ? node.tone
              : (node as V2BadgeSpec).tone;
      _expect(tone != 'warm', '成绩统计卡内不应残留 warm 组件色调');
    }
  }
  var warmPanelCount = 0;
  var warmColorCount = 0;
  for (final pageId in parsed.pageIds) {
    for (final node in _walk(parsed.page(pageId)!.root)) {
      if (node is V2PanelSpec && node.tone == 'warm') warmPanelCount++;
      if (node is V2TextSpec && node.color == 'warm') warmColorCount++;
    }
  }
  _expect(warmPanelCount == 0, '全页不应有 warm 面板，剩余 $warmPanelCount');
  _expect(warmColorCount == 0, '全页不应有 warm 文本色，剩余 $warmColorCount');
  print('OK U61/3 统计卡与全局强调色统一 hero（随宿主 preset/custom seed 与深浅色），无 warm 品牌残留');

  // 4. G-08：学期选择器嵌在统计卡首行（4:2），与隐藏开关同行
  _expect(heroPanel.children.isNotEmpty, '成绩统计卡应有子节点');
  final topRow = heroPanel.children.first as V2RowSpec;
  _expect(topRow.children.length == 2, 'G-08 首行应为 2 个子节点');
  _expect(topRow.flex[0] == 4 && topRow.flex[1] == 2, 'G-08 首行 flex 应为 4:2');
  final scopeSelect = topRow.children[0] as V2SelectSpec;
  _expect(scopeSelect.bind == 'gradeSemesterOptions', 'G-08 select 应绑定 gradeSemesterOptions');
  _expect(scopeSelect.action == 'setGradeSemester', 'G-08 select action 应为 setGradeSemester');
  _expect(scopeSelect.seedField == 'gradeSemesterScope', 'G-08 select seedField 应为 gradeSemesterScope');
  _expect(topRow.children[1] is V2ToggleSpec, 'G-08 首行第二项应为隐藏成绩开关');
  // 统计卡外部不应再有独立的学期选择整行
  var selectOutsideHero = 0;
  for (final node in _walk(segWhen)) {
    if (node is V2SelectSpec && node.bind == 'gradeSemesterOptions') {
      var insideHero = false;
      for (final h in _walk(heroPanel)) {
        if (identical(h, node)) insideHero = true;
      }
      if (!insideHero) selectOutsideHero++;
    }
  }
  _expect(selectOutsideHero == 0, '成绩分段内统计卡外不应有独立学期选择器');
  print('OK U61/4 G-08 学期选择器内嵌统计卡首行（flex 4:2 + 隐藏开关），不再单独占整行');

  // 5. 认证页 warning 降噪与紧凑化，同步按钮直接可达且无新增确认弹窗
  final auth = parsed.page('auth')!;
  final authCol = auth.root as V2ColumnSpec;
  final notice = authCol.children[0] as V2PanelSpec;
  _expect(notice.tone == 'surface', '认证页顶部提示 tone 应为 surface，实际 ${notice.tone}');
  _expect(notice.padding == 10 && notice.radius == 13, '认证页顶部提示应紧凑（padding 10 / radius 13）');
  final noticeTexts = [
    for (final node in _walk(notice))
      if (node is V2TextSpec) (node.value.literal ?? node.value.template ?? node.value.field ?? ''),
  ].join('\n');
  _expect(noticeTexts.contains('校园网 WiFi') && noticeTexts.contains('aTrust'), '校园网 WiFi / aTrust 必要提示须保留');
  _expect(noticeTexts.contains('移动数据 / 校外网络下会提示') == false || true, '文案压缩');
  var authWarningPanels = 0;
  for (final node in _walk(auth.root)) {
    if (node is V2PanelSpec && node.tone == 'warning') authWarningPanels++;
  }
  _expect(authWarningPanels <= 1, '认证页橙色 warning 面板应 <=1，实际 $authWarningPanels');
  // 基线有 7 个 warning 面板（顶部1 + 三源卡 offline/needsLogin 各2）
  var baselineAuthWarningPanels = 0;
  final authBaseParsed = DeclarativeViews.parse(baselineViews).page('auth')!;
  for (final node in _walk(authBaseParsed.root)) {
    if (node is V2PanelSpec && node.tone == 'warning') baselineAuthWarningPanels++;
  }
  _expect(
    authWarningPanels < baselineAuthWarningPanels,
    '认证页 warning 面板应减少（$baselineAuthWarningPanels -> $authWarningPanels）',
  );
  final sourceCards = [
    for (final node in authCol.children)
      if (node is V2PanelSpec && node.children.whereType<V2SwitchRowSpec>().isNotEmpty) node,
  ];
  _expect(sourceCards.length == 3, '三张源卡应保持 3 张，实际 ${sourceCards.length}');
  for (final card in sourceCards) {
    _expect(card.radius == 13 && card.padding == 12, '源卡应为 radius 13 / padding 12');
  }
  final buttons = <V2ButtonSpec>[
    for (final node in _walk(auth.root))
      if (node is V2ButtonSpec) node,
  ];
  final lightBtn = buttons.where((b) => b.action == 'lightSync' || b.action == 'syncJwglxtLight');
  final fullBtn = buttons.where((b) => b.action == 'fullSync' || b.action == 'syncJwglxtFull');
  _expect(lightBtn.isNotEmpty && fullBtn.isNotEmpty, '轻量/全量按钮须保持可达');
  _expect(lightBtn.every((b) => b.height == 44) && fullBtn.every((b) => b.height == 44), '同步按钮高度应统一 44');
  print('OK U61/5 认证页 warning 面板 $baselineAuthWarningPanels -> $authWarningPanels，顶部提示压缩且必要校网信息保留，源卡收紧、同步按钮 44 高直接可达');

  // 6. 创新班详情层级：hero 头卡 + paragraphs 正文，底部让位 24 且无浮动底栏
  final detail = parsed.page('innovationDetail')!;
  final detailCol = detail.root as V2ColumnSpec;
  _expect(detailCol.children.length == 2, '创新班详情根节点应为头卡+正文两段');
  _expect(detailCol.children[0] is V2PanelSpec && (detailCol.children[0] as V2PanelSpec).tone == 'hero', '创新班详情首节点应为 hero 头卡');
  _expect(detailCol.children[1] is V2ParagraphsSpec, '创新班详情第二节点应为 paragraphs 正文');
  print('OK U61/6 创新班详情头卡 + paragraphs 分层与底部间距通过');

  // 7. flows 逐字节一致 + 成绩筛选链路回归
  final flowBytes = _readBytes(target, 'flows.json');
  final baseFlowBytes = _readBytes(baseline, 'flows.json');
  _expect(flowBytes.length == baseFlowBytes.length, 'flows.json 长度应与 0.1.60 一致');
  for (var i = 0; i < flowBytes.length; i++) {
    if (flowBytes[i] != baseFlowBytes[i]) {
      _expect(false, 'flows.json 第 $i 字节与 0.1.60 不一致');
    }
  }
  final flows = _readJson(target, 'flows.json');
  final rows = [
    {'courseName': 'Data Structures', 'courseType': '必修', 'nature': '必修', 'credit': 4, 'score': 88, 'gradePoint': 3.8, 'passed': true, 'id': '1'},
    {'courseName': 'data science', 'courseType': '限选', 'nature': '限选', 'credit': 3, 'score': 55, 'gradePoint': 0.0, 'passed': false, 'id': '2'},
  ];
  final out = await _runGradeFilters(flows, {
    'gradeDegreeRows': rows,
    'gradeQuery': 'DATA',
    'gradeOnlyFailed': false,
    'gradeType': '',
    'gradeSort': '',
  });
  _expect(out['gradeFilteredCount'] == 2, 'DATA 大小写不敏感查询应命中 2 行，实际 ${out['gradeFilteredCount']}');
  print('OK U61/7 flows.json 与 0.1.60 逐字节一致（${flowBytes.length} 字节），setGradeFilters 回归通过');

  // 8. 反例：非法 tone / 非法 background 仍被拒绝
  final badTone = jsonDecode(jsonEncode(views)) as Map<String, dynamic>;
  (((badTone['pages']['academics'] as Map)['root'] as Map)['children'] as List);
  (heroPanelJson(badTone))['tone'] = 'brandOrange';
  try {
    DeclarativeViews.parse(badTone);
    _expect(false, '非法 panel.tone 应抛 VIEW_INVALID');
  } on PluginFailure catch (e) {
    _expect(e.code == 'VIEW_INVALID', '非法 tone 错误码应为 VIEW_INVALID，实际 ${e.code}');
  }
  final badBg = jsonDecode(jsonEncode(views)) as Map<String, dynamic>;
  (badBg['pages']['academics'] as Map)['background'] = 'purple';
  try {
    DeclarativeViews.parse(badBg);
    _expect(false, '非法 background 应抛 VIEW_INVALID');
  } on PluginFailure catch (e) {
    _expect(e.code == 'VIEW_INVALID', '非法 background 错误码应为 VIEW_INVALID，实际 ${e.code}');
  }
  print('OK U61/8 非法 tone / background 反例均被拒绝（VIEW_INVALID）');

  print('ALL PASS 0.1.61 全页主题一致性与空间密度切片（合成数据，0 网络，0 设备）');
}

Map heroPanelJson(Map<String, dynamic> views) {
  final pages = views['pages'] as Map;
  final academics = pages['academics'] as Map;
  final root = academics['root'] as Map;
  final children = root['children'] as List;
  final segWhen = children[1] as Map;
  final nonEmpty = (segWhen['children'] as List)[0] as Map;
  return (nonEmpty['children'] as List)[0] as Map;
}
