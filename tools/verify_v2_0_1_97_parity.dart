// 0.1.97 parity 修复验证（宿主 2026-12-29 能力批次 + 剩余插件侧缺口）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_97_parity.dart
//
// 只读插件源码 JSON 与制品节点，渲染走真实宿主 DeclarativeViews/DeclarativePage；
// 0 网络、0 真实账号或成绩、0 设备、0 正式签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/ui/state/app_state.dart';
import 'package:gridnova_campus/ui/theme.dart';
import 'package:provider/provider.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.97';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.96';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '2cdcf1b4f0473a5122a5c276c0ed8c6ad95f7933a28d12f20335d8525f5a516a',
  'flows.json':
      '63d7cfa446d5442ced9706235b6b4ad479546989330a43c10447e90feb0e7948',
  'views.json':
      'e259ad0949cc68973668d69d2a2bae9a88cae68b3654db6dbdf791cb2120af85',
};

const String _semesterTooltip = '切换学期';
const String _deleteReviewTooltip = '删除复习任务';
const String _courseTypeTooltip = '课程性质';
const String _scoreDisplayValue = '{"field":"scoreDisplay"}';

const List<String> _sectionTitles = [
  '一、负责人介绍',
  '二、班级简介',
  '三、师资团队',
  '四、专业融合',
  '五、招生方式',
  '六、培养模式',
  '七、特色活动及成效',
];

final RegExp _numberedTitle = RegExp(r'^[0-9]+[.、]');
final RegExp _smallSection = RegExp('^[一二三四五六七八九十]+、.{0,16}\$');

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

List<Map<String, dynamic>> _icons(Map<String, dynamic> page) => _walkMaps(page)
    .where(
      (node) =>
          node['type'] == 'icon' &&
          node['name'] is String &&
          (node['name'] as String).isNotEmpty,
    )
    .toList();

Map<String, dynamic> _singleIcon(
  Map<String, dynamic> page,
  String name,
  num size,
  String tone,
) {
  final hits = _icons(page)
      .where(
        (node) =>
            node['name'] == name &&
            node['size'] == size &&
            node['tone'] == tone,
      )
      .toList();
  expect(
    hits,
    hasLength(1),
    reason: 'icon ' + name + '/' + size.toString() + '/' + tone,
  );
  return hits.single;
}

List<Map<String, dynamic>> _panels(Map<String, dynamic> page) =>
    _walkMaps(page).where((node) => node['type'] == 'panel').toList();

List<Map<String, dynamic>> _texts(Map<String, dynamic> page) =>
    _walkMaps(page).where((node) => node['type'] == 'styledText').toList();

List<Map<String, dynamic>> _flows(Map<String, dynamic> flows, String name) =>
    (((flows['flows'] as Map)[name] as Map)['steps'] as List)
        .cast<Map>()
        .map((step) => step.cast<String, dynamic>())
        .toList();

List<Map<String, dynamic>> _innovationClasses(Map<String, dynamic> flows) =>
    ((_flows(flows, 'innovationData').first['value'] as List))
        .cast<Map>()
        .map((row) => row.cast<String, dynamic>())
        .toList();

List<Map<String, dynamic>> _paragraphs(Map<String, dynamic> classRow) =>
    (classRow['paragraphs'] as List)
        .cast<Map>()
        .map((row) => row.cast<String, dynamic>())
        .toList();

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
  tester.view.physicalSize = const Size(420, 1600);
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

/// 找到某个锚点文本上方、圆角等于 radius 的外层 Container（面板本体）。
Container? _containerWithRadius(
  WidgetTester tester,
  Finder anchor,
  double radius,
) {
  final containers = find.ancestor(
    of: anchor,
    matching: find.byType(Container),
  );
  for (final element in containers.evaluate()) {
    final widget = element.widget as Container;
    final decoration = widget.decoration;
    if (decoration is BoxDecoration &&
        decoration.borderRadius == BorderRadius.circular(radius)) {
      return widget;
    }
  }
  return null;
}

bool _hasTabularFigures(TextStyle? style) {
  final features = style?.fontFeatures;
  if (features == null) return false;
  return features.any((feature) => feature.feature == 'tnum');
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');
  final baseFlows = _readJson(_baseDir + '/flows.json');

  group('0.1.97 结构与数据', () {
    test('V97/1 继承 0.1.96 冻结基线，且全量视图可被宿主解析', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.96/' + entry.key,
        );
      }
      final parsed = DeclarativeViews.parse(views);
      final baseParsed = DeclarativeViews.parse(baseViews);
      expect(parsed.pageIds.toSet(), baseParsed.pageIds.toSet());
      for (final pageId in parsed.pageIds) {
        expect(parsed.page(pageId), isNotNull, reason: pageId);
      }
    });

    test('V97/2 六个图标名按基准改名（E-11 / C-33 / C-10 / L-19 / L-20 / G-06）', () {
      _singleIcon(_page(views, 'academics'), 'insightsOutlined', 34, 'neutral');
      _singleIcon(_page(views, 'academics'), 'eventBusy', 18, 'warning');
      _singleIcon(_page(views, 'calendar'), 'eventAvailable', 15, 'accent');
      _singleIcon(_page(views, 'calendar'), 'notifications', 12, 'muted');
      // 基准给 48，宿主 V2IconSpec.size 解析上限是 40，制品保留 40 不越界。
      _singleIcon(_page(views, 'plan'), 'pictureAsPdf', 40, 'muted');
      _singleIcon(_page(views, 'credit'), 'ruleFolder', 17, 'accent');

      // 0.1.96 原值：同一位置还是旧图标名，尺寸 40。
      _singleIcon(_page(baseViews, 'academics'), 'menuBook', 34, 'neutral');
      _singleIcon(_page(baseViews, 'academics'), 'event', 18, 'warning');
      _singleIcon(_page(baseViews, 'calendar'), 'event', 15, 'accent');
      _singleIcon(_page(baseViews, 'calendar'), 'schedule', 12, 'muted');
      _singleIcon(_page(baseViews, 'plan'), 'description', 40, 'muted');
      _singleIcon(_page(baseViews, 'credit'), 'menuBook', 17, 'accent');
    });

    test('V97/3 panel.paddingRight 按基准补三处（G-07 / G-52 / E-24）', () {
      final hero = _panels(_page(views, 'academics'))
          .where(
            (node) =>
                node['tone'] == 'hero' &&
                node['radius'] == 18 &&
                node['padding'] == 12,
          )
          .single;
      expect(hero['paddingLeft'], 16);
      expect(hero['paddingRight'], 16);

      final row = _panels(_page(views, 'academics'))
          .where(
            (node) =>
                node['radius'] == 13 &&
                node['padding'] == 12 &&
                node['borderToneField'] == 'cardBorder57',
          )
          .single;
      expect(row['paddingLeft'], 14);
      expect(row['paddingRight'], 14);

      final cards = _panels(_page(views, 'academics'))
          .where(
            (node) =>
                node['radius'] == 15 &&
                node['padding'] == 10 &&
                node['borderToneField'] == 'dayTone52',
          )
          .toList();
      expect(cards, hasLength(4));
      for (final card in cards) {
        expect(card['paddingLeft'], 12);
        expect(card['paddingRight'], 12);
      }

      // 0.1.96 三个位置都没有 paddingRight（右侧回落 padding）。
      final basePanels = _panels(_page(baseViews, 'academics'));
      final baseHero = basePanels
          .where(
            (node) =>
                node['tone'] == 'hero' &&
                node['radius'] == 18 &&
                node['padding'] == 12,
          )
          .single;
      expect(baseHero.containsKey('paddingRight'), isFalse);
      expect(
        basePanels
            .where((node) => node['borderToneField'] == 'cardBorder57')
            .single
            .containsKey('paddingRight'),
        isFalse,
      );
      for (final card in basePanels.where(
        (node) => node['borderToneField'] == 'dayTone52',
      )) {
        expect(card.containsKey('paddingRight'), isFalse);
      }
    });

    test('V97/4 styledText 排版三处声明（G-12 / G-55 / E-24）', () {
      final gpa = _texts(_page(views, 'academics'))
          .where(
            (node) =>
                node['value'] == '{{statsGpaText}}' && node['fontSize'] == 36,
          )
          .single;
      expect(gpa['letterSpacing'], -1.2);
      expect(gpa['lineHeight'], 1);
      expect(gpa['tabularFigures'], isTrue);

      final score = _texts(
        _page(views, 'academics'),
      ).where((node) => jsonEncode(node['value']) == _scoreDisplayValue).single;
      expect(score['lineHeight'], 1.1);
      expect(score['tabularFigures'], isTrue);

      final dates = _texts(
        _page(views, 'academics'),
      ).where((node) => node['value'] == '{{dateShort}}').toList();
      expect(dates, hasLength(8));
      for (final date in dates) {
        expect(date['tabularFigures'], isTrue, reason: 'E-24 日期块等宽数字');
      }

      final baseGpa = _texts(_page(baseViews, 'academics'))
          .where(
            (node) =>
                node['value'] == '{{statsGpaText}}' && node['fontSize'] == 36,
          )
          .single;
      expect(baseGpa.containsKey('letterSpacing'), isFalse);
      expect(baseGpa.containsKey('tabularFigures'), isFalse);
    });

    test('V97/5 select 参数按基准补三处（G-08 / G-17 / E-10 / G-44）', () {
      final selects = _walkMaps(
        _page(views, 'academics'),
      ).where((node) => node['type'] == 'select').toList();

      final gradeSemester = selects
          .where((node) => node['bind'] == 'gradeSemesterOptions')
          .single;
      expect(gradeSemester['tooltip'], _semesterTooltip);
      expect(gradeSemester['triggerRadius'], 11);
      expect(gradeSemester['menuRadius'], 13);
      expect(gradeSemester['menuOffsetY'], 44);
      expect(gradeSemester['checkBold'], isTrue);

      final examSemester = selects
          .where((node) => node['bind'] == 'examSemesterOptions')
          .single;
      expect(examSemester['tooltip'], _semesterTooltip);
      expect(
        examSemester.containsKey('label'),
        isFalse,
        reason: 'E-10 label 不再当浮动标签',
      );
      expect(examSemester['compact'], isTrue);
      expect(examSemester['icon'], 'event');
      expect(examSemester['triggerRadius'], 11);
      expect(examSemester['menuRadius'], 13);
      expect(examSemester['menuOffsetY'], 44);
      expect(examSemester['checkBold'], isTrue);
      expect(examSemester['maxWidth'], 400);

      final courseType = selects
          .where((node) => node['label'] == '课程类型')
          .single;
      expect(courseType['tooltip'], _courseTypeTooltip);
      expect(courseType['triggerRadius'], 10);

      // 0.1.96 三个 select 都没有 tooltip。
      final baseSelects = _walkMaps(
        _page(baseViews, 'academics'),
      ).where((node) => node['type'] == 'select').toList();
      expect(baseSelects, hasLength(3));
      for (final node in baseSelects) {
        expect(node.containsKey('tooltip'), isFalse);
      }
    });

    test('V97/6 C-14 四段段序与 20% 未得段', () {
      final bar = _walkMaps(_page(views, 'credit'))
          .where((node) => node['type'] == 'segmentBar' && node['height'] == 7)
          .single;
      final items = (bar['items'] as List).cast<Map>().toList();
      expect(items, hasLength(4));
      expect(items.map((item) => item['tone']).toList(), [
        'accent',
        'accent',
        'success',
        'success',
      ]);
      expect((items[0]['value'] as Map)['field'], 'segRate76ReqEarned');
      expect((items[1]['value'] as Map)['field'], 'segRate76ReqPending');
      expect((items[2]['value'] as Map)['field'], 'segRate76EleEarned');
      expect((items[3]['value'] as Map)['field'], 'segRate76ElePending');
      expect(items[0].containsKey('alpha'), isFalse);
      expect(items[1]['alpha'], 0.2);
      expect(items[2].containsKey('alpha'), isFalse);
      expect(items[3]['alpha'], 0.2);

      final baseItems =
          ((_walkMaps(_page(baseViews, 'credit'))
                          .where(
                            (node) =>
                                node['type'] == 'segmentBar' &&
                                node['height'] == 7,
                          )
                          .single['items']
                      as List)
                  .cast<Map>())
              .toList();
      expect((baseItems[1]['value'] as Map)['field'], 'segRate76EleEarned');
      expect(baseItems.any((item) => item.containsKey('alpha')), isFalse);
    });

    test('V97/7 I-11/I-12 剩余 18 处标题误切全部并回正文', () {
      final classes = _innovationClasses(flows);
      final baseClasses = _innovationClasses(baseFlows);
      expect(classes, hasLength(25));

      for (final row in classes) {
        final paragraphs = _paragraphs(row);
        expect(
          paragraphs.length,
          inInclusiveRange(5, 8),
          reason: (row['id'] as String) + ' 段落数回归门',
        );
        for (final paragraph in paragraphs) {
          final title = (paragraph['title'] as String?) ?? '';
          expect(
            _numberedTitle.hasMatch(title),
            isFalse,
            reason: (row['id'] as String) + ' 仍把编号列表当标题：' + title,
          );
          if (title.isNotEmpty) {
            expect(
              _smallSection.hasMatch(title),
              isTrue,
              reason: (row['id'] as String) + ' 标题不是小节名：' + title,
            );
          }
        }
      }

      final inn03 = classes.firstWhere((row) => row['id'] == 'inn03');
      final inn03Paragraphs = _paragraphs(inn03);
      expect(inn03Paragraphs, hasLength(7));
      expect(
        inn03Paragraphs.map((row) => row['title']).toList(),
        _sectionTitles,
      );
      final inn03Tail = inn03Paragraphs.last['text'] as String;
      expect(inn03Tail.startsWith('(一)践行赛教融合'), isTrue);
      expect(inn03Tail.contains('1.100%的传-帮-带-创成长机会'), isTrue);
      expect(inn03Tail.contains('（四）近5年，先进机电技术创新'), isTrue);

      final inn04 = classes.firstWhere((row) => row['id'] == 'inn04');
      expect(_paragraphs(inn04), hasLength(7));
      final inn04Tail = _paragraphs(inn04).last['text'] as String;
      expect(inn04Tail.contains('1.学科竞赛'), isTrue);
      expect(inn04Tail.contains('6.综合发展'), isTrue);

      final inn17 = classes.firstWhere((row) => row['id'] == 'inn17');
      final inn17Paragraphs = _paragraphs(inn17);
      expect(inn17Paragraphs, hasLength(7));
      expect(inn17Paragraphs[4]['title'], '五、招生方式');
      final admission = inn17Paragraphs[4]['text'] as String;
      expect(admission.contains('选拔流程及规模：'), isTrue);
      expect(admission.endsWith('4、招生规模：30人'), isTrue);

      // 0.1.96 原值：误切还在，段落数 15 / 13 / 11。
      expect(
        _paragraphs(baseClasses.firstWhere((row) => row['id'] == 'inn03')),
        hasLength(15),
      );
      expect(
        _paragraphs(baseClasses.firstWhere((row) => row['id'] == 'inn04')),
        hasLength(13),
      );
      expect(
        _paragraphs(baseClasses.firstWhere((row) => row['id'] == 'inn17')),
        hasLength(11),
      );
      final baseNumbered = baseClasses
          .expand(_paragraphs)
          .where(
            (row) => _numberedTitle.hasMatch((row['title'] as String?) ?? ''),
          )
          .length;
      expect(baseNumbered, 18);
      expect(inn03['body'], isNotNull);
      expect(
        inn03['body'],
        baseClasses.firstWhere((row) => row['id'] == 'inn03')['body'],
        reason: '只改预切结果，不动 body 原文',
      );
    });

    test('V97/8 S-17 成绩 id 回到「学期 + 课程名」', () {
      final steps = _flows(flows, 'syncJwglxtGrades');
      final mapGrades = steps.firstWhere(
        (step) => step['id'] == 'mapGradesRaw',
      );
      final fields = (mapGrades['fields'] as Map).cast<String, dynamic>();
      final id = (fields['id'] as Map).cast<String, dynamic>();
      expect(id['value'], 'g-{{semesterId?}}-{{courseName?}}');
      final template = id['value'] as String;
      expect(template.contains('courseCode'), isFalse);
      expect(template.contains('scoreText'), isFalse);
      expect(template.contains('nature'), isFalse);

      final baseSteps = _flows(baseFlows, 'syncJwglxtGrades');
      final baseId =
          ((baseSteps.firstWhere(
                        (step) => step['id'] == 'mapGradesRaw',
                      )['fields']
                      as Map)['id']
                  as Map)
              .cast<String, dynamic>();
      expect(
        baseId['value'],
        'g-{{semesterId?}}-{{courseCode?}}-{{courseName?}}-{{nature?}}-'
        '{{examType?}}-{{scoreText?}}',
      );
    });

    test('V97/9 S-28 matrix 同步剔除课表链路，能力收回到 grades/exams', () {
      final steps = _flows(flows, 'syncMatrixFull');
      final ids = steps.map((step) => step['id']).toList();
      expect(ids.contains('matrixScanTimetable'), isFalse);
      expect(ids.contains('matrixListTimetable'), isFalse);
      expect(ids.contains('matrixMergeSessions'), isFalse);
      expect(ids.contains('countMatrixCourses'), isFalse);
      expect(ids.contains('emitCourses'), isFalse);
      expect(ids.contains('emitSessions'), isFalse);
      expect(ids.contains('emitSyncCourses'), isFalse);
      expect(ids.contains('emitSyncSessions'), isFalse);
      for (final step in steps.where((step) => step['op'] == 'emit')) {
        expect(
          const {'courses', 'sessions'}.contains(step['input']),
          isFalse,
          reason: 'matrix 不得输出课表：' + (step['id'] as String),
        );
      }

      final anyRows = steps.firstWhere(
        (step) => step['id'] == 'appendMatrixAnyRows',
      );
      expect(anyRows['inputs'], ['grades', 'exams']);
      for (final summaryId in const [
        'setSyncSummary',
        'copymatrixSummaryText',
      ]) {
        final summary = steps.firstWhere((step) => step['id'] == summaryId);
        expect(
          summary['value'],
          '老教务全量同步查询完成：成绩 {{gradesCount}} 条、考试 {{examsCount}} 条。',
          reason: summaryId,
        );
      }
      final stepsText = jsonEncode(steps);
      expect(stepsText.contains('coursesCount'), isFalse);
      expect(stepsText.contains('sessionsCount'), isFalse);
      expect(steps, hasLength(83), reason: '121 步去掉 34 步课表链路与 4 个课表输出');

      final baseSteps = _flows(baseFlows, 'syncMatrixFull');
      expect(baseSteps, hasLength(121));
      expect(
        baseSteps.map((step) => step['id']).contains('matrixScanTimetable'),
        isTrue,
      );
    });

    test('V97/10 A-13 三源同步登录态断言声明 errorKind=needsLogin', () {
      const expected = {
        'syncJwglxtTimetable': ['requireSessionHost', 'requireSessionNoLogin'],
        'syncJwglxtExams': ['requireSessionHost', 'requireSessionNoLogin'],
        'syncAexpFull': ['aexpCasLanding', 'aexpNoLoginTimeout'],
        'syncMatrixFull': ['matrixCasLanding', 'matrixNoLogin'],
      };
      for (final entry in expected.entries) {
        final steps = _flows(flows, entry.key);
        for (final assertId in entry.value) {
          final step = steps.firstWhere((row) => row['id'] == assertId);
          expect(step['op'], 'assert');
          expect(
            step['errorKind'],
            'needsLogin',
            reason: entry.key + '/' + assertId,
          );
        }
        final baseSteps = _flows(baseFlows, entry.key);
        for (final assertId in entry.value) {
          final step = baseSteps.firstWhere((row) => row['id'] == assertId);
          expect(
            step.containsKey('errorKind'),
            isFalse,
            reason: '0.1.96 ' + entry.key + '/' + assertId,
          );
        }
      }
    });

    test('V97/11 manifest 提升到 0.1.97 且保持协议与特性上限', () {
      final baseManifest = _readJson(_baseDir + '/manifest.json');
      expect(manifest['version'], '0.1.97');
      expect(baseManifest['version'], '0.1.96');
      expect(manifest['hostRange'], '>=1.31.0 <2.0.0');
      expect(
        jsonEncode(manifest['permissions']),
        jsonEncode(baseManifest['permissions']),
      );
      expect(
        jsonEncode(manifest['contributes']),
        jsonEncode(baseManifest['contributes']),
      );
      final features = (manifest['features'] as List).cast<String>();
      expect(features, hasLength(20));
      expect(features.last, contains('宿主能力批次声明'));
      expect(features.every((item) => item.length <= 80), isTrue);
      final description = manifest['description'] as String;
      expect(description.length <= 200, isTrue);
      expect(description.startsWith('0.1.97：继承 0.1.96'), isTrue);
      expect(File(_targetDir + '/plugin.sig.json').existsSync(), isFalse);
      expect(File(_targetDir + '/plugin.gnplugin').existsSync(), isFalse);
    });
  });

  group('0.1.97 宿主渲染', () {
    testWidgets('V97/12 六个新图标名在宿主图标表里取到基准字形', (tester) async {
      final probes = <({Map<String, dynamic> node, IconData icon})>[
        (
          node: _singleIcon(
            _page(views, 'academics'),
            'insightsOutlined',
            34,
            'neutral',
          ),
          icon: Icons.insights_outlined,
        ),
        (
          node: _singleIcon(
            _page(views, 'academics'),
            'eventBusy',
            18,
            'warning',
          ),
          icon: Icons.event_busy_outlined,
        ),
        (
          node: _singleIcon(
            _page(views, 'calendar'),
            'eventAvailable',
            15,
            'accent',
          ),
          icon: Icons.event_available_rounded,
        ),
        (
          node: _singleIcon(
            _page(views, 'calendar'),
            'notifications',
            12,
            'muted',
          ),
          icon: Icons.notifications_outlined,
        ),
        (
          node: _singleIcon(_page(views, 'plan'), 'pictureAsPdf', 40, 'muted'),
          icon: Icons.picture_as_pdf_outlined,
        ),
        (
          node: _singleIcon(_page(views, 'credit'), 'ruleFolder', 17, 'accent'),
          icon: Icons.rule_folder_outlined,
        ),
      ];
      for (final probe in probes) {
        await _pumpNodes(tester, [probe.node], const {});
        expect(
          find.byIcon(probe.icon),
          findsOneWidget,
          reason: probe.icon.toString(),
        );
      }
    });

    testWidgets('V97/13 E-24 考试卡右侧内边距按基准渲染为 12', (tester) async {
      final card = _at(_page(views, 'academics'), [
        'root',
        'children',
        2,
        'children',
        1,
        'children',
        0,
        'children',
        4,
        'item',
        'children',
        1,
        'children',
        0,
      ]);
      expect(card['type'], 'panel');
      expect(card['radius'], 15);
      await _pumpNodes(
        tester,
        [card],
        {
          'dateShort': '1/15',
          'weekdayName': '周四',
          'weekText': '',
          'courseName': '高等数学A',
          'titleTone56': 'neutral',
          'dateTone56': 'accent',
          'dateBgTone56': 'accent',
          'dayText': '3',
          'dayTone52': 'warning',
          'startMark52': '',
          'endMark52': '',
          'startOnlyMark68': '',
          'examBatchText52': '',
        },
      );
      final container = _containerWithRadius(tester, find.text('高等数学A'), 15);
      expect(container, isNotNull, reason: '考试卡必须由 15 圆角的面板承载');
      final padding = container!.padding! as EdgeInsets;
      expect(padding.right, 12);
      expect(padding.left, 12);
      expect(padding.top, 10);
    });

    testWidgets('V97/14 G-12 36px 主绩点行高 1、字距 -1.2、等宽数字', (tester) async {
      final gpa = _texts(_page(views, 'academics'))
          .where(
            (node) =>
                node['value'] == '{{statsGpaText}}' && node['fontSize'] == 36,
          )
          .single;
      await _pumpNodes(tester, [gpa], {'statsGpaText': '3.86'});
      final text = tester.widget<Text>(find.text('3.86'));
      expect(text.style?.fontSize, 36);
      expect(text.style?.letterSpacing, -1.2);
      expect(text.style?.height, 1);
      expect(_hasTabularFigures(text.style), isTrue);
    });

    testWidgets('V97/15 G-55 19px 分数行高 1.1 且等宽数字', (tester) async {
      final score = _texts(
        _page(views, 'academics'),
      ).where((node) => jsonEncode(node['value']) == _scoreDisplayValue).single;
      await _pumpNodes(
        tester,
        [score],
        {'scoreDisplay': '88', 'scoreTone': 'success'},
      );
      final text = tester.widget<Text>(find.text('88'));
      expect(text.style?.fontSize, 19);
      expect(text.style?.height, 1.1);
      expect(_hasTabularFigures(text.style), isTrue);
    });

    testWidgets('V97/16 E-24 日期块 14px 使用等宽数字', (tester) async {
      final date = _texts(_page(views, 'academics'))
          .where(
            (node) =>
                node['value'] == '{{dateShort}}' && node['fontSize'] == 14,
          )
          .first;
      await _pumpNodes(
        tester,
        [date],
        {'dateShort': '1/15', 'dateTone56': 'accent'},
      );
      final text = tester.widget<Text>(find.text('1/15'));
      expect(text.style?.fontSize, 14);
      expect(_hasTabularFigures(text.style), isTrue);
    });

    testWidgets('V97/17 G-08/G-17 学期胶囊：tooltip + 11 圆角 + 勾选加粗菜单', (
      tester,
    ) async {
      final select = _walkMaps(_page(views, 'academics'))
          .where(
            (node) =>
                node['type'] == 'select' &&
                node['bind'] == 'gradeSemesterOptions',
          )
          .single;
      await _pumpNodes(
        tester,
        [select],
        {
          'gradeSemesterOptions': [
            {'value': '', 'label': '全部修读记录'},
            {'value': '2026-2027-1', 'label': '2026-2027学年第一学期'},
          ],
          'gradeSemesterScope': '',
        },
      );

      final tooltip = tester.widget<Tooltip>(find.byType(Tooltip).first);
      expect(tooltip.message, _semesterTooltip);
      final trigger = _containerWithRadius(tester, find.text('全部修读记录'), 11);
      expect(trigger, isNotNull, reason: '触发胶囊 11 圆角');

      await tester.tap(find.text('全部修读记录'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
      final picked = tester
          .widgetList<Text>(find.text('全部修读记录'))
          .where((widget) => widget.style?.fontWeight == FontWeight.w600)
          .toList();
      expect(picked, isNotEmpty, reason: '选中项加粗');
    });

    testWidgets('V97/18 E-10 考试学期选择器是胶囊 + tooltip，不再有浮动 label', (tester) async {
      final select = _walkMaps(_page(views, 'academics'))
          .where(
            (node) =>
                node['type'] == 'select' &&
                node['bind'] == 'examSemesterOptions',
          )
          .single;
      await _pumpNodes(
        tester,
        [select],
        {
          'examSemesterOptions': [
            {'value': '', 'label': '全部学期'},
            {'value': '2026-2027-1', 'label': '2026-2027学年第一学期'},
          ],
          'examSemesterScope': '',
        },
      );
      expect(
        find.byType(InputDecorator),
        findsNothing,
        reason: 'E-10 不再渲染输入框形态',
      );
      final tooltip = tester.widget<Tooltip>(find.byType(Tooltip).first);
      expect(tooltip.message, _semesterTooltip);
      expect(
        find.byIcon(Icons.event_outlined),
        findsOneWidget,
        reason: '触发胶囊带 event 图标',
      );
      expect(_containerWithRadius(tester, find.text('全部学期'), 11), isNotNull);
    });

    testWidgets('V97/19 G-44 课程性质 tooltip 与 10 圆角', (tester) async {
      final select = _walkMaps(_page(views, 'academics'))
          .where((node) => node['type'] == 'select' && node['label'] == '课程类型')
          .single;
      await _pumpNodes(tester, [select], {'gradeType': ''});
      final tooltip = tester.widget<Tooltip>(find.byType(Tooltip).first);
      expect(tooltip.message, _courseTypeTooltip);
      expect(_containerWithRadius(tester, find.text('全部'), 10), isNotNull);
    });

    testWidgets(
      'V97/20 C-14 四段实际渲染色序为 accent / accent@0.2 / success / success@0.2',
      (tester) async {
        final bar = _walkMaps(_page(views, 'credit'))
            .where(
              (node) => node['type'] == 'segmentBar' && node['height'] == 7,
            )
            .single;
        await _pumpNodes(
          tester,
          [bar],
          {
            'segRate76ReqEarned': '0.5',
            'segRate76ReqPending': '0.1',
            'segRate76EleEarned': '0.3',
            'segRate76ElePending': '0.1',
          },
        );

        Color colorOf(int index) {
          final container = tester.widget<Container>(
            find.byKey(ValueKey<String>('segmentBar-' + index.toString())),
          );
          return container.color!;
        }

        final earned = colorOf(0);
        final pending = colorOf(1);
        final electiveEarned = colorOf(2);
        final electivePending = colorOf(3);

        expect(earned.a, 1.0);
        expect(pending.a, closeTo(0.2, 1e-9));
        expect(earned.withValues(alpha: 0.2), pending);
        expect(electiveEarned.a, 1.0);
        expect(electivePending.a, closeTo(0.2, 1e-9));
        expect(electiveEarned.withValues(alpha: 0.2), electivePending);
        expect(
          earned,
          isNot(electiveEarned),
          reason: '必修 accent 与选修 success 不同色',
        );
        expect(
          (find
              .byKey(const ValueKey<String>('segmentBar-0'))
              .evaluate()
              .length),
          1,
        );
      },
    );

    testWidgets('V97/21 E-11/E-14 删除复习任务按钮渲染出基准 tooltip', (tester) async {
      final buttons = _walkMaps(_page(views, 'academics'))
          .where(
            (node) =>
                node['type'] == 'button' && node['action'] == 'removeReview',
          )
          .toList();
      expect(buttons, hasLength(2));
      for (final button in buttons) {
        expect(button['tooltip'], _deleteReviewTooltip);
        await _pumpNodes(tester, [button], const {});
        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip).first);
        expect(tooltip.message, _deleteReviewTooltip);
      }
      final baseButtons = _walkMaps(_page(baseViews, 'academics'))
          .where(
            (node) =>
                node['type'] == 'button' && node['action'] == 'removeReview',
          )
          .toList();
      expect(baseButtons, hasLength(2));
      for (final button in baseButtons) {
        expect(button.containsKey('tooltip'), isFalse);
      }
    });

    testWidgets('V97/22 E-15/G-32 两个对话框入口带基准图标并能渲染', (tester) async {
      const expected = <String, String>{
        'addReview': 'addTask',
        'trialGpa': 'calculate',
      };
      final dialogs = _walkMaps(_page(views, 'academics'))
          .where(
            (node) =>
                node['type'] == 'dialog' &&
                expected.containsKey(node['action']),
          )
          .toList();
      expect(dialogs, hasLength(2));
      for (final dialog in dialogs) {
        expect(
          dialog['icon'],
          expected[dialog['action']],
          reason: dialog['action'] as String,
        );
      }

      final trial = dialogs.firstWhere((node) => node['action'] == 'trialGpa');
      await _pumpNodes(
        tester,
        [trial],
        {'gradesInScope': const <Object?>[], 'todayDate': '2026-12-29'},
      );
      await tester.tap(find.text('预计成绩与目标绩点试算'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.calculate_outlined), findsOneWidget);
      expect(find.text('绩点试算'), findsOneWidget);

      final baseDialogs = _walkMaps(_page(baseViews, 'academics'))
          .where(
            (node) =>
                node['type'] == 'dialog' &&
                expected.containsKey(node['action']),
          )
          .toList();
      expect(baseDialogs, hasLength(2));
      for (final dialog in baseDialogs) {
        expect(dialog.containsKey('icon'), isFalse);
      }
    });
  });
}
