// 0.1.96 parity 修复验证（G-47 / E-12 / H-27 / H-28 / I-11+I-12）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_96_parity.dart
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
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.96';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.95';

const Map<String, String> _baseSha256 = {
  'manifest.json': '7339e2938f02141920f3bc278e71bb543ac7e400ca62e19ad3d1033a0b5e2a20',
  'flows.json': '0b8f8d42822d4579f33d6dfa503cf3b3dd6da399f74e8d9e83c471294ea3f1b1',
  'views.json': '611115d6de134eb40730e5843c5924c92e58f95f7ddebda0a6e0a21e94c0b44a',
};

const String _gradeDetailTitle = '成绩明细';
const String _gradeDetailSubtitleOld = '{{gradeDetailCountText}}';
const String _gradeDetailSubtitleNew = '共 {{filteredCount}} 门';
const String _nextExamLabel = '最近一场考试';
const String _calendarLabelOld = '学习';
const String _calendarLabelNew = '学习与教务入口';
const String _commonSystemsTitle = '常用教务与校园系统';
const String _calendarUrl = 'https://www.swust.edu.cn/11130/list.htm';
const String _libraryUrl = 'https://lib.swust.edu.cn/';
const String _campusBadge = '需校园网 / aTrust';
const String _admissionMergedTail = '（七）由学院统一组织面试，确定20—30人的最后人选。';

const List<String> _hubOrder = [
  'calendar',
  'jw',
  'innovation',
  'shuttle',
  'contacts',
  'facilities',
];

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _readText(String path) => File(path).readAsStringSync();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

Map<String, dynamic> _page(Map<String, dynamic> views, String id) =>
    ((views['pages'] as Map)[id] as Map).cast<String, dynamic>();

List<Map<String, dynamic>> _walkMaps(Object? node) {
  final out = <Map<String, dynamic>>[];
  void walk(Object? value) {
    if (value is Map) {
      final typed = value.cast<String, dynamic>();
      out.add(typed);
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

bool _hasText(Object? node, String text) => _walkMaps(node).any(
  (item) => item['type'] == 'styledText' && item['value'] == text,
);

// 成绩明细共有三处 collapsible：隐藏态两处（subtitle 已隐藏）与常驻一处；
// 只有常驻那处绑定 gradesList 计数，G-47 说的是它。
List<Map<String, dynamic>> _gradeDetailCollapsibles(Map<String, dynamic> page) =>
    _walkMaps(page)
        .where(
          (node) =>
              node['type'] == 'collapsible' &&
              node['title'] == _gradeDetailTitle &&
              node['countFrom'] == 'gradesList',
        )
        .toList();

List<Map<String, dynamic>> _nextExamPanels(Map<String, dynamic> page) =>
    _walkMaps(page).where((node) {
      if (node['type'] != 'panel') return false;
      final children = node['children'];
      if (children is! List) return false;
      return children.any(
        (child) =>
            child is Map &&
            child['type'] == 'row' &&
            _hasText(child, _nextExamLabel),
      );
    }).toList();

Map<String, dynamic> _manageNode(Map<String, dynamic> hub) =>
    _walkMaps(hub).singleWhere((node) => node['type'] == 'manage');

Map<String, dynamic> _sectionsNode(Map<String, dynamic> hub) =>
    _walkMaps(hub).singleWhere((node) => node['type'] == 'managedSections');

Map<String, dynamic> _sectionOf(Map<String, dynamic> hub, String id) {
  final sections = _sectionsNode(hub);
  return (sections['items'] as List)
      .cast<Map>()
      .map((entry) => entry.cast<String, dynamic>())
      .firstWhere((entry) => entry['id'] == id);
}

List<Map<String, dynamic>> _sectionChildren(Map<String, dynamic> hub, String id) =>
    (_sectionOf(hub, id)['children'] as List)
        .cast<Map>()
        .map((entry) => entry.cast<String, dynamic>())
        .toList();

List<String> _httpUrls(Map<String, dynamic> views) => [
  for (final node in _walkMaps(views))
    if (node['url'] is String && (node['url'] as String).startsWith('http'))
      node['url'] as String,
];

List<Map<String, dynamic>> _innovationClasses(Map<String, dynamic> flows) {
  final flow = ((flows['flows'] as Map)['innovationData'] as Map);
  final steps = (flow['steps'] as List).cast<Map>();
  return (steps.first['value'] as List)
      .cast<Map>()
      .map((entry) => entry.cast<String, dynamic>())
      .toList();
}

List<Map<String, dynamic>> _paragraphs(Map<String, dynamic> classRow) =>
    (classRow['paragraphs'] as List)
        .cast<Map>()
        .map((entry) => entry.cast<String, dynamic>())
        .toList();

final RegExp _numberedTitle = RegExp(r'^[0-9]+[.、]');

Map<String, int> _misSplitByClass(List<Map<String, dynamic>> classes) {
  final out = <String, int>{};
  for (final classRow in classes) {
    final count = _paragraphs(classRow)
        .where((paragraph) => _numberedTitle.hasMatch('' + (paragraph['title'] as String? ?? '')))
        .length;
    if (count > 0) out[classRow['id'] as String] = count;
  }
  return out;
}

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
    _probeDoc({
      'type': 'column',
      'gap': 8,
      'children': nodes,
    }),
  ).page('probe')!;
  final appState = AppState();
  addTearDown(appState.dispose);
  tester.view.physicalSize = const Size(400, 1600);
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

List<Map<String, Object?>> _gradeRows(int count, {int failed = 0}) => [
  for (var index = 0; index < count; index++)
    <String, Object?>{
      'courseName': '合成课程 ' + (index + 1).toString(),
      'metaLine': '3.0 学分 · 专业必修',
      'scoreDisplay': index < failed ? '52' : '88',
      'scoreTone': 'onSurface',
      'hasNumericScoreText': true,
      'retakeTag57': '',
      'courseType': '必修',
      'degreeTag57': '',
    },
];

void main() {
  final flows = _readJson(_targetDir + '/flows.json');
  final views = _readJson(_targetDir + '/views.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');
  final baseFlows = _readJson(_baseDir + '/flows.json');

  group('0.1.96 结构与数据', () {
    test('V96/1 继承 0.1.95 冻结基线，且全量视图可被宿主解析', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.95/' + entry.key,
        );
      }
      final parsed = DeclarativeViews.parse(views);
      final baseParsed = DeclarativeViews.parse(baseViews);
      expect(parsed.pageIds.toSet(), baseParsed.pageIds.toSet());
      for (final pageId in parsed.pageIds) {
        expect(parsed.page(pageId), isNotNull, reason: pageId);
      }
      expect(parsed.page('hub'), isNotNull);
      expect(parsed.page('academics'), isNotNull);
      expect(parsed.page('innovationDetail'), isNotNull);
    });

    test('V96/2 G-47 明细副标题回到 filteredCount，制品不再引用 gradeDetailCountText', () {
      final academics = _page(views, 'academics');
      final collapsibles = _gradeDetailCollapsibles(academics);
      expect(collapsibles, hasLength(1));
      final detail = collapsibles.single;
      expect(detail['subtitle'], _gradeDetailSubtitleNew);
      expect(detail['countFrom'], 'gradesList');

      final baseDetail = _gradeDetailCollapsibles(_page(baseViews, 'academics')).single;
      expect(baseDetail['subtitle'], _gradeDetailSubtitleOld, reason: '0.1.95 原值');

      expect(_readText(_targetDir + '/flows.json').contains('gradeDetailCountText'), isFalse);
      expect(_readText(_targetDir + '/views.json').contains('gradeDetailCountText'), isFalse);
      expect(_readText(_baseDir + '/flows.json').contains('gradeDetailCountText'), isFalse);
    });

    test('V96/3 E-12 最近一场考试面板由 primary 主色底承载，且 0.1.95 本已具备', () {
      final academics = _page(views, 'academics');
      final panels = _nextExamPanels(academics);
      expect(panels, hasLength(1));
      final panel = panels.single;
      expect(panel['tone'], 'primary');
      expect(panel['radius'], 16);
      expect(panel['padding'], 14);
      expect(panel['gap'], 4);

      final basePanel = _nextExamPanels(_page(baseViews, 'academics')).single;
      expect(
        basePanel['tone'],
        'primary',
        reason: 'E-12 判定过期：0.1.95 已声明 tone primary（写在 children 之后）',
      );
      expect(basePanel['radius'], 16);
    });

    test('V96/4 H-27 calendar 分组标签改为「学习与教务入口」，其余五项不动', () {
      final hub = _page(views, 'hub');
      final baseHub = _page(baseViews, 'hub');
      final items = (_manageNode(hub)['items'] as List)
          .cast<Map>()
          .map((entry) => entry.cast<String, dynamic>())
          .toList();
      final baseItems = (_manageNode(baseHub)['items'] as List)
          .cast<Map>()
          .map((entry) => entry.cast<String, dynamic>())
          .toList();
      expect(items.map((entry) => entry['id']).toList(), _hubOrder);
      expect(baseItems.map((entry) => entry['id']).toList(), _hubOrder);
      expect(items.first['label'], _calendarLabelNew);
      expect(baseItems.first['label'], _calendarLabelOld, reason: '0.1.95 原值');
      for (var index = 1; index < _hubOrder.length; index++) {
        expect(items[index]['label'], baseItems[index]['label'], reason: _hubOrder[index]);
      }

      final sections = (_sectionsNode(hub)['items'] as List)
          .cast<Map>()
          .map((entry) => entry.cast<String, dynamic>())
          .toList();
      expect(sections.map((entry) => entry['id']).toList(), _hubOrder);
      expect(sections.first['title'], _calendarLabelNew);
      expect(_sectionOf(baseHub, 'calendar')['title'], _calendarLabelOld, reason: '0.1.95 原值');
      for (var index = 1; index < _hubOrder.length; index++) {
        expect(
          sections[index]['title'],
          _sectionOf(baseHub, _hubOrder[index])['title'],
          reason: _hubOrder[index],
        );
      }
      expect(_manageNode(baseHub)['hint'], _manageNode(hub)['hint']);
      expect(_page(baseViews, 'hub')['title'], _page(views, 'hub')['title']);
    });

    test('V96/5 H-28 常用教务与校园系统补校历与图书馆两条外部浏览器入口', () {
      final hub = _page(views, 'hub');
      final baseHub = _page(baseViews, 'hub');
      final children = _sectionChildren(hub, 'jw');
      final baseChildren = _sectionChildren(baseHub, 'jw');

      final titleIndex = children.indexWhere(
        (node) => node['type'] == 'styledText' && node['value'] == _commonSystemsTitle,
      );
      expect(titleIndex, greaterThanOrEqualTo(0));
      final baseTitleIndex = baseChildren.indexWhere(
        (node) => node['type'] == 'styledText' && node['value'] == _commonSystemsTitle,
      );
      expect(baseTitleIndex, greaterThanOrEqualTo(0));

      final rows = (children[titleIndex + 1]['children'] as List)
          .cast<Map>()
          .map((entry) => entry.cast<String, dynamic>())
          .toList();
      final baseRows = (baseChildren[baseTitleIndex + 1]['children'] as List)
          .cast<Map>()
          .map((entry) => entry.cast<String, dynamic>())
          .toList();
      expect(baseRows.length, 7);
      expect(rows.length, baseRows.length + 4);
      for (var index = 0; index < baseRows.length; index++) {
        expect(jsonEncode(rows[index]), jsonEncode(baseRows[index]));
      }

      expect(rows[baseRows.length]['type'], 'divider');
      final calendarRow = rows[baseRows.length + 1];
      expect(calendarRow['type'], 'actionRow');
      expect(calendarRow['label'], '校历');
      expect(calendarRow['subtitle'], '每学期的开学日与教学周安排');
      expect(calendarRow['url'], _calendarUrl);
      expect(calendarRow['target'], 'external');
      expect(calendarRow['trailingIcon'], 'openInNew');
      expect(calendarRow.containsKey('badge'), isFalse, reason: '基准校历为公开页，无内网徽标');

      expect(rows[baseRows.length + 2]['type'], 'divider');
      final libraryRow = rows.last;
      expect(libraryRow['type'], 'actionRow');
      expect(libraryRow['label'], '图书馆');
      expect(libraryRow['subtitle'], '借阅查询 · 电子资源');
      expect(libraryRow['url'], _libraryUrl);
      expect(libraryRow['badge'], _campusBadge);
      expect(libraryRow['badgeTone'], 'warning');
      expect(libraryRow['target'], 'external');

      final baseUrls = _httpUrls(baseViews);
      expect(baseUrls, hasLength(10), reason: '0.1.95 全量 URL 10 条');
      expect(baseUrls.contains(_calendarUrl), isFalse);
      expect(baseUrls.contains(_libraryUrl), isFalse);
      final urls = _httpUrls(views);
      expect(urls, hasLength(12));
      expect(urls.contains(_calendarUrl), isTrue);
      expect(urls.contains(_libraryUrl), isTrue);
      // 其余分组保持逐字节一致，改动只在 jw 常用系统面板末尾。
      for (final sectionId in _hubOrder.where((id) => id != 'jw' && id != 'calendar')) {
        expect(
          jsonEncode(_sectionOf(hub, sectionId)),
          jsonEncode(_sectionOf(baseHub, sectionId)),
          reason: sectionId,
        );
      }
    });

    test('V96/6 I-11/I-12 inn10 第 6 段标题误切并回正文，其余 18 处留待下一版', () {
      final classes = _innovationClasses(flows);
      final baseClasses = _innovationClasses(baseFlows);
      expect(classes, hasLength(25));

      final target = classes.firstWhere((row) => row['id'] == 'inn10');
      final baseTarget = baseClasses.firstWhere((row) => row['id'] == 'inn10');
      expect(_paragraphs(baseTarget), hasLength(8), reason: '0.1.95 原为 8 段');
      expect(_paragraphs(baseTarget)[5]['title'], startsWith('3.0，且无不及格科目。'));
      expect(_paragraphs(baseTarget)[5]['text'], '');

      final paragraphs = _paragraphs(target);
      expect(paragraphs, hasLength(7), reason: '合并后 7 段，与 inn01 等基准班同构');
      expect(
        paragraphs.map((row) => row['title']).toList(),
        [
          '一、负责人介绍',
          '二、班级简介',
          '三、师资团队',
          '四、专业融合',
          '五、招生方式',
          '六、培养模式',
          '七、特色活动及成效',
        ],
      );
      final admission = paragraphs[4]['text'] as String;
      expect(admission.contains('3.0，且无不及格科目。'), isTrue);
      expect(admission.endsWith(_admissionMergedTail), isTrue);
      expect(admission.length, 244);
      expect(
        _paragraphs(target).where(
          (row) => _numberedTitle.hasMatch(row['title'] as String? ?? ''),
        ),
        isEmpty,
      );
      expect(target['body'], baseTarget['body'], reason: '只改预切结果，不动 body 原文');

      final remaining = _misSplitByClass(classes);
      expect(remaining, {'inn03': 8, 'inn04': 6, 'inn17': 4});
      final baseRemaining = _misSplitByClass(baseClasses);
      expect(baseRemaining, {'inn03': 8, 'inn04': 6, 'inn10': 1, 'inn17': 4});
      for (final row in classes) {
        if (row['id'] == 'inn10') continue;
        expect(jsonEncode(row), jsonEncode(
          baseClasses.firstWhere((base) => base['id'] == row['id']),
        ));
      }
    });

    test('V96/7 manifest 提升到 0.1.96 且保持协议与特性上限', () {
      final baseManifest = _readJson(_baseDir + '/manifest.json');
      expect(manifest['version'], '0.1.96');
      expect(baseManifest['version'], '0.1.95');
      expect(manifest['hostRange'], '>=1.31.0 <2.0.0');
      expect(manifest['hostRange'], baseManifest['hostRange']);
      expect(jsonEncode(manifest['permissions']), jsonEncode(baseManifest['permissions']));
      expect(jsonEncode(manifest['contributes']), jsonEncode(baseManifest['contributes']));
      final features = (manifest['features'] as List).cast<String>();
      expect(features, hasLength(20));
      expect(features.last, contains('成绩明细副标题回到筛选后门数'));
      expect(features.every((item) => item.length <= 80), isTrue);
      final description = manifest['description'] as String;
      expect(description.length <= 200, isTrue);
      expect(description.startsWith('0.1.96：继承 0.1.95'), isTrue);
      expect(File(_targetDir + '/plugin.sig.json').existsSync(), isFalse);
      expect(File(_targetDir + '/plugin.gnplugin').existsSync(), isFalse);
    });
  });

  group('0.1.96 宿主渲染', () {
    testWidgets('V96/8 G-47 明细副标题随筛选后行数变化（8 门 / 1 门）', (tester) async {
      final collapsible = _gradeDetailCollapsibles(_page(views, 'academics')).single;
      await _pumpNodes(tester, [collapsible], {
        'gradeFilteredRows': _gradeRows(8, failed: 1),
        'gradeQuery': '',
        'gradeOnlyFailed': false,
        'hideGrades': false,
      });
      expect(find.text(_gradeDetailTitle), findsOneWidget);
      expect(find.text('共 8 门'), findsOneWidget);

      await _pumpNodes(tester, [collapsible], {
        'gradeFilteredRows': _gradeRows(1, failed: 1),
        'gradeQuery': '',
        'gradeOnlyFailed': true,
        'hideGrades': false,
      });
      expect(find.text('共 1 门'), findsOneWidget);
      expect(find.text('共 8 门'), findsNothing);
    });

    testWidgets('V96/9 E-12 最近一场考试面板底色为 primaryContainer@0.72', (tester) async {
      final panel = _nextExamPanels(_page(views, 'academics')).single;
      await _pumpNodes(tester, [panel], {
        'nextExamCountdown': '还有 3 天',
        'nextExamCourse': '高等数学A',
        'nextExamDetail': '2027-01-15 14:00 · 西2-305',
        'nextExamSemesterLine': '2026-2027学年第一学期 · 第 19 周',
        'reviewTasks': const <Object?>[],
      });
      final scheme = Theme.of(
        tester.element(find.byType(DeclarativePage)),
      ).colorScheme;
      Color? fill;
      final containers = find.ancestor(
        of: find.text(_nextExamLabel),
        matching: find.byType(Container),
      );
      for (final element in containers.evaluate()) {
        final decoration = (element.widget as Container).decoration;
        if (decoration is BoxDecoration && decoration.color != null) {
          fill = decoration.color;
          break;
        }
      }

      expect(fill, isNotNull, reason: '面板必须由带底色的 Container 承载');
      expect(fill, scheme.primaryContainer.withValues(alpha: 0.72));
      expect(fill, isNot(scheme.surfaceContainer), reason: '默认 tone surface 会退化成 surfaceContainer');
    });
  });
}
