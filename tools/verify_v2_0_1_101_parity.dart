// 0.1.101 parity 验证（5.1.1 清尾：A-05 / A-15 / A-21 / E-09 / L-06 / S-22 / H-26）。
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: prefer_interpolation_to_compose_strings
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_101_parity.dart
//
// 只读插件源码 JSON 与制品节点；两条 flow 用宿主真实解释器 + 合成 transport/storage 跑，
// 0 网络、0 真实账号或成绩、0 设备、0 正式签名、0 catalog 改动。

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
import 'package:gridnova_campus/ui/state/app_state.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.101';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.100';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '1c798653e6409d1b6e8105da17ad87c6dfa84f23d1528a3b807053a3d0b5d876',
  'flows.json':
      'dca02f8dbad8d4d2b587b825b87b3c5a6fc78e487db29207696528acb5775b58',
  'views.json':
      '04fc0f50826ef5a9d18479a5c2d6bf4ae2582cd8459f51f9b97b1529b8992f13',
};

/// A-15 基准原文（v5.1.1 sources_page.dart 的「关于登录」正文）。
const String _aboutLoginBody =
    '学校的教务系统、实验系统、一站式大厅都用同一套统一身份认证，没有各自的账号密码。'
    '\n\n'
    '登录一次后得到的会话会加密保存在本机，短时间内访问任何校内系统都不必重复验证。'
    '会话过期时（通常数小时到数天），重新验证一次手机号即可。';

/// A-21 两条 UI 层校验文案。
const String _phoneMessage = '请输入正确的 11 位手机号';
const String _codeMessage = '请输入短信里的动态码';

/// H-26 保存失败文案。
const String _hubSaveMessage = '综合页设置保存失败，请重试';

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

/// 只读存储：write 静默丢弃、read 永远读不到东西。用来让 H-26 的回读断言
/// 必然失败，从而验证失败文案来自制品声明而不是宿主。
class _DropWriteStorage implements PluginStorage {
  @override
  Future<Object?> read(String pluginId, String key) async => null;

  @override
  Future<void> write(String pluginId, String key, Object? value) async {}

  @override
  Future<void> remove(String pluginId, String key) async {}
}

Map<String, Object?> _syntheticManifest() => <String, Object?>{
  'schemaVersion': 1,
  'id': 'org.example.verify101',
  'name': '0.1.101 验证合成插件',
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
  PluginStorage? storage,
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
    storage: storage ?? MemoryPluginStorage(),
  );
  return plugin.runFlow(
    'probe',
    broker: broker,
    prompts: (_) async => const <String, String>{},
    initialVars: initialVars,
  );
}

/// 取第一个匹配节点的 `type` 链，便于断言某个节点下面挂了哪些子节点类型。
List<String> _childTypes(Map<String, dynamic> node) =>
    ((node['children'] as List?) ?? const <Object?>[])
        .cast<Map>()
        .map((child) => child['type'].toString())
        .toList();

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');

  late final ExternalPlugin artifact = ExternalPlugin.fromJson(
    manifestSource: File(_targetDir + '/manifest.json').readAsStringSync(),
    flowsSource: File(_targetDir + '/flows.json').readAsStringSync(),
    viewsSource: File(_targetDir + '/views.json').readAsStringSync(),
  );

  group('0.1.101 结构与基线', () {
    test('V101/1 继承 0.1.100 冻结基线：页面集合、flow 集合与未改页面逐字节一致', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.100/' + entry.key,
        );
      }
      final parsed = DeclarativeViews.parse(views);
      final baseParsed = DeclarativeViews.parse(baseViews);
      expect(parsed.pageIds.toSet(), baseParsed.pageIds.toSet());
      final baseFlows = _readJson(_baseDir + '/flows.json');
      expect(_flowIds(flows), _flowIds(baseFlows));
      // 本轮只动数据源 / 成绩考试 / 校历三页，其余页面仍是 0.1.100 的原文。
      const touched = {'auth', 'academics', 'calendar'};
      final basePages = baseViews['pages'] as Map;
      final pages = views['pages'] as Map;
      for (final id in basePages.keys) {
        expect(
          jsonEncode(basePages[id]) == jsonEncode(pages[id]),
          touched.contains(id) ? isFalse : isTrue,
          reason: id.toString(),
        );
      }
    });

    test('V101/2 manifest：版本、hostRange 与 features 尾部条目', () {
      expect(manifest['version'], '0.1.101');
      expect(manifest['hostRange'], '>=1.34.0 <2.0.0');
      final features = (manifest['features'] as List).cast<String>();
      expect(features.length, lessThanOrEqualTo(20));
      expect(features.last, contains('基准'));
      final description = manifest['description'] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains('0.1.101'));
      expect(artifact.manifest.version, '0.1.101');
      expect(artifact.manifest.hostRange, '>=1.34.0 <2.0.0');
    });

    test('V101/3 全部 flow 与九个页面都能被宿主解释器解析', () {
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

  group('A-05 会话脱敏与相对时间', () {
    test('V101/4 宿主脱敏给「校园账号」、相对时间到「N 天前」、缺失时间「尚未」', () {
      final state = AppState();
      expect(state.pluginSessionMaskForTest(' '), '校园账号');
      expect(state.pluginSessionMaskForTest('13800000000'), '138****0000');
      final now = DateTime(2026, 12, 29, 12);
      expect(state.pluginSessionRelativeTimeForTest(null, now), '尚未');
      expect(
        state.pluginSessionRelativeTimeForTest(
          now.subtract(const Duration(minutes: 5)),
          now,
        ),
        '5 分钟前',
      );
      expect(
        state.pluginSessionRelativeTimeForTest(
          now.subtract(const Duration(hours: 3)),
          now,
        ),
        '3 小时前',
      );
      expect(
        state.pluginSessionRelativeTimeForTest(
          now.subtract(const Duration(hours: 30)),
          now,
        ),
        '1 天前',
      );
      // 超过 24 小时不再落绝对时间（旧实现在这里给 yyyy-MM-dd HH:mm）。
      final old = state.pluginSessionRelativeTimeForTest(
        now.subtract(const Duration(days: 9)),
        now,
      );
      expect(old, '9 天前');
      expect(old, isNot(contains('2026-')));
      expect(
        state.pluginSessionFields('org.example.verify101')['authLastAtText'],
        '尚未',
      );
      state.dispose();
    });

    test('V101/4b 源卡账号行仍绑定宿主脱敏与相对时间字段', () {
      final texts = _nodes(
        _page(views, 'auth'),
        'styledText',
      ).map((hit) => hit.node['value']).whereType<String>().toSet();
      expect(texts, contains('{{authPhoneMasked}}'));
      expect(texts, contains('校园统一身份 · {{authLastAtText}}认证'));
      expect(texts, contains('尚未登录'));
    });
  });

  group('A-15 关于登录卡正文', () {
    test('V101/5 正文逐字等于 v5.1.1 基准原文', () {
      Map<String, dynamic>? card;
      for (final hit in _nodes(_page(views, 'auth'), 'panel')) {
        final kids = (hit.node['children'] as List).cast<Map>();
        if (kids.length < 2) continue;
        final headTexts = ((kids.first['children'] as List?) ?? const [])
            .cast<Map>()
            .map((child) => child['value'])
            .whereType<String>();
        if (headTexts.contains('关于登录')) card = hit.node;
      }
      expect(card, isNotNull, reason: '关于登录卡应存在');
      final body = (card!['children'] as List)[1].cast<String, dynamic>();
      expect(body['type'], 'styledText');
      expect(body['value'], _aboutLoginBody);
      expect(body['value'], isNot(contains('Cookie')));
    });
  });

  group('A-21 登录校验文案', () {
    test('V101/6 两道校验文案与动态码长度规则', () {
      final phoneChecks = ['w82CheckPhone', 'checkPhone'];
      for (final entry in ['sendSmsCode', 'loginWithSms'].asMap().entries) {
        final step = _flowStep(flows, entry.value, phoneChecks[entry.key]);
        expect(step['matches'], r'^1[3-9]\d{9}$');
        expect(step['message'], _phoneMessage);
        expect(step['message'], isNot(contains('格式不正确')));
      }
      final trim = _flowStep(flows, 'loginWithSms', 'a21CodeTrimmed');
      expect(trim['op'], 'extract');
      expect(trim['input'], 'code');
      expect(trim['pattern'], r'^\s*(.*?)\s*$');
      final code = _flowStep(flows, 'loginWithSms', 'checkCode');
      expect(code['input'], 'a21CodeTrimmed');
      expect(code['matches'], r'^.{4,}$');
      expect(code['message'], _codeMessage);
    });

    test('V101/6b 真实解释器跑校验：空/短码与非法手机号都按基准文案拒绝', () async {
      final steps = _flowSteps(flows, 'loginWithSms')
          .where(
            (step) => const {
              'checkPhone',
              'a21CodeTrimmed',
              'checkCode',
            }.contains(step['id']),
          )
          .toList();
      expect(steps, hasLength(3));
      Future<({String code, String message})> run(
        Map<String, Object?> vars,
      ) async {
        try {
          await _runSynthetic(steps, initialVars: vars);
          return (code: 'ok', message: '');
        } on PluginFailure catch (failure) {
          return (code: failure.code, message: failure.message);
        }
      }

      final badPhone = await run({'phone': '12345', 'code': '1234'});
      expect(badPhone.code, 'FLOW_ASSERTION_FAILED');
      expect(badPhone.message, _phoneMessage);
      final shortCode = await run({'phone': '13800000000', 'code': ' 123 '});
      expect(shortCode.message, _codeMessage);
      final emptyCode = await run({'phone': '13800000000', 'code': ''});
      expect(emptyCode.message, _codeMessage);
      final padded = await run({'phone': '13800000000', 'code': ' 1234 '});
      expect(padded.code, 'ok');
    });
  });

  group('E-09 考试列表内边距', () {
    test('V101/7 左右 pagePadding、顶部 8、底部只留底栏避让', () {
      final padding = _page(views, 'academics')['listPadding'] as Map;
      expect(padding['left'], 16);
      expect(padding['right'], 16);
      expect(padding['top'], 8);
      expect(padding['bottom'], 0);
      expect(padding['bottomNav'], isTrue);
      final basePadding = _page(baseViews, 'academics')['listPadding'] as Map;
      expect(basePadding['bottom'], 8, reason: '0.1.100 多出的 8');
    });
  });

  group('L-06 学期行样式', () {
    test('V101/8 圆角 12、当前学期 accent 图标与边框、「当前」徽标、右箭头', () {
      final lists = _nodes(
        _page(views, 'calendar'),
        'collection',
      ).where((hit) => hit.node['bind'] == 'termEntries').toList();
      expect(lists, hasLength(1));
      final item = (lists.first.node['item'] as Map).cast<String, dynamic>();
      expect(item['radius'], 12);
      final panel = ((item['children'] as List).first as Map)
          .cast<String, dynamic>();
      expect(panel['radius'], 12);
      expect(panel['borderToneField'], 'borderTone');
      final row = ((panel['children'] as List).first as Map)
          .cast<String, dynamic>();
      final kids = (row['children'] as List).cast<Map>().toList();
      // 基准：当前学期 accent、其余 textSecondary（对应 neutral）。
      expect(kids[0]['type'], 'when');
      expect(kids[0]['varEquals'], '当前');
      expect(((kids[0]['children'] as List).first as Map)['tone'], 'accent');
      expect(kids[1]['type'], 'when');
      expect(kids[1]['varNotEquals'], '当前');
      expect(((kids[1]['children'] as List).first as Map)['tone'], 'neutral');
      expect(((kids[0]['children'] as List).first as Map)['name'], 'eventNote');
      expect((row['flex'] as List).cast<int>(), [0, 0, 1, 0]);
      final texts = (kids[3]['children'] as List).cast<Map>().toList();
      final badgeLabels = <String>[];
      final badgeTones = <String>[];
      for (final node in texts) {
        if (node['type'] != 'when') continue;
        for (final child in (node['children'] as List).cast<Map>()) {
          if (child['type'] == 'badge') {
            badgeLabels.add(child['label'].toString());
            badgeTones.add(child['tone'].toString());
          }
        }
      }
      expect(badgeLabels, ['当前', '进行中']);
      expect(badgeTones, ['accent', 'success']);
      expect(texts.last['name'], 'chevronRight');
    });
  });

  group('S-22 源卡站点识别展示', () {
    test('V101/9 实验教务源卡显示三态识别结果并挂在启用开关后', () {
      final page = _page(views, 'auth');
      final states = _nodes(
        page,
        'when',
      ).where((hit) => hit.node['var'] == 'aexpSiteDetectState').toList();
      expect(states, hasLength(3));
      final labels = <String>[];
      final tones = <String>[];
      for (final hit in states) {
        final badge = ((hit.node['children'] as List).first as Map)
            .cast<String, dynamic>();
        expect(badge['type'], 'badge');
        labels.add(badge['label'].toString());
        tones.add(badge['tone'].toString());
      }
      expect(labels, ['站点识别 · 已识别', '站点识别 · 需重新登录', '站点识别 · 当前离线']);
      expect(tones, ['success', 'warning', 'neutral']);
      final actions = page['actions'] as Map;
      expect(actions['detectAexpSite'], 'detectAexpSite');
      final followUps = page['actionFollowUps'] as Map;
      expect((followUps['toggleAexp'] as List), ['detectAexpSite']);
      // 三态行挂在「实验教务系统」源卡容器里，紧跟在启用开关之后。
      final switchRow = _nodes(
        page,
        'switchRow',
      ).where((hit) => hit.node['label'] == '实验教务系统').toList();
      expect(switchRow, hasLength(1));
      final container = switchRow.first.parent;
      expect(container, isNotNull);
      final types = _childTypes(container!);
      expect(types.indexOf('when'), 1);
    });
  });

  group('H-26 综合页保存失败文案', () {
    test('V101/10 保存链路写后回读，失败给「综合页设置保存失败，请重试」', () async {
      final steps = _flowSteps(flows, 'saveHub');
      expect(
        steps.map((step) => step['id']),
        containsAll(<String>['a26VerifyHubOrder', 'a26AssertHubOrder']),
      );
      final assertion = _flowStep(flows, 'saveHub', 'a26AssertHubOrder');
      expect(assertion['op'], 'assert');
      expect(assertion['empty'], isFalse);
      expect(assertion['message'], _hubSaveMessage);
      final vars = <String, Object?>{
        'hubOrder': ['calendar', 'jw'],
        'hubPinned': <String>[],
        'hubHidden': <String>[],
      };
      // 正常存储：写入后回读能取到刚写的排序，流程走完不抛。
      final outputs = await _runSynthetic(steps, initialVars: vars);
      expect(outputs, isNotNull);
      // 写入被静默丢弃：回读断言失败，宿主逐字展示制品声明的文案。
      ({String code, String message})? failure;
      try {
        await _runSynthetic(
          steps,
          initialVars: vars,
          storage: _DropWriteStorage(),
        );
      } on PluginFailure catch (error) {
        failure = (code: error.code, message: error.message);
      }
      expect(failure, isNotNull);
      final hubFailure = failure!;
      expect(hubFailure.code, 'FLOW_ASSERTION_FAILED');
      expect(hubFailure.message, _hubSaveMessage);
      // 宿主侧：存储错误码换成可读文案，不再把 STORAGE_* 直接抛给用户。
      final hostSource = File(
        'lib/ui/external_plugin_page.dart',
      ).readAsStringSync();
      expect(hostSource, contains('_storageFailureText'));
      expect(hostSource, contains('STORAGE_LIMIT'));
    });
  });
}
