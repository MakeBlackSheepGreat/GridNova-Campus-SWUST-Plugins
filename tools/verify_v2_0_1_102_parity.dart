// 0.1.102 parity 验证（表单反馈与列表细节：A-20 / A-23 / A-24 / G-05 / G-19 / E-08 / C-11）。
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: prefer_interpolation_to_compose_strings
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_102_parity.dart
//
// 只读插件源码 JSON 与宿主实现源码；A-24 的成功尾段用宿主真实解释器 + 合成
// transport/storage 跑，0 网络、0 真实账号或成绩、0 设备、0 正式签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.102';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.101';
const String _olderDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.100';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '3a29689346145dc60a98a6c270fbc6ed0bde700508b7f2d6ea56d216d18b8aae',
  'flows.json':
      '87fa31bfbe8c66fca980c811bb09feaa38cedbb1de2896fa07344bee66278c30',
  'views.json':
      '2c49e2c3e5c0c7100d30c379e4d247c19c1a12445e5b2f9948745ed244b71736',
};

/// A-20 动态码字段与发送按钮的基准声明（v5.1.1 `lib/ui/sources_page.dart:880-934`）。
const String _codeLabel = '短信动态码';
const String _codeHint = '6 位动态码';
const String _sendLabel = '获取动态码';
const String _countdownLabel = '重新发送({{seconds}}s)';

/// A-24 登录成功文案（`sources_page.dart:804` 的 `?? \'登录成功\'`）。
const String _loginSuccessMessage = '登录成功';

/// A-35 的登录失败判定原文（本轮不改成 A-24 的 `?? \'登录失败\'` 兜底）。
const String _loginFailureText = '登录未通过，请检查手机号与动态码';

/// G-19 成绩分析折叠卡（`grades_page.dart:437-451`）。
const String _analysisTitle = '成绩分析';
const String _analysisSubtitle = '分布、学期变化与计算口径';

/// C-11 通识选修卡（`credit_page.dart:386-410`）。
const String _generalTitle = '通识选修';
const String _generalRatioTemplate =
    '{{generalEarnedTotal}} / {{generalRequiredTotal}}';
const String _generalDoneHint = '通识选修学分已修满';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

Map<String, dynamic> _page(Map<String, dynamic> views, String id) =>
    ((views['pages'] as Map)[id] as Map).cast<String, dynamic>();

List<Map<String, dynamic>> _flowSteps(
  Map<String, dynamic> flows,
  String name,
) => (((flows['flows'] as Map)[name] as Map)['steps'] as List)
    .cast<Map>()
    .map((step) => step.cast<String, dynamic>())
    .toList();

Map<String, dynamic> _flowStep(
  Map<String, dynamic> flows,
  String flowName,
  String stepId,
) {
  for (final step in _flowSteps(flows, flowName)) {
    if (step['id'] == stepId) return step;
  }
  fail(flowName + ' 缺少步骤 ' + stepId);
}

List<String> _flowIds(Map<String, dynamic> flows) =>
    (flows['flows'] as Map).keys.cast<String>().toList()..sort();

/// 深度优先收集指定 type 的节点，附带父节点，便于断言「谁挂在谁下面」。
List<({Map<String, dynamic> node, Map<String, dynamic>? parent})> _nodes(
  Object? root,
  String type,
) {
  final hits = <({Map<String, dynamic> node, Map<String, dynamic>? parent})>[];
  void walk(Object? current, Map<String, dynamic>? parent) {
    if (current is Map) {
      final node = current.cast<String, dynamic>();
      if (node['type'] == type) hits.add((node: node, parent: parent));
      for (final value in node.values) {
        walk(value, node);
      }
      return;
    }
    if (current is List) {
      for (final value in current) {
        walk(value, parent);
      }
    }
  }

  walk(root, null);
  return hits;
}

List<Map<String, dynamic>> _kids(Map<String, dynamic> node) =>
    ((node['children'] as List?) ?? const <Object?>[])
        .cast<Map>()
        .map((child) => child.cast<String, dynamic>())
        .toList();

/// 取第一个匹配节点的 `type` 链，便于断言某个节点下面挂了哪些子节点类型。
List<String> _childTypes(Map<String, dynamic> node) =>
    _kids(node).map((child) => child['type'].toString()).toList();

String _hostSource(String path) => File(path).readAsStringSync();

/// 截取宿主某个 class 的声明块，用于断言该节点没有某项能力。
String _classBlock(String path, String start, String end) {
  final source = _hostSource(path);
  final from = source.indexOf(start);
  final to = source.indexOf(end);
  expect(from, greaterThanOrEqualTo(0), reason: '未找到 ' + start);
  expect(to, greaterThan(from), reason: '未找到 ' + end);
  return source.substring(from, to);
}

class _Transport implements NetworkTransport {
  _Transport(this.respond);
  final TransportResponse Function(TransportRequest request) respond;
  final List<Uri> requested = <Uri>[];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requested.add(request.url);
    return respond(request);
  }
}

Map<String, Object?> _syntheticManifest() => <String, Object?>{
  'schemaVersion': 1,
  'id': 'org.example.verify102',
  'name': '0.1.102 验证合成插件',
  'version': '0.1.0',
  'hostRange': '>=1.34.0 <2.0.0',
  'license': 'MIT',
  'permissions': [
    {'capability': 'storage.plugin', 'origins': <Object?>[]},
    {
      'capability': 'network.request',
      'origins': ['https://cas.swust.edu.cn'],
    },
  ],
  'dependencies': const <Object?>[],
  'entry': {'flows': 'flows.json', 'views': 'views.json'},
  'contributes': [
    {'slot': 'ui.page', 'flow': 'probe', 'view': 'home'},
  ],
};

Map<String, Object?> _syntheticViews() => <String, Object?>{
  'schemaVersion': 1,
  'pages': {
    'home': {
      'title': '结果',
      'root': {'type': 'text', 'value': 'ok'},
    },
  },
};

Future<Map<String, Object?>> _runSynthetic(
  List<Map<String, dynamic>> steps, {
  Map<String, Object?>? initialVars,
}) async {
  final flowsDocument = <String, Object?>{
    'schemaVersion': 2,
    'flows': {
      'probe': {
        'id': 'probe',
        'steps': [for (final step in steps) step.cast<String, Object?>()],
      },
    },
  };
  final plugin = ExternalPlugin.fromJson(
    manifestSource: jsonEncode(_syntheticManifest()),
    flowsSource: jsonEncode(flowsDocument),
    viewsSource: jsonEncode(_syntheticViews()),
  );
  final broker = HostBroker(
    transport: _Transport(
      (request) => const TransportResponse(status: 200, body: '{"ok":true}'),
    ),
    grants: {
      plugin.manifest.id: PluginGrant.allRequestedForFixture(plugin.manifest),
    },
    storage: MemoryPluginStorage(),
  );
  return plugin.runFlow(
    'probe',
    broker: broker,
    prompts: (_) async => const <String, String>{},
    initialVars: initialVars,
  );
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');
  final baseFlows = _readJson(_baseDir + '/flows.json');

  late final ExternalPlugin artifact = ExternalPlugin.fromJson(
    manifestSource: File(_targetDir + '/manifest.json').readAsStringSync(),
    flowsSource: File(_targetDir + '/flows.json').readAsStringSync(),
    viewsSource: File(_targetDir + '/views.json').readAsStringSync(),
  );

  group('0.1.102 结构与基线', () {
    test('V102/1 继承 0.1.101 冻结基线：页面/flow 集合一致，改动只落在 3 处', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.101/' + entry.key,
        );
      }
      expect(
        DeclarativeViews.parse(views).pageIds.toSet(),
        DeclarativeViews.parse(baseViews).pageIds.toSet(),
      );
      expect(_flowIds(flows), _flowIds(baseFlows));
      // 本轮只动 academics（G-19）与 credit（C-11）两页，其余页面逐字节不变。
      const touched = {'academics', 'credit'};
      final basePages = baseViews['pages'] as Map;
      final pages = views['pages'] as Map;
      for (final id in basePages.keys) {
        expect(
          jsonEncode(basePages[id]) == jsonEncode(pages[id]),
          touched.contains(id) ? isFalse : isTrue,
          reason: id.toString(),
        );
      }
      // flows 只加两步（A-24），其余流程逐字节不变。
      const touchedFlows = {'loginWithSms'};
      final baseFlowMap = baseFlows['flows'] as Map;
      final flowMap = flows['flows'] as Map;
      for (final id in baseFlowMap.keys) {
        expect(
          jsonEncode(baseFlowMap[id]) == jsonEncode(flowMap[id]),
          touchedFlows.contains(id) ? isFalse : isTrue,
          reason: id.toString(),
        );
      }
      expect(
        _flowSteps(flows, 'loginWithSms').length,
        _flowSteps(baseFlows, 'loginWithSms').length + 2,
      );
    });

    test('V102/2 manifest：版本 0.1.102、hostRange 不变与 features 尾部条目', () {
      expect(manifest['version'], '0.1.102');
      expect(manifest['hostRange'], '>=1.34.0 <2.0.0');
      final baseManifest = _readJson(_baseDir + '/manifest.json');
      expect(manifest['hostRange'], baseManifest['hostRange']);
      final features = (manifest['features'] as List).cast<String>();
      expect(features.length, lessThanOrEqualTo(20));
      expect(features.last, contains('基准'));
      final description = manifest['description'] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains('0.1.102'));
      expect(artifact.manifest.version, '0.1.102');
      expect(artifact.manifest.hostRange, '>=1.34.0 <2.0.0');
    });

    test('V102/3 全部 flow 与九个页面都能被宿主解释器解析', () {
      for (final flowId in _flowIds(flows)) {
        final document = flows.cast<String, Object?>();
        expect(
          () => DeclarativeFlow.fromDocument(document, flowId),
          returnsNormally,
          reason: flowId,
        );
      }
      expect(DeclarativeViews.parse(views).pageIds, hasLength(9));
    });
  });

  group('A-20 登录动态码字段与发送按钮', () {
    test('V102/4 动态码字段与「获取动态码」动作按基准声明', () {
      final sheets = _nodes(_page(views, 'auth'), 'formSheet');
      expect(sheets, hasLength(3));
      for (final hit in sheets) {
        final fields = (hit.node['fields'] as List).cast<Map>();
        expect(fields, hasLength(2));
        final phone = fields[0].cast<String, dynamic>();
        expect(phone['name'], 'phone');
        expect(phone['keyboard'], 'phone');
        expect(phone['maxLength'], 11);
        final code = fields[1].cast<String, dynamic>();
        expect(code['name'], 'code');
        expect(code['label'], _codeLabel);
        expect(code['hint'], _codeHint);
        expect(code['keyboard'], 'otp');
        expect(code['maxLength'], 8);
        expect(code['prefixIcon'], 'password');
        final actions = (hit.node['actions'] as List).cast<Map>();
        expect(actions, hasLength(2));
        final send = actions[0].cast<String, dynamic>();
        expect(send['label'], _sendLabel);
        expect(send['action'], 'sendSmsCode');
        expect(send['tone'], 'surface');
        expect(send['countdownSeconds'], 60);
        expect(send['countdownLabel'], _countdownLabel);
        expect((send['seedFields'] as Map)['phone'], 'phone');
        // 宿主按 keyboard 落字距：otp 3.0、phone 1.5（基准 880-934 行）。
        final pageSource = _hostSource(
          'lib/plugins/runtime/declarative_page.dart',
        );
        expect(pageSource, contains("'otp' => 3.0"));
        expect(pageSource, contains("'phone' => 1.5"));
      }
    });

    test('V102/4b 同排按钮需宿主能力：字段未声明内联动作，未绕过', () {
      // 基准 913-932 行：按钮 116x52，与动态码输入框同排。宿主 formSheet 的
      // 字段声明没有动作位，动作一律竖排全宽；这里断言制品没有声明宿主不认识的
      // 字段（不硬改宿主、也不写一个会被解析期拒绝的键）。
      final fieldBlock = _classBlock(
        'lib/plugins/runtime/declarative_views_v2.dart',
        'class V2FormFieldSpec {',
        'class V2FormActionSpec {',
      );
      expect(fieldBlock.contains('action'), isFalse);
      expect(fieldBlock.contains('width'), isFalse);
      final actionBlock = _classBlock(
        'lib/plugins/runtime/declarative_views_v2.dart',
        'class V2FormActionSpec {',
        'class V2ChipsSpec extends ViewNode {',
      );
      expect(actionBlock.contains('inlineWithField'), isFalse);
      for (final hit in _nodes(_page(views, 'auth'), 'formSheet')) {
        for (final field in (hit.node['fields'] as List).cast<Map>()) {
          expect(field.containsKey('action'), isFalse);
          expect(field.containsKey('width'), isFalse);
        }
        for (final action in (hit.node['actions'] as List).cast<Map>()) {
          expect(action.containsKey('inlineWithField'), isFalse);
          expect(action.containsKey('field'), isFalse);
        }
      }
    });
  });

  group('A-23 登录反馈区', () {
    test('V102/5 成功/失败反馈变量与页脚原文按基准声明', () {
      final sheets = _nodes(_page(views, 'auth'), 'formSheet');
      expect(sheets, hasLength(3));
      for (final hit in sheets) {
        expect(hit.node['infoTextField'], 'smsInfo');
        expect(hit.node['infoTone'], 'success');
        expect(hit.node['errorTextField'], 'smsError');
        expect(hit.node['errorTone'], 'danger');
        expect(hit.node['footerText'], '短信由学校统一身份认证平台下发。动态码有效期通常为 5 分钟。');
      }
      final pageSource = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      expect(pageSource, contains('Icons.check_circle_outline_rounded'));
      expect(pageSource, contains('Icons.error_outline_rounded'));
      expect(pageSource, contains('alpha: 0.10'));
      expect(pageSource, contains('alpha: 0.26'));
    });

    test('V102/5b 提交中进度条需宿主能力：面板无实时进度来源，未伪造', () {
      // 宿主 formSheet 支持 progressField/progressTextField，但页面动作的流程输出
      // 只在 runFlow 结束时一次性合并（external_plugin_page.dart 的 runFlow），
      // 没有像后台同步那样把 onStep 进度喂进面板，所以「提交中进度条 + message」
      // 在插件侧无法声明出真实数据；本轮不写假值，缺口写进报告。
      final v2 = _hostSource('lib/plugins/runtime/declarative_views_v2.dart');
      expect(v2, contains('progressField'));
      expect(v2, contains('progressTextField'));
      final pageSource = _hostSource('lib/ui/external_plugin_page.dart');
      expect(pageSource.contains('onStep'), isFalse);
      for (final hit in _nodes(_page(views, 'auth'), 'formSheet')) {
        expect(hit.node.containsKey('progressField'), isFalse);
        expect(hit.node.containsKey('progressTextField'), isFalse);
      }
    });
  });

  group('A-24 登录提交', () {
    test('V102/6 成功尾段输出 message=登录成功，smsInfo 仍清空', () async {
      final ids = const [
        'clearInfo',
        'a24LoginSuccessMessage',
        'a24EmitLoginSuccess',
        'clearError',
        'emitInfo',
        'emitError',
      ];
      final steps = _flowSteps(
        flows,
        'loginWithSms',
      ).where((step) => ids.contains(step['id'])).toList();
      expect(steps, hasLength(ids.length));
      final message = _flowStep(
        flows,
        'loginWithSms',
        'a24LoginSuccessMessage',
      );
      expect(message['op'], 'set');
      expect(message['value'], _loginSuccessMessage);
      final emit = _flowStep(flows, 'loginWithSms', 'a24EmitLoginSuccess');
      expect(emit['op'], 'emit');
      expect(emit['input'], 'a24LoginSuccessMessage');
      expect(emit['saveAs'], 'message');
      final outputs = await _runSynthetic(steps);
      expect(outputs['message'], _loginSuccessMessage);
      // 成功提示走 SnackBar（基准 802-808），sheet 里的 info 不残留。
      expect(outputs['smsInfo'], '');
      expect(outputs['smsError'], '');
    });

    test('V102/6b 宿主按 info→message→summary 取成功文案，失败文案仍是 A-35 原文', () {
      final pageSource = _hostSource('lib/ui/external_plugin_page.dart');
      expect(pageSource, contains('_successMessage'));
      expect(pageSource, contains("'message'"));
      expect(pageSource, contains('操作已完成'));
      // 失败兜底不改成「登录失败」：A-35 的判定原文在 v2 里必带 message，
      // 基准 `result.message ?? '登录失败'` 的 null 分支不可达。
      final fallback = _flowStep(flows, 'loginWithSms', 'w65ErrorSafe');
      expect(fallback['op'], 'fallback_value');
      expect(fallback['fallback'], _loginFailureText);
      expect(
        _flowStep(baseFlows, 'loginWithSms', 'w65ErrorSafe')['fallback'],
        fallback['fallback'],
      );
      // 提交中按钮内 spinner：宿主 _buildAction 在 runningAction 命中时换成加载圈。
      final sheetSource = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      expect(sheetSource, contains('_runningAction == action.action'));
      expect(sheetSource, contains('CircularProgressIndicator'));
    });
  });

  group('G-05 成绩列表内边距', () {
    test('V102/7 16/8/16 + bottomNavPadding，与基准一致且本轮未改', () {
      final padding = _page(views, 'academics')['listPadding'] as Map;
      expect(padding['left'], 16);
      expect(padding['top'], 8);
      expect(padding['right'], 16);
      expect(padding['bottom'], 0);
      expect(padding['bottomNav'], isTrue);
      // 宿主：bottomNav=true 时底部 = bottomNavPadding(context) + bottom。
      final pageSource = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      expect(pageSource, contains('bottomNavPadding(context) + extraBottom'));
      // 0.1.100 多出的 8 已由 0.1.101 的 E-09 补丁清掉，本轮沿用。
      final older = _readJson(_olderDir + '/views.json');
      expect((_page(older, 'academics')['listPadding'] as Map)['bottom'], 8);
      expect(
        (_page(baseViews, 'academics')['listPadding'] as Map)['bottom'],
        padding['bottom'],
      );
    });
  });

  group('G-19 成绩分析折叠卡', () {
    test('V102/8 圆角 16、标题/副标题原文、装在 when(hideGrades=false) 内且排第一', () {
      final holders = _nodes(
        _page(views, 'academics'),
        'when',
      ).where((hit) => hit.node['toggle'] == 'hideGrades').toList();
      Map<String, dynamic>? analysis;
      for (final hit in holders) {
        if (hit.node['equals'] != false) continue;
        final kids = _kids(hit.node);
        if (kids.isEmpty) continue;
        if (kids.first['type'] != 'collapsible') continue;
        if (kids.first['title'] != _analysisTitle) continue;
        analysis = hit.node;
        break;
      }
      expect(analysis, isNotNull, reason: '成绩分析卡应存在');
      final kids = _kids(analysis!);
      final card = kids.first;
      expect(card['title'], _analysisTitle);
      expect(card['subtitle'], _analysisSubtitle);
      expect(card['radius'], 16);
      expect(_childTypes(analysis).first, 'collapsible');
      // 紧随其后的仍是绩点试算对话框（0.1.66 起顺序回基准）。
      expect(_childTypes(analysis)[1], 'dialog');
      // 0.1.101 未声明 radius，说明圆角是本轮新增。
      final baseHolders = _nodes(
        _page(baseViews, 'academics'),
        'when',
      ).where((hit) => hit.node['toggle'] == 'hideGrades').toList();
      for (final hit in baseHolders) {
        if (hit.node['equals'] != false) continue;
        final baseKids = _kids(hit.node);
        if (baseKids.isEmpty || baseKids.first['title'] != _analysisTitle) {
          continue;
        }
        expect(baseKids.first.containsKey('radius'), isFalse);
      }
    });
  });

  group('E-08 考试页下拉刷新', () {
    test('V102/9 下拉仍只绑成绩数据源组；分段级下拉需宿主能力', () {
      final academics = _page(views, 'academics');
      expect(academics['pullRefreshAction'], 'gradesSync');
      final sourceSync = academics['sourceSync'] as Map;
      final group = (sourceSync['gradesSync'] as List).cast<Map>();
      expect(group, hasLength(1));
      expect(group.first['action'], 'syncJwglxtGrades');
      // 考试同步动作在页面上是按钮（syncExamsLight），下拉拿不到它。
      expect((academics['actions'] as Map)['syncExamsLight'], 'syncExamsLight');
      // 宿主：pullRefreshAction 是页面级单值，分段控件没有下拉动作位。
      final segmentedBlock = _classBlock(
        'lib/plugins/runtime/declarative_views_v2.dart',
        'class V2SegmentedSpec extends ViewNode {',
        'class V2SelectSpec extends ViewNode {',
      );
      expect(segmentedBlock.contains('pullRefresh'), isFalse);
      final viewsSource = _hostSource(
        'lib/plugins/runtime/declarative_views.dart',
      );
      expect(viewsSource, contains('pullRefreshAction'));
      // 插件也没有「交互 → 下拉刷新」开关变量，未绕过。
      final viewsText = jsonEncode(views);
      expect(viewsText.contains('pullToRefresh'), isFalse);
    });
  });

  group('C-11 通识选修卡', () {
    test('V102/10 标题、右侧合计模板与两条提示原文', () {
      final panel = _generalPanel(views);
      final head = _kids(panel).first;
      expect(_childTypes(head).first, 'row');
      // 头部第二项起是两个 when 分支（满足 / 未满足），合计文本在分支里。
      final ratioBranches = _kids(head).skip(1).toList();
      expect(ratioBranches, hasLength(2));
      final ratio = _kids(ratioBranches.first).first;
      expect(ratio['value'], _generalRatioTemplate);
      final texts = _nodes(
        panel,
        'styledText',
      ).map((hit) => hit.node['value']).whereType<String>().toList();
      expect(texts, contains(_generalTitle));
      expect(texts.where((text) => text == _generalDoneHint), hasLength(1));
      expect(
        texts.any(
          (text) => text.startsWith('距毕业还差 {{generalRemaining}} 学分通识选修。'),
        ),
        isTrue,
      );
      // 数字格式由宿主 formatCreditText 输出：整数不带小数、否则 1 位。
      final metrics = _hostSource('lib/plugins/runtime/credit_metrics.dart');
      expect(metrics, contains('String formatCreditText(double value)'));
      expect(metrics, contains('toStringAsFixed(0)'));
      expect(metrics, contains('toStringAsFixed(1)'));
    });

    test('V102/10b 图标随全部满足切换、右侧合计满足时 success 着色', () {
      final panel = _generalPanel(views);
      final head = _kids(panel).first;
      final titleRow = _kids(head).first;
      final iconBranches = _kids(titleRow).take(2).toList();
      expect(iconBranches.map((node) => node['type']).toList(), [
        'when',
        'when',
      ]);
      expect(iconBranches[0]['var'], 'generalAllSatisfied');
      expect(iconBranches[0]['varEquals'], isTrue);
      expect(iconBranches[1]['var'], 'generalAllSatisfied');
      expect(iconBranches[1]['varNotEquals'], isTrue);
      final done = _kids(iconBranches[0]).first;
      final idle = _kids(iconBranches[1]).first;
      expect(done['type'], 'icon');
      expect(done['tone'], 'success');
      expect(done['size'], 17);
      expect(idle['type'], 'icon');
      expect(idle['name'], 'school');
      expect(idle['size'], 17);
      expect(idle['tone'], 'neutral');
      // 图标名的字形：基准 check_circle_rounded，宿主白名单里最接近的是
      // checkCircleFilled（Icons.check_circle，实心勾）。
      expect(done['name'], 'checkCircleFilled');
      final v2 = _hostSource('lib/plugins/runtime/declarative_views_v2.dart');
      expect(v2, contains("'checkCircleFilled': Icons.check_circle,"));
      final ratioBranches = _kids(head).skip(1).toList();
      expect(ratioBranches.map((node) => node['type']).toList(), [
        'when',
        'when',
      ]);
      final doneRatio = _kids(ratioBranches[0]).first;
      final idleRatio = _kids(ratioBranches[1]).first;
      expect(doneRatio['value'], _generalRatioTemplate);
      expect(doneRatio['color'], 'success');
      expect(idleRatio['value'], _generalRatioTemplate);
      expect(idleRatio.containsKey('color'), isFalse);
      // 0.1.101 是单个静态 muted 图标与无色合计，说明两处状态色是本轮新增。
      final basePanel = _generalPanel(baseViews);
      final baseTitleRow = _kids(_kids(basePanel).first).first;
      final baseIcon = _kids(baseTitleRow).first;
      expect(baseIcon['type'], 'icon');
      expect(baseIcon['tone'], 'muted');
      final baseRatio = _kids(_kids(basePanel).first)[1];
      expect(baseRatio['type'], 'styledText');
    });
  });
}

/// 通识选修卡：标题行里含「通识选修」文本的唯一面板。
Map<String, dynamic> _generalPanel(Map<String, dynamic> views) {
  for (final hit in _nodes(_page(views, 'credit'), 'panel')) {
    final kids = _kids(hit.node);
    if (kids.length < 2) continue;
    final head = kids.first;
    if (head['type'] != 'row') continue;
    final inner = _kids(head);
    if (inner.isEmpty) continue;
    final titleRow = inner.first;
    if (titleRow['type'] != 'row') continue;
    final texts = _kids(
      titleRow,
    ).map((child) => child['value']).whereType<String>();
    if (texts.contains(_generalTitle)) return hit.node;
  }
  fail('未找到通识选修卡');
}
