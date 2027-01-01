// 0.1.75 考试面板对齐切片（E-12 / E-14 / E-24 / E-30 / E-33）离线验证。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_75_exams_parity.dart
//
// 只读插件源码 JSON 与 v5.1.1 基准源码，使用合成数据，0 网络、0 设备。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _pluginId = 'cn.swust.campus-v2';
const Color _mistBlueSeed = Color(0xFF5D78D6);
const String _realFontFamily = 'MsyhRealUi75';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.75';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.74';
const String _baselineSrc =
    'third_party/swust_plugins_repo/sources/swust-legacy/exams_page.dart';

Future<void> _loadRealFonts() async {
  final fontFile = File(r'C:\Windows\Fonts\msyh.ttc');
  if (!fontFile.existsSync()) {
    throw StateError('缺少本机真实比例字体 msyh.ttc，无法做真实排版验证');
  }
  final loader = FontLoader(_realFontFamily)
    ..addFont(Future.value(ByteData.view(fontFile.readAsBytesSync().buffer)));
  await loader.load();
}

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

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

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('验证不应发起网络请求：${request.url}');
  }
}

HostBroker _broker(_NoTransport transport) => HostBroker(
      transport: transport,
      storage: MemoryPluginStorage(),
      grants: {
        _pluginId: PluginGrant.fromApprovedPermissions(const [
          PermissionRequest(capability: PluginCapability.storagePlugin),
          PermissionRequest(capability: PluginCapability.dataRead),
        ]),
      },
    );

String _isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

Map<String, Object?> _examSeed({
  required String id,
  required String courseName,
  required String? examDate,
  String startTime = '',
  String endTime = '',
  String location = '',
  String seatNo = '',
  String examBatch = '',
}) =>
    {
      'id': id,
      'courseName': courseName,
      'semesterId': '2026-2027-1',
      'examDate': examDate,
      'startTime': startTime,
      'endTime': endTime,
      'location': location,
      'seatNo': seatNo,
      'examBatch': examBatch,
    };

Future<Map<String, Object?>> _runRefreshAcademics() async {
  final flows = _readJson('$_targetDir/flows.json');
  final flow = DeclarativeFlow.fromDocument(flows, 'refreshAcademics');
  final transport = _NoTransport();
  final today = _today();
  final result = await flow.run(
    broker: _broker(transport),
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: {
      'grades': const <Object?>[],
      'planCourses': const <Object?>[],
      'calendarEvents': const <Object?>[],
      'semesters': [
        {
          'id': '2026-2027-1',
          'name': '2026-2027学年第一学期',
          'startDate': _isoDay(today.subtract(const Duration(days: 120))),
        },
      ],
      'examSemesterScope': '',
      'exams': [
        _examSeed(
          id: 'next',
          courseName: '线性代数A',
          examDate: _isoDay(today.add(const Duration(days: 1))),
          startTime: '09:00',
          endTime: '11:00',
          location: '西区教学楼 305 阶梯教室',
          seatNo: '21',
        ),
        _examSeed(
          id: 'ongoing',
          courseName: '高等数学（下）',
          examDate: _isoDay(today),
          startTime: '00:01',
          endTime: '23:59',
          location: '东区第一教学楼 101 室',
          seatNo: '8',
        ),
        _examSeed(
          id: 'soon-start-only',
          courseName: '概率论与数理统计',
          examDate: _isoDay(today.add(const Duration(days: 3))),
          startTime: '14:00',
          seatNo: '7',
        ),
        _examSeed(
          id: 'later',
          courseName: '大学英语（四）',
          examDate: _isoDay(today.add(const Duration(days: 10))),
          startTime: '08:00',
          endTime: '10:00',
          examBatch: '第一场',
        ),
        _examSeed(
          id: 'pending',
          courseName: '大学物理（下）',
          examDate: null,
          location: '待定教室',
          seatNo: '3',
        ),
        _examSeed(
          id: 'finished',
          courseName: '思想道德与法治',
          examDate: '2026-07-01',
          startTime: '09:00',
          endTime: '11:00',
          location: '西2-201',
          seatNo: '12',
        ),
      ],
    },
  );
  expect(transport.calls, 0, reason: 'refreshAcademics 合成运行不得发网络');
  return result.outputs;
}

Map<String, Object?> _reviewTask({
  required String id,
  required String title,
  required String startDate,
  required String startTime,
  required bool completed,
  required bool examDateChanged,
}) =>
    {
      'id': id,
      'title': title,
      'startAt': '${startDate}T$startTime:00',
      'endAt': '${startDate}T${startTime == '19:00' ? '20:30' : '22:00'}:00',
      'startDate': startDate,
      'startTime': startTime,
      'completed': completed,
      'relatedExamId': 'next',
      'examDateChanged': examDateChanged,
      'startShort': '${int.parse(startDate.substring(5, 7))}/'
          '${int.parse(startDate.substring(8, 10))} $startTime',
    };

Map<String, Object?> _widgetData(
  Map<String, Object?> flowOut, {
  required List<Map<String, Object?>> reviewTasks,
}) {
  final day = _isoDay(_today());
  return {
    'gradeCount': 1,
    'gradeFilteredCount': 1,
    'statsGpaText': '3.85',
    'statsRequiredGpaText': '3.72',
    'statsWeightedText': '88.6',
    'hasPlan': true,
    'creditPlanEarnedText': '110.5',
    'creditRequiredTotalText': '160.0',
    'creditRatio': 0.69,
    'creditRatioPercent': 69,
    'gradeSemesterScope': '',
    'gradeSemesterOptions': const [
      {'value': '', 'label': '全部修读记录'},
    ],
    'gradeFilteredRows': const [],
    'gradeQuery': '',
    'gradeOnlyFailed': false,
    'gradeType': '全部',
    'gradeSort': '',
    'todayDate': day,
    ...flowOut,
    'examSemesterOptions': const [
      {'value': '', 'label': '全部考试'},
    ],
    'examSemesterScope': '',
    'reviewTasks': reviewTasks,
    'reviewTaskCount': reviewTasks.length,
    'hasReviewTasks': reviewTasks.isNotEmpty,
    'orphanReviews': const [],
  };
}

Future<void> _pumpAcademics(
  WidgetTester tester, {
  required Brightness brightness,
  required double width,
  required Map<String, Object?> data,
  double textScale = 1.0,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page('academics')!;
  final scheme = ColorScheme.fromSeed(
    seedColor: _mistBlueSeed,
    brightness: brightness,
  );
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: scheme,
        brightness: brightness,
        fontFamily: _realFontFamily,
      ),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: DeclarativePage(
          key: UniqueKey(),
          definition: definition,
          data: data,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('考试').first);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Color? _blockColor(WidgetTester tester, String text) {
  final containers = tester.widgetList<Container>(
    find.ancestor(of: find.text(text), matching: find.byType(Container)),
  );
  for (final container in containers) {
    final decoration = container.decoration;
    if (decoration is BoxDecoration &&
        decoration.borderRadius == BorderRadius.circular(10)) {
      return decoration.color;
    }
  }
  return null;
}

void main() {
  setUpAll(_loadRealFonts);

  test('V75/1 manifest、hostRange 1.16、非考试分段与基准逐条对齐', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    final baseManifest = _readJson('$_baseDir/manifest.json');
    expect(manifest['version'], '0.1.75');
    expect(manifest['hostRange'], '>=1.16.0 <2.0.0');
    expect(
      SemVerRange.parse(manifest['hostRange'] as String).allows(
        SemVer.parse(kHostProtocolVersion),
      ),
      isTrue,
      reason: '宿主 $kHostProtocolVersion 不在 ${manifest['hostRange']} 内',
    );
    expect(
      jsonEncode(manifest['permissions']),
      jsonEncode(baseManifest['permissions']),
    );
    expect(
      jsonEncode(manifest['contributes']),
      jsonEncode(baseManifest['contributes']),
    );
    expect((manifest['features'] as List).length, 20);
    expect(manifest['features'].last, contains('考试分组行'));

    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    expect(pages.keys.toList(), basePages.keys.toList());
    for (final id in pages.keys) {
      if (id == 'academics') continue;
      expect(
        jsonEncode(pages[id]),
        jsonEncode(basePages[id]),
        reason: '$id 页面不应改动',
      );
    }
    final academics = pages['academics'] as Map;
    final baseAcademics = basePages['academics'] as Map;
    final pageMeta = Map<String, dynamic>.from(academics)..remove('root');
    final basePageMeta = Map<String, dynamic>.from(baseAcademics)..remove('root');
    expect(jsonEncode(pageMeta), jsonEncode(basePageMeta));
    final rootChildren = (academics['root'] as Map)['children'] as List;
    final baseRootChildren = (baseAcademics['root'] as Map)['children'] as List;
    expect(jsonEncode(rootChildren[1]), jsonEncode(baseRootChildren[1]),
        reason: '成绩分段不应改动');
    expect(jsonEncode(rootChildren[0]), jsonEncode(baseRootChildren[0]));

    final parsed = DeclarativeViews.parse(views);
    final examRoot = parsed.page('academics')!.root;
    final texts = _walk(examRoot).whereType<V2TextSpec>().toList();
    final nextCourse =
        texts.where((t) => t.value.template == '{{nextExamCourse}}');
    expect(nextCourse.single.fontSize, 17);
    expect(nextCourse.single.maxLines, 1);

    // E-12：最近卡标题与倒计时加重到 cardTitle/14。
    final nextTitle =
        texts.where((t) => t.value.resolve() == '最近一场考试');
    final countdown =
        texts.where((t) => t.value.template == '{{nextExamCountdown}}');
    expect(nextTitle.single.style, 'cardTitle');
    expect(nextTitle.single.fontSize, 14);
    expect(countdown.single.style, 'cardTitle');
    expect(countdown.single.fontSize, 14);
    final pins = _walk(examRoot)
        .whereType<V2IconSpec>()
        .where((i) => i.name == 'pushPinOutlined');
    expect(pins.single.size, 17);

    // E-14：复习任务行合为单行，改期按钮按 examDateChanged 守卫。
    final reviewCollections = _walk(examRoot)
        .whereType<V2CollectionSpec>()
        .where((c) => c.bind == 'reviewTasks')
        .toList();
    expect(reviewCollections.length, 1);
    final review = reviewCollections.single;
    expect(review.hideWhenEmpty, isTrue,
        reason: '无复习任务时不应显示「暂无复习任务」占位');
    expect(review.item, isA<V2RowSpec>());
    final reviewRow = review.item as V2RowSpec;
    expect(reviewRow.flex, [0, 0, 1, 0, 0, 0]);
    expect(reviewRow.children.length, 6);
    final changedGates = reviewRow.children
        .whereType<V2WhenSpec>()
        .where((w) => w.varName == 'examDateChanged' && w.varEquals == true);
    expect(changedGates.length, 1);
    final gatedDialog = changedGates.single.children.single;
    expect(gatedDialog, isA<V2DialogSpec>());
    expect((gatedDialog as V2DialogSpec).label.resolve(), '改期');
    expect(gatedDialog.successMessage, '复习安排已更新');
    final reviewIcons = reviewRow.children
        .whereType<V2WhenSpec>()
        .expand((w) => w.children)
        .whereType<V2IconSpec>()
        .map((i) => i.name)
        .toList();
    expect(reviewIcons, containsAll(<String>['checkCircle', 'menuBook']));
    final reviewButtons = reviewRow.children.whereType<V2ButtonSpec>().toList();
    expect(reviewButtons.single.action, 'removeReview');
    expect(reviewButtons.single.icon, 'close');
    final doneText = _walk(review.item)
        .whereType<V2TextSpec>()
        .where((t) => t.value.resolve() == '待完成');
    expect(doneText.single.style, 'small');

    // E-24/E-33：日期块挂 dateBgTone56，日期文本加重。
    for (final bind in const [
      'examOngoing',
      'examUpcoming',
      'examPending',
      'examFinished',
    ]) {
      final collections = _walk(examRoot)
          .whereType<V2CollectionSpec>()
          .where((c) => c.bind == bind)
          .toList();
      expect(collections.length, 1);
      final collection = collections.single;
      expect(collection.hideWhenEmpty, isTrue);
      expect((collection.header.single as V2TextSpec).value.template,
          contains('{{count}}'));
      final items = _walk(collection.item);
      final panels = items.whereType<V2PanelSpec>().toList();
      final toned = panels.where((p) => p.toneField == 'dateBgTone56');
      expect(toned.length, 2,
          reason: '$bind 两个日期块分支（有/无角标）都应挂 dateBgTone56');
      expect(toned.every((p) => p.radius == 10 && p.tone == 'surface'), isTrue);
      expect(
        panels
            .where((p) => p.borderToneField == 'dayTone52')
            .every((p) => p.toneField == null),
        isTrue,
        reason: '$bind 外层考试卡不应整体换底色',
      );
      final dateTexts = items
          .whereType<V2TextSpec>()
          .where((t) => t.value.template == '{{dateShort}}');
      expect(dateTexts.length, greaterThanOrEqualTo(2),
          reason: '$bind 两个日期块分支都应加重');
      for (final dateText in dateTexts) {
        expect(dateText.style, 'cardTitle');
        expect(dateText.fontSize, 14);
      }
      final courses = items
          .whereType<V2TextSpec>()
          .where((t) => t.value.field == 'courseName')
          .toList();
      expect(courses.length, 3, reason: '$bind 紧凑行 1 + 常规行 2');
      final compactCourses =
          courses.where((c) => c.fontSize == 13).toList();
      expect(compactCourses.length, 1);
      expect(compactCourses.single.style, 'label');
      expect(compactCourses.single.maxLines, 1);
      for (final course in courses.where((c) => c.fontSize == 14.5)) {
        expect(course.style, 'cardTitle');
      }
      // E-30：批次文本回到基准 caption 口径。
      final batch = items
          .whereType<V2TextSpec>()
          .where((t) => t.value.template == '{{examBatchText52}}')
          .toList();
      expect(batch.length, 2);
      for (final batchText in batch) {
        expect(batchText.style, 'caption');
        expect(batchText.color, 'onSurface');
      }
      // 地点行守卫改用 location 字段（locationText52 已从流程字段中移除）。
      final locationGates = items
          .whereType<V2WhenSpec>()
          .where((w) => w.varName == 'location')
          .toList();
      expect(locationGates.length, 1);
      expect(
        items.whereType<V2WhenSpec>().where((w) => w.varName == 'locationText52'),
        isEmpty,
      );
    }

    final baseline = File(_baselineSrc).readAsStringSync();
    for (final anchor in const [
      'Icons.check_circle',
      'Icons.menu_book_outlined',
      "Icons.push_pin_outlined, size: 17",
      'if (reviewExamDateChanged(task, exam))',
      'AppTheme.surfaceHigh',
      "tooltip: '删除复习任务'",
    ]) {
      expect(baseline.contains(anchor), isTrue, reason: '基准源码锚点缺失：$anchor');
    }
  });

  test('V75/2 SDK 解析、builder --check、flows 字段与 0 网络合成', () async {
    final sdkPackage = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(sdkPackage.version, '0.1.75');
    expect(sdkPackage.hostRange, '>=1.16.0 <2.0.0');

    final py = Platform.isWindows ? 'python' : 'python3';
    final check = Process.runSync(
      py,
      ['third_party/swust_plugins_repo/tools/build_v2_0_1_75.py', '--check'],
      stdoutEncoding: systemEncoding,
    );
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');

    final baseFlows = _readJson('$_baseDir/flows.json');
    final flows = _readJson('$_targetDir/flows.json');
    final baseSteps = ((baseFlows['flows'] as Map)['refreshAcademics']
        as Map)['steps'] as List;
    final steps =
        ((flows['flows'] as Map)['refreshAcademics'] as Map)['steps'] as List;
    expect(steps.length, baseSteps.length);
    for (var i = 0; i < steps.length; i++) {
      final a = steps[i] as Map;
      final b = baseSteps[i] as Map;
      if ((a['id'] ?? '').toString().startsWith('examBadge52')) {
        final af = Map<String, dynamic>.from(a['fields'] as Map);
        final bf = Map<String, dynamic>.from(b['fields'] as Map);
        expect(af.length, 32, reason: '${a['id']} 字段数须恰为 32');
        expect(af.containsKey('dateBgTone56'), isTrue);
        expect(af.containsKey('locationText52'), isFalse);
        expect(af['location'], isNotNull);
        expect(bf.containsKey('locationText52'), isTrue);
        af.remove('dateBgTone56');
        bf.remove('locationText52');
        expect(jsonEncode(af), jsonEncode(bf),
            reason: '${a['id']} 其余字段不得缺失或改义');
      } else {
        expect(jsonEncode(a), jsonEncode(b), reason: '步骤 ${a['id']} 不应改动');
      }
    }
    final otherFlows = ((flows['flows'] as Map).keys.toSet())
        .difference({'refreshAcademics'});
    for (final id in otherFlows) {
      expect(
        jsonEncode((flows['flows'] as Map)[id]),
        jsonEncode((baseFlows['flows'] as Map)[id]),
        reason: '流程 $id 不应改动',
      );
    }

    final out = await _runRefreshAcademics();
    expect(out['nextExamCourse'], '线性代数A');
    final upcoming = (out['examUpcoming'] as List).cast<Map>();
    final soon =
        upcoming.firstWhere((r) => r['courseName'] == '概率论与数理统计');
    expect(soon['dateBgTone56'], 'surface');
    expect(soon['dateTone56'], 'accent');
    expect(soon['dayTone52'], 'warning');
    final later = upcoming.firstWhere((r) => r['courseName'] == '大学英语（四）');
    expect(later['dateBgTone56'], 'surface');
    expect(later['examBatchText52'], '第一场');
    final ongoing = (out['examOngoing'] as List).cast<Map>().single;
    expect(ongoing['dateBgTone56'], 'surface');
    expect(ongoing['placeLineText52'], '东区第一教学楼 101 室 · 座位 8');
    final finished = (out['examFinished'] as List).cast<Map>().single;
    expect(finished['dateBgTone56'], 'neutral');
    expect(finished['dateTone56'], 'muted');
    expect(finished['dayText'], '');
    final pending = (out['examPending'] as List).cast<Map>().single;
    expect(pending['location'], '待定教室');
    expect(pending['dateShort'], '');
    expect(pending['dateBgTone56'], 'surface');
    print('OK V75/2 SDK/--check/32 字段/0 网络合成通过');
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [360.0, 320.0]) {
      testWidgets('雾蓝 ${brightness.name} ${width.toInt()}dp 复习行与日期块', (
        tester,
      ) async {
        final out = await _runRefreshAcademics();
        final day = _isoDay(_today().add(const Duration(days: 1)));
        final data = _widgetData(
          out,
          reviewTasks: [
            _reviewTask(
              id: 'rev-pending',
              title: '线性代数A复习',
              startDate: day,
              startTime: '19:00',
              completed: false,
              examDateChanged: true,
            ),
            _reviewTask(
              id: 'rev-done',
              title: '加练一套',
              startDate: day,
              startTime: '21:00',
              completed: true,
              examDateChanged: false,
            ),
          ],
        );
        final captured = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = captured.add;
        try {
          await _pumpAcademics(
            tester,
            brightness: brightness,
            width: width,
            data: data,
          );

          // E-12：最近卡标题/倒计时 14px 600。
          final nextTitle = find.text('最近一场考试');
          expect(nextTitle, findsOneWidget);
          expect(tester.widget<Text>(nextTitle).style?.fontWeight,
              FontWeight.w600);
          expect(tester.widget<Text>(nextTitle).style?.fontSize, 14.0);
          expect(find.textContaining('还有 '), findsOneWidget);

          // E-14：单行复习任务行。
          expect(find.text('线性代数A复习 · ${soonStartShort(day)}'), findsOneWidget);
          expect(find.text('加练一套 · ${doneStartShort(day)}'), findsOneWidget);
          expect(find.text('待完成'), findsOneWidget);
          expect(find.text('改期'), findsOneWidget,
              reason: '仅 examDateChanged 的任务显示改期');
          expect(find.text('删除'), findsNWidgets(2));
          expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
          expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
          expect(find.byIcon(Icons.close_rounded), findsNWidgets(2));
          expect(find.text('暂无复习任务'), findsNothing);
          expect(find.text('再加一项'), findsOneWidget,
              reason: '已有复习任务时按钮文案为「再加一项」');
          expect(find.text('安排复习'), findsNothing);

          // E-24 / E-33：已结束日期块灰底与常规强调底不同，标题/日期为 muted。
          final finishedColor = _blockColor(tester, '7/1');
          final upcomingColor = _blockColor(
            tester,
            _monthDay(_isoDay(_today().add(const Duration(days: 3)))),
          );
          expect(finishedColor, isNotNull);
          expect(upcomingColor, isNotNull);
          expect(finishedColor, isNot(upcomingColor),
              reason: '已结束日期块应为中性灰底，常规卡为普通面板底');
          final finishedCourse = find.text('思想道德与法治');
          expect(tester.widget<Text>(finishedCourse).style?.fontWeight,
              FontWeight.w600);

          // E-27 紧凑行与 E-30 批次、E-32 角标文案仍在。
          expect(find.text('大学物理（下）'), findsOneWidget);
          expect(find.text('时间待定'), findsOneWidget);
          expect(find.text('第一场'), findsOneWidget);
          expect(find.text('3 天后'), findsOneWidget);
          expect(find.text('10 天后'), findsOneWidget);
          expect(find.text('已结束 · 1'), findsOneWidget);
          expect(find.text('即将开始 · 2'), findsOneWidget);
          expect(find.text('进行中 · 1'), findsOneWidget);
          expect(find.text('时间待确认 · 1'), findsOneWidget);

          final overflowErrors = captured
              .map((e) => e.exceptionAsString())
              .where((s) => s.contains('overflowed'))
              .toList();
          expect(overflowErrors, isEmpty, reason: '渲染溢出: $overflowErrors');
          expect(tester.takeException(), isNull);
        } finally {
          FlutterError.onError = prevOnError;
        }

        // 无复习任务：只剩「安排复习」，不显示空态文案。
        await _pumpAcademics(
          tester,
          brightness: brightness,
          width: width,
          data: _widgetData(out, reviewTasks: const []),
        );
        expect(find.text('安排复习'), findsOneWidget);
        expect(find.text('暂无复习任务'), findsNothing);
        expect(find.text('改期'), findsNothing);
        expect(find.text('待完成'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

String _monthDay(String isoDay) =>
    '${int.parse(isoDay.substring(5, 7))}/${int.parse(isoDay.substring(8, 10))}';

String soonStartShort(String isoDay) => '${_monthDay(isoDay)} 19:00';

String doneStartShort(String isoDay) => '${_monthDay(isoDay)} 21:00';
