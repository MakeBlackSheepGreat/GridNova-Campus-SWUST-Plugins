// 0.1.98 parity 修复验证（宿主 1.32.0 可选能力 + 剩余 flows 缺口）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_98_parity.dart
//
// 只读插件源码 JSON 与制品节点，渲染走真实宿主 DeclarativeViews/DeclarativePage；
// 0 网络、0 真实账号或成绩、0 设备、0 正式签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/calendar_metrics.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_data_snapshot.dart';
import 'package:gridnova_campus/school/school_profile.dart';
import 'package:gridnova_campus/ui/state/app_state.dart';
import 'package:gridnova_campus/ui/theme.dart';
import 'package:provider/provider.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.98';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.97';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      'c46d984db2281b2ab559b9878c844b21e1b6d8bc606de174a7049197683aed6e',
  'flows.json':
      '45735cef01bb1fccaef6d98999d7fb6cc8177f238e3fd47098572458062a0e05',
  'views.json':
      '8f9f4b78375ae90c76e5ebbe537dccf78674b7299ce02cae384f8f162ad69e90',
};

const String _restoreSession = 'restoreSession';
const int _pdfMaxBytes = 24 * 1024 * 1024;
const String _matrixNoDataWarning = '未从老教务系统中识别出可解析的数据表，可能该账号下本学期暂无数据';
const String _holidayMarkLabel = '休';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

Map<String, dynamic> _page(Map<String, dynamic> views, String id) =>
    ((views['pages'] as Map)[id] as Map).cast<String, dynamic>();

Map<String, dynamic> _at(Map<String, dynamic> node, List<Object> path) {
  Object? current = node;
  for (final key in path) {
    if (key is int) {
      current = (current! as List)[key];
    } else {
      current = (current! as Map)[key];
    }
  }
  return (current! as Map).cast<String, dynamic>();
}

List<Map<String, dynamic>> _walkMaps(Object? node) {
  final out = <Map<String, dynamic>>[];
  void walk(Object? value) {
    if (value is Map) {
      out.add(value.cast<String, dynamic>());
      for (final child in value.values) {
        walk(child);
      }
    } else if (value is List) {
      for (final child in value) {
        walk(child);
      }
    }
  }

  walk(node);
  return out;
}

List<Map<String, dynamic>> _flows(Map<String, dynamic> flows, String name) =>
    (((flows['flows'] as Map)[name] as Map)['steps'] as List)
        .cast<Map>()
        .map((step) => step.cast<String, dynamic>())
        .toList();

Map<String, dynamic> _flowStep(
  Map<String, dynamic> flows,
  String flowName,
  String stepId,
) {
  for (final step in _flows(flows, flowName)) {
    if (step['id'] == stepId) return step;
  }
  fail(flowName + ' 缺少步骤 ' + stepId);
}

List<Map<String, dynamic>> _texts(Map<String, dynamic> page) =>
    _walkMaps(page).where((node) => node['type'] == 'styledText').toList();

List<Map<String, dynamic>> _dialogs(Map<String, dynamic> page) =>
    _walkMaps(page).where((node) => node['type'] == 'dialog').toList();

Map<String, Object?> _probeDoc(Map<String, Object?> root) => {
  'schemaVersion': 2,
  'pages': {
    'probe': {'title': 'probe', 'root': root},
  },
};

Future<void> _pumpNodes(
  WidgetTester tester,
  List<Object?> nodes,
  Map<String, Object?> data,
) async {
  activeMd3Theme = Md3Theme.defaultBlue;
  AppTheme.apply(Brightness.light);
  final definition = DeclarativeViews.parse(
    _probeDoc({'type': 'column', 'gap': 8, 'children': nodes}),
  ).page('probe')!;
  final appState = AppState();
  addTearDown(appState.dispose);
  tester.view.physicalSize = const Size(420, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: appState,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: DeclarativePage(definition: definition, data: data),
      ),
    ),
  );
  await tester.pump();
}

/// 把制品里声明的登录入口字段搬进探针页：解析与渲染都走宿主真实实现，
/// 只把根节点换成稳定文本，避免整页上万节点拖慢渲染。
PageDefinition _loginProbePage(
  Map<String, dynamic> page,
  String pageId,
  Map<String, Object?>? sourceSync,
) {
  final actions = (page['actions'] as Map).cast<String, Object?>();
  final doc = <String, Object?>{
    'schemaVersion': 2,
    'pages': {
      'probe': <String, Object?>{
        'title': pageId,
        'actions': {_restoreSession: actions[_restoreSession]},
        if (page['needsLoginAction'] != null)
          'needsLoginAction': page['needsLoginAction'],
        if (sourceSync != null) 'sourceSync': sourceSync,
        'root': {
          'type': 'column',
          'children': [
            {'type': 'styledText', 'value': '正文'},
          ],
        },
      },
    },
  };
  return DeclarativeViews.parse(doc).page('probe')!;
}

Future<void> _pumpPage(
  WidgetTester tester,
  PageDefinition definition, {
  required Map<String, Object?> data,
  required List<String> calls,
}) async {
  activeMd3Theme = Md3Theme.defaultBlue;
  AppTheme.apply(Brightness.light);
  final appState = AppState();
  addTearDown(appState.dispose);
  tester.view.physicalSize = const Size(420, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: appState,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: DeclarativePage(
          definition: definition,
          data: data,
          onActionWithSource: (action, _) => calls.add(action),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');
  final baseFlows = _readJson(_baseDir + '/flows.json');

  group('0.1.98 结构与数据', () {
    test('V98/1 继承 0.1.97 冻结基线，全量视图可解析，flows 新增 detectAexpSite', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.97/' + entry.key,
        );
      }
      final parsed = DeclarativeViews.parse(views);
      final baseParsed = DeclarativeViews.parse(baseViews);
      expect(parsed.pageIds.toSet(), baseParsed.pageIds.toSet());
      final current = (flows['flows'] as Map).keys.toSet();
      final base = (baseFlows['flows'] as Map).keys.toSet();
      expect(current.length, base.length + 1, reason: '只新增一个 flow');
      expect(current.difference(base), {'detectAexpSite'});
      expect(base.difference(current), isEmpty);
    });

    test('V98/1b 全量 flows 都能被宿主解析器接受（含新增与改写的步骤）', () {
      final document = (flows as Map).cast<String, Object?>();
      final names = (flows['flows'] as Map).keys.cast<String>().toList();
      expect(names, hasLength(45));
      for (final name in names) {
        final parsed = DeclarativeFlow.fromDocument(document, name);
        expect(parsed.id, name, reason: name);
      }
      for (final name in (baseFlows['flows'] as Map).keys.cast<String>()) {
        expect(
          () => DeclarativeFlow.fromDocument(
            (baseFlows as Map).cast<String, Object?>(),
            name,
          ),
          returnsNormally,
          reason: '0.1.97/' + name,
        );
      }
    });

    test('V98/2 manifest 提到 0.1.98、下限 1.32.0 并声明 school.profile', () {
      final baseManifest = _readJson(_baseDir + '/manifest.json');
      expect(manifest['version'], '0.1.98');
      expect(baseManifest['version'], '0.1.97');
      expect(manifest['hostRange'], '>=1.32.0 <2.0.0');
      expect(baseManifest['hostRange'], '>=1.31.0 <2.0.0');
      expect(
        jsonEncode(manifest['permissions']),
        jsonEncode(baseManifest['permissions']),
      );
      final features = (manifest['features'] as List).cast<String>();
      expect(features, hasLength(20));
      expect(features.any((item) => item.contains('1.32.0')), isTrue);
      expect(features.every((item) => item.length <= 80), isTrue);
      final description = manifest['description'] as String;
      expect(description.length <= 200, isTrue);
      expect(description.startsWith('0.1.98：继承 0.1.97'), isTrue);

      final contributes = (manifest['contributes'] as List).cast<Map>();
      final baseContributes = (baseManifest['contributes'] as List).cast<Map>();
      expect(contributes.length, baseContributes.length + 1);
      expect(
        jsonEncode(contributes.take(baseContributes.length).toList()),
        jsonEncode(baseContributes),
        reason: '既有 contributes 顺序与内容不变',
      );
      final profileEntry = contributes.last;
      expect(profileEntry['slot'], 'school.profile');
      expect(profileEntry.containsKey('flow'), isFalse);
      expect(profileEntry.containsKey('view'), isFalse);
      final profile = (profileEntry['profile'] as Map).cast<String, Object?>();
      expect(profile['id'], 'swust');
      expect((profile['calendar'] as Map).length, 3);
      expect((profile['holidays'] as List).length, 9);
      expect(
        (baseManifest['contributes'] as List).cast<Map>().any(
          (item) => item['slot'] == 'school.profile',
        ),
        isFalse,
        reason: '0.1.97 未发布档案',
      );
    });

    test('V98/3 L-23/L-24 校历改读快照，写死日期表全部删除', () {
      final steps = _flows(flows, 'refreshCalendar');
      final ids = steps.map((step) => step['id']).toList();
      expect(ids.contains('hset'), isFalse);
      expect(ids.contains('bset'), isFalse);
      expect(ids.contains('holidayMarks86'), isFalse);
      final text = jsonEncode(steps);
      expect(text.contains('2026-09-15'), isFalse);
      expect(text.contains('builtinTerms'), isFalse);

      final semesters = steps.firstWhere((step) => step['id'] == 'so') as Map;
      expect(semesters['op'], 'semester_overview');
      expect(semesters['builtin'], 'schoolCalendar');

      final holidays = steps.firstWhere((step) => step['id'] == 'ho') as Map;
      expect(holidays['holidays'], 'schoolHolidays');
      expect(holidays['saveMarksAs'], 'calendarMarksRaw');

      final marks =
          steps.firstWhere((step) => step['id'] == 'holidayMarkLabels98')
              as Map;
      expect(marks['op'], 'map_records');
      expect(marks['input'], 'calendarMarksRaw');
      expect(marks['saveAs'], 'calendarMarks');
      final label = ((marks['fields'] as Map)['label'] as Map)
          .cast<String, Object?>();
      expect(label['value'], _holidayMarkLabel);
      expect(label.containsKey('path'), isFalse);

      final monthIds = _flows(flows, 'pickMonth').map((s) => s['id']).toList();
      expect(monthIds.contains('holidayMarkLabels98'), isTrue);
      expect(monthIds.contains('e3marks'), isTrue);
      final monthHo = _flowStep(flows, 'pickMonth', 'ho');
      expect(monthHo['holidays'], 'schoolHolidays');

      // 0.1.97 原值：三份写死的日期表都在。
      final baseIds = _flows(
        baseFlows,
        'refreshCalendar',
      ).map((s) => s['id']).toList();
      expect(baseIds.contains('hset'), isTrue);
      expect(baseIds.contains('bset'), isTrue);
      expect(baseIds.contains('holidayMarks86'), isTrue);
      final baseSo = _flowStep(baseFlows, 'refreshCalendar', 'so');
      expect(baseSo['builtin'], 'builtinTerms');
      expect(
        _flowStep(baseFlows, 'refreshCalendar', 'ho')['holidays'],
        'holidays',
      );
    });

    test('V98/4 S-50 PDF 字节请求声明 24 MiB 与 followRedirects=false', () {
      final step = _flowStep(flows, 'loadPlanPdf', 'bytes');
      expect(step['op'], 'request');
      expect(step['responseType'], 'base64');
      expect(step['maxBytes'], _pdfMaxBytes);
      expect(step['followRedirects'], isFalse);
      final baseStep = _flowStep(baseFlows, 'loadPlanPdf', 'bytes');
      expect(baseStep.containsKey('maxBytes'), isFalse);
      expect(baseStep.containsKey('followRedirects'), isFalse);
    });

    test('V98/5 S-29 老教务空数据改走 warnings 通道', () {
      final steps = _flows(flows, 'syncMatrixFull');
      final ids = steps.map((step) => step['id']).toList();
      expect(ids.contains('requireMatrixData'), isFalse);
      final count = _flowStep(flows, 'syncMatrixFull', 's29AnyRowsCount');
      expect(count['op'], 'count_list');
      expect(count['input'], 'matrixAnyRows');
      final warn = _flowStep(flows, 'syncMatrixFull', 's29NoDataWarning');
      expect(warn['op'], 'map_value');
      expect(warn['input'], 'matrixAnyCount');
      expect((warn['values'] as Map)['0'], _matrixNoDataWarning);
      expect(warn['default'], '');
      final emit = _flowStep(flows, 'syncMatrixFull', 's29EmitWarnings');
      expect(emit['op'], 'emit');
      expect(emit['saveAs'], 'warnings');
      expect(emit['input'], 'matrixNoDataWarning');
      expect(
        ids.indexOf('s29AnyRowsCount') > ids.indexOf('appendMatrixAnyRows'),
        isTrue,
      );
      expect(
        ids.indexOf('s29AnyRowsCount') < ids.indexOf('countMatrixGrades'),
        isTrue,
      );

      final baseIds = _flows(
        baseFlows,
        'syncMatrixFull',
      ).map((s) => s['id']).toList();
      expect(baseIds.contains('requireMatrixData'), isTrue);
      final baseAssert = _flowStep(
        baseFlows,
        'syncMatrixFull',
        'requireMatrixData',
      );
      expect(baseAssert['op'], 'assert');
      expect(baseAssert['empty'], isFalse);
      expect(baseAssert['message'], _matrixNoDataWarning);
      expect(
        jsonEncode(_flows(baseFlows, 'syncMatrixFull')).contains('"warnings"'),
        isFalse,
      );
    });

    test('V98/6 S-19 考试字段占位词守卫只剔除占位词', () {
      final step = _flowStep(flows, 'syncJwglxtExams', 'mapExamsRaw');
      final fields = (step['fields'] as Map).cast<String, dynamic>();
      final guard = RegExp((fields['location'] as Map)['regex'] as String);
      for (final name in ['location', 'seatNo', 'examType']) {
        final field = (fields[name] as Map).cast<String, dynamic>();
        expect(
          field['regex'],
          (fields['location'] as Map)['regex'],
          reason: name,
        );
        expect(field['group'], 1, reason: name);
        expect(field['default'], '', reason: name);
      }
      for (final placeholder in [
        '-',
        '--',
        '—',
        '待定',
        '时间待定',
        '未安排',
        '未公布',
        '未放开不可查',
        '暂无',
        '无',
        'null',
      ]) {
        expect(guard.firstMatch(placeholder), isNull, reason: placeholder);
      }
      for (final real in ['教3-201', '东区 2201', 'A101', '体育馆']) {
        final match = guard.firstMatch(real);
        expect(match, isNotNull, reason: real);
        expect(match!.group(1), real, reason: real);
      }
      final baseFields =
          (_flowStep(baseFlows, 'syncJwglxtExams', 'mapExamsRaw')['fields']
                  as Map)
              .cast<String, dynamic>();
      for (final name in ['location', 'seatNo', 'examType']) {
        expect(
          (baseFields[name] as Map).containsKey('regex'),
          isFalse,
          reason: name,
        );
      }
    });

    test('V98/7 S-23 实验教务分页上限 12 -> 20', () {
      for (final flowName in ['syncAexpLight', 'syncAexpFull']) {
        final step = _flowStep(flows, flowName, 'aexpPages');
        expect(step['maxPages'], 20, reason: flowName);
        expect(step['op'], 'http_pages');
        expect(
          _flowStep(baseFlows, flowName, 'aexpPages')['maxPages'],
          12,
          reason: flowName,
        );
      }
    });

    test('V98/8 S-22 新增 detectAexpSite 并输出站点/版本/登录态', () {
      final steps = _flows(flows, 'detectAexpSite');
      expect(steps.first['id'], 's22ReadDesktopUa');
      final targets = _flowStep(flows, 'detectAexpSite', 's22ProbeTargets');
      expect(
        jsonEncode(targets['value']),
        contains('https://sjjx.dean.swust.edu.cn/aexp/stuIndex.jsp'),
      );
      expect(
        _flowStep(flows, 'detectAexpSite', 's22ProbePages')['op'],
        'fetch_urls',
      );
      final emits = steps
          .where((step) => step['op'] == 'emit')
          .map((step) => step['saveAs'])
          .toSet();
      expect(
        emits,
        containsAll(<String>{
          'aexpSiteMatched',
          'aexpSiteVersion',
          'aexpSiteDetectState',
          'aexpSiteEvidence',
          'aexpSiteEvidenceCount',
          'aexpSiteProbeStatus',
          'aexpSiteProbeUrl',
          'aexpSiteProbeFinalUrl',
        }),
      );
      expect(_flowStep(flows, 'detectAexpSite', 's22Version')['value'], 'AEXP');
      final state = _flowStep(flows, 'detectAexpSite', 's22State');
      final values = (state['values'] as Map).cast<String, Object?>();
      expect(values['true|true'], 'needsLogin');
      expect(values['true|false'], 'detected');
      expect(values['false|false'], 'offline');
      expect(jsonEncode(steps), contains('aexp|实践教学|stuIndex'));
      expect((flows['flows'] as Map).containsKey('detectAexpSite'), isTrue);
      expect(
        (baseFlows['flows'] as Map).containsKey('detectAexpSite'),
        isFalse,
      );
      final ids = steps.map((step) => step['id']).toSet();
      expect(ids.length, steps.length, reason: '步骤 id 不重复');
    });

    test('V98/9 G-53 成绩行课程名补 fontSize 14', () {
      final hits = _texts(_page(views, 'academics'))
          .where(
            (node) =>
                jsonEncode(node['value']) == '{"field":"courseName"}' &&
                node['style'] == 'label' &&
                node['color'] == 'onSurface',
          )
          .toList();
      expect(hits, hasLength(1));
      expect(hits.single['fontSize'], 14);
      expect(hits.single['maxLines'], 1);
      final baseHits = _texts(_page(baseViews, 'academics'))
          .where(
            (node) =>
                jsonEncode(node['value']) == '{"field":"courseName"}' &&
                node['style'] == 'label' &&
                node['color'] == 'onSurface',
          )
          .toList();
      expect(baseHits.single.containsKey('fontSize'), isFalse);
    });

    test('V98/10 S-38 needsLoginAction 指向已绑定的 restoreSession', () {
      for (final pageId in ['academics', 'credit']) {
        final page = _page(views, pageId);
        final actions = (page['actions'] as Map).cast<String, dynamic>();
        expect(actions[_restoreSession], _restoreSession, reason: pageId);
        final sourceSync = (page['sourceSync'] as Map).cast<String, dynamic>();
        var entries = 0;
        for (final group in sourceSync.values) {
          for (final entry in (group as List).cast<Map>()) {
            expect(entry['needsLoginAction'], _restoreSession, reason: pageId);
            entries++;
          }
        }
        expect(entries > 0, isTrue, reason: pageId);
        final baseActions = (_page(baseViews, pageId)['actions'] as Map)
            .cast<String, dynamic>();
        expect(
          baseActions.containsKey(_restoreSession),
          isFalse,
          reason: pageId,
        );
      }
      final auth = _page(views, 'auth');
      expect(auth['needsLoginAction'], _restoreSession);
      expect((auth['actions'] as Map)[_restoreSession], _restoreSession);
      expect(_page(baseViews, 'auth').containsKey('needsLoginAction'), isFalse);
      var total = 0;
      for (final pageId in ['academics', 'credit']) {
        for (final group
            in (_page(views, pageId)['sourceSync'] as Map).values) {
          total += (group as List).length;
        }
      }
      expect(total, 8, reason: 'academics 1 + credit 7 条源级声明');
    });

    test('V98/11 对话框图标：仅基准带图标的两处声明 icon', () {
      const expected = {'addReview': 'addTask', 'trialGpa': 'calculate'};
      final all = <Map<String, dynamic>>[];
      for (final pageId in (views['pages'] as Map).keys) {
        all.addAll(_dialogs(_page(views, pageId as String)));
      }
      expect(all, hasLength(5));
      for (final dialog in all) {
        final action = dialog['action'] as String;
        if (expected.containsKey(action)) {
          expect(dialog['icon'], expected[action], reason: action);
        } else {
          expect(
            dialog.containsKey('icon'),
            isFalse,
            reason: 'v5.1.1 的 ' + action + ' 对话框标题区无图标',
          );
        }
      }
      final plain = all
          .where((dialog) => !expected.containsKey(dialog['action']))
          .map((dialog) => dialog['action'])
          .toList();
      expect(plain.toSet(), {'rescheduleReview', 'signOut'});
      expect(plain.where((a) => a == 'signOut'), hasLength(2));
    });

    test('V98/12 不产出签名与打包产物', () {
      expect(File(_targetDir + '/plugin.sig.json').existsSync(), isFalse);
      expect(File(_targetDir + '/plugin.gnplugin').existsSync(), isFalse);
    });
  });

  group('0.1.98 宿主联动（真渲染）', () {
    testWidgets('V98/13 G-53 成绩行课程名渲染为 14px 单行', (tester) async {
      final node = _texts(_page(views, 'academics'))
          .where(
            (item) =>
                jsonEncode(item['value']) == '{"field":"courseName"}' &&
                item['style'] == 'label' &&
                item['color'] == 'onSurface',
          )
          .single;
      await _pumpNodes(tester, [node], {'courseName': '高等数学A'});
      final text = tester.widget<Text>(find.text('高等数学A'));
      expect(text.style?.fontSize, 14);
      expect(text.maxLines, 1);
    });

    testWidgets('V98/14 源级 needsLoginAction 渲染「重新登录」并派发 restoreSession', (
      tester,
    ) async {
      final page = _page(views, 'academics');
      final definition = _loginProbePage(page, 'academics', page['sourceSync']);
      final calls = <String>[];
      await _pumpPage(
        tester,
        definition,
        data: const {
          'syncResultNeedsLogin': true,
          'sourceSyncDatasetResults': [
            {'sourceId': 'jwglxt', 'needsLogin': true, 'statusLabel': '需要重新登录'},
          ],
        },
        calls: calls,
      );
      expect(find.text('重新登录'), findsOneWidget);
      expect(find.text('登录状态已失效，需要重新登录'), findsOneWidget);
      await tester.tap(find.text('重新登录'));
      await tester.pumpAndSettle();
      expect(calls, [_restoreSession]);
    });

    testWidgets('V98/14b 页面级 needsLoginAction（auth）同样渲染并派发', (tester) async {
      final page = _page(views, 'auth');
      final definition = _loginProbePage(page, 'auth', null);
      final calls = <String>[];
      await _pumpPage(
        tester,
        definition,
        data: const {'syncResultNeedsLogin': true},
        calls: calls,
      );
      expect(find.text('重新登录'), findsOneWidget);
      await tester.tap(find.text('重新登录'));
      await tester.pumpAndSettle();
      expect(calls, [_restoreSession]);
    });

    test('V98/15 档案贡献可被宿主解析，并投影成 schoolCalendar / schoolHolidays', () {
      final contributes = (manifest['contributes'] as List).cast<Map>();
      final profile =
          (contributes.firstWhere(
                    (item) => item['slot'] == 'school.profile',
                  )['profile']
                  as Map)
              .cast<String, Object?>();
      final parsed = SchoolProfile.fromJson(profile);
      expect(parsed.id, 'swust');
      expect(parsed.calendar.length, 3);
      expect(parsed.holidays.length, 9);

      final calendar = schoolCalendarRows(parsed);
      expect(calendar, hasLength(3));
      expect(calendar.first['id'], '2026-2027-1');
      expect(calendar.first['startDate'], '2026-08-31');
      expect(calendar.first['endDate'], '2027-01-17');
      expect(calendar.first['totalWeeks'], 20);
      expect(calendar.first['startMonth'], '2026-08');
      expect(calendar.first['name'], '');
      expect(calendar[1]['startDate'], '2027-02-22');
      expect(calendar[1]['endDate'], '2027-07-11');
      expect(calendar[2]['startDate'], '2027-08-30');
      expect(calendar[2]['endDate'], '2028-01-16');

      final holidays = schoolHolidayRows(parsed);
      expect(holidays, hasLength(9));
      expect(holidays.first['name'], '中秋节');
      expect(holidays.first['start'], '2026-09-15');
      expect(holidays.first['days'], 1);
      final nationalDay = holidays.firstWhere(
        (row) => row['start'] == '2026-10-01',
      );
      expect(nationalDay['name'], '国庆节');
      expect(nationalDay['end'], '2026-10-07');
      expect(nationalDay['days'], 7);
      for (final row in holidays) {
        expect(row['tone'], 'danger');
      }
      // 没有档案时两个投影都是空列表，不会回落任何内置学校值。
      expect(schoolCalendarRows(null), isEmpty);
      expect(schoolHolidayRows(null), isEmpty);
    });

    testWidgets('V98/16 快照假期经 holiday_overview 出 marks，月历渲染 7 个「休」角标', (
      tester,
    ) async {
      final contributes = (manifest['contributes'] as List).cast<Map>();
      final profile =
          (contributes.firstWhere(
                    (item) => item['slot'] == 'school.profile',
                  )['profile']
                  as Map)
              .cast<String, Object?>();
      final holidays = schoolHolidayRows(SchoolProfile.fromJson(profile));
      final overview = computeHolidayOverview(
        holidays: holidays,
        month: '2026-10',
        now: DateTime(2026, 12, 29),
      );
      final marks = (overview['marks']! as List).cast<Map<String, Object?>>();
      expect(marks, hasLength(7), reason: '国庆 10/1–10/7');
      expect(marks.first['date'], '2026-10-01');
      expect(marks.first['tone'], 'danger');
      expect(
        marks.first.containsKey('label'),
        isFalse,
        reason: '宿主 marks 只带 tone',
      );
      // 插件侧 holidayMarkLabels98 的等价映射：只补「休」角标。
      final withLabels = [
        for (final mark in marks) {...mark, 'label': _holidayMarkLabel},
      ];
      final upcoming = (overview['upcoming']! as List)
          .cast<Map<String, Object?>>();
      expect(upcoming, hasLength(7), reason: '2026-12-29 之后仍有 7 个假期');
      expect(upcoming.first['name'], '元旦');

      final node = _at(_page(views, 'calendar'), [
        'root',
        'children',
        2,
        'children',
        1,
      ]);
      expect(node['type'], 'calendar');
      expect(node['markLabels'], isTrue);
      await _pumpNodes(
        tester,
        [node],
        {'calendarMonth': '2026-10', 'calendarMarks': withLabels},
      );
      expect(find.text(_holidayMarkLabel), findsNWidgets(7));
      // 不带 label 的 marks 不渲染角标（证明角标是插件侧补的）。
      await _pumpNodes(
        tester,
        [node],
        {'calendarMonth': '2026-10', 'calendarMarks': marks},
      );
      expect(find.text(_holidayMarkLabel), findsNothing);
    });
  });
}
